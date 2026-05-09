//
//  PexelsService.swift
//  PantryHub
//
//  Fetches food photos from Pexels via the pexels-image edge function.
//  All API calls go server-side — the Pexels key never leaves the edge function.
//

import Foundation
import ClerkKit

enum PexelsService {

    struct PexelsResult {
        let imageUrl: String?
        let photographerName: String?
        let photographerUrl: String?
    }

    /// Fetches a single Pexels photo for a search query via the edge function.
    static func fetchImage(query: String) async -> PexelsResult {
        do {
            let token = try await Clerk.shared.auth.getToken()
            guard let token else { return .empty }

            let url = URL(string: "\(AppConfig.supabaseURL)/functions/v1/pexels-image")!
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

            let body = try JSONSerialization.data(withJSONObject: ["query": query])
            request.httpBody = body

            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse,
                  (200...299).contains(http.statusCode) else {
                print("[Pexels] HTTP error for query=\(query)")
                return .empty
            }

            let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            return PexelsResult(
                imageUrl: json?["imageUrl"] as? String,
                photographerName: json?["photographerName"] as? String,
                photographerUrl: json?["photographerUrl"] as? String
            )
        } catch {
            print("[Pexels] fetchImage failed for query=\(query): \(error.localizedDescription)")
            return .empty
        }
    }

    /// Fetches Pexels images for multiple recipes concurrently.
    /// Uses imageSearchQuery if set, falls back to recipe name.
    /// Returns a dictionary keyed by recipe ID.
    static func fetchImages(for recipes: [FeedRecipe]) async -> [UUID: PexelsResult] {
        await withTaskGroup(of: (UUID, PexelsResult).self, returning: [UUID: PexelsResult].self) { group in
            for recipe in recipes {
                let query = (recipe.imageSearchQuery?.isEmpty == false) ? recipe.imageSearchQuery! : recipe.name
                group.addTask {
                    let result = await fetchImage(query: query)
                    return (recipe.id, result)
                }
            }

            var results: [UUID: PexelsResult] = [:]
            for await (id, result) in group {
                results[id] = result
            }
            return results
        }
    }
}

extension PexelsService.PexelsResult {
    static let empty = PexelsService.PexelsResult(imageUrl: nil, photographerName: nil, photographerUrl: nil)
}
