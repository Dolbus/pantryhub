import SwiftUI
import ClerkKit
import Supabase

struct SettingsView: View {
    @Binding var isPresented: Bool
    let onNavigateToSaved: () -> Void
    var pantryItemCount: Int = 0
    var savedRecipeCount: Int = 0
    var mealsCooked: Int = 0

    @Environment(AuthService.self) private var authService
    @Environment(Clerk.self) private var clerk

    @AppStorage("appColorScheme") private var colorSchemePreference: Int = 0

    @State private var firstName: String = ""
    @State private var lastName: String = ""
    @State private var isSavingName = false
    @State private var nameSaved = false
    @State private var showDeleteConfirmation = false
    @State private var isDeleting = false
    @State private var deleteErrorMessage: String? = nil
    @State private var showFeedback = false
    @State private var showEditProfile = false
    @State private var showAppearancePicker = false
    @State private var showDietaryPreferences = false

    private var displayName: String {
        let first = clerk.user?.firstName ?? ""
        let last = clerk.user?.lastName ?? ""
        let full = [first, last].filter { !$0.isEmpty }.joined(separator: " ")
        return full.isEmpty ? "PantryHub User" : full
    }

    private var userInitials: String {
        let first = clerk.user?.firstName?.prefix(1) ?? ""
        let last = clerk.user?.lastName?.prefix(1) ?? ""
        let initials = "\(first)\(last)"
        return initials.isEmpty ? "P" : initials.uppercased()
    }

    private var userEmail: String {
        clerk.user?.primaryEmailAddress?.emailAddress ?? ""
    }

    private var appVersion: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "v\(version) (\(build))"
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 0) {
                closeButton
                profileHeader
                statTiles
                divider

                sectionLabel("Content")
                savedMealsRow
                dietaryPreferencesRow
                appearanceRow
                if showAppearancePicker {
                    appearancePicker
                }
                divider

                sectionLabel("Support")
                settingsRow(icon: "envelope", label: "Give Feedback") {
                    showFeedback = true
                }
                settingsRow(icon: "questionmark.circle", label: "Contact Support") {
                    if let url = URL(string: "mailto:support@pantryhub.app") {
                        UIApplication.shared.open(url)
                    }
                }
                settingsRow(icon: "lock.shield", label: "Privacy Policy") {
                    if let url = URL(string: "https://pantryhub.app/privacy") {
                        UIApplication.shared.open(url)
                    }
                }
                settingsRow(icon: "doc.text", label: "Terms of Service") {
                    if let url = URL(string: "https://pantryhub.app/terms") {
                        UIApplication.shared.open(url)
                    }
                }
                divider

                sectionLabel("Account")
                destructiveRow(icon: "rectangle.portrait.and.arrow.right", label: "Sign Out") {
                    Task { await authService.signOut() }
                }
                destructiveRow(icon: "trash", label: "Delete Account") {
                    showDeleteConfirmation = true
                }

                appFooter
            }
            .padding(.bottom, 40)
        }
        .background(Color.phCard)
        .onAppear {
            firstName = clerk.user?.firstName ?? ""
            lastName = clerk.user?.lastName ?? ""
        }
        .sheet(isPresented: $showFeedback) {
            FeedbackFormView()
        }
        .sheet(isPresented: $showEditProfile) {
            editProfileSheet
        }
        .alert("Delete Account", isPresented: $showDeleteConfirmation) {
            Button("Delete", role: .destructive) {
                Task { await deleteAccount() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This will permanently delete your account and all pantry data. This action cannot be undone.")
        }
        .alert("Could Not Delete Account",
               isPresented: Binding(get: { deleteErrorMessage != nil },
                                    set: { if !$0 { deleteErrorMessage = nil } })) {
            Button("OK", role: .cancel) { deleteErrorMessage = nil }
        } message: {
            Text(deleteErrorMessage ?? "")
        }
        .overlay {
            if isDeleting {
                ZStack {
                    Color.black.opacity(0.35).ignoresSafeArea()
                    VStack(spacing: 12) {
                        ProgressView().controlSize(.large).tint(.white)
                        Text("Deleting your account…")
                            .font(.phBody)
                            .foregroundStyle(.white)
                    }
                    .padding(24)
                    .background(Color.black.opacity(0.6))
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                }
            }
        }
    }

    // MARK: - Close Button

    private var closeButton: some View {
        HStack {
            Spacer()
            Button {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                    isPresented = false
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Color.phTextSecond)
                    .frame(width: 32, height: 32)
                    .background(Color.phBackground)
                    .clipShape(Circle())
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 16)
        .padding(.bottom, 4)
    }

    // MARK: - Profile Header

    private var profileHeader: some View {
        Button {
            showEditProfile = true
        } label: {
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(displayName)
                        .font(.phLargeTitle)
                        .foregroundStyle(Color.phTextPrimary)
                        .lineLimit(1)
                    if !userEmail.isEmpty {
                        Text(userEmail)
                            .font(.phCaption)
                            .foregroundStyle(Color.phTextSecond)
                            .lineLimit(1)
                    }
                }
                Spacer()
                ZStack {
                    Circle()
                        .fill(Color.phGreen)
                        .frame(width: 56, height: 56)
                    Text(userInitials)
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Stat Tiles

    private var statTiles: some View {
        HStack(spacing: 12) {
            statTile(icon: "refrigerator", count: pantryItemCount, label: "Pantry Items", color: Color.phGreen)
            statTile(icon: "bookmark.fill", count: savedRecipeCount, label: "Saved Recipes", color: Color.phOrange)
            statTile(icon: "fork.knife", count: mealsCooked, label: "Meals Cooked", color: Color.phBlue)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
    }

    private func statTile(icon: String, count: Int, label: String, color: Color) -> some View {
        VStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 20))
                .foregroundStyle(color)
            Text("\(count)")
                .font(.phTitle2)
                .foregroundStyle(Color.phTextPrimary)
            Text(label)
                .font(.phMicro)
                .foregroundStyle(Color.phTextSecond)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .background(Color.phBackground)
        .clipShape(RoundedRectangle(cornerRadius: Theme.cardCornerRadius))
    }

    // MARK: - Navigation Rows

    private var savedMealsRow: some View {
        Button {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                isPresented = false
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                onNavigateToSaved()
            }
        } label: {
            settingsRowContent(icon: "bookmark.fill", label: "Saved Meals")
        }
        .buttonStyle(.plain)
    }

    @Environment(UserPreferencesStore.self) private var userPreferencesStore

    private var dietaryPreferencesRow: some View {
        Button {
            showDietaryPreferences = true
        } label: {
            settingsRowContent(icon: "leaf.circle", label: "Dietary & Allergens")
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $showDietaryPreferences) {
            NavigationStack {
                UserPreferencesView()
                    .toolbar {
                        ToolbarItem(placement: .navigationBarTrailing) {
                            Button("Done") { showDietaryPreferences = false }
                                .font(.phBodyMed)
                                .foregroundStyle(Color.phGreen)
                        }
                    }
            }
            .environment(userPreferencesStore)
            .environment(authService)
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        }
    }

    private var appearanceRow: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.25)) {
                showAppearancePicker.toggle()
            }
        } label: {
            HStack(spacing: 14) {
                Image(systemName: "paintbrush")
                    .font(.system(size: 18))
                    .foregroundStyle(Color.phTextSecond)
                    .frame(width: 28, alignment: .center)
                Text("Appearance")
                    .font(.phBody)
                    .foregroundStyle(Color.phTextPrimary)
                Spacer()
                Text(appearanceLabel)
                    .font(.phCaption)
                    .foregroundStyle(Color.phTextHint)
                Image(systemName: showAppearancePicker ? "chevron.down" : "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.phTextHint)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
        }
        .buttonStyle(.plain)
    }

    private var appearanceLabel: String {
        switch colorSchemePreference {
        case 1: return "Light"
        case 2: return "Dark"
        default: return "System"
        }
    }

    private var appearancePicker: some View {
        Picker("Theme", selection: $colorSchemePreference) {
            Text("System").tag(0)
            Text("Light").tag(1)
            Text("Dark").tag(2)
        }
        .pickerStyle(.segmented)
        .padding(.horizontal, 62)
        .padding(.bottom, 12)
        .transition(.opacity.combined(with: .move(edge: .top)))
    }

    // MARK: - Row Builders

    private func settingsRow(icon: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            settingsRowContent(icon: icon, label: label)
        }
        .buttonStyle(.plain)
    }

    private func settingsRowContent(icon: String, label: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 18))
                .foregroundStyle(Color.phTextSecond)
                .frame(width: 28, alignment: .center)
            Text(label)
                .font(.phBody)
                .foregroundStyle(Color.phTextPrimary)
            Spacer()
            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.phTextHint)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    private func destructiveRow(icon: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.system(size: 18))
                    .foregroundStyle(Color.phRed)
                    .frame(width: 28, alignment: .center)
                Text(label)
                    .font(.phBody)
                    .foregroundStyle(Color.phRed)
                Spacer()
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Helpers

    private func sectionLabel(_ title: String) -> some View {
        HStack {
            Text(title.uppercased())
                .font(.phMicro)
                .foregroundStyle(Color.phTextHint)
                .tracking(0.8)
            Spacer()
        }
        .padding(.horizontal, 20)
        .padding(.top, 20)
        .padding(.bottom, 6)
    }

    private var divider: some View {
        Rectangle()
            .fill(Color.phBorder)
            .frame(height: 1)
            .padding(.horizontal, 20)
    }

    // MARK: - Edit Profile Sheet

    private var editProfileSheet: some View {
        NavigationStack {
            VStack(spacing: 24) {
                ZStack {
                    Circle()
                        .fill(Color.phGreen)
                        .frame(width: 80, height: 80)
                    Text(userInitials)
                        .font(.system(size: 32, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                }
                .padding(.top, 20)

                VStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("First Name")
                            .font(.phCaptionMed)
                            .foregroundStyle(Color.phTextSecond)
                        TextField("First name", text: $firstName)
                            .font(.phBody)
                            .padding(12)
                            .background(Color.phBackground)
                            .clipShape(RoundedRectangle(cornerRadius: Theme.smallCorner))
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Last Name")
                            .font(.phCaptionMed)
                            .foregroundStyle(Color.phTextSecond)
                        TextField("Last name", text: $lastName)
                            .font(.phBody)
                            .padding(12)
                            .background(Color.phBackground)
                            .clipShape(RoundedRectangle(cornerRadius: Theme.smallCorner))
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Email")
                            .font(.phCaptionMed)
                            .foregroundStyle(Color.phTextSecond)
                        Text(userEmail)
                            .font(.phBody)
                            .foregroundStyle(Color.phTextHint)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                            .background(Color.phBackground)
                            .clipShape(RoundedRectangle(cornerRadius: Theme.smallCorner))
                    }
                    Text("Email is managed through your account provider.")
                        .font(.phCaption)
                        .foregroundStyle(Color.phTextHint)
                }
                .padding(.horizontal, 20)

                if isSavingName {
                    ProgressView()
                        .scaleEffect(0.9)
                } else if nameSaved {
                    HStack(spacing: 6) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(Color.phGreen)
                        Text("Saved")
                            .foregroundStyle(Color.phGreen)
                    }
                    .font(.phCaption)
                }

                Spacer()

                Button {
                    Task { await saveName() }
                } label: {
                    Text("Save Changes")
                        .font(.phBodyMed)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(Color.phGreen)
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius))
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 20)
                .disabled(isSavingName)
            }
            .background(Color.phCard)
            .navigationTitle("Edit Profile")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Cancel") {
                        showEditProfile = false
                    }
                    .foregroundStyle(Color.phTextSecond)
                }
            }
        }
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
    }

    // MARK: - App Footer

    private var appFooter: some View {
        VStack(spacing: 4) {
            Text("PantryHub \(appVersion)")
                .font(.phCaption)
                .foregroundStyle(Color.phTextHint)
            Text("Made with love for home cooks")
                .font(.phMicro)
                .foregroundStyle(Color.phTextHint.opacity(0.7))
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 32)
        .padding(.bottom, 16)
    }

    // MARK: - Actions

    private func saveName() async {
        guard !firstName.isEmpty || !lastName.isEmpty else { return }
        isSavingName = true
        nameSaved = false
        do {
            try await Clerk.shared.user?.update(
                .init(firstName: firstName, lastName: lastName)
            )
            await MainActor.run {
                isSavingName = false
                nameSaved = true
            }
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            await MainActor.run {
                nameSaved = false
                showEditProfile = false
            }
        } catch {
            await MainActor.run { isSavingName = false }
        }
    }

    private func deleteAccount() async {
        guard let userId = authService.currentUserId else {
            await MainActor.run { deleteErrorMessage = "Not signed in." }
            return
        }
        guard let client = SupabaseService.client else {
            await MainActor.run { deleteErrorMessage = "Server unavailable. Try again later." }
            return
        }

        await MainActor.run { isDeleting = true }
        defer { Task { @MainActor in isDeleting = false } }

        // 1. Wipe Supabase data via the security-definer RPC. Must succeed
        // BEFORE we destroy the Clerk identity — once Clerk is gone we lose
        // the JWT needed to authorize the RPC.
        do {
            try await client
                .rpc("delete_user_data", params: ["p_user_id": userId])
                .execute()
        } catch {
            await MainActor.run {
                deleteErrorMessage = "Could not delete your data: \(error.localizedDescription)"
            }
            return
        }

        // 2. Destroy the Clerk auth identity.
        do {
            try await Clerk.shared.user?.delete()
        } catch {
            await MainActor.run {
                deleteErrorMessage = "Your data was deleted, but ending the session failed: \(error.localizedDescription). Sign out manually."
            }
            return
        }

        // 3. Dismiss settings — ContentView will swap to AuthView when
        // Clerk's user becomes nil.
        await MainActor.run { isPresented = false }
    }
}

#Preview {
    SettingsView(
        isPresented: .constant(true),
        onNavigateToSaved: {},
        pantryItemCount: 14,
        savedRecipeCount: 3,
        mealsCooked: 7
    )
    .environment(AuthService())
    .environment(Clerk.shared)
    .environment(UserPreferencesStore())
}
