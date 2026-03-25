import UIKit
import Vision
import Supabase

// MARK: - Errors

enum UploadError: LocalizedError {
    case compressionFailed
    case contentFlagged

    var errorDescription: String? {
        switch self {
        case .compressionFailed: return "Could not prepare the image for upload."
        case .contentFlagged:    return "This photo doesn't look quite right."
        }
    }
}

// MARK: - Service

actor ImageUploadService {
    static let shared = ImageUploadService()
    private init() {}

    private let client = SupabaseService.shared.client

    // MARK: - Vision content moderation

    /// Returns true if the image passes the content check.
    func isAcceptable(_ image: UIImage) async -> Bool {
        guard let cgImage = image.cgImage else { return true }
        return await withCheckedContinuation { continuation in
            let request = VNClassifyImageRequest { request, error in
                guard error == nil,
                      let observations = request.results as? [VNClassificationObservation] else {
                    continuation.resume(returning: true)
                    return
                }
                // Flag if any high-confidence category suggests explicit content
                let flagKeywords = ["explicit", "nudity", "pornography", "adult", "suggestive"]
                let flagged = observations.contains { obs in
                    obs.confidence > 0.6 &&
                    flagKeywords.contains(where: { obs.identifier.lowercased().contains($0) })
                }
                continuation.resume(returning: !flagged)
            }
            try? VNImageRequestHandler(cgImage: cgImage, options: [:]).perform([request])
        }
    }

    // MARK: - Compression

    /// Scales down and JPEG-compresses an image to fit within maxBytes.
    func compress(_ image: UIImage, maxBytes: Int) -> Data? {
        let scaled = image.nommScaled(toMaxDimension: 1920)
        var quality: CGFloat = 0.85
        while quality >= 0.1 {
            if let data = scaled.jpegData(compressionQuality: quality), data.count <= maxBytes {
                return data
            }
            quality -= 0.1
        }
        return scaled.jpegData(compressionQuality: 0.1)
    }

    // MARK: - Upload capture photo  (path: captures/<userId>/<captureId>.jpg)

    func uploadCapturePhoto(_ image: UIImage, userId: UUID, captureId: UUID) async throws -> String {
        guard let data = compress(image, maxBytes: 1_000_000) else {
            throw UploadError.compressionFailed
        }
        let path = "captures/\(userId.uuidString)/\(captureId.uuidString).jpg"
        var opts = FileOptions()
        opts.contentType = "image/jpeg"
        opts.upsert = true
        try await client.storage.from("capture-photos").upload(path, data: data, options: opts)
        return try client.storage.from("capture-photos").getPublicURL(path: path).absoluteString
    }

    // MARK: - Upload avatar  (path: avatars/<userId>.jpg)

    func uploadAvatar(_ image: UIImage, userId: UUID) async throws -> String {
        guard let data = compress(image, maxBytes: 500_000) else {
            throw UploadError.compressionFailed
        }
        let path = "avatars/\(userId.uuidString).jpg"
        var opts = FileOptions()
        opts.contentType = "image/jpeg"
        opts.upsert = true
        try await client.storage.from("avatars").upload(path, data: data, options: opts)
        // Append timestamp to bust CDN/client caches on re-upload
        let baseUrl = try client.storage.from("avatars").getPublicURL(path: path).absoluteString
        return "\(baseUrl)?v=\(Int(Date().timeIntervalSince1970))"
    }
}

// MARK: - UIImage scaling helper

extension UIImage {
    func nommScaled(toMaxDimension maxDim: CGFloat) -> UIImage {
        let longest = max(size.width, size.height)
        guard longest > maxDim else { return self }
        let scale = maxDim / longest
        let newSize = CGSize(width: (size.width * scale).rounded(),
                            height: (size.height * scale).rounded())
        return UIGraphicsImageRenderer(size: newSize).image { _ in
            draw(in: CGRect(origin: .zero, size: newSize))
        }
    }
}
