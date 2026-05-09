import SwiftUI

enum RecipeDetailTab: String, CaseIterable {
    case ingredientsTab = "Ingredients"
    case instructionsTab = "Instructions"
}

struct RecipeDetailView: View {
    let recipe: SuggestedRecipe
    @Environment(\.dismiss) private var dismiss
    @Environment(PantryStore.self) var pantryStore
    @Environment(SavedRecipeStore.self) var savedRecipeStore
    @Environment(AuthService.self) var authService
    @State private var selectedTab: RecipeDetailTab = .ingredientsTab
    @State private var isSaved = false
    @State private var showCookingSteps = false
    @State private var showDeduction = false
    @State private var lastCookId: UUID?
    @State private var selectedRating: Int = 0

    @State private var showRatingSheet = false
    @State private var showToast = false
    @State private var toastMessage = "Saved to My Recipes"
    @State private var showCookWarning = false
    @State private var isSavingRecipe = false

    var body: some View {
        ZStack(alignment: .top) {
            Color.phBackground.ignoresSafeArea()

            VStack(spacing: 0) {
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 0) {
                        heroSection
                        VStack(alignment: .leading, spacing: 20) {
                            recipeHeader
                            statsRow
                            tabBar
                            tabContent
                        }
                        .padding(Theme.padding)
                        .padding(.bottom, 20)
                    }
                }
                stickyStartCookingButton
            }

            if showToast { toastBanner }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbarButtons }
        .onAppear { isSaved = savedRecipeStore.contains(recipe) }
        .cookingFlow(
            recipe: recipe,
            deductionItems: effectiveDeductionItems,
            showCookingSteps: $showCookingSteps,
            showDeduction: $showDeduction,
            lastCookId: $lastCookId,
            showRatingSheet: $showRatingSheet,
            showCookWarning: $showCookWarning
        )
        .sheet(isPresented: $showRatingSheet) { ratingSheet }
        .alert("Cook Saved Locally", isPresented: $showCookWarning) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Your pantry will be updated, but this cook couldn't be recorded to the cloud. It won't appear in your history.")
        }
    }

    // MARK: - Extracted body components

    private var toastBanner: some View {
        VStack {
            Text(toastMessage)
                .font(.phCaptionMed)
                .foregroundStyle(.white)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(Color.black.opacity(0.75))
                .cornerRadius(20)
                .transition(.move(edge: .top).combined(with: .opacity))
            Spacer()
        }
        .padding(.top, 16)
        .zIndex(1)
    }

    @ToolbarContentBuilder
    private var toolbarButtons: some ToolbarContent {
        ToolbarItem(placement: .navigationBarLeading) {
            Button {
                guard !isSavingRecipe else { return }
                if isSaved {
                    if let saved = savedRecipeStore.recipes.first(where: { $0.id == recipe.id || $0.name == recipe.name }) {
                        savedRecipeStore.remove(saved)
                    }
                    isSaved = false
                } else {
                    guard let userId = authService.currentUserId else { return }
                    isSavingRecipe = true
                    Task {
                        await RecipeInteractionService.ensureRecipeInDB(recipe: recipe, userId: userId, source: recipe.source)
                        let didSave = await savedRecipeStore.add(from: recipe, userId: userId)
                        isSaved = didSave
                        isSavingRecipe = false
                        toastMessage = didSave ? "Saved to My Recipes" : "Couldn't save recipe"
                        withAnimation { showToast = true }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                            withAnimation { showToast = false }
                        }
                    }
                }
            } label: {
                Image(systemName: isSaved ? "bookmark.fill" : "bookmark")
                    .font(.system(size: 20))
                    .foregroundStyle(isSaved ? Color.phGreen : Color.phTextHint)
                    .opacity(isSavingRecipe ? 0.45 : 1)
            }
        }
        ToolbarItem(placement: .navigationBarTrailing) {
            Button { dismiss() } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 24))
                    .foregroundStyle(Color.phTextHint)
            }
        }
    }

    // Cooking flow (CookingStepsView → deduction → rating) is handled by .cookingFlow() modifier

    private var effectiveDeductionItems: [DeductionItem] {
        if !recipe.deductionItems.isEmpty { return recipe.deductionItems }
        return buildDeductionItemsFromIngredients()
    }

    private func buildDeductionItemsFromIngredients() -> [DeductionItem] {
        recipe.ingredients.compactMap { ing in
            guard let pantryItem = matchPantryItem(for: ing) else { return nil }
            let (amount, unit) = parseQuantity(ing.quantity)
            let fractionalUnits: Set<String> = ["tbsp", "tablespoon", "tablespoons", "tsp", "teaspoon", "teaspoons",
                                                 "cup", "cups", "oz", "ounce", "ounces", "ml", "g", "clove", "cloves",
                                                 "pinch", "dash", "sprinkle", "slice", "slices"]
            let unitLower = unit.lowercased()
            let isFractional = fractionalUnits.contains(unitLower)
            return DeductionItem(
                name: pantryItem.name,
                unit: unit,
                amount: amount,
                pantryItemId: pantryItem.id,
                isFractionalUnit: isFractional
            )
        }
    }

    private func matchPantryItem(for ing: RecipeIngredient) -> PantryItem? {
        if let pid = ing.pantryItemId, let item = pantryStore.items.first(where: { $0.id == pid }) {
            return item
        }
        return PantryMatcher.matchItem(name: ing.name, pantryItems: pantryStore.items)
    }

    private func parseQuantity(_ qty: String) -> (Double, String) {
        let trimmed = qty.trimmingCharacters(in: .whitespaces).lowercased()
        if trimmed.isEmpty { return (1, "unit") }
        if trimmed == "to taste" { return (0, "to taste") }
        if trimmed.hasPrefix("a pinch") { return (1, "pinch") }
        if trimmed.hasPrefix("a dash") { return (1, "dash") }
        if trimmed.hasPrefix("a sprinkle") { return (1, "sprinkle") }

        let parts = trimmed.split(separator: " ", maxSplits: 1)
        guard let first = parts.first else { return (1, "unit") }
        let numberStr = String(first)
        let unit = parts.count > 1 ? String(parts[1]) : "unit"

        if numberStr.contains("/") {
            let fractionParts = numberStr.split(separator: "/")
            if fractionParts.count == 2,
               let num = Double(fractionParts[0]),
               let den = Double(fractionParts[1]), den != 0 {
                return (num / den, unit)
            }
        }
        if let value = Double(numberStr) {
            return (value, unit)
        }
        return (1, trimmed)
    }

    private var ratingSheet: some View {
        VStack(spacing: 20) {
            Text("Rate this Recipe")
                .font(.phHeadline)
            HStack(spacing: 12) {
                ForEach(1..<6, id: \.self) { star in
                    Button {
                        selectedRating = star
                    } label: {
                        Image(systemName: star <= selectedRating ? "star.fill" : "star")
                            .font(.system(size: 32))
                            .foregroundStyle(star <= selectedRating ? Color.phStarYellow : Color.phTextHint.opacity(0.5))
                    }
                    .buttonStyle(.plain)
                }
            }
            Button("Done") {
                if selectedRating > 0, let cookId = lastCookId {
                    Task {
                        await RecipeInteractionService.updateRating(cookId: cookId, rating: selectedRating)
                    }
                }
                showRatingSheet = false
                selectedRating = 0
            }
            .font(.phBodyMed)
            .padding(.top, 10)
        }
        .presentationDetents([.height(280)])
    }

    private var heroSection: some View {
        ZStack(alignment: .bottomTrailing) {
            CachedRecipeImage(
                url: recipe.imageUrl.flatMap { URL(string: $0) },
                emoji: recipe.emojiCover,
                emojiSize: 44,
                contentMode: .fill
            )
            .frame(height: 260)
            .clipped()

            if let name = recipe.photographerName, !name.isEmpty {
                Text("Photo by \(name) on Pexels")
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.7))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.black.opacity(0.3))
                    .clipShape(Capsule())
                    .padding(12)
            }
        }
        .mask(RoundedCornersShape(radius: 40, corners: [.bottomLeft, .bottomRight]))
    }

    private var recipeHeader: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let tag = recipe.tags.first {
                Text(tag)
                    .font(.phCaptionMed)
                    .foregroundStyle(Color.phGreen)
            }
            
            Text(recipe.name)
                .font(.phLargeTitle)
                .foregroundStyle(Color.phTextPrimary)
                .multilineTextAlignment(.leading)
        }
        .padding(.top, 10)
    }

    private var statsRow: some View {
        HStack(spacing: 0) {
            statItem(value: recipe.cookTime, label: "Minutes")
            Spacer()
            Button {
                withAnimation {
                    selectedTab = .instructionsTab
                }
            } label: {
                statItem(value: "\(recipe.steps.count)", label: "Steps")
            }
            .buttonStyle(.plain)
            Spacer()
            statItem(value: recipe.difficulty, label: "Difficulty")
            Spacer()
            Button {
                guard lastCookId != nil else { return }
                showRatingSheet = true
            } label: {
                statItem(value: String(format: "%.1f", recipe.rating), label: "Rating")
            }
            .buttonStyle(.plain)
            .disabled(lastCookId == nil)
            .opacity(lastCookId == nil ? 0.55 : 1)
        }
        .padding(.vertical, 10)
    }

    private func statItem(value: String, label: String) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.phBodyMed)
                .foregroundStyle(Color.phTextPrimary)
            Text(label)
                .font(.phCaption)
                .foregroundStyle(Color.phTextSecond)
        }
    }

    private var tabBar: some View {
        HStack(spacing: 0) {
            ForEach(RecipeDetailTab.allCases, id: \.self) { tab in
                Button {
                    withAnimation(.spring(response: 0.3)) {
                        selectedTab = tab
                    }
                } label: {
                    Text(tab.rawValue)
                        .font(.phCaptionMed)
                        .foregroundStyle(selectedTab == tab ? .white : Color.phTextSecond)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(selectedTab == tab ? Color.phGreen : Color.clear)
                        .cornerRadius(20)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(Color.phCard)
        .cornerRadius(24)
        .overlay(
            RoundedRectangle(cornerRadius: 24)
                .strokeBorder(Color.phBorder, lineWidth: 1)
        )
    }

    @ViewBuilder
    private var tabContent: some View {
        switch selectedTab {
        case .ingredientsTab:
            ingredientsSection
                .transition(.opacity)
        case .instructionsTab:
            instructionsSection
                .transition(.opacity)
        }
    }

    private var ingredientsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            if recipe.ingredients.isEmpty {
                Text("No ingredients listed")
                    .font(.phBody)
                    .foregroundStyle(Color.phTextSecond)
                    .frame(maxWidth: .infinity)
                    .padding(Theme.padding)
            } else {
                VStack(spacing: 0) {
                    ForEach(recipe.ingredients) { ing in
                        ingredientRow(ing)
                    }
                }
                .cornerRadius(Theme.cornerRadius)
                .shadow(color: Theme.cardShadow, radius: 3, x: 0, y: 1)
            }
        }
    }

    @ViewBuilder
    private func ingredientRow(_ ing: RecipeIngredient) -> some View {
        HStack(spacing: 12) {
            Text(ing.emoji)
                .font(.system(size: 20))
                .frame(width: 28, alignment: .center)
            VStack(alignment: .leading, spacing: 2) {
                Text(ing.name)
                    .font(.phBody)
                    .foregroundStyle(Color.phTextPrimary)
                Text(ing.quantity)
                    .font(.phCaption)
                    .foregroundStyle(Color.phTextSecond)
            }
            Spacer()
            ingredientStatus(ing)
        }
        .padding(.horizontal, Theme.padding)
        .padding(.vertical, 12)
        .background(Color.phCard)
        if ing.id != recipe.ingredients.last?.id {
            Divider()
                .padding(.leading, 52)
        }
    }

    @ViewBuilder
    private func ingredientStatus(_ ing: RecipeIngredient) -> some View {
        if let item = matchPantryItem(for: ing) {
            if item.primaryUnit.fullness <= 0.2 {
                statusTag(text: "Low", icon: "exclamationmark.triangle.fill", color: .yellow)
            } else {
                statusTag(text: "In Pantry", icon: "checkmark.circle.fill", color: Color.phGreen)
            }
        } else {
            statusTag(text: "Missing", icon: "xmark.circle.fill", color: .red)
        }
    }

    private func statusTag(text: String, icon: String, color: Color) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 10))
            Text(text)
                .font(.phMicro)
        }
        .foregroundStyle(color)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(color.opacity(0.15))
        .cornerRadius(6)
    }

    private var instructionsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            if recipe.steps.isEmpty {
                Text("No steps")
                    .font(.phBody)
                    .foregroundStyle(Color.phTextSecond)
                    .frame(maxWidth: .infinity)
                    .padding(Theme.padding)
            } else {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(Array(recipe.steps.enumerated()), id: \.offset) { idx, step in
                    HStack(alignment: .top, spacing: 12) {
                        ZStack {
                            Circle()
                                .fill(Color.phGreen)
                                .frame(width: 28, height: 28)
                            Text("\(idx + 1)")
                                .font(.phCaptionMed)
                                .foregroundStyle(.white)
                        }
                        .frame(width: 28, height: 28)
                        Text(step)
                            .font(.phBody)
                            .foregroundStyle(Color.phTextPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .padding(Theme.padding)
            .background(Color.phCard)
            .cornerRadius(Theme.cornerRadius)
            .shadow(color: Theme.cardShadow, radius: 3, x: 0, y: 1)
            }
        }
    }

    private var stickyStartCookingButton: some View {
        VStack(spacing: 0) {
            Divider()
            if recipe.ingredients.isEmpty && recipe.steps.isEmpty {
                Text("Recipe details couldn't be loaded. Try another recipe.")
                    .font(.phCaption)
                    .foregroundStyle(Color.phTextSecond)
                    .frame(maxWidth: .infinity)
                    .padding(Theme.padding)
            } else {
                HStack(spacing: 10) {
                    Image(systemName: "flame.fill")
                    Text("Start Cooking")
                }
                .font(.phBodyMed)
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .background(Color.phGreen)
                .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius))
                .padding(Theme.padding)
                .contentShape(Rectangle())
                .onTapGesture { showCookingSteps = true }
                .accessibilityAddTraits(.isButton)
            }
        }
        .background(Color.phCard)
    }
}

// MARK: - RecipeIngredient emoji helper
extension RecipeIngredient {
    var emoji: String {
        let nameLower = name.lowercased()
        if nameLower.contains("salmon") { return "🐟" }
        if nameLower.contains("butter") { return "🧈" }
        if nameLower.contains("dressing") { return "🥗" }
        if nameLower.contains("lemon") { return "🍋" }
        if nameLower.contains("herb") || nameLower.contains("parsley") || nameLower.contains("dill") { return "🌿" }
        if nameLower.contains("garlic") { return "🧄" }
        if nameLower.contains("salt") || nameLower.contains("pepper") { return "🧂" }
        return "•"
    }
}

#Preview {
    let recipe = SuggestedRecipe(
        name: "Pan-Seared Salmon with Herbs",
        cookTime: "25 min",
        matchPercent: 95,
        emojiCover: "🐟",
        imageUrl: "https://images.unsplash.com/photo-1467003909585-2f8a72700288?q=80&w=800&auto=format&fit=crop",
        difficulty: "Medium",
        rating: 4.8,
        ingredients: SuggestedRecipe.demoSalmonIngredients,
        steps: SuggestedRecipe.demoSalmonSteps,
        deductionItems: SuggestedRecipe.demoSalmonDeductions,
        tags: ["Seafood & Herbs"]
    )
    NavigationStack {
        RecipeDetailView(recipe: recipe)
            .environment(PantryStore.preview())
            .environment(SavedRecipeStore())
            .environment(AuthService())
    }
}
