//
//  PantryStore.swift
//  PantryHub
//
//  Shared pantry state: items, addItems, applyDeductions. Persists via PantryPersistenceProtocol.
//

import SwiftUI

@MainActor @Observable
final class PantryStore {
    var items: [PantryItem] = []
    var syncError: String?
    var isLoading = false
    var revision = 0
    /// Item IDs currently fetching product images. UI shows loading overlay when id is in this set.
    var imageLoadingIds: Set<UUID> = []

    private let persistence: any PantryPersistenceProtocol

    init(persistence: any PantryPersistenceProtocol) {
        self.persistence = persistence
    }

    /// Load items from persistence. Call when view appears (e.g. .task).
    func load() async {
        isLoading = true
        syncError = nil
        defer { isLoading = false }
        do {
            items = try await persistence.load()
            fetchProductImagesForItems(items)
        } catch {
            syncError = error.localizedDescription
            print("[PantryStore] Load failed: \(error)")
        }
    }

    private func persist() {
        let currentItems = items
        Task {
            do {
                try await persistence.save(items: currentItems)
                syncError = nil
            } catch {
                syncError = error.localizedDescription
                print("[PantryStore] Save failed: \(error)")
            }
        }
    }

    func addItems(_ newItems: [PantryItem]) {
        items.append(contentsOf: newItems)
        bumpRevision()
        persist()
        fetchProductImagesForItems(newItems)
    }

    func dismissSyncError() {
        syncError = nil
    }

    /// Triggers background fetch of product images for items that don't have imageUrl.
    func fetchProductImagesForItems(_ items: [PantryItem]) {
        let toFetch = items.filter { $0.imageUrl == nil }
        guard !toFetch.isEmpty else {
            print("[PantryStore] fetchProductImages: no items to fetch (all have imageUrl)")
            return
        }
        print("[PantryStore] fetchProductImages: starting for \(toFetch.count) items")

        let ids = Set(toFetch.map(\.id))
        imageLoadingIds.formUnion(ids)

        Task {
            await withTaskGroup(of: Void.self) { group in
                for item in toFetch {
                    group.addTask { [weak self] in
                        let url = await ProductImageService.fetchProductImageURL(for: item)
                        guard let self else { return }
                        await MainActor.run {
                            self.imageLoadingIds.remove(item.id)
                            if let url, let idx = self.items.firstIndex(where: { $0.id == item.id }) {
                                var updated = self.items[idx]
                                updated.imageUrl = url
                                self.items[idx] = updated
                                self.persist()
                                #if DEBUG
                                // Wrapped: leaks pantry contents (brand + product name).
                                print("[PantryStore] Got image for \(item.brand) \(item.name)")
                                #endif
                            }
                        }
                    }
                }
            }
        }
    }

    /// Remove all items and persist. Use for testing/reset.
    func clearAll() {
        items = []
        bumpRevision()
        persist()
    }

    /// Resolve pantry item by ID or by name (case-insensitive, contains).
    func findItem(for deduction: DeductionItem) -> PantryItem? {
        if let id = deduction.pantryItemId {
            return items.first { $0.id == id }
        }
        let nameLower = deduction.name.lowercased()
        return items.first { $0.name.lowercased().contains(nameLower) || nameLower.contains($0.name.lowercased()) }
    }

    /// Apply deductions to pantry inventory.
    func applyDeductions(_ deductionItems: [DeductionItem]) {
        for deduction in deductionItems {
            guard deduction.unit != "to taste" else { continue }
            guard var item = findItem(for: deduction) else { continue }
            guard let idx = items.firstIndex(where: { $0.id == item.id }) else { continue }

            if deduction.isFractionalUnit {
                let toDeduct: Double
                if let fd = deduction.fullnessDelta {
                    toDeduct = abs(fd)
                } else {
                    toDeduct = UnitConversionService.convertToFullness(
                        amount: deduction.amount,
                        unit: deduction.unit,
                        pantryItem: item
                    )
                }

                var units = item.units
                var remaining = toDeduct
                var i = 0
                while remaining > 0 && i < units.count {
                    let current = units[i].fullness
                    let deduct = min(remaining, current)
                    units[i].fullness = max(0, current - deduct)
                    remaining -= deduct
                    if units[i].fullness <= 0 {
                        units.remove(at: i)
                    } else {
                        i += 1
                    }
                }
                if units.isEmpty {
                    items.removeAll { $0.id == item.id }
                } else {
                    item.units = units
                    items[idx] = item
                }
            } else {
                let toRemove = Int(deduction.amount)
                var units = item.units
                for _ in 0..<min(toRemove, units.count) {
                    if !units.isEmpty {
                        units.removeFirst()
                    }
                }
                if units.isEmpty {
                    items.removeAll { $0.id == item.id }
                } else {
                    item.units = units
                    items[idx] = item
                }
            }
        }
        bumpRevision()
        persist()
    }

    func updateItem(_ updated: PantryItem) {
        if let idx = items.firstIndex(where: { $0.id == updated.id }) {
            items[idx] = updated
            bumpRevision()
            persist()
        }
    }

    private func bumpRevision() {
        revision &+= 1
    }
}

// MARK: - Preview
extension PantryStore {
    /// Creates a PantryStore for SwiftUI previews with mock data.
    static func preview(items: [PantryItem] = PantryItem.mockItems) -> PantryStore {
        let store = PantryStore(persistence: PreviewPersistenceService(items: items))
        store.items = items
        return store
    }
}
