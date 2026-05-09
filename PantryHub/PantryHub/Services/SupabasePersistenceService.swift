//
//  SupabasePersistenceService.swift
//  PantryHub
//
//  Persists pantry items to Supabase. Requires authenticated user (Clerk).
//

import Foundation
import Supabase

struct SupabasePersistenceService: PantryPersistenceProtocol {
    private let client: SupabaseClient
    private let userId: String

    init?(client: SupabaseClient? = SupabaseService.client, userId: String) {
        guard let client else { return nil }
        self.client = client
        self.userId = userId
    }

    func load() async throws -> [PantryItem] {
        // Single joined query instead of N+1
        let rows: [ProductWithUnitsRow] = try await client
            .from("products")
            .select("*, pantry_units(*)")
            .eq("user_id", value: userId)
            .execute()
            .value

        return rows.compactMap { row in
            let units = row.pantry_units
                .sorted { $0.sort_order < $1.sort_order }
                .map { PantryUnit(id: $0.id, fullness: $0.fullness, isOpened: $0.is_opened) }
            guard !units.isEmpty else { return nil }
            return PantryItem(
                id: row.id,
                name: row.name,
                brand: row.brand,
                category: ItemCategory(rawValue: row.category) ?? .produce,
                location: PantryLocation(rawValue: row.location) ?? .unassigned,
                units: units,
                expiryDate: row.expiry_date,
                emojiRepresentation: row.emoji_representation,
                silhouetteSymbol: row.silhouette_symbol,
                imageUrl: row.image_url
            )
        }
    }

    func save(items: [PantryItem]) async throws {
        // 1. Batch upsert all products in one call
        let productRows = items.map {
            ProductRow(
                id: $0.id, userId: userId, name: $0.name, brand: $0.brand,
                category: $0.category.supabaseSafeValue, location: $0.location.rawValue,
                expiryDate: $0.expiryDate, emojiRepresentation: $0.emojiRepresentation,
                silhouetteSymbol: $0.silhouetteSymbol, imageUrl: $0.imageUrl
            )
        }
        if !productRows.isEmpty {
            try await client
                .from("products")
                .upsert(productRows, onConflict: "id")
                .execute()
        }

        // 2. Build all unit rows
        let allUnitRows = items.flatMap { item in
            item.units.enumerated().map { (idx, unit) in
                PantryUnitRow(
                    id: unit.id, productId: item.id,
                    fullness: unit.fullness, isOpened: unit.isOpened, sortOrder: idx
                )
            }
        }
        let localUnitIds = Set(allUnitRows.map(\.id))

        // 3. Fetch existing unit IDs for these products, diff, batch delete removed
        let productIds = items.map { $0.id.uuidString }
        if !productIds.isEmpty {
            let existingUnits: [UnitIdRow] = try await client
                .from("pantry_units")
                .select("id, product_id")
                .in("product_id", values: productIds)
                .execute()
                .value

            let toDelete = existingUnits.map(\.id).filter { !localUnitIds.contains($0) }
            if !toDelete.isEmpty {
                try await client
                    .from("pantry_units")
                    .delete()
                    .in("id", values: toDelete.map(\.uuidString))
                    .execute()
            }
        }

        // 4. Batch upsert all current units
        if !allUnitRows.isEmpty {
            try await client
                .from("pantry_units")
                .upsert(allUnitRows, onConflict: "id")
                .execute()
        }

        // 5. Delete orphaned products (removed from local)
        let localIds = Set(items.map(\.id))
        let existing: [ProductIdRow] = try await client
            .from("products")
            .select("id")
            .eq("user_id", value: userId)
            .execute()
            .value

        let orphanIds = existing.map(\.id).filter { !localIds.contains($0) }
        if !orphanIds.isEmpty {
            try await client
                .from("products")
                .delete()
                .in("id", values: orphanIds.map(\.uuidString))
                .execute()
        }
    }
}

// MARK: - DTOs

private struct ProductIdRow: Codable {
    let id: UUID
}

private struct UnitIdRow: Codable {
    let id: UUID
    let product_id: UUID
}

private struct ProductWithUnitsRow: Codable {
    let id: UUID
    let user_id: String
    let name: String
    let brand: String
    let category: String
    let location: String
    let expiry_date: Date?
    let emoji_representation: String
    let silhouette_symbol: String
    let image_url: String?
    let pantry_units: [PantryUnitRow]
}

private struct ProductRow: Codable {
    let id: UUID
    let user_id: String
    let name: String
    let brand: String
    let category: String
    let location: String
    let expiry_date: Date?
    let emoji_representation: String
    let silhouette_symbol: String
    let image_url: String?

    init(id: UUID, userId: String, name: String, brand: String, category: String, location: String,
         expiryDate: Date?, emojiRepresentation: String, silhouetteSymbol: String, imageUrl: String? = nil) {
        self.id = id
        self.user_id = userId
        self.name = name
        self.brand = brand
        self.category = category
        self.location = location
        self.expiry_date = expiryDate
        self.emoji_representation = emojiRepresentation
        self.silhouette_symbol = silhouetteSymbol
        self.image_url = imageUrl
    }
}

private struct PantryUnitRow: Codable {
    let id: UUID
    let product_id: UUID
    let fullness: Double
    let is_opened: Bool
    let sort_order: Int

    init(id: UUID, productId: UUID, fullness: Double, isOpened: Bool, sortOrder: Int) {
        self.id = id
        self.product_id = productId
        self.fullness = fullness
        self.is_opened = isOpened
        self.sort_order = sortOrder
    }
}
