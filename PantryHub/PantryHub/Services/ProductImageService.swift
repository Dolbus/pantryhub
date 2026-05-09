//
//  ProductImageService.swift
//  PantryHub
//
//  Fetches product images via Serper Image Search. Falls back to category placeholder if unavailable.
//

import Foundation

enum ProductImageService {
    private static let baseURL = "https://google.serper.dev/images"
    private static let timeout: TimeInterval = 5

    /// Returns a placeholder image URL for the given category.
    static func placeholderURL(for category: ItemCategory) -> String {
        let seed = category.rawValue.lowercased().replacingOccurrences(of: " ", with: "")
        return "https://picsum.photos/seed/\(seed)/400/400"
    }

    /// Image sourcing deferred — returns nil so ProductPackageView emoji/illustration fallback is used.
    static func fetchProductImageURL(for item: PantryItem) async -> String? {
        return nil
    }

    /// Legacy stub; returns placeholder URL for the item's category.
    static func generateImageURL(for item: PantryItem) async -> String? {
        placeholderURL(for: item.category)
    }
}
