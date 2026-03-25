import SwiftUI
import UIKit

// MARK: - Simple in-memory image cache (NSCache handles eviction automatically)

actor ImageCache {
    static let shared = ImageCache()

    private let cache = NSCache<NSString, UIImage>()
    private var tasks: [URL: Task<UIImage, Error>] = [:]

    private init() {
        cache.countLimit = 200
        cache.totalCostLimit = 50 * 1024 * 1024 // ~50 MB
    }

    func load(_ url: URL) async throws -> UIImage {
        let key = url.absoluteString as NSString

        if let cached = cache.object(forKey: key) {
            return cached
        }

        if let existing = tasks[url] {
            return try await existing.value
        }

        let task = Task<UIImage, Error> {
            defer { Task { await self.removeTask(for: url) } }
            let (data, _) = try await URLSession.shared.data(from: url)
            guard let image = UIImage(data: data) else { throw ImageError.decodeFailed }
            cache.setObject(image, forKey: key)
            return image
        }

        tasks[url] = task
        return try await task.value
    }

    private func removeTask(for url: URL) {
        tasks[url] = nil
    }

    /// Remove a specific URL from cache (e.g. after avatar update).
    func invalidate(_ url: URL) {
        cache.removeObject(forKey: url.absoluteString as NSString)
        tasks[url] = nil
    }

    /// Remove all URLs matching a prefix (e.g. all avatar images for a user).
    func invalidateAll() {
        cache.removeAllObjects()
        tasks.removeAll()
    }
}

enum ImageError: Error {
    case decodeFailed
}

// MARK: - CachedAsyncImage — circle variant (avatars, venue pins)

struct CachedAsyncImage<Fallback: View>: View {
    let url: URL?
    let diameter: CGFloat
    let fallback: () -> Fallback

    @State private var image: UIImage?
    @State private var loading = true

    init(url: URL?, diameter: CGFloat, @ViewBuilder fallback: @escaping () -> Fallback) {
        self.url = url
        self.diameter = diameter
        self.fallback = fallback
    }

    var body: some View {
        ZStack {
            if let img = image {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFill()
                    .frame(width: diameter, height: diameter)
                    .clipShape(Circle())
                    .transition(.opacity.animation(.easeIn(duration: 0.3)))
            } else if loading {
                ShimmerCircle(diameter: diameter)
            } else {
                fallback()
            }
        }
        .frame(width: diameter, height: diameter)
        .task(id: url) {
            guard let url else { loading = false; return }
            do {
                let img = try await ImageCache.shared.load(url)
                withAnimation(.easeIn(duration: 0.3)) { image = img; loading = false }
            } catch {
                if !Task.isCancelled { loading = false }
            }
        }
    }
}

// MARK: - CachedAsyncRect — rectangular variant (hero images, capture photos)

struct CachedAsyncRect<Fallback: View>: View {
    let url: URL?
    let height: CGFloat
    let fallback: () -> Fallback

    @State private var image: UIImage?
    @State private var loading = true

    init(url: URL?, height: CGFloat, @ViewBuilder fallback: @escaping () -> Fallback) {
        self.url = url
        self.height = height
        self.fallback = fallback
    }

    var body: some View {
        ZStack {
            if let img = image {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFill()
                    .frame(maxWidth: .infinity)
                    .frame(height: height)
                    .clipped()
                    .transition(.opacity.animation(.easeInOut(duration: 0.3)))
            } else if loading {
                ShimmerRect(height: height)
            } else {
                fallback()
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .task(id: url) {
            guard let url else { loading = false; return }
            do {
                let img = try await ImageCache.shared.load(url)
                withAnimation(.easeInOut(duration: 0.3)) { image = img; loading = false }
            } catch {
                if !Task.isCancelled { loading = false }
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
