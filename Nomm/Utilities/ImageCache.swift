import SwiftUI
import UIKit

// MARK: - Modernized Image Actor (session-scoped, bounded)

/// An actor-based image cache that handles Task pooling and concurrency safely.
actor ImageCache {
    static let shared = ImageCache()

    private let cache = NSCache<NSString, UIImage>()
    /// Tasks currently in progress — prevents duplicate network requests.
    private var tasks: [URL: Task<UIImage, Error>] = [:]

    private init() {
        cache.countLimit = 200
        cache.totalCostLimit = 50 * 1024 * 1024 // ~50 MB
    }

    /// Fetches an image, checking the memory cache and pooling active network tasks.
    func load(_ url: URL, diameter: CGFloat) async throws -> UIImage {
        // 1. Check memory cache
        if let cached = cache.object(forKey: url.absoluteString as NSString) {
            return cached
        }

        // 2. Check for an existing in-flight task
        if let existingTask = tasks[url] {
            return try await existingTask.value
        }

        // 3. Start a new task
        let task = Task<UIImage, Error> {
            defer {
                // Ensure task is removed once complete so subsequent loads can retry if needed
                Task { await self.removeTask(for: url) }
            }

            let (data, _) = try await URLSession.shared.data(from: url)
            guard let image = UIImage(data: data) else {
                throw ImageError.decodeFailed
            }

            // Scale down to save memory (3x for retina)
            let scaled = image.nommScaled(toMaxDimension: diameter * 3)
            
            let cost = scaled.jpegData(compressionQuality: 1.0)?.count ?? 0
            cache.setObject(scaled, forKey: url.absoluteString as NSString, cost: cost)
            
            return scaled
        }

        tasks[url] = task
        return try await task.value
    }

    private func removeTask(for url: URL) {
        tasks[url] = nil
    }
}

enum ImageError: Error {
    case decodeFailed
}

// MARK: - CachedAsyncImage — Modern concurrency, shimmer placeholder, fade-in

struct CachedAsyncImage<Fallback: View>: View {
    let url: URL?
    let diameter: CGFloat
    let fallback: () -> Fallback

    @State private var loadedImage: UIImage?
    @State private var isLoading = true
    @State private var currentTask: Task<Void, Never>?

    init(url: URL?, diameter: CGFloat, @ViewBuilder fallback: @escaping () -> Fallback) {
        self.url = url
        self.diameter = diameter
        self.fallback = fallback
    }

    var body: some View {
        ZStack {
            if let img = loadedImage {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFill()
                    .frame(width: diameter, height: diameter)
                    .clipShape(Circle())
                    .transition(.opacity.animation(.easeIn(duration: 0.25)))
            } else if isLoading {
                ShimmerCircle(diameter: diameter)
            } else {
                fallback()
            }
        }
        .frame(width: diameter, height: diameter)
        .task(id: url) {
            await loadIfNeeded()
        }
    }

    private func loadIfNeeded() async {
        guard let url else {
            isLoading = false
            return
        }

        do {
            let image = try await ImageCache.shared.load(url, diameter: diameter)
            withAnimation(.easeIn(duration: 0.25)) {
                loadedImage = image
                isLoading = false
            }
        } catch {
            // Task cancellation is normal when scrolling
            if !Task.isCancelled {
                isLoading = false
            }
        }
    }
}

// MARK: - CachedAsyncRect — Rectangular variant for hero images and capture card photos

struct CachedAsyncRect<Fallback: View>: View {
    let url: URL?
    let height: CGFloat
    let fallback: () -> Fallback

    @State private var loadedImage: UIImage?
    @State private var isLoading = true

    init(url: URL?, height: CGFloat, @ViewBuilder fallback: @escaping () -> Fallback) {
        self.url = url
        self.height = height
        self.fallback = fallback
    }

    var body: some View {
        ZStack {
            if let img = loadedImage {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFill()
                    .frame(maxWidth: .infinity)
                    .frame(height: height)
                    .clipped()
                    .transition(.opacity.animation(.easeInOut(duration: 0.3)))
            } else if isLoading {
                ShimmerRect(height: height)
            } else {
                fallback()
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .task(id: url) {
            await loadIfNeeded()
        }
    }

    private func loadIfNeeded() async {
        guard let url else {
            isLoading = false
            return
        }
        do {
            // Use screen width (not just height) so full-width images stay sharp at @3x
            let screenWidth = await MainActor.run { UIScreen.main.bounds.width }
            let scaleDimension = max(height, screenWidth)
            let image = try await ImageCache.shared.load(url, diameter: scaleDimension)
            withAnimation(.easeInOut(duration: 0.3)) {
                loadedImage = image
                isLoading = false
            }
        } catch {
            if !Task.isCancelled {
                isLoading = false
            }
        }
    }
}

// MARK: - Shimmer placeholders

struct ShimmerCircle: View {
    let diameter: CGFloat
    @State private var phase: CGFloat = -1

    var body: some View {
        Circle()
            .fill(Color(.systemGray5))
            .frame(width: diameter, height: diameter)
            .overlay(
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [.clear, .white.opacity(0.35), .clear],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .offset(x: phase * diameter)
            )
            .clipShape(Circle())
            .onAppear {
                withAnimation(.easeInOut(duration: 1.2).repeatForever(autoreverses: false)) {
                    phase = 1
                }
            }
    }
}

struct ShimmerRect: View {
    let height: CGFloat
    @State private var phase: CGFloat = -1

    var body: some View {
        Rectangle()
            .fill(Color(.systemGray5))
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .overlay(
                Rectangle()
                    .fill(
                        LinearGradient(
                            colors: [.clear, .white.opacity(0.35), .clear],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .offset(x: phase * 300)
            )
            .clipped()
            .onAppear {
                withAnimation(.easeInOut(duration: 1.2).repeatForever(autoreverses: false)) {
                    phase = 1
                }
            }
    }
}
