import SwiftUI
import UIKit
import PhotosUI
import UniformTypeIdentifiers

private enum ChatAttachmentSource: String, Identifiable {
    case camera, gallery, files
    var id: String { rawValue }
}

struct RecipeChatView: View {
    @Environment(PantryStore.self) var pantryStore
    @Environment(RecipeFeedStore.self) var feedStore
    @Environment(SavedRecipeStore.self) var savedRecipeStore
    @Environment(AuthService.self) var authService
    @Environment(UserPreferencesStore.self) var preferencesStore
    @Environment(\.dismiss) private var dismiss

    @State private var messages: [RecipeMessage] = []
    @State private var inputText = ""
    @State private var isTyping = false
    @State private var isRecording = false
    @State private var activeAttachmentSource: ChatAttachmentSource? = nil
    @State private var pendingAttachedImages: [UIImage]? = nil
    @State private var cameraCaptureBuffer: [UIImage] = []
    @State private var showAttachmentOptions = false
    @State private var showFilePicker = false
    @State private var voiceTask: Task<Void, Never>?
    @State private var sendTask: Task<Void, Never>?
    @State private var voiceError: String? = nil
    @State private var showVoiceError = false
    @State private var showResetConfirmation = false
    @FocusState private var inputFocused: Bool
    @State private var scrollProxy: ScrollViewProxy? = nil
    @State private var selectedRecipe: SuggestedRecipe? = nil
    @State private var chipTapCount = 0
    @State private var pendingDeductionMessageIds: Set<UUID> = []
    @State private var addedRecipeIds: Set<UUID> = []
    @State private var showEmptyState = true

    var body: some View {
        NavigationStack {
            ZStack {
                Color.phBackground.ignoresSafeArea()
                
                if showEmptyState && messages.isEmpty && !isTyping && inputText.isEmpty {
                    VStack {
                        Spacer()
                        Text("Describe a craving or upload a photo and I'll find the perfect recipe for you")
                            .font(.phBody)
                            .foregroundStyle(Color.phTextSecond)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 32)
                        Spacer()
                    }
                    .padding(.bottom, 100) // Offset to be above the input bar
                }

                VStack(spacing: 0) {
                    messageList
                    
                    if showEmptyState && messages.isEmpty && !isTyping && inputText.isEmpty {
                        suggestionChips
                    }
                    
                    inputBar
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button { dismiss() } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(Color.phTextPrimary)
                    }
                }
                ToolbarItem(placement: .principal) {
                    Text("Ask My Chef")
                        .font(.phTitle2)
                        .foregroundStyle(Color.phTextPrimary)
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { showResetConfirmation = true } label: {
                        Image(systemName: "arrow.counterclockwise")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(Color.phTextHint)
                            .frame(width: 32, height: 32)
                            .background(Color.phCard)
                            .clipShape(Circle())
                            .overlay(Circle().strokeBorder(Color.phBorder, lineWidth: 1))
                    }
                }
            }
            .confirmationDialog(
                "Start a new conversation?",
                isPresented: $showResetConfirmation,
                titleVisibility: .visible
            ) {
                Button("New Conversation", role: .destructive) {
                    resetConversation()
                }
                Button("Cancel", role: .cancel) {}
            }
            .navigationDestination(item: $selectedRecipe) { recipe in
                RecipeDetailView(recipe: recipe)
            }
            .sheet(isPresented: $showAttachmentOptions) {
                RecipeAddOptionsSheet(
                    isPresented: $showAttachmentOptions,
                    onCamera: { activeAttachmentSource = .camera },
                    onGallery: { activeAttachmentSource = .gallery },
                    onFiles: { showFilePicker = true }
                )
                .presentationDetents([.height(400)])
                .presentationDragIndicator(.visible)
            }
            .sheet(item: $activeAttachmentSource) { source in
                Group {
                    switch source {
                    case .camera:
                        CameraPicker(image: $cameraCaptureBuffer)
                    case .gallery:
                        RecipeAttachmentPicker(
                            onImagesSelected: { images in
                                pendingAttachedImages = images
                                activeAttachmentSource = nil
                            },
                            onCancel: { activeAttachmentSource = nil }
                        )
                    case .files:
                        EmptyView()
                    }
                }
                .onDisappear {
                    if case .camera = source, !cameraCaptureBuffer.isEmpty {
                        pendingAttachedImages = cameraCaptureBuffer
                        cameraCaptureBuffer = []
                    }
                    activeAttachmentSource = nil
                }
            }
            .sheet(isPresented: $showFilePicker) {
                RecipeFilePicker { images in pendingAttachedImages = images }
            }
            .alert("Voice Input", isPresented: $showVoiceError) {
                Button("OK") { voiceError = nil; showVoiceError = false }
            } message: {
                if let err = voiceError { Text(err) }
            }
            .task {
                guard let userId = authService.currentUserId else { return }
                ChefChatService.configure(userId: userId)
                if let restored = await ChefChatService.loadOpenSession(userId: userId, pantryItems: pantryStore.items) {
                    messages = restored
                    showEmptyState = false
                }
            }
            .onDisappear {
                voiceTask?.cancel()
                voiceTask = nil
                sendTask?.cancel()
                sendTask = nil
            }
        }
    }

    private func resetConversation() {
        ChefChatService.reset()
        if let userId = authService.currentUserId {
            ChefChatService.configure(userId: userId)
        }
        withAnimation(.easeInOut(duration: 0.3)) {
            messages = []
            showEmptyState = true
        }
        inputText = ""
        pendingAttachedImages = nil
        pendingDeductionMessageIds = []
        addedRecipeIds = []
    }

    // MARK: - Message List

    private var messageList: some View {
        ScrollViewReader { proxy in
            ScrollView(showsIndicators: false) {
                LazyVStack(spacing: 12) {
                    ForEach(messages) { message in
                        messageBubble(message)
                            .id(message.id)
                    }
                    if isTyping {
                        typingIndicator
                    }
                    Color.clear.frame(height: 1).id("bottom")
                }
                .padding(.horizontal, Theme.padding)
                .padding(.vertical, 16)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onAppear { scrollProxy = proxy }
            .onChange(of: messages.count) { _, _ in
                withAnimation { proxy.scrollTo("bottom", anchor: .bottom) }
            }
            .onChange(of: isTyping) { _, val in
                if val { withAnimation { proxy.scrollTo("bottom", anchor: .bottom) } }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Suggestion Chips

    private var suggestionChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(RecipeMessage.suggestionChips, id: \.self) { chip in
                    Button {
                        chipTapCount += 1
                        dismissEmptyStateAndSend(chip)
                    } label: {
                        Text(chip)
                            .font(.phCaptionMed)
                            .foregroundStyle(Color.phTextPrimary)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                            .background(Color.phCard)
                            .clipShape(Capsule())
                            .overlay(Capsule().strokeBorder(Color.phBorder, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .contentShape(Rectangle())
                    .sensoryFeedback(.impact(weight: .light), trigger: chipTapCount)
                }
            }
            .padding(.horizontal, Theme.padding)
            .padding(.vertical, 12)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .transition(.opacity)
    }

    // MARK: - Message Bubbles

    @ViewBuilder
    private func messageBubble(_ message: RecipeMessage) -> some View {
        HStack(alignment: .bottom, spacing: 8) {
            if message.sender == .assistant {
                ZStack {
                    Circle().fill(Color.phGreenLight).frame(width: 32, height: 32)
                    Image(systemName: "frying.pan.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(Color.phGreen)
                }
                VStack(alignment: .leading, spacing: 4) {
                    assistantBubbleContent(message)
                    Text(message.timestamp, style: .time)
                        .font(.phMicro)
                        .foregroundStyle(Color.phTextHint)
                        .padding(.leading, 4)
                }
                Spacer(minLength: 48)
            } else {
                Spacer(minLength: 48)
                VStack(alignment: .trailing, spacing: 4) {
                    Text(message.text)
                        .font(.phBody)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(Color.phGreen)
                        .clipShape(RoundedCornersShape(radius: 18, corners: [UIRectCorner.topLeft, .topRight, .bottomLeft]))
                    Text(message.timestamp, style: .time)
                        .font(.phMicro)
                        .foregroundStyle(Color.phTextHint)
                        .padding(.trailing, 4)
                }
            }
        }
    }

    @ViewBuilder
    private func assistantBubbleContent(_ message: RecipeMessage) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(message.text)
                .font(.phBody)
                .foregroundStyle(Color.phTextPrimary)
                .fixedSize(horizontal: false, vertical: true)

            if let recipes = message.suggestedRecipes, !recipes.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(recipes) { recipe in
                        recipeSuggestionCard(recipe: recipe)
                    }
                }
            } else if let recipe = message.suggestedRecipe {
                recipeSuggestionCard(recipe: recipe)
            }

            if let options = message.greetingOptions {
                greetingOptionsView(options: options)
            }

            if let items = message.deductionItems, !items.isEmpty {
                inlineDeductionTable(items: items, messageId: message.id)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Color.phCard)
        .clipShape(RoundedCornersShape(radius: 18, corners: [UIRectCorner.topLeft, .topRight, .bottomRight]))
        .shadow(color: Theme.cardShadow, radius: 4, x: 0, y: 1)
    }

    private func recipeSuggestionCard(recipe: SuggestedRecipe) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Divider()
            Button {
                selectedRecipe = recipe
            } label: {
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(recipe.name)
                            .font(.phCaptionMed)
                            .foregroundStyle(Color.phTextPrimary)
                            .lineLimit(3)
                            .multilineTextAlignment(.leading)
                        HStack(spacing: 12) {
                            Label(recipe.cookTime, systemImage: "clock")
                                .font(.phMicro)
                                .foregroundStyle(Color.phGreen)
                            Text("\(recipe.matchPercent)% match")
                                .font(.phMicro)
                                .foregroundStyle(Color.phGreen)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.phTextHint)
                }
                .padding(.vertical, 10)
            }
            .buttonStyle(.plain)
            .contextMenu {
                Button {
                    addCustomRecipe(recipe)
                } label: {
                    Label("Save Recipe", systemImage: "bookmark")
                }
                Button {
                    shareRecipe(recipe)
                } label: {
                    Label("Share", systemImage: "square.and.arrow.up")
                }
                Button {
                    copyRecipe(recipe)
                } label: {
                    Label("Copy", systemImage: "doc.on.doc")
                }
            }

            if !addedRecipeIds.contains(recipe.id) {
                Button {
                    addCustomRecipe(recipe)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "plus.circle.fill")
                        Text("Add to My Recipes")
                    }
                    .font(.phCaptionMed)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Color.phGreen)
                    .cornerRadius(Theme.chipCorner)
                }
                .buttonStyle(.plain)
                .padding(.bottom, 6)
            } else {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(Color.phGreen)
                    Text("Added to your recipes")
                        .font(.phCaptionMed)
                        .foregroundStyle(Color.phGreen)
                }
                .padding(.bottom, 6)
            }
        }
    }

    private func addCustomRecipe(_ recipe: SuggestedRecipe) {
        addedRecipeIds.insert(recipe.id)
        let feed = FeedRecipe.from(recipe, description: "Custom recipe from Chef chat")
        guard let userId = authService.currentUserId else { return }
        Task {
            await feedStore.addCustomRecipe(feed, userId: userId)
            _ = await savedRecipeStore.add(from: recipe, userId: userId)
        }
    }

    private func shareRecipe(_ recipe: SuggestedRecipe) {
        let text = formatRecipeForSharing(recipe)
        let activityVC = UIActivityViewController(activityItems: [text], applicationActivities: nil)
        if let windowScene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
           let root = windowScene.windows.first?.rootViewController {
            var presenter = root
            while let presented = presenter.presentedViewController { presenter = presented }
            activityVC.popoverPresentationController?.sourceView = presenter.view
            presenter.present(activityVC, animated: true)
        }
    }

    private func copyRecipe(_ recipe: SuggestedRecipe) {
        UIPasteboard.general.string = formatRecipeForSharing(recipe)
    }

    private func formatRecipeForSharing(_ recipe: SuggestedRecipe) -> String {
        var lines = [recipe.name, "Cook time: \(recipe.cookTime)", ""]
        lines.append("Ingredients:")
        for ing in recipe.ingredients {
            lines.append("  - \(ing.name): \(ing.quantity)")
        }
        if !recipe.steps.isEmpty {
            lines.append("")
            lines.append("Steps:")
            for (i, step) in recipe.steps.enumerated() {
                lines.append("  \(i + 1). \(step)")
            }
        }
        return lines.joined(separator: "\n")
    }

    private func greetingOptionsView(options: [(label: String, action: String)]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Divider()
            ForEach(options, id: \.action) { opt in
                Button {
                    self.dismissEmptyStateAndSend(opt.action)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: opt.action.contains("recipe") ? "fork.knife" : "checkmark.circle")
                            .font(.system(size: 14))
                            .foregroundStyle(Color.phGreen)
                        Text(opt.label)
                            .font(.phCaptionMed)
                            .foregroundStyle(Color.phTextPrimary)
                            .multilineTextAlignment(.leading)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12))
                            .foregroundStyle(Color.phTextHint)
                    }
                    .padding(.vertical, 8)
                    .padding(.horizontal, 4)
                    .background(Color.phGreenLight.opacity(0.5))
                    .cornerRadius(Theme.chipCorner)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func inlineDeductionTable(items: [DeductionItem], messageId: UUID) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Divider()
            Text("Adjust quantities, then confirm to update your pantry.")
                .font(.phMicro)
                .foregroundStyle(Color.phTextSecond)
            VStack(spacing: 0) {
                HStack {
                    Text("Ingredient").font(.phMicro).foregroundStyle(Color.phTextSecond)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text("Qty").font(.phMicro).foregroundStyle(Color.phTextSecond)
                        .frame(width: 60, alignment: .center)
                }
                .padding(.vertical, 6)
                ForEach(items) { item in
                    HStack {
                        Text(item.name).font(.phCaption).foregroundStyle(Color.phTextPrimary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(item.displayQuantity).font(.phCaptionMed).foregroundStyle(Color.phGreen)
                            .frame(width: 60, alignment: .center)
                    }
                    .padding(.vertical, 4)
                }
            }
            if !pendingDeductionMessageIds.contains(messageId) {
                Button {
                    pantryStore.applyDeductions(items)
                    pendingDeductionMessageIds.insert(messageId)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "checkmark.circle.fill")
                        Text("Confirm Deduction")
                    }
                    .font(.phCaptionMed)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(Color.phGreen)
                    .cornerRadius(Theme.chipCorner)
                }
                .buttonStyle(.plain)
            } else {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.phGreen)
                    Text("Pantry updated").font(.phCaptionMed).foregroundStyle(Color.phGreen)
                }
            }
        }
    }

    // MARK: - Typing Indicator

    private var typingIndicator: some View {
        HStack(alignment: .bottom, spacing: 8) {
            ZStack {
                Circle().fill(Color.phGreenLight).frame(width: 32, height: 32)
                Image(systemName: "frying.pan.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(Color.phGreen)
            }
            Text("Chef is typing...")
                .font(.phCaption)
                .foregroundStyle(Color.phTextHint)
                .italic()
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(Color.phCard)
                .clipShape(RoundedCornersShape(radius: 18, corners: [UIRectCorner.topLeft, .topRight, .bottomRight]))
            Spacer()
        }
        .id("typing")
        .transition(.opacity)
    }

    // MARK: - Input Bar

    private var inputBar: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 10) {
                HStack(spacing: 8) {
                    VStack(spacing: 8) {
                        if let images = pendingAttachedImages, !images.isEmpty {
                            HStack(spacing: 8) {
                                if let first = images.first {
                                    Image(uiImage: first)
                                        .resizable().scaledToFill()
                                        .frame(width: 36, height: 36)
                                        .clipShape(RoundedRectangle(cornerRadius: 8))
                                }
                                Text(images.count == 1 ? "1 image" : "\(images.count) images")
                                    .font(.phCaption)
                                    .foregroundStyle(Color.phTextSecond)
                                Spacer()
                                Button { pendingAttachedImages = nil } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 20))
                                        .foregroundStyle(Color.phTextHint)
                                }
                            }
                            .padding(.horizontal, 12).padding(.vertical, 8)
                            .background(Color.phCard).cornerRadius(12)
                        }
                        HStack(spacing: 8) {
                            Button { showAttachmentOptions = true } label: {
                                Image(systemName: "arrow.up.doc")
                                    .font(.system(size: 16))
                                    .foregroundStyle(Color.phTextHint)
                            }
                            .buttonStyle(.plain)

                            TextField("Describe the dish...", text: $inputText, axis: .vertical)
                                .font(.phBody)
                                .foregroundStyle(Color.phTextPrimary)
                                .lineLimit(1...4)
                                .focused($inputFocused)

                            if inputText.isEmpty || pendingAttachedImages != nil {
                                Button {
                                    if isRecording { voiceTask?.cancel() }
                                    else { Task { await startVoiceInput() } }
                                } label: {
                                    Image(systemName: isRecording ? "stop.circle.fill" : "mic.fill")
                                        .font(.system(size: 16))
                                        .foregroundStyle(isRecording ? Color.phRed : Color.phTextHint)
                                }
                                .buttonStyle(.plain)
                                .disabled(isTyping)
                            }
                        }
                    }
                }
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(Color.phCard)
                .cornerRadius(22)
                .overlay(
                    RoundedRectangle(cornerRadius: 22)
                        .strokeBorder(inputFocused ? Color.phGreen : Color.phBorder, lineWidth: 1.5)
                )

                Button {
                    if let images = pendingAttachedImages, !images.isEmpty {
                        let userText = inputText.trimmingCharacters(in: .whitespaces)
                        pendingAttachedImages = nil
                        inputText = ""
                        Task { await sendMessageWithImages(images, userMessage: userText.isEmpty ? nil : userText) }
                    } else {
                        guard !inputText.trimmingCharacters(in: .whitespaces).isEmpty else { return }
                        let text = inputText
                        inputText = ""
                        dismissEmptyStateAndSend(text)
                    }
                } label: {
                    ZStack {
                        Circle()
                            .fill(canSend ? Color.phTextPrimary : Color.phBorder)
                            .frame(width: 40, height: 40)
                        Image(systemName: "arrow.up")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(.white)
                    }
                }
                .disabled(!canSend)
                .animation(.spring(response: 0.3), value: canSend)
            }
            .padding(.horizontal, Theme.padding)
            .padding(.vertical, 10)
            .background(Color.phCard)
        }
    }

    private var canSend: Bool {
        !inputText.trimmingCharacters(in: .whitespaces).isEmpty
        || (pendingAttachedImages != nil && !pendingAttachedImages!.isEmpty)
    }

    // MARK: - Voice Input

    private func startVoiceInput() async {
        guard !isRecording else { return }
        isRecording = true
        let task = Task {
            defer { Task { @MainActor in isRecording = false; voiceTask = nil } }
            do {
                let text = try await SpeechRecognitionService.transcribe()
                if !text.isEmpty { await MainActor.run { inputText = text } }
            } catch is CancellationError {
            } catch {
                await MainActor.run { voiceError = error.localizedDescription; showVoiceError = true }
            }
        }
        voiceTask = task
        do { try await task.value } catch {}
    }

    // MARK: - Image Handling

    private func sendMessageWithImages(_ images: [UIImage], userMessage: String?) async {
        let text = userMessage ?? "I have these ingredients. What can I make?"
        dismissEmptyState()
        withAnimation { messages.append(RecipeMessage(text: text, sender: .user)) }

        guard !images.isEmpty else { return }
        let imageData = images.compactMap { $0.jpegData(compressionQuality: 0.8) }
        guard !imageData.isEmpty else { return }

        isTyping = true
        do {
            let scanResults = try await VisionService.analyzeImages(images: imageData, zone: .unassigned)
            guard !scanResults.isEmpty else {
                await MainActor.run {
                    isTyping = false
                    withAnimation {
                        messages.append(RecipeMessage(
                            text: "I couldn't detect any ingredients in the image. Try a clearer photo or describe what you see.",
                            sender: .assistant
                        ))
                    }
                }
                return
            }
            let response = try await ChefChatService.sendWithImageContext(
                userMessage: text,
                detectedIngredients: scanResults,
                pantryItems: pantryStore.items,
                allergens: preferencesStore.preferences.allergens,
                dietaryPreferences: preferencesStore.preferences.dietaryPreferences
            )
            await MainActor.run {
                isTyping = false
                withAnimation { messages.append(response) }
            }
        } catch {
            await MainActor.run {
                isTyping = false
                withAnimation {
                    messages.append(RecipeMessage(
                        text: "Sorry, I couldn't analyze those images. Please try again.",
                        sender: .assistant
                    ))
                }
            }
        }
    }

    // MARK: - Send Logic

    private func dismissEmptyState() {
        if showEmptyState {
            withAnimation(.easeOut(duration: 0.3)) {
                showEmptyState = false
            }
        }
    }

    private func dismissEmptyStateAndSend(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        inputFocused = false
        dismissEmptyState()

        withAnimation { messages.append(RecipeMessage(text: trimmed, sender: .user)) }
        isTyping = true

        sendTask?.cancel()
        sendTask = Task { @MainActor in
            defer { isTyping = false }
            do {
                let response = try await ChefChatService.send(
                    text: trimmed,
                    pantryItems: pantryStore.items,
                    allergens: preferencesStore.preferences.allergens,
                    dietaryPreferences: preferencesStore.preferences.dietaryPreferences
                )
                withAnimation { messages.append(response) }
            } catch is CancellationError {
                // View dismissed, don't append error
            } catch {
                withAnimation {
                    messages.append(RecipeMessage(
                        text: "Sorry, something went wrong. Please try again.",
                        sender: .assistant
                    ))
                }
            }
        }
    }
}
