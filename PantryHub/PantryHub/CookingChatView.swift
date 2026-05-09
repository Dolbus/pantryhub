import SwiftUI
import ClerkKit

struct CookingChatView: View {
    let cookingSession: CookingSession
    let onChecklistActions: ([ChecklistAction]) -> Void

    @Environment(PantryStore.self) private var pantryStore
    @Environment(AuthService.self) private var authService
    @Environment(UserPreferencesStore.self) private var preferencesStore
    @Environment(\.dismiss) private var dismiss

    @State private var messages: [RecipeMessage] = []
    @State private var inputText = ""
    @State private var isTyping = false
    @State private var hasLoadedPersistedChat = false
    @FocusState private var inputFocused: Bool

    @State private var liveService = GeminiLiveService()
    @State private var showVoiceError: String? = nil
    // IDs for the in-progress voice bubbles. Reset to nil when a turn completes
    // so the next delta starts a fresh bubble instead of appending forever.
    @State private var currentAssistantVoiceMessageId: UUID? = nil
    @State private var currentUserVoiceMessageId: UUID? = nil

    var body: some View {
        NavigationStack {
            ZStack {
                Color.phBackground.ignoresSafeArea()
                VStack(spacing: 0) {
                    messageList
                    inputBar
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button { dismiss() } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 22))
                            .foregroundStyle(Color.phTextHint)
                    }
                }
                ToolbarItem(placement: .principal) {
                    VStack(spacing: 1) {
                        Text("Ask Chef")
                            .font(.phHeadline)
                            .foregroundStyle(Color.phTextPrimary)
                        Text("Cooking: \(cookingSession.recipe.name)")
                            .font(.phMicro)
                            .foregroundStyle(Color.phTextHint)
                    }
                }
            }
            .task {
                await loadPersistedChatIfNeeded()
            }
            .onDisappear {
                liveService.disconnect()
            }
        }
    }

    @MainActor
    private func loadPersistedChatIfNeeded() async {
        guard !hasLoadedPersistedChat else { return }
        hasLoadedPersistedChat = true

        if let userId = authService.currentUserId {
            ChefChatService.configure(userId: userId)
            if let restored = await ChefChatService.loadOpenSession(userId: userId, pantryItems: pantryStore.items),
               !restored.isEmpty {
                messages = restored
                return
            }
        }

        messages = [
            RecipeMessage(
                text: "I'm watching your checklist. Ask me anything while you cook — I can also check off steps or add new ones for you.",
                sender: .assistant
            )
        ]
    }

    // MARK: - Message List

    private var messageList: some View {
        ScrollViewReader { proxy in
            ScrollView(showsIndicators: false) {
                LazyVStack(spacing: 12) {
                    ForEach(messages) { msg in
                        messageBubble(msg)
                            .id(msg.id)
                    }
                    if isTyping {
                        typingIndicator.id("typing")
                    }
                }
                .padding(Theme.padding)
                .padding(.bottom, 8)
            }
            .onChange(of: messages.count) { _, _ in
                withAnimation { proxy.scrollTo(messages.last?.id, anchor: .bottom) }
            }
            .onChange(of: isTyping) { _, _ in
                withAnimation { proxy.scrollTo("typing", anchor: .bottom) }
            }
        }
    }

    private func messageBubble(_ msg: RecipeMessage) -> some View {
        HStack(alignment: .bottom, spacing: 8) {
            if msg.sender == .assistant {
                Text(cookingSession.recipe.emojiCover)
                    .font(.system(size: 22))
                    .frame(width: 32, height: 32)
            } else {
                Spacer()
            }

            Text(msg.text)
                .font(.phBody)
                .foregroundStyle(msg.sender == .user ? .white : Color.phTextPrimary)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(msg.sender == .user ? Color.phGreen : Color.phCard)
                .cornerRadius(18)
                .frame(maxWidth: UIScreen.main.bounds.width * 0.72, alignment: msg.sender == .user ? .trailing : .leading)

            if msg.sender == .user {
                Spacer()
            }
        }
        .frame(maxWidth: .infinity, alignment: msg.sender == .user ? .trailing : .leading)
    }

    private var typingIndicator: some View {
        HStack(spacing: 8) {
            Text(cookingSession.recipe.emojiCover)
                .font(.system(size: 22))
                .frame(width: 32, height: 32)
            HStack(spacing: 4) {
                ForEach(0..<3, id: \.self) { i in
                    Circle()
                        .fill(Color.phTextHint)
                        .frame(width: 7, height: 7)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(Color.phCard)
            .cornerRadius(18)
            Spacer()
        }
    }

    // MARK: - Input Bar

    private var inputBar: some View {
        VStack(spacing: 0) {
            Divider()

            // Voice status banner
            if case .listening = liveService.sessionState {
                voiceActiveBanner
            } else if case .speaking = liveService.sessionState {
                voiceSpeakingBanner
            } else if case .connecting = liveService.sessionState {
                voiceConnectingBanner
            }

            HStack(spacing: 10) {
                TextField("Ask about this recipe...", text: $inputText, axis: .vertical)
                    .font(.phBody)
                    .foregroundStyle(Color.phTextPrimary)
                    .lineLimit(1...4)
                    .focused($inputFocused)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(Color.phCard)
                    .cornerRadius(20)
                    .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(Color.phBorder, lineWidth: 1))

                // Voice toggle button
                Button { toggleVoice() } label: {
                    Image(systemName: voiceIcon)
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(voiceIconColor)
                        .frame(width: 36, height: 36)
                }

                Button { sendMessage() } label: {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.system(size: 32))
                        .foregroundStyle(inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? Color.phTextHint : Color.phGreen)
                }
                .disabled(inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isTyping)
            }
            .padding(.horizontal, Theme.padding)
            .padding(.vertical, 10)
            .background(Color.phBackground)
        }
        .alert("Voice Error", isPresented: .constant(showVoiceError != nil)) {
            Button("OK") { showVoiceError = nil }
        } message: {
            if let err = showVoiceError { Text(err) }
        }
        .onChange(of: liveService.sessionState) { _, newState in
            if case .error(let message) = newState {
                showVoiceError = message
            }
        }
    }

    private var voiceIcon: String {
        switch liveService.sessionState {
        case .listening: return "mic.fill"
        case .speaking:  return "speaker.wave.2.fill"
        case .connecting: return "mic.slash.fill"
        default:         return "mic"
        }
    }

    private var voiceIconColor: Color {
        switch liveService.sessionState {
        case .listening: return .red
        case .speaking:  return Color.phGreen
        case .connecting: return Color.phTextHint
        default:         return Color.phTextHint
        }
    }

    private var voiceActiveBanner: some View {
        HStack(spacing: 8) {
            Circle().fill(Color.red).frame(width: 8, height: 8)
                .opacity(1).animation(.easeInOut(duration: 0.6).repeatForever(), value: true)
            Text("Listening… tap mic to stop")
                .font(.phCaptionMed).foregroundStyle(Color.phTextPrimary)
            Spacer()
            Button("Stop") { liveService.stopListening() }
                .font(.phCaptionMed).foregroundStyle(.red)
        }
        .padding(.horizontal, Theme.padding)
        .padding(.vertical, 8)
        .background(Color.phOrangeLight)
    }

    private var voiceSpeakingBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "speaker.wave.2.fill")
                .foregroundStyle(Color.phGreen).font(.system(size: 13))
            Text("Chef is speaking…")
                .font(.phCaptionMed).foregroundStyle(Color.phTextPrimary)
            Spacer()
        }
        .padding(.horizontal, Theme.padding)
        .padding(.vertical, 8)
        .background(Color.phGreenLight)
    }

    private var voiceConnectingBanner: some View {
        HStack(spacing: 8) {
            ProgressView().scaleEffect(0.8)
            Text("Connecting voice…")
                .font(.phCaptionMed).foregroundStyle(Color.phTextSecond)
            Spacer()
        }
        .padding(.horizontal, Theme.padding)
        .padding(.vertical, 8)
        .background(Color.phCard)
    }

    // MARK: - Voice Toggle

    private func toggleVoice() {
        switch liveService.sessionState {
        case .idle, .error:
            startVoiceSession()
        case .ready:
            liveService.startListening()
        case .listening:
            liveService.stopListening()
        case .speaking:
            break
        case .connecting:
            break
        }
    }

    private func startVoiceSession() {
        Task {
            let pantryList = pantryStore.items.isEmpty
                ? "Pantry is empty."
                : pantryStore.items.map { item in
                    let fullness = item.primaryUnit.fullness
                    let level = fullness < 0.2 ? " (almost gone)" : fullness < 0.5 ? " (half left)" : ""
                    return "\(item.name)\(level)"
                }.joined(separator: ", ")

            let instruction = """
            You are a cooking assistant helping the user cook \(cookingSession.recipe.name).
            \(cookingSession.contextSummary)
            User's pantry: \(pantryList)
            Be brief and helpful.
            """

            liveService.onAssistantDelta = { delta in
                appendVoiceDelta(delta, sender: .assistant)
            }
            liveService.onUserDelta = { delta in
                appendVoiceDelta(delta, sender: .user)
            }
            liveService.onTurnComplete = {
                currentAssistantVoiceMessageId = nil
                currentUserVoiceMessageId = nil
            }

            await liveService.connect(systemInstruction: instruction)
        }
    }

    private func appendVoiceDelta(_ delta: String, sender: MessageSender) {
        let currentId = sender == .assistant ? currentAssistantVoiceMessageId : currentUserVoiceMessageId
        if let id = currentId, let idx = messages.firstIndex(where: { $0.id == id }) {
            messages[idx].text += delta
        } else {
            let msg = RecipeMessage(text: delta, sender: sender)
            messages.append(msg)
            if sender == .assistant {
                currentAssistantVoiceMessageId = msg.id
            } else {
                currentUserVoiceMessageId = msg.id
            }
        }
    }

    // MARK: - Send

    private func sendMessage() {
        let text = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }

        inputText = ""
        inputFocused = false
        messages.append(RecipeMessage(text: text, sender: .user))
        isTyping = true

        Task {
            do {
                let response = try await ChefChatService.send(
                    text: text,
                    pantryItems: pantryStore.items,
                    allergens: preferencesStore.preferences.allergens,
                    dietaryPreferences: preferencesStore.preferences.dietaryPreferences,
                    cookingSession: cookingSession
                )
                await MainActor.run {
                    isTyping = false
                    messages.append(response)
                    if let actions = response.checklistActions, !actions.isEmpty {
                        onChecklistActions(actions)
                    }
                }
            } catch {
                await MainActor.run {
                    isTyping = false
                    messages.append(RecipeMessage(
                        text: "Sorry, I couldn't respond right now. Try again.",
                        sender: .assistant
                    ))
                }
            }
        }
    }
}
