import SwiftUI

struct RecommendedCarouselView: View {
    let recipes: [FeedRecipe]
    let pantryItems: [PantryItem]
    var isLoading: Bool = false
    var canRefresh: Bool = true
    var onRefresh: () -> Void = {}
    var onRecipeTap: (FeedRecipe) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader
            if isLoading && recipes.isEmpty {
                loadingState
            } else if recipes.isEmpty {
                emptyState
            } else {
                heroCard(recipes[0])
                    .padding(.horizontal, Theme.padding)
            }
        }
    }

    // MARK: - Header

    private var sectionHeader: some View {
        HStack {
            Text("🎯 Recommended For You")
                .font(.phSectionHeader)
                .foregroundStyle(Color.phTextPrimary)
            Spacer()
            if isLoading && !recipes.isEmpty {
                ProgressView()
                    .controlSize(.small)
                    .tint(Color.phGreen)
            } else {
                Button(action: onRefresh) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(canRefresh ? Color.phGreen : Color.phTextHint)
                }
                .disabled(!canRefresh)
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, Theme.padding)
    }

    // MARK: - Hero Card

    private func heroCard(_ recipe: FeedRecipe) -> some View {
        Button {
            onRecipeTap(recipe)
        } label: {
            ZStack(alignment: .bottomLeading) {
                heroImage(recipe)

                LinearGradient(
                    colors: [.black.opacity(0.75), .clear],
                    startPoint: .bottom,
                    endPoint: .center
                )
                .clipShape(RoundedRectangle(cornerRadius: 16))

                VStack(alignment: .leading, spacing: 6) {
                    Text(recipe.name)
                        .font(.phTitle)
                        .foregroundStyle(.white)
                        .lineLimit(2)

                    HStack(spacing: 10) {
                        Label(recipe.cookTime, systemImage: "clock")
                            .font(.phCaptionMed)
                            .foregroundStyle(.white.opacity(0.9))

                        difficultyBadge(recipe.difficulty)
                        confidenceBadge(recipe)

                        HStack(spacing: 3) {
                            Text("\(recipe.matchPercent)%")
                                .font(.phCaptionMed)
                                .foregroundStyle(.white.opacity(0.9))
                            Image(systemName: "checkmark.seal.fill")
                                .font(.system(size: 10))
                                .foregroundStyle(.white.opacity(0.9))
                        }
                    }

                    if let warning = expiryWarning(for: recipe) {
                        HStack(spacing: 4) {
                            Text("⚠️")
                                .font(.system(size: 12))
                            Text(warning)
                                .font(.phCaption)
                                .foregroundStyle(Color.phOrange)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.black.opacity(0.4))
                        .cornerRadius(8)
                    }

                    if recipe.confidenceTier == .fallback,
                       let missing = recipe.missingIngredientsSummary {
                        Text("Needs extras: \(missing)")
                            .font(.phCaption)
                            .foregroundStyle(Color.phAmber)
                            .lineLimit(2)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.black.opacity(0.4))
                            .cornerRadius(8)
                    }
                }
                .padding(16)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 240)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .shadow(color: Color.black.opacity(0.1), radius: 8, x: 0, y: 4)
        }
        .buttonStyle(.plain)
    }

    private func heroImage(_ recipe: FeedRecipe) -> some View {
        CachedRecipeImage(
            url: recipe.imageUrl.flatMap { URL(string: $0) },
            emoji: recipe.emojiCover,
            emojiSize: 60
        )
        .frame(maxWidth: .infinity)
        .frame(height: 240)
        .clipped()
    }

    private func difficultyBadge(_ difficulty: String) -> some View {
        Text(difficulty)
            .font(.system(size: 10, weight: .bold, design: .rounded))
            .foregroundStyle(.white)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(difficultyColor(difficulty).opacity(0.8))
            .clipShape(Capsule())
    }

    private func difficultyColor(_ d: String) -> Color {
        switch d.uppercased() {
        case "EASY":   return Color.phGreen
        case "MEDIUM": return Color.phAmber
        case "HARD":   return Color.phRed
        default:       return Color.phGreen
        }
    }

    private func confidenceBadge(_ recipe: FeedRecipe) -> some View {
        Text(confidenceLabel(for: recipe))
            .font(.system(size: 10, weight: .bold, design: .rounded))
            .foregroundStyle(.white)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(confidenceColor(for: recipe).opacity(0.85))
            .clipShape(Capsule())
    }

    private func confidenceLabel(for recipe: FeedRecipe) -> String {
        switch recipe.confidenceTier {
        case .exact: return "EXACT"
        case .substitution: return "SWAP"
        case .fallback: return "NEEDS EXTRAS"
        }
    }

    private func confidenceColor(for recipe: FeedRecipe) -> Color {
        switch recipe.confidenceTier {
        case .exact: return Color.phGreen
        case .substitution: return Color.phAmber
        case .fallback: return Color.phOrange
        }
    }

    // MARK: - Expiry Warning

    private func expiryWarning(for recipe: FeedRecipe) -> String? {
        for ingredient in recipe.ingredients {
            guard let pid = ingredient.pantryItemId,
                  let pantryItem = pantryItems.first(where: { $0.id == pid }),
                  let expiry = pantryItem.expiryDate else { continue }
            let days = Calendar.current.dateComponents([.day], from: .now, to: expiry).day ?? 999
            if days <= 2 {
                return "Uses expiring \(pantryItem.name.lowercased())"
            }
        }
        return nil
    }

    // MARK: - Loading State

    private var loadingState: some View {
        VStack(spacing: 8) {
            ProgressView()
                .controlSize(.regular)
                .tint(Color.phGreen)
            Text("Finding your perfect recipe...")
                .font(.phCaption)
                .foregroundStyle(Color.phTextSecond)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 30)
    }

    // MARK: - Empty State

    private var emptyState: some View {
        VStack(spacing: 8) {
            Text("Couldn't generate a recommendation")
                .font(.phBody)
                .foregroundStyle(Color.phTextSecond)
            Text("Tap refresh to try again, or add more items to your pantry.")
                .font(.phCaption)
                .foregroundStyle(Color.phTextHint)
                .multilineTextAlignment(.center)
            Button(action: onRefresh) {
                Text("Try Again")
                    .font(.phCaptionMed)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 10)
                    .background(Color.phGreen)
                    .cornerRadius(Theme.chipCorner)
            }
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 30)
        .padding(.horizontal, Theme.padding)
    }
}
