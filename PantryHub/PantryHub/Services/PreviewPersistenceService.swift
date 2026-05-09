//
//  PreviewPersistenceService.swift
//  PantryHub
//
//  In-memory persistence for SwiftUI previews.
//

import Foundation

struct PreviewPersistenceService: PantryPersistenceProtocol {
    private let items: [PantryItem]

    init(items: [PantryItem] = PantryItem.mockItems) {
        self.items = items
    }

    func load() async throws -> [PantryItem] {
        items
    }

    func save(items: [PantryItem]) async throws {
        // No-op for previews
    }
}
