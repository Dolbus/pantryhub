import SwiftUI
import ClerkKit

struct MainTabView: View {
    @Environment(AuthService.self) private var authService
    @Environment(Clerk.self) private var clerk
    @State private var pantryStore: PantryStore?
    @State private var savedRecipeStore = SavedRecipeStore()
    @State private var recipeFeedStore = RecipeFeedStore()
    @State private var userPreferencesStore = UserPreferencesStore()
    @State private var myKitchenStore = MyKitchenStore()
    @State private var selectedTab: Tab = .pantry
    @State private var showSettings = false
    @State private var showChat = false
    @State private var greetings = TabGreetings()

    enum Tab: Int {
        case pantry, recipes, myKitchen
    }

    @State private var myKitchenSearchText = ""

    private var myKitchenGreeting: String {
        let count = myKitchenStore.monthCookCount
        if count == 0 {
            return "Your kitchen is ready. Cook a recipe and it'll show up here."
        }
        return "You've cooked \(count) recipe\(count == 1 ? "" : "s") this month. Nice work!"
    }

    var body: some View {
        Group {
            if let store = pantryStore {
                NavigationStack {
                    VStack(spacing: 0) {
                        GlobalHeaderView(
                            selectedTab: selectedTab,
                            greeting: selectedTab == .myKitchen ? myKitchenGreeting : greetings.greeting(for: selectedTab),
                            searchText: $myKitchenSearchText,
                            onChatTap: { showChat = true }
                        )

                        Group {
                            switch selectedTab {
                            case .pantry:
                                HomeView(showSettings: $showSettings)
                            case .recipes:
                                RecipeView()
                            case .myKitchen:
                                MyKitchenView(searchText: $myKitchenSearchText)
                            }
                        }
                        .frame(maxHeight: .infinity)
                    }
                    .background(Color.phWarmCream)
                }
                .environment(store)
                .environment(savedRecipeStore)
                .environment(recipeFeedStore)
                .environment(userPreferencesStore)
                .environment(myKitchenStore)
                .fullScreenCover(isPresented: $showChat) {
                    RecipeChatView()
                        .environment(store)
                        .environment(savedRecipeStore)
                        .environment(recipeFeedStore)
                        .environment(authService)
                        .environment(userPreferencesStore)
                }
            } else {
                ProgressView("Loading pantry…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.phWarmCream)
            }
        }
        .task {
            await setupPantryStore()
            await loadPreferences()
            await loadGreetings()
        }
        .onChange(of: selectedTab) { _, newTab in
            Task { await loadGreetings() }
            if newTab == .myKitchen, let userId = authService.currentUserId {
                Task { await myKitchenStore.load(userId: userId) }
            }
        }
        .onChange(of: authService.isSignedIn) { _, signedIn in
            if !signedIn {
                pantryStore = nil
                savedRecipeStore = SavedRecipeStore()
                recipeFeedStore = RecipeFeedStore()
                myKitchenStore = MyKitchenStore()
                userPreferencesStore = UserPreferencesStore()
                greetings = TabGreetings()
                selectedTab = .pantry
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if pantryStore != nil {
                customTabBar
            }
        }
        .overlay {
            settingsSidebarOverlay
        }
    }

    // MARK: - Setup

    private func setupPantryStore() async {
        guard let userId = authService.currentUserId else { return }
        let persistence: any PantryPersistenceProtocol
        if let supabase = SupabasePersistenceService(userId: userId) {
            persistence = supabase
        } else {
            persistence = LocalPersistenceService()
        }
        let store = PantryStore(persistence: persistence)
        pantryStore = store
        await store.load()
        await savedRecipeStore.load(userId: userId)
        await myKitchenStore.load(userId: userId)
    }

    private func loadPreferences() async {
        guard let userId = authService.currentUserId else { return }
        await userPreferencesStore.load(userId: userId)
    }

    private func loadGreetings() async {
        let userName = clerk.user?.firstName ?? ""
        let items = pantryStore?.items ?? []
        let savedCount = savedRecipeStore.recipes.count
        let lastSaved = savedRecipeStore.recipes.last?.name

        greetings = await GreetingService.generateGreetings(
            userName: userName,
            pantryItems: items,
            savedRecipeCount: savedCount,
            lastSavedRecipeName: lastSaved
        )
    }

    // MARK: - Settings Sidebar

    private var settingsSidebarOverlay: some View {
        ZStack(alignment: .leading) {
            if showSettings {
                Color.black.opacity(0.45)
                    .ignoresSafeArea()
                    .transition(.opacity)
                    .onTapGesture {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                            showSettings = false
                        }
                    }
            }
            if showSettings {
                SettingsView(
                    isPresented: $showSettings,
                    onNavigateToSaved: {
                        selectedTab = .myKitchen
                    },
                    pantryItemCount: pantryStore?.items.count ?? 0,
                    savedRecipeCount: savedRecipeStore.recipes.count,
                    mealsCooked: myKitchenStore.totalCookCount
                )
                .environment(userPreferencesStore)
                .frame(width: UIScreen.main.bounds.width * 0.82)
                .ignoresSafeArea(edges: .vertical)
                .transition(.move(edge: .leading))
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: showSettings)
    }

    // MARK: - Custom Tab Bar
    private var customTabBar: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 0) {
                tabItem(icon: "house.fill",    label: "Pantry",  tab: .pantry)
                tabItem(icon: "fork.knife",    label: "Recipes", tab: .recipes)
                tabItem(icon: "fork.knife.circle", label: "My Kitchen", tab: .myKitchen)
            }
            .padding(.horizontal, 8)
            .padding(.top, 10)
            .padding(.bottom, 6)
        }
        .background(
            Color.phCard
                .shadow(color: Color.black.opacity(0.08), radius: 12, x: 0, y: -4)
                .ignoresSafeArea(edges: .bottom)
        )
    }

    @ViewBuilder
    private func tabItem(icon: String, label: String, tab: Tab) -> some View {
        let isActive = selectedTab == tab
        Button {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                selectedTab = tab
            }
        } label: {
            VStack(spacing: 4) {
                ZStack {
                    if isActive {
                        RoundedRectangle(cornerRadius: 12)
                            .fill(Color.phGreenLight)
                            .frame(width: 52, height: 32)
                            .transition(.scale.combined(with: .opacity))
                    }
                    Image(systemName: icon)
                        .font(.system(size: 20, weight: isActive ? .semibold : .regular))
                        .foregroundStyle(isActive ? Color.phGreen : Color.phTextHint)
                }
                .animation(.spring(response: 0.3, dampingFraction: 0.7), value: isActive)
                Text(label)
                    .font(.phMicro)
                    .foregroundStyle(isActive ? Color.phGreen : Color.phTextHint)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
    }
}

#Preview {
    MainTabView()
        .environment(AuthService())
        .environment(Clerk.shared)
}
