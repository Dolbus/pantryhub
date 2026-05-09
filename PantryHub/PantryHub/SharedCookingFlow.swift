//
//  SharedCookingFlow.swift
//  PantryHub
//
//  Shared cooking flow: CookingStepsView → log cook → RecipeDeductionView → rating.
//  Used by RecipeDetailView and SavedRecipesView to avoid duplicated logic.
//

import SwiftUI

struct CookingFlowModifier: ViewModifier {
    let recipe: SuggestedRecipe
    let deductionItems: [DeductionItem]
    @Binding var showCookingSteps: Bool
    @Binding var showDeduction: Bool
    @Binding var lastCookId: UUID?

    var showRatingSheet: Binding<Bool>?
    var showCookWarning: Binding<Bool>?

    @Environment(PantryStore.self) var pantryStore
    @Environment(AuthService.self) var authService

    func body(content: Content) -> some View {
        content
            .fullScreenCover(isPresented: $showCookingSteps) {
                CookingStepsView(
                    recipe: recipe,
                    steps: recipe.steps,
                    onDone: { handleCookDone() }
                )
            }
            .sheet(isPresented: $showDeduction) {
                RecipeDeductionView(
                    recipe: recipe,
                    deductionItems: deductionItems,
                    cookId: lastCookId,
                    onConfirm: { items in
                        pantryStore.applyDeductions(items)
                        showDeduction = false
                        if lastCookId != nil {
                            showRatingSheet?.wrappedValue = true
                        }
                    },
                    onSkip: {
                        showDeduction = false
                        if lastCookId != nil {
                            showRatingSheet?.wrappedValue = true
                        }
                    }
                )
                .interactiveDismissDisabled(true)
            }
    }

    private func handleCookDone() {
        guard let userId = authService.currentUserId else {
            showCookingSteps = false
            showDeduction = true
            return
        }
        Task {
            await RecipeInteractionService.ensureRecipeInDB(
                recipe: recipe, userId: userId, source: recipe.source
            )
            lastCookId = await RecipeInteractionService.logCook(
                userId: userId, recipeId: recipe.id, recipeName: recipe.name,
                emojiCover: recipe.emojiCover, imageUrl: recipe.imageUrl,
                cookTime: recipe.cookTime
            )
            if lastCookId == nil {
                showCookWarning?.wrappedValue = true
            }
            showCookingSteps = false
            showDeduction = true
        }
    }
}

extension View {
    func cookingFlow(
        recipe: SuggestedRecipe,
        deductionItems: [DeductionItem],
        showCookingSteps: Binding<Bool>,
        showDeduction: Binding<Bool>,
        lastCookId: Binding<UUID?>,
        showRatingSheet: Binding<Bool>? = nil,
        showCookWarning: Binding<Bool>? = nil
    ) -> some View {
        modifier(CookingFlowModifier(
            recipe: recipe,
            deductionItems: deductionItems,
            showCookingSteps: showCookingSteps,
            showDeduction: showDeduction,
            lastCookId: lastCookId,
            showRatingSheet: showRatingSheet,
            showCookWarning: showCookWarning
        ))
    }
}
