//
//  PantryPersistenceProtocol.swift
//  PantryHub
//
//  Protocol for pantry persistence. Implementations: local JSON, Supabase.
//

import Foundation

protocol PantryPersistenceProtocol: Sendable {
    func load() async throws -> [PantryItem]
    func save(items: [PantryItem]) async throws
}
