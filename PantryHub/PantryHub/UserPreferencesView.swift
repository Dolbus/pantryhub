import SwiftUI

struct UserPreferencesView: View {
    @Environment(UserPreferencesStore.self) var preferencesStore
    @Environment(AuthService.self) var authService
    @Environment(\.dismiss) private var dismiss
    @State private var customAllergen = ""
    @State private var isSaving = false
    @State private var showSaved = false

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 24) {
                allergenSection
                Divider().padding(.horizontal, Theme.padding)
                dietarySection
                saveButton
            }
            .padding(.vertical, 20)
        }
        .background(Color.phBackground)
        .navigationTitle("Dietary & Allergens")
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: - Allergens

    private var allergenSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Allergens")
                .font(.phTitle2)
                .foregroundStyle(Color.phTextPrimary)
                .padding(.horizontal, Theme.padding)

            Text("Recipes containing these ingredients will be automatically excluded.")
                .font(.phCaption)
                .foregroundStyle(Color.phTextSecond)
                .padding(.horizontal, Theme.padding)

            FlowLayout(spacing: 8) {
                ForEach(UserPreferences.commonAllergens, id: \.self) { allergen in
                    chipButton(
                        label: allergen,
                        isSelected: preferencesStore.preferences.allergens.contains(allergen)
                    ) {
                        preferencesStore.toggleAllergen(allergen)
                    }
                }
                ForEach(customAllergens, id: \.self) { allergen in
                    chipButton(
                        label: allergen,
                        isSelected: true
                    ) {
                        preferencesStore.toggleAllergen(allergen)
                    }
                }
            }
            .padding(.horizontal, Theme.padding)

            HStack(spacing: 8) {
                TextField("Add custom allergen...", text: $customAllergen)
                    .font(.phBody)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(Color.phCard)
                    .cornerRadius(Theme.cornerRadius)
                    .overlay(
                        RoundedRectangle(cornerRadius: Theme.cornerRadius)
                            .strokeBorder(Color.phBorder, lineWidth: 1)
                    )

                Button {
                    preferencesStore.addCustomAllergen(customAllergen)
                    customAllergen = ""
                } label: {
                    Image(systemName: "plus.circle.fill")
                        .font(.system(size: 28))
                        .foregroundStyle(customAllergen.isEmpty ? Color.phBorder : Color.phGreen)
                }
                .disabled(customAllergen.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(.horizontal, Theme.padding)
        }
    }

    private var customAllergens: [String] {
        preferencesStore.preferences.allergens.filter {
            !UserPreferences.commonAllergens.contains($0)
        }
    }

    // MARK: - Dietary Preferences

    private var dietarySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Dietary Preferences")
                .font(.phTitle2)
                .foregroundStyle(Color.phTextPrimary)
                .padding(.horizontal, Theme.padding)

            Text("These preferences help personalize your recipe suggestions.")
                .font(.phCaption)
                .foregroundStyle(Color.phTextSecond)
                .padding(.horizontal, Theme.padding)

            FlowLayout(spacing: 8) {
                ForEach(UserPreferences.commonDietary, id: \.self) { dietary in
                    chipButton(
                        label: dietary,
                        isSelected: preferencesStore.preferences.dietaryPreferences.contains(dietary)
                    ) {
                        preferencesStore.toggleDietary(dietary)
                    }
                }
            }
            .padding(.horizontal, Theme.padding)
        }
    }

    // MARK: - Save

    private var saveButton: some View {
        VStack(spacing: 8) {
            Button {
                Task { await save() }
            } label: {
                HStack(spacing: 8) {
                    if isSaving {
                        ProgressView()
                            .tint(.white)
                            .scaleEffect(0.8)
                    }
                    Text(isSaving ? "Saving..." : "Save Preferences")
                }
                .font(.phBodyMed)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .background(Color.phGreen)
                .cornerRadius(Theme.cornerRadius)
            }
            .disabled(isSaving)

            if showSaved {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(Color.phGreen)
                    Text("Preferences saved")
                        .font(.phCaption)
                        .foregroundStyle(Color.phGreen)
                }
                .transition(.opacity)
            }
        }
        .padding(.horizontal, Theme.padding)
        .padding(.top, 8)
    }

    private func save() async {
        guard let userId = authService.currentUserId else { return }
        isSaving = true
        await preferencesStore.save(userId: userId)
        isSaving = false
        withAnimation { showSaved = true }
        try? await Task.sleep(nanoseconds: 2_000_000_000)
        withAnimation { showSaved = false }
    }

    // MARK: - Chip Button

    private func chipButton(label: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.phCaptionMed)
                .foregroundStyle(isSelected ? .white : Color.phTextSecond)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(isSelected ? Color.phGreen : Color.phCard)
                .cornerRadius(Theme.chipCorner)
                .overlay(
                    RoundedRectangle(cornerRadius: Theme.chipCorner)
                        .strokeBorder(isSelected ? Color.clear : Color.phBorder, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Flow Layout

struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let result = layout(proposal: proposal, subviews: subviews)
        return result.size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let result = layout(proposal: proposal, subviews: subviews)
        for (index, offset) in result.offsets.enumerated() {
            subviews[index].place(at: CGPoint(x: bounds.minX + offset.x, y: bounds.minY + offset.y), proposal: .unspecified)
        }
    }

    private func layout(proposal: ProposedViewSize, subviews: Subviews) -> (size: CGSize, offsets: [CGPoint]) {
        let maxWidth = proposal.width ?? .infinity
        var offsets: [CGPoint] = []
        var currentX: CGFloat = 0
        var currentY: CGFloat = 0
        var lineHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if currentX + size.width > maxWidth && currentX > 0 {
                currentX = 0
                currentY += lineHeight + spacing
                lineHeight = 0
            }
            offsets.append(CGPoint(x: currentX, y: currentY))
            lineHeight = max(lineHeight, size.height)
            currentX += size.width + spacing
        }

        return (CGSize(width: maxWidth, height: currentY + lineHeight), offsets)
    }
}

#Preview {
    NavigationStack {
        UserPreferencesView()
            .environment(UserPreferencesStore())
            .environment(AuthService())
    }
}
