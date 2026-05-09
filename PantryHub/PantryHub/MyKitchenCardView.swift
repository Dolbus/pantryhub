import SwiftUI

enum MyKitchenCardBadgeType {
    case lastCooked(date: Date)
    case rating(stars: Int)
    case tags([String])
    case none
}

struct MyKitchenCardView: View {
    let title: String
    let emojiCover: String
    let cookTime: String
    let imageUrl: String?
    let badgeType: MyKitchenCardBadgeType
    var onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 0) {
                ZStack {
                    if let url = imageUrl, let parsed = URL(string: url) {
                        CachedRecipeImage(url: parsed, emoji: emojiCover)
                            .frame(height: 110)
                            .clipped()
                    } else {
                        RoundedRectangle(cornerRadius: Theme.cardCornerRadius)
                            .fill(
                                LinearGradient(
                                    colors: [Color.phGreen.opacity(0.7), Color.phGreenMid.opacity(0.4)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .frame(height: 110)

                        Text(emojiCover)
                            .font(.system(size: 50))
                    }
                }
                .frame(height: 110)
                .clipShape(RoundedRectangle(cornerRadius: Theme.cardCornerRadius))

                VStack(alignment: .leading, spacing: 6) {
                    Text(title)
                        .font(.phCaptionMed)
                        .foregroundStyle(Color.phTextPrimary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .frame(height: 36, alignment: .top)

                    Label(cookTime, systemImage: "clock")
                        .font(.phMicro)
                        .foregroundStyle(Color.phTextSecond)

                    badgeView
                }
                .padding(10)
            }
            .frame(width: 160)
            .phCard()
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var badgeView: some View {
        switch badgeType {
        case .lastCooked(let date):
            Text("Cooked \(timeAgo(from: date))")
                .font(.phMicro)
                .foregroundStyle(Color.phTextSecond)
                .padding(.top, 4)

        case .rating(let stars):
            HStack(spacing: 2) {
                ForEach(0..<5) { i in
                    Image(systemName: i < stars ? "star.fill" : "star")
                        .font(.system(size: 10))
                        .foregroundStyle(i < stars ? Color.yellow : Color.phBorder)
                }
            }
            .padding(.top, 4)

        case .tags(let tags):
            if let first = tags.first {
                Text(first)
                    .font(.phMicro)
                    .foregroundStyle(Color.phGreen)
                    .lineLimit(1)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.phGreenLight)
                    .cornerRadius(4)
                    .padding(.top, 4)
            }

        case .none:
            EmptyView()
        }
    }

    private func timeAgo(from date: Date) -> String {
        let days = Calendar.current.dateComponents([.day], from: date, to: .now).day ?? 0
        if days == 0 { return "today" }
        if days == 1 { return "yesterday" }
        return "\(days) days ago"
    }
}
