import SwiftUI
import Supabase

struct FeedbackFormView: View {
    @Environment(AuthService.self) private var authService
    @Environment(\.dismiss) private var dismiss

    @State private var message: String = ""
    @State private var isSubmitting = false
    @State private var didSubmit = false
    @State private var submitError: String? = nil

    private var canSubmit: Bool {
        message.trimmingCharacters(in: .whitespacesAndNewlines).count >= 10
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if didSubmit {
                    successView
                } else {
                    formView
                }
            }
            .background(Color.phBackground)
            .navigationTitle("Give Feedback")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(Color.phTextSecond)
                }
                if !didSubmit {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button("Submit") {
                            Task { await submitFeedback() }
                        }
                        .font(.phBodyMed)
                        .foregroundStyle(canSubmit ? Color.phGreen : Color.phTextHint)
                        .disabled(!canSubmit || isSubmitting)
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    // MARK: - Form

    private var formView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("What's on your mind?")
                        .font(.phHeadline)
                        .foregroundStyle(Color.phTextPrimary)
                    Text("Share a bug, suggestion, or anything else. We read every message.")
                        .font(.phCaption)
                        .foregroundStyle(Color.phTextSecond)
                }

                ZStack(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: Theme.cardCornerRadius)
                        .fill(Color.phCard)
                        .shadow(color: Theme.cardShadow, radius: Theme.cardShadowRadius, x: 0, y: Theme.cardShadowY)

                    if message.isEmpty {
                        Text("Describe your feedback here…")
                            .font(.phBody)
                            .foregroundStyle(Color.phTextHint)
                            .padding(14)
                            .allowsHitTesting(false)
                    }

                    TextEditor(text: $message)
                        .font(.phBody)
                        .foregroundStyle(Color.phTextPrimary)
                        .frame(minHeight: 160)
                        .padding(10)
                        .scrollContentBackground(.hidden)
                }

                if let error = submitError {
                    HStack(spacing: 6) {
                        Image(systemName: "exclamationmark.circle")
                        Text(error)
                    }
                    .font(.phCaption)
                    .foregroundStyle(Color.phRed)
                }

                Button {
                    Task { await submitFeedback() }
                } label: {
                    HStack {
                        if isSubmitting {
                            ProgressView()
                                .tint(.white)
                                .scaleEffect(0.85)
                        }
                        Text(isSubmitting ? "Sending…" : "Submit Feedback")
                            .font(.phBodyMed)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(canSubmit ? Color.phGreen : Color.phGreenMid)
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius))
                }
                .disabled(!canSubmit || isSubmitting)
            }
            .padding(Theme.padding)
        }
    }

    // MARK: - Success

    private var successView: some View {
        VStack(spacing: 20) {
            Spacer()
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 64))
                .foregroundStyle(Color.phGreen)
            Text("Thanks for your feedback!")
                .font(.phTitle2)
                .foregroundStyle(Color.phTextPrimary)
            Text("We really appreciate you taking the time to share your thoughts.")
                .font(.phBody)
                .foregroundStyle(Color.phTextSecond)
                .multilineTextAlignment(.center)
                .padding(.horizontal)
            Spacer()
            Button("Done") { dismiss() }
                .font(.phBodyMed)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(Color.phGreen)
                .foregroundStyle(.white)
                .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius))
                .padding(.horizontal, Theme.padding)
                .padding(.bottom, Theme.padding)
        }
    }

    // MARK: - Submit

    private func submitFeedback() async {
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 10 else { return }

        isSubmitting = true
        submitError = nil

        var inserted = false

        if let client = SupabaseService.client {
            do {
                struct FeedbackPayload: Encodable {
                    let user_id: String?
                    let message: String
                    let created_at: String
                }
                let payload = FeedbackPayload(
                    user_id: authService.currentUserId,
                    message: trimmed,
                    created_at: ISO8601DateFormatter().string(from: Date())
                )
                try await client
                    .from("feedback")
                    .insert(payload)
                    .execute()
                inserted = true
            } catch {
                // Supabase insert failed — fall through to mailto fallback
            }
        }

        if !inserted {
            // Mailto fallback
            let subject = "PantryHub Feedback"
            let body = trimmed.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
            let subjectEncoded = subject.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
            if let url = URL(string: "mailto:support@pantryhub.app?subject=\(subjectEncoded)&body=\(body)") {
                await MainActor.run {
                    UIApplication.shared.open(url)
                }
            }
        }

        await MainActor.run {
            isSubmitting = false
            didSubmit = true
        }
    }
}

#Preview {
    FeedbackFormView()
        .environment(AuthService())
}
