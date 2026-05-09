import SwiftUI

// MARK: - Phase Model

private enum CookPhase: String, CaseIterable {
    case prep = "Prep"
    case cook = "Cook"
    case plate = "Plate"

    var icon: String {
        switch self {
        case .prep:  return "scissors"
        case .cook:  return "flame"
        case .plate: return "fork.knife"
        }
    }
}

private struct PhaseStep: Identifiable {
    let id: Int
    let phase: CookPhase
    let text: String
}

// MARK: - Step Classifier

private func classifyPhase(_ step: String) -> CookPhase {
    let lower = step.lowercased()
    let prepKeywords = ["preheat", "gather", "measure", "chop", "dice", "mince", "slice", "thaw", "drain", "rinse", "mix", "whisk", "marinate", "prepare", "wash", "peel", "grate", "crush", "cut", "trim"]
    let plateKeywords = ["serve", "plate", "garnish", "top with", "drizzle", "finish", "sprinkle", "arrange on", "transfer to plate"]
    if plateKeywords.contains(where: { lower.contains($0) }) { return .plate }
    if prepKeywords.contains(where: { lower.contains($0) }) { return .prep }
    return .cook
}

private func buildPhaseSteps(from steps: [String]) -> [PhaseStep] {
    guard !steps.isEmpty else { return [] }
    var result = steps.enumerated().map { idx, text in
        PhaseStep(id: idx, phase: classifyPhase(text), text: text)
    }
    if !result.contains(where: { $0.phase == .prep }) {
        result[0] = PhaseStep(id: result[0].id, phase: .prep, text: result[0].text)
    }
    if !result.contains(where: { $0.phase == .plate }) {
        let last = result.count - 1
        result[last] = PhaseStep(id: result[last].id, phase: .plate, text: result[last].text)
    }
    return result
}

// MARK: - Main View

struct CookingStepsView: View {
    let recipe: SuggestedRecipe
    let steps: [String]
    let onDone: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(PantryStore.self) private var pantryStore
    @Environment(SavedRecipeStore.self) private var savedRecipeStore
    @Environment(RecipeFeedStore.self) private var feedStore
    @Environment(AuthService.self) private var authService
    @Environment(UserPreferencesStore.self) private var preferencesStore

    // Shared cooking session (injected from SharedCookingFlow)
    @State private var cookingSession: CookingSession
    @State private var showChefChat = false
    @State private var checklistFeedback: String? = nil

    init(recipe: SuggestedRecipe, steps: [String], onDone: @escaping () -> Void) {
        self.recipe = recipe
        self.steps = steps
        self.onDone = onDone
        _cookingSession = State(initialValue: CookingSession(recipe: recipe))
    }

    private var allSteps: [String] { cookingSession.allSteps }

    private var phaseSteps: [PhaseStep] { buildPhaseSteps(from: allSteps) }

    private var firstIncompleteId: Int? {
        phaseSteps.first(where: { !cookingSession.completedIds.contains($0.id) })?.id
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Color.phBackground.ignoresSafeArea()
                VStack(spacing: 0) {
                    ScrollViewReader { proxy in
                        ScrollView(showsIndicators: false) {
                            VStack(alignment: .leading, spacing: 24) {
                                ForEach(CookPhase.allCases, id: \.self) { phase in
                                    let phaseStepList = phaseSteps.filter { $0.phase == phase }
                                    if !phaseStepList.isEmpty {
                                        phaseSection(phase: phase, steps: phaseStepList, proxy: proxy)
                                    }
                                }
                            }
                            .padding(Theme.padding)
                            .padding(.bottom, 120)
                        }
                        .onAppear {
                            if let first = firstIncompleteId {
                                proxy.scrollTo(first, anchor: .top)
                            }
                        }
                    }
                    doneButton
                }

                // Floating Ask Chef button
                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        askChefButton
                            .padding(.trailing, Theme.padding)
                            .padding(.bottom, 90)
                    }
                }

                // Checklist feedback toast
                if let feedback = checklistFeedback {
                    VStack {
                        Spacer()
                        Text(feedback)
                            .font(.phCaptionMed)
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .background(Color.phGreen)
                            .cornerRadius(20)
                            .padding(.bottom, 160)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                    .animation(.spring(response: 0.4), value: checklistFeedback)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button { dismiss() } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 24))
                            .foregroundStyle(Color.phTextHint)
                    }
                }
                ToolbarItem(placement: .principal) {
                    Text("Cooking: \(recipe.name)")
                        .font(.phHeadline)
                        .foregroundStyle(Color.phTextPrimary)
                        .lineLimit(1)
                }
            }
            .sheet(isPresented: $showChefChat) {
                CookingChatView(
                    cookingSession: cookingSession,
                    onChecklistActions: { actions in
                        applyChecklistActions(actions)
                    }
                )
                .environment(pantryStore)
                .environment(savedRecipeStore)
                .environment(feedStore)
                .environment(authService)
                .environment(preferencesStore)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
            }
        }
    }

    // MARK: - Phase Section

    private func phaseSection(phase: CookPhase, steps: [PhaseStep], proxy: ScrollViewProxy) -> some View {
        let total = steps.count
        let done = steps.filter { cookingSession.completedIds.contains($0.id) }.count
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: phase.icon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.phGreen)
                Text(phase.rawValue.uppercased())
                    .font(.phMicro)
                    .foregroundStyle(Color.phGreen)
                Spacer()
                Text("\(done)/\(total)")
                    .font(.phMicro)
                    .foregroundStyle(Color.phTextHint)
            }
            .padding(.horizontal, 4)

            ForEach(steps) { step in
                stepCard(step: step, proxy: proxy)
                    .id(step.id)
            }
        }
    }

    // MARK: - Step Card

    private func stepCard(step: PhaseStep, proxy: ScrollViewProxy) -> some View {
        let isCompleted = cookingSession.completedIds.contains(step.id)
        let isCurrent = step.id == firstIncompleteId
        return Button {
            withAnimation(.spring(response: 0.3)) {
                if isCompleted {
                    cookingSession.uncheck(id: step.id)
                } else {
                    cookingSession.complete(id: step.id)
                    if let nextId = phaseSteps.first(where: { !cookingSession.completedIds.contains($0.id) })?.id {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                            withAnimation(.spring(response: 0.3)) {
                                proxy.scrollTo(nextId, anchor: .top)
                            }
                        }
                    }
                }
            }
        } label: {
            HStack(alignment: .top, spacing: 14) {
                ZStack {
                    Circle()
                        .fill(isCompleted ? Color.phGreenMid : (isCurrent ? Color.phGreen : Color.phGreenLight))
                        .frame(width: 32, height: 32)
                    if isCompleted {
                        Image(systemName: "checkmark")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.white)
                    } else {
                        Image(systemName: isCurrent ? "arrow.right" : "circle")
                            .font(.system(size: isCurrent ? 13 : 10, weight: .semibold))
                            .foregroundStyle(isCurrent ? .white : Color.phGreen)
                    }
                }
                .frame(width: 32, height: 32)

                Text(step.text)
                    .font(.phBody)
                    .foregroundStyle(isCompleted ? Color.phTextHint : Color.phTextPrimary)
                    .strikethrough(isCompleted, color: Color.phTextHint)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(Theme.padding)
            .background(
                Color.phCard
                    .overlay(
                        RoundedRectangle(cornerRadius: Theme.cornerRadius)
                            .strokeBorder(isCurrent && !isCompleted ? Color.phGreen.opacity(0.4) : Color.clear, lineWidth: 1.5)
                    )
            )
            .cornerRadius(Theme.cornerRadius)
            .shadow(color: Theme.cardShadow, radius: 3, x: 0, y: 1)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Ask Chef Button

    private var askChefButton: some View {
        Button { showChefChat = true } label: {
            HStack(spacing: 8) {
                Image(systemName: "bubble.left.and.text.bubble.right.fill")
                    .font(.system(size: 15, weight: .semibold))
                Text("Ask Chef")
                    .font(.phBodyMed)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .background(Color.phGreen)
            .cornerRadius(24)
            .shadow(color: Color.phGreen.opacity(0.35), radius: 8, x: 0, y: 4)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Done Button

    private var doneButton: some View {
        VStack(spacing: 0) {
            Divider()
            Button { onDone() } label: {
                HStack(spacing: 10) {
                    Image(systemName: "checkmark.circle.fill")
                    Text("I'm Done Cooking")
                }
                .font(.phBodyMed)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .background(Color.phGreen)
                .cornerRadius(Theme.cornerRadius)
            }
            .padding(Theme.padding)
        }
        .background(Color.phCard)
    }

    // MARK: - Apply Checklist Actions

    private func applyChecklistActions(_ actions: [ChecklistAction]) {
        guard !actions.isEmpty else { return }
        withAnimation(.spring(response: 0.3)) {
            for action in actions { cookingSession.apply(action) }
        }
        let addCount = actions.filter { $0.type == .addStep }.count
        let completeCount = actions.filter { $0.type == .complete }.count
        let uncheckCount = actions.filter { $0.type == .uncheck }.count

        var parts: [String] = []
        if completeCount > 0 { parts.append("\(completeCount) step\(completeCount > 1 ? "s" : "") checked off") }
        if uncheckCount > 0 { parts.append("\(uncheckCount) step\(uncheckCount > 1 ? "s" : "") unchecked") }
        if addCount > 0 { parts.append("\(addCount) step\(addCount > 1 ? "s" : "") added") }

        if !parts.isEmpty {
            checklistFeedback = "Chef updated: " + parts.joined(separator: ", ")
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                withAnimation { checklistFeedback = nil }
            }
        }
    }
}

#Preview {
    CookingStepsView(
        recipe: .demoSalmonRecipe,
        steps: SuggestedRecipe.demoSalmonSteps,
        onDone: { }
    )
}
