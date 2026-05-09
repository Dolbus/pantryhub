import SwiftUI
import ClerkKit

struct GlobalHeaderView: View {
    let selectedTab: MainTabView.Tab
    let greeting: String
    @Binding var searchText: String
    let onChatTap: () -> Void

    @Environment(Clerk.self) private var clerk

    private var userName: String {
        clerk.user?.firstName ?? ""
    }

    private var avatarUrl: String? {
        clerk.user?.imageUrl
    }

    private var chatPlaceholder: String {
        TabGreetings.placeholder(for: selectedTab)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            avatarRow
            greetingText
            if selectedTab == .myKitchen {
                searchBar
            } else {
                chatBar
            }
        }
        .padding(.horizontal, Theme.padding)
        .padding(.top, 8)
        .padding(.bottom, 14)
        .background(Color.phWarmCream)
    }

    // MARK: - Avatar Row

    private var avatarRow: some View {
        HStack {
            avatarView
            Spacer()
        }
    }

    private var avatarView: some View {
        Group {
            if let urlStr = avatarUrl, let url = URL(string: urlStr) {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFill()
                    default:
                        initialsCircle
                    }
                }
                .frame(width: 40, height: 40)
                .clipShape(Circle())
            } else {
                initialsCircle
            }
        }
    }

    private var initialsCircle: some View {
        ZStack {
            Circle()
                .fill(Color.phGreen)
                .frame(width: 40, height: 40)
            Text(initials)
                .font(.system(size: 16, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
        }
    }

    private var initials: String {
        let first = clerk.user?.firstName?.prefix(1) ?? ""
        let last = clerk.user?.lastName?.prefix(1) ?? ""
        let result = "\(first)\(last)"
        return result.isEmpty ? "P" : result.uppercased()
    }

    // MARK: - Greeting

    private var greetingText: some View {
        Text(greeting.isEmpty ? defaultGreeting : greeting)
            .font(.phTitle)
            .foregroundStyle(Color.phTextPrimary)
            .lineLimit(3)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var defaultGreeting: String {
        let name = userName.isEmpty ? "there" : userName
        switch selectedTab {
        case .pantry:  return "Hey \(name), check your pantry."
        case .recipes: return "What shall we cook, \(name)?"
        case .myKitchen: return "Your saved recipes, \(name)."
        }
    }

    // MARK: - Search Bar

    private var searchBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(Color.phTextHint)
            TextField("Search your kitchen...", text: $searchText)
                .font(.phBody)
                .foregroundStyle(Color.phTextPrimary)
            if !searchText.isEmpty {
                Button { searchText = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Color.phTextHint)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(Color.phCard)
        .cornerRadius(Theme.cornerRadius)
        .overlay(
            RoundedRectangle(cornerRadius: Theme.cornerRadius)
                .strokeBorder(Color.phBorder, lineWidth: 1)
        )
    }

    // MARK: - Chat Bar

    private var chatBar: some View {
        Button(action: onChatTap) {
            HStack(spacing: 10) {
                Image(systemName: "bubble.left.and.text.bubble.right")
                    .font(.system(size: 15))
                    .foregroundStyle(Color.phTextHint)
                Text(chatPlaceholder)
                    .font(.phBody)
                    .foregroundStyle(Color.phTextHint)
                    .lineLimit(1)
                Spacer()
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.phGreen)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 13)
            .background(Color.phCard)
            .cornerRadius(24)
            .overlay(
                RoundedRectangle(cornerRadius: 24)
                    .strokeBorder(Color.phBorder, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}

#Preview {
    GlobalHeaderView(
        selectedTab: .recipes,
        greeting: "Good evening, Sarah. Your salmon expires tomorrow.",
        searchText: .constant(""),
        onChatTap: {}
    )
    .environment(Clerk.shared)
}
