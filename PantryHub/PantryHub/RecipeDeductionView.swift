import SwiftUI

struct RecipeDeductionView: View {
    let recipe: SuggestedRecipe
    let deductionItems: [DeductionItem]
    let cookId: UUID?
    let onConfirm: ([DeductionItem]) -> Void
    let onSkip: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(PantryStore.self) var pantryStore
    @Environment(AuthService.self) var authService
    @State private var editableDeductions: [DeductionItem]
    @State private var selectedIds: Set<UUID>
    @State private var showConfirmed = false
    @State private var showSkipConfirmation = false

    init(
        recipe: SuggestedRecipe,
        deductionItems: [DeductionItem],
        cookId: UUID? = nil,
        onConfirm: @escaping ([DeductionItem]) -> Void,
        onSkip: @escaping () -> Void = {}
    ) {
        self.recipe = recipe
        self.deductionItems = deductionItems
        self.cookId = cookId
        self.onConfirm = onConfirm
        self.onSkip = onSkip
        _editableDeductions = State(initialValue: deductionItems)
        _selectedIds = State(initialValue: Set(deductionItems.filter { $0.pantryItemId != nil }.map(\.id)))
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Color.phBackground.ignoresSafeArea()
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 20) {
                        headerSection
                        deductionTable
                        confirmButton
                        skipButton
                    }
                    .padding(Theme.padding)
                    .padding(.bottom, 40)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button { showSkipConfirmation = true } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 24))
                            .foregroundStyle(Color.phTextHint)
                    }
                }
                ToolbarItem(placement: .principal) {
                    Text("Deduct from Pantry")
                        .font(.phHeadline)
                        .foregroundStyle(Color.phTextPrimary)
                }
            }
            .alert("Skip pantry update?", isPresented: $showSkipConfirmation) {
                Button("Keep Reviewing", role: .cancel) { }
                Button("Skip Pantry Update", role: .destructive) {
                    onSkip()
                    dismiss()
                }
            } message: {
                Text("Your cook will stay saved, but your pantry quantities will not change.")
            }
            .overlay {
                if showConfirmed {
                    confirmationOverlay
                }
            }
        }
    }

    private var skipButton: some View {
        Button {
            showSkipConfirmation = true
        } label: {
            Text("Skip Pantry Update")
                .font(.phBodyMed)
                .foregroundStyle(Color.phTextSecond)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(Color.phCard)
                .overlay(
                    RoundedRectangle(cornerRadius: Theme.cornerRadius)
                        .stroke(Color.phBorder, lineWidth: 1)
                )
                .cornerRadius(Theme.cornerRadius)
        }
        .buttonStyle(.plain)
    }

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("What you used for \(recipe.name)")
                .font(.phTitle2)
                .foregroundStyle(Color.phTextPrimary)
            Text("Adjust quantities below, then confirm to update your pantry.")
                .font(.phCaption)
                .foregroundStyle(Color.phTextSecond)
        }
    }

    private var deductionTable: some View {
        VStack(spacing: 0) {
            HStack {
                Text("")
                    .frame(width: 28)
                Text("Ingredient")
                    .font(.phMicro)
                    .foregroundStyle(Color.phTextSecond)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text("Qty")
                    .font(.phMicro)
                    .foregroundStyle(Color.phTextSecond)
                    .frame(width: 70, alignment: .center)
                Text("")
                    .frame(width: 80, alignment: .trailing)
            }
            .padding(.horizontal, Theme.padding)
            .padding(.vertical, 10)
            .background(Color.phBorder.opacity(0.5))

            ForEach($editableDeductions) { $item in
                deductionRow(binding: $item, isLast: item.id == editableDeductions.last?.id)
            }
        }
        .background(Color.phCard)
        .cornerRadius(Theme.cornerRadius)
        .shadow(color: Theme.cardShadow, radius: 3, x: 0, y: 1)
    }

    private func deductionRow(binding: Binding<DeductionItem>, isLast: Bool) -> some View {
        let item = binding.wrappedValue
        let isSelected = selectedIds.contains(item.id)
        let isUnmatched = item.pantryItemId == nil

        return VStack(spacing: 0) {
            HStack {
                Button {
                    if isSelected { selectedIds.remove(item.id) }
                    else { selectedIds.insert(item.id) }
                } label: {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 22))
                        .foregroundStyle(isSelected ? Color.phGreen : Color.phBorder)
                }
                .buttonStyle(.plain)
                .frame(width: 28)

                VStack(alignment: .leading, spacing: 2) {
                    Text(item.name)
                        .font(.phBody)
                        .foregroundStyle(isUnmatched ? Color.phTextHint : Color.phTextPrimary)
                    if item.unit == "to taste" {
                        Text("Not tracked")
                            .font(.phMicro)
                            .foregroundStyle(Color.phTextHint)
                    } else if isUnmatched {
                        Text("Not found in your pantry")
                            .font(.phMicro)
                            .foregroundStyle(Color.phTextHint)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Text(item.displayQuantity)
                    .font(.phCaptionMed)
                    .foregroundStyle(isUnmatched ? Color.phTextHint : Color.phGreen)
                    .frame(width: 70, alignment: .center)

                if item.unit != "to taste" && !isUnmatched {
                    HStack(spacing: 4) {
                        Button {
                            decrement(binding)
                        } label: {
                            Image(systemName: "minus.circle.fill")
                                .font(.system(size: 24))
                                .foregroundStyle(canDecrement(item) ? Color.phGreen : Color.phBorder)
                        }
                        .disabled(!canDecrement(item))

                        Button {
                            increment(binding)
                        } label: {
                            Image(systemName: "plus.circle.fill")
                                .font(.system(size: 24))
                                .foregroundStyle(Color.phGreen)
                        }
                    }
                    .frame(width: 80, alignment: .trailing)
                } else {
                    Spacer().frame(width: 80)
                }
            }
            .padding(.horizontal, Theme.padding)
            .padding(.vertical, 12)
            .background(Color.phCard)
            .opacity(isUnmatched && !isSelected ? 0.6 : 1.0)

            if !isLast {
                Divider()
                    .padding(.leading, Theme.padding)
            }
        }
    }

    private func increment(_ binding: Binding<DeductionItem>) {
        let item = binding.wrappedValue
        binding.wrappedValue.amount += item.stepSize
    }

    private func canDecrement(_ item: DeductionItem) -> Bool {
        item.amount > item.stepSize
    }

    private func decrement(_ binding: Binding<DeductionItem>) {
        let item = binding.wrappedValue
        if item.amount > item.stepSize {
            binding.wrappedValue.amount -= item.stepSize
        }
    }

    private var selectedDeductions: [DeductionItem] {
        editableDeductions.filter { selectedIds.contains($0.id) }
    }

    private var confirmButton: some View {
        Button {
            let confirmed = selectedDeductions
            withAnimation {
                showConfirmed = true
            }
            if let cookId, let userId = authService.currentUserId {
                Task {
                    await RecipeInteractionService.logDeductions(
                        cookId: cookId, userId: userId,
                        items: confirmed, pantryItems: pantryStore.items
                    )
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                showConfirmed = false
                onConfirm(confirmed)
                dismiss()
            }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "checkmark.circle.fill")
                Text("Confirm Deduction")
            }
            .font(.phBodyMed)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(Color.phGreen)
            .cornerRadius(Theme.cornerRadius)
        }
    }

    private var confirmationOverlay: some View {
        ZStack {
            Color.black.opacity(0.3)
                .ignoresSafeArea()
            VStack(spacing: 12) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 48))
                    .foregroundStyle(Color.phGreen)
                Text("Pantry Updated!")
                    .font(.phTitle2)
                    .foregroundStyle(Color.phTextPrimary)
                Text("\(selectedDeductions.count) items deducted")
                    .font(.phCaption)
                    .foregroundStyle(Color.phTextSecond)
            }
            .padding(32)
            .background(Color.phCard)
            .cornerRadius(Theme.cornerRadius)
            .shadow(color: .black.opacity(0.2), radius: 20)
        }
    }
}

#Preview {
    RecipeDeductionView(recipe: .demoSalmonRecipe, deductionItems: SuggestedRecipe.demoSalmonDeductions, onConfirm: { _ in })
        .environment(PantryStore.preview())
        .environment(AuthService())
}
