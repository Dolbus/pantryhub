import Foundation
import Observation

@Observable
final class CookingSession {
    let recipe: SuggestedRecipe
    private(set) var baseSteps: [String]
    private(set) var extraSteps: [String] = []
    private(set) var completedIds: Set<Int> = []

    init(recipe: SuggestedRecipe) {
        self.recipe = recipe
        self.baseSteps = recipe.steps
    }

    var allSteps: [String] { baseSteps + extraSteps }

    func complete(id: Int) {
        completedIds.insert(id)
    }

    func uncheck(id: Int) {
        completedIds.remove(id)
    }

    func addStep(_ text: String) {
        extraSteps.append(text)
    }

    func apply(_ action: ChecklistAction) {
        switch action.type {
        case .complete:
            if let idx = action.stepIndex, idx < allSteps.count {
                completedIds.insert(idx)
            }
        case .uncheck:
            if let idx = action.stepIndex, idx < allSteps.count {
                completedIds.remove(idx)
            }
        case .addStep:
            if let text = action.stepText, !text.isEmpty {
                extraSteps.append(text)
            }
        }
    }

    // Context string for the chef system prompt
    var contextSummary: String {
        let steps = allSteps.enumerated().map { idx, step in
            let done = completedIds.contains(idx) ? "✓" : "○"
            return "\(done) Step \(idx + 1): \(step)"
        }.joined(separator: "\n")
        return """
        The user is currently cooking: \(recipe.name)
        Current checklist state:
        \(steps)
        """
    }
}
