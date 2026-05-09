//
//  LocalPersistenceService.swift
//  PantryHub
//
//  Local JSON persistence. Used when user is not signed in.
//

import Foundation

struct LocalPersistenceService: PantryPersistenceProtocol {
    private static let fileName = "pantry.json"

    private static var fileURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(fileName)
    }

    func load() async throws -> [PantryItem] {
        let url = Self.fileURL
        guard FileManager.default.fileExists(atPath: url.path) else {
            return []
        }
        do {
            let data = try Data(contentsOf: url)
            return try JSONDecoder().decode([PantryItem].self, from: data)
        } catch {
            print("[LocalPersistence] Load failed: \(error)")
            return []
        }
    }

    func save(items: [PantryItem]) async throws {
        let data = try JSONEncoder().encode(items)
        try data.write(to: Self.fileURL)
    }
}
