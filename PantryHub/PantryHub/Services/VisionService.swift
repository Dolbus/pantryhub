//
//  VisionService.swift
//  PantryHub
//
//  Analyzes pantry photos via Gemini vision API and returns detected items with confidence.
//

import Foundation
import UIKit

enum VisionService {
    private static let maxImageDimension: CGFloat = 1024
    private static let jpegQuality: CGFloat = 0.8

    /// Analyzes images of a pantry zone and returns detected items with confidence scores.
    /// - Parameters:
    ///   - images: Array of image data (JPEG preferred; will be compressed if needed)
    ///   - zone: The pantry location (fridge, freezer, shelves)
    /// - Returns: Deduplicated ScanResults sorted by confidence
    static func analyzeImages(images: [Data], zone: PantryLocation) async throws -> [ScanResult] {
        guard !images.isEmpty else { return [] }

        let compressed = images.compactMap { compressImage($0) }
        guard !compressed.isEmpty else { return [] }

        let prompt = buildPrompt(zone: zone)
        let jsonText = try await GeminiService.generateContentWithImages(
            prompt: prompt,
            imageData: compressed,
            requestJSON: true
        )

        let deduped = parseAndDeduplicate(jsonText: jsonText, location: zone)
        guard !deduped.isEmpty else { throw VisionError.noItemsDetected }
        return flagPotentialDuplicates(in: deduped)
    }

    // MARK: - Potential Duplicate Flagging (advisory; no merging)

    /// Words that, when they're the only thing distinguishing two product names,
    /// indicate a *different product* — flavor, fat content, dairy alternative,
    /// or common style/variety qualifier. If any of these appears in the
    /// difference between two candidate names, we do NOT flag them as a
    /// potential duplicate, because they're genuinely different products.
    private static let typeChangerWords: Set<String> = [
        // Fat content
        "skim", "fat-free", "fatfree", "low-fat", "lowfat", "whole", "2%", "1%",
        "reduced", "full-fat", "fullfat", "light", "lite",
        // Dairy / plant alternatives
        "almond", "soy", "oat", "coconut", "rice", "cashew", "hemp", "macadamia",
        "pea", "plant-based", "plantbased", "non-dairy", "nondairy",
        "dairy-free", "dairyfree",
        // Flavors
        "vanilla", "strawberry", "chocolate", "plain", "blueberry", "raspberry",
        "lemon", "honey", "mocha", "caramel", "mint", "peach", "mango", "cherry",
        "banana", "coffee", "hazelnut", "cinnamon",
        // Style / variety / sweetness
        "greek", "regular", "diet", "zero", "sugar-free", "sugarfree",
        "unsweetened", "sweetened", "organic",
        // Heat / form
        "hot", "cold", "frozen", "sliced", "diced", "ground", "shredded",
        "halved", "chopped"
    ]

    /// Returns the input with `potentialDuplicateOfName` set on any result
    /// whose product name is a complete word-set subset of another result's
    /// name AND whose extra words contain no type-changing qualifier AND
    /// whose brand does not disagree. Conservative by design: a flag is a
    /// non-destructive advisory the user can ignore.
    private static func flagPotentialDuplicates(in results: [ScanResult]) -> [ScanResult] {
        guard results.count > 1 else { return results }

        struct Tokenized {
            let id: UUID
            let displayName: String
            let words: Set<String>
            let brand: String
        }

        let tokenized: [Tokenized] = results.map {
            let lowered = $0.productName.lowercased()
            let words = Set(lowered.split(whereSeparator: { !$0.isLetter && !$0.isNumber && $0 != "-" })
                .map(String.init)
                .filter { !$0.isEmpty })
            return Tokenized(id: $0.id, displayName: $0.productName, words: words, brand: $0.brand.lowercased())
        }

        // For each result, find any other result whose word-set is a strict
        // subset of this one's word-set, with no type-changer in the diff.
        // If found, this result is flagged as a potential duplicate of the
        // shorter (subset) result.
        var flags: [UUID: String] = [:]
        for outer in tokenized {
            for inner in tokenized {
                guard outer.id != inner.id else { continue }
                guard inner.words.isStrictSubset(of: outer.words) else { continue }
                let extras = outer.words.subtracting(inner.words)
                guard !extras.isEmpty else { continue }
                // Brand disagreement → genuinely different products
                if outer.brand != "unknown",
                   inner.brand != "unknown",
                   outer.brand != inner.brand {
                    continue
                }
                // Any type-changing qualifier present → genuinely different
                if extras.contains(where: { typeChangerWords.contains($0) }) {
                    continue
                }
                // Conservative: flag the longer one as a possible duplicate
                // of the shorter one. The user reviews and decides.
                flags[outer.id] = inner.displayName
                break
            }
        }

        return results.map { result in
            var copy = result
            copy.potentialDuplicateOfName = flags[result.id]
            return copy
        }
    }

    private static func buildPrompt(zone: PantryLocation) -> String {
        let zoneHint = zone == .unassigned ? "pantry" : zone.rawValue
        return """
        You are a pantry inventory assistant. Analyze these \(zoneHint) photos taken from different angles. Identify all visible food items, beverages, and pantry products.

        Return ONLY a valid JSON object (no markdown, no code blocks):
        {"items":[{"productName":"Product name","brand":"Brand or Unknown","category":"Dairy|Meat|Seafood|Bakery|Leftovers|Produce|Beverages|Snacks","confidence":0.0-1.0,"fullness":0.0-1.0,"emojiRepresentation":"emoji"}]}

        Rules:
        - productName: clear product name (e.g. "Whole Milk", "Chicken Breast")
        - brand: brand if visible on label, else "Unknown"
        - category: MUST be exactly one of these eight values, no others: Dairy, Meat, Seafood, Bakery, Leftovers, Produce, Beverages, Snacks. Map condiments → Snacks, sauces → Snacks, frozen meals → Leftovers, frozen produce → Produce, frozen meat → Meat. Never return "Condiments", "Frozen", or "Other".
        - confidence: 0.0-1.0 based on how clearly the item is visible and identifiable
        - fullness: 0.0-1.0 estimated how full the container is (1.0 if unopened or whole item)
        - emojiRepresentation: single emoji for the product (e.g. 🥛 🍊 🧀)
        - Deduplicate: if same product appears in multiple photos, list once with highest confidence
        - Only include items you can reasonably identify; skip blurry or ambiguous items.

        Strict no-guess rules (these prevent fabrications):
        - If no food, drink, or pantry items are visible, return {"items":[]}. Do not invent items.
        - Opaque or unlabeled containers (tupperware, plain jars, foil-wrapped packages, etc.): do NOT guess their contents. Skip them entirely.
        - Do NOT extract items from text on receipts, shopping lists, recipe cards, cookbooks, magazines, posters, or any printed matter. Only return items that are physically present as packaging or food.
        - Do NOT extract items from screens of any kind (phone, tablet, TV, monitor). A photograph of a screen showing a product is not the product.
        - When in doubt about whether something is actually present vs depicted, omit it.
        """
    }

    private static func parseAndDeduplicate(jsonText: String, location: PantryLocation) -> [ScanResult] {
        let cleaned = JSONExtractor.extract(from: jsonText)
        guard let data = cleaned.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = json["items"] as? [[String: Any]] else {
            return []
        }

        var seen: [String: ScanResult] = [:]
        for item in items {
            guard let productName = item["productName"] as? String,
                  !productName.trimmingCharacters(in: .whitespaces).isEmpty else { continue }

            let brand = (item["brand"] as? String) ?? "Unknown"
            let category = parseCategory(item["category"] as? String)
            let confidence = (item["confidence"] as? Double).map { min(1, max(0, $0)) } ?? 0.5
            let fullness = (item["fullness"] as? Double).map { min(1, max(0, $0)) } ?? 1.0
            let emojiRaw = (item["emojiRepresentation"] as? String) ?? "📦"
            let emoji = emojiRaw.trimmingCharacters(in: .whitespaces)
            let emojiSafe = emoji.isEmpty ? "📦" : (emoji.first.map { String($0) } ?? "📦")

            let result = ScanResult(
                productName: productName.trimmingCharacters(in: .whitespaces),
                brand: brand,
                category: category,
                location: location,
                confidence: confidence,
                fullness: fullness,
                emojiRepresentation: emojiSafe
            )

            let key = productName.lowercased()
            if let existing = seen[key] {
                if result.confidence > existing.confidence {
                    seen[key] = result
                }
            } else {
                seen[key] = result
            }
        }

        return Array(seen.values).sorted { $0.confidence > $1.confidence }
    }

    private static func parseCategory(_ raw: String?) -> ItemCategory {
        guard let raw = raw?.trimmingCharacters(in: .whitespaces),
              let category = ItemCategory(rawValue: raw),
              ItemCategory.supabaseSafeCases.contains(category) else {
            return .produce
        }
        return category
    }

    /// Compresses image to JPEG with max dimension and quality for API efficiency.
    private static func compressImage(_ data: Data) -> Data? {
        guard let image = UIImage(data: data) else { return nil }
        let resized = resize(image: image, maxDimension: maxImageDimension)
        return resized.jpegData(compressionQuality: jpegQuality)
    }

    private static func resize(image: UIImage, maxDimension: CGFloat) -> UIImage {
        let size = image.size
        guard size.width > maxDimension || size.height > maxDimension else { return image }

        let ratio = min(maxDimension / size.width, maxDimension / size.height)
        let newSize = CGSize(width: size.width * ratio, height: size.height * ratio)

        let renderer = UIGraphicsImageRenderer(size: newSize)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: newSize))
        }
    }
}

enum VisionError: LocalizedError {
    case noItemsDetected

    var errorDescription: String? {
        switch self {
        case .noItemsDetected:
            return "No items could be identified. Try better lighting or a closer photo."
        }
    }
}
