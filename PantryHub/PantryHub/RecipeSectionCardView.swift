import SwiftUI

struct RecipeSectionCardView: View {
    let recipe: FeedRecipe
    var showExpiryWarning: Bool = false
    var expiryText: String? = nil
    var onTap: () -> Void = {}

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 0) {
                recipeImage
                cardContent
            }
            .frame(maxWidth: .infinity)
            .background(Color.phCard)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .shadow(color: Color.black.opacity(0.06), radius: 6, x: 0, y: 3)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Image

    private var recipeImage: some View {
        CachedRecipeImage(
            url: recipe.imageUrl.flatMap { URL(string: $0) },
            emoji: recipe.emojiCover,
            emojiSize: 48
        )
        .frame(maxWidth: .infinity)
        .frame(height: 160)
        .clipped()
    }

    // MARK: - Content

    private var cardContent: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(recipe.name)
                .font(.phBodyMed)
                .foregroundStyle(Color.phTextPrimary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)

            if !recipe.description.isEmpty {
                Text(recipe.description)
                    .font(.phCaption)
                    .foregroundStyle(Color.phTextSecond)
                    .lineLimit(2)
            }

            HStack(spacing: 8) {
                Label(recipe.cookTime, systemImage: "clock")
                    .font(.phCaption)
                    .foregroundStyle(Color.phTextSecond)
                    .lineLimit(1)

                difficultyBadge
                confidenceBadge

                Spacer()

                HStack(spacing: 4) {
                    Text("\(recipe.matchPercent)% match")
                        .font(.phCaption)
                        .foregroundStyle(Color.phGreen)
                    Image(systemName: "checkmark.seal.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(Color.phGreen)
                }
            }

            if showExpiryWarning, let text = expiryText {
                HStack(spacing: 4) {
                    Text("⚠️")
                        .font(.system(size: 11))
                    Text(text)
                        .font(.phCaption)
                        .foregroundStyle(Color.phOrange)
                    .lineLimit(1)
                }
            }

            if recipe.confidenceTier == .fallback, let missing = recipe.missingIngredientsSummary {
                Text("Needs extras: \(missing)")
                    .font(.phCaption)
                    .foregroundStyle(Color.phAmber)
                    .lineLimit(2)
            } else if recipe.confidenceTier == .substitution,
                      let substitutions = recipe.approvedSubstitutionsSummary {
                Text(substitutions)
                    .font(.phCaption)
                    .foregroundStyle(Color.phGreen)
                    .lineLimit(2)
            }
        }
        .padding(12)
    }

    private var difficultyBadge: some View {
        Text(recipe.difficulty)
            .font(.system(size: 9, weight: .bold, design: .rounded))
            .foregroundStyle(difficultyColor)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(difficultyColor.opacity(0.15))
            .clipShape(Capsule())
    }

    private var difficultyColor: Color {
        switch recipe.difficulty.uppercased() {
        case "EASY":   return Color.phGreen
        case "MEDIUM": return Color.phAmber
        case "HARD":   return Color.phRed
        default:       return Color.phGreen
        }
    }

    private var confidenceBadge: some View {
        Text(confidenceLabel)
            .font(.system(size: 9, weight: .bold, design: .rounded))
            .foregroundStyle(confidenceColor)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(confidenceColor.opacity(0.14))
            .clipShape(Capsule())
    }

    private var confidenceLabel: String {
        switch recipe.confidenceTier {
        case .exact: return "EXACT"
        case .substitution: return "SWAP"
        case .fallback: return "NEEDS EXTRAS"
        }
    }

    private var confidenceColor: Color {
        switch recipe.confidenceTier {
        case .exact: return Color.phGreen
        case .substitution: return Color.phAmber
        case .fallback: return Color.phOrange
        }
    }
}

// MARK: - Recently Cooked Card (compact variant)

struct RecentlyCookedCardView: View {
    let entry: CookedRecipeEntry
    var onCookAgain: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            imageSection
            contentSection
        }
        .frame(width: 140)
        .background(Color.phCard)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .shadow(color: Color.black.opacity(0.06), radius: 4, x: 0, y: 2)
    }

    private var imageSection: some View {
        CachedRecipeImage(
            url: entry.imageUrl.flatMap { URL(string: $0) },
            emoji: entry.emojiCover,
            emojiSize: 32
        )
        .frame(width: 140, height: 90)
        .clipped()
    }

    private var contentSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(entry.recipeName)
                .font(.phCaptionMed)
                .foregroundStyle(Color.phTextPrimary)
                .lineLimit(2)

            Text(entry.timeAgoText)
                .font(.phMicro)
                .foregroundStyle(Color.phTextSecond)

            Button(action: onCookAgain) {
                Text("Cook again?")
                    .font(.phMicro)
                    .foregroundStyle(Color.phGreen)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.phGreenLight)
                    .clipShape(Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(8)
    }
}
