import SwiftUI

struct CachedRecipeImage: View {
    let url: URL?
    let emoji: String
    var emojiSize: CGFloat = 40
    var contentMode: ContentMode = .fill

    @State private var loadedImage: Image?
    @State private var didFail = false

    var body: some View {
        ZStack {
            placeholder
                .opacity(loadedImage == nil ? 1 : 0)

            if let loadedImage {
                loadedImage
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
                    .transition(.opacity.animation(.easeIn(duration: 0.25)))
            }
        }
        .task(id: url) {
            await loadImage()
        }
    }

    private var placeholder: some View {
        ZStack {
            LinearGradient(
                colors: [Color.phGreenLight, Color.phGreenLight.opacity(0.7)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Text(emoji)
                .font(.system(size: emojiSize))
        }
    }

    private func loadImage() async {
        guard let url else { return }

        loadedImage = nil
        didFail = false

        if let cached = Self.cachedResponse(for: url),
           let uiImage = UIImage(data: cached) {
            withAnimation(.easeIn(duration: 0.15)) {
                loadedImage = Image(uiImage: uiImage)
            }
            return
        }

        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            guard let http = response as? HTTPURLResponse,
                  (200...299).contains(http.statusCode),
                  let uiImage = UIImage(data: data) else {
                didFail = true
                return
            }
            withAnimation(.easeIn(duration: 0.25)) {
                loadedImage = Image(uiImage: uiImage)
            }
        } catch {
            didFail = true
        }
    }

    private static func cachedResponse(for url: URL) -> Data? {
        let request = URLRequest(url: url)
        return URLCache.shared.cachedResponse(for: request)?.data
    }
}

// MARK: - Image Preloader

enum RecipeImagePreloader {
    static func preload(_ urls: [URL]) {
        Task.detached(priority: .utility) {
            await withTaskGroup(of: Void.self) { group in
                for url in urls {
                    let request = URLRequest(url: url)
                    if URLCache.shared.cachedResponse(for: request) != nil { continue }
                    group.addTask {
                        do {
                            let (data, response) = try await URLSession.shared.data(for: request)
                            guard let http = response as? HTTPURLResponse,
                                  (200...299).contains(http.statusCode) else { return }
                            let cached = CachedURLResponse(response: response, data: data)
                            URLCache.shared.storeCachedResponse(cached, for: request)
                        } catch {}
                    }
                }
            }
        }
    }

    static func preloadRecipeImages(_ recipes: [FeedRecipe]) {
        let urls = recipes.compactMap { $0.imageUrl }.compactMap { URL(string: $0) }
        guard !urls.isEmpty else { return }
        preload(urls)
    }
}
