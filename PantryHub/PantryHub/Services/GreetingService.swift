import Foundation

enum GreetingService {

    static func generateGreetings(
        userName: String,
        pantryItems: [PantryItem],
        savedRecipeCount: Int,
        lastSavedRecipeName: String?
    ) async -> TabGreetings {
        let name = userName.isEmpty ? "there" : userName
        let hour = Calendar.current.component(.hour, from: .now)

        let expiringNames = pantryItems
            .filter { item in
                guard let expiry = item.expiryDate else { return false }
                let days = Calendar.current.dateComponents([.day], from: .now, to: expiry).day ?? 999
                return days <= 2
            }
            .map(\.name)

        return TabGreetings(
            pantryGreeting: pantryGreeting(name: name, itemCount: pantryItems.count, expiring: expiringNames),
            recipesGreeting: recipesGreeting(name: name, hour: hour, expiring: expiringNames),
            savedGreeting: savedGreeting(name: name, count: savedRecipeCount, lastName: lastSavedRecipeName)
        )
    }

    static func invalidateCache() {}

    // MARK: - Per-tab greetings

    private static func pantryGreeting(name: String, itemCount: Int, expiring: [String]) -> String {
        if itemCount == 0 {
            return "Hey \(name), your pantry is empty. Let's stock up!"
        }
        if let first = expiring.first {
            let rest = expiring.count > 1 ? " and \(expiring.count - 1) more" : ""
            return "\(first.capitalized)\(rest) expiring soon, \(name). Use it tonight?"
        }
        return "Hey \(name), \(itemCount) items in your pantry."
    }

    private static func recipesGreeting(name: String, hour: Int, expiring: [String]) -> String {
        let tod = timeOfDayLabel(hour)
        if let first = expiring.first {
            return "Good \(tod), \(name). \(first.capitalized) expires soon — perfect time to cook."
        }
        return "Good \(tod), \(name). What shall we cook?"
    }

    private static func savedGreeting(name: String, count: Int, lastName: String?) -> String {
        if count == 0 {
            return "Nothing saved yet, \(name). Go explore the Recipes tab."
        }
        if let last = lastName {
            return "Your cookbook, \(name). Last saved: \(last)."
        }
        return "Your cookbook, \(name). \(count) recipe\(count == 1 ? "" : "s") saved."
    }

    // MARK: - Helpers

    private static func timeOfDayLabel(_ hour: Int) -> String {
        switch hour {
        case 5..<12:  return "morning"
        case 12..<17: return "afternoon"
        case 17..<21: return "evening"
        default:       return "night"
        }
    }
}
