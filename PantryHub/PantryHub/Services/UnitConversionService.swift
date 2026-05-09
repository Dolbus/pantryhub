//
//  UnitConversionService.swift
//  PantryHub
//
//  Converts physical units (tbsp, slices, cups) to pantry fullness delta (0.0–1.0).
//

import Foundation

enum UnitConversionService {
    /// Converts physical amount + unit to fullness delta for a single pantry unit.
    /// - Parameters:
    ///   - amount: e.g. 2 for "2 tbsp"
    ///   - unit: "tbsp", "tsp", "cup", "slices", "oz", "fillet", "unit", "clove", "piece", "serving"
    ///   - pantryItem: optional item for product-specific conversion
    /// - Returns: fullness to deduct (0.0–1.0)
    static func convertToFullness(amount: Double, unit: String, pantryItem: PantryItem?) -> Double {
        let unitLower = unit.lowercased()
        let nameLower = (pantryItem?.name ?? "").lowercased()
        let category = pantryItem?.category

        let fullnessPerUnit: Double
        switch unitLower {
        case "tbsp", "tablespoon", "tablespoons":
            fullnessPerUnit = fullnessPerTbsp(for: nameLower, category: category)
        case "tsp", "teaspoon", "teaspoons":
            fullnessPerUnit = fullnessPerTbsp(for: nameLower, category: category) / 3
        case "cup", "cups":
            fullnessPerUnit = fullnessPerCup(for: nameLower, category: category)
        case "slice", "slices":
            fullnessPerUnit = fullnessPerSlice(for: nameLower, category: category)
        case "oz", "ounce", "ounces":
            fullnessPerUnit = 0.05
        case "fillet", "unit", "piece", "pieces", "serving", "servings":
            return 1.0 * amount
        case "clove", "cloves":
            fullnessPerUnit = 0.10
        default:
            fullnessPerUnit = defaultFullnessPerUnit(unit: unitLower)
        }

        return min(1.0, amount * fullnessPerUnit)
    }

    private static func fullnessPerTbsp(for name: String, category: ItemCategory?) -> Double {
        if name.contains("butter") { return 0.125 }
        if name.contains("dressing") || name.contains("condiment") { return 0.03 }
        if name.contains("oil") || name.contains("vinegar") { return 0.04 }
        return 0.05
    }

    private static func fullnessPerCup(for name: String, category: ItemCategory?) -> Double {
        if name.contains("milk") || name.contains("juice") || name.contains("cream") { return 0.25 }
        if category == .beverages { return 0.25 }
        return 0.25
    }

    private static func fullnessPerSlice(for name: String, category: ItemCategory?) -> Double {
        if name.contains("bread") || name.contains("sourdough") || name.contains("bun") { return 0.08 }
        if name.contains("cheese") || name.contains("cheddar") { return 0.1 }
        return 0.1
    }

    private static func defaultFullnessPerUnit(unit: String) -> Double {
        if unit.contains("tbsp") || unit.contains("tablespoon") { return 0.05 }
        if unit.contains("cup") { return 0.25 }
        if unit.contains("slice") { return 0.1 }
        return 0.1
    }
}
