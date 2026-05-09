//
//  GeminiTestView.swift
//  PantryHub
//
//  Debug view to verify AI connections (Gemini primary, GPT-5.2 fallback).
//

import SwiftUI

struct GeminiTestView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(PantryStore.self) var pantryStore
    @State private var status: Status = .idle
    @State private var resultText = ""
    @State private var providerUsed: String? = nil
    @State private var geminiStatus: ConnectionStatus = .pending
    @State private var openAIStatus: ConnectionStatus = .pending
    @State private var isTestingAll = false

    enum Status: Equatable {
        case idle
        case loading
        case success
        case failure(String)
    }

    enum ConnectionStatus: Equatable {
        case pending
        case testing
        case ok
        case failed(String)
    }

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 24) {
                    // Quick test (primary → fallback)
                    quickTestSection

                    Divider()
                        .padding(.vertical, 8)

                    // Test both connections
                    testAllSection

                    Divider()
                        .padding(.vertical, 8)

                    // Reset pantry (debug)
                    resetPantrySection
                }
                
            }
            .background(Color.phBackground)
            .navigationTitle("AI Connection Test")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                        .foregroundStyle(Color.phGreen)
                }
            }
        }
    }

    private var quickTestSection: some View {
        VStack(spacing: 16) {
            Text("Quick test (Gemini → GPT-5.2 fallback)")
                .font(.phHeadline)
                .foregroundStyle(Color.phTextPrimary)

            if case .success = status {
                if let provider = providerUsed {
                    Text("Via \(provider)")
                        .font(.phMicro)
                        .foregroundStyle(Color.phTextSecond)
                }
                Text(resultText)
                    .font(.phMicro)
                    .foregroundStyle(Color.phTextPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
                    .background(Color.phCard)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            }

            if case .failure(let msg) = status {
                Text(msg)
                    .font(.phMicro)
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
                    .background(Color.red.opacity(0.1))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            }

            Button {
                runQuickTest()
            } label: {
                HStack {
                    if status == .loading {
                        ProgressView()
                            .tint(.white)
                    } else {
                        Image(systemName: "bolt.fill")
                        Text("Test Connection")
                    }
                }
                .font(.phHeadline)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(status == .loading ? Color.phGreen.opacity(0.6) : Color.phGreen)
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }
            .disabled(status == .loading)
        }
        .padding()
        .background(Color.phCard)
        .clipShape(RoundedRectangle(cornerRadius: Theme.cardCornerRadius))
        .padding(.horizontal)
    }

    private var testAllSection: some View {
        VStack(spacing: 16) {
            Text("Test both models")
                .font(.phHeadline)
                .foregroundStyle(Color.phTextPrimary)

            connectionRow(
                name: "Gemini 2.5 Flash (primary)",
                status: geminiStatus
            )
            connectionRow(
                name: "GPT-5.2 (fallback)",
                status: openAIStatus
            )

            Button {
                runTestAll()
            } label: {
                HStack {
                    if isTestingAll {
                        ProgressView()
                            .tint(.white)
                    } else {
                        Image(systemName: "checkmark.circle")
                        Text("Test All Connections")
                    }
                }
                .font(.phHeadline)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(isTestingAll ? Color.phGreen.opacity(0.6) : Color.phGreen)
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }
            .disabled(isTestingAll)
        }
        .padding()
        .background(Color.phCard)
        .clipShape(RoundedRectangle(cornerRadius: Theme.cardCornerRadius))
        .padding(.horizontal)
    }

    private func connectionRow(name: String, status: ConnectionStatus) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(name)
                    .font(.phBody)
                    .foregroundStyle(Color.phTextPrimary)
                Spacer()
                switch status {
                case .pending:
                    Image(systemName: "circle.dashed")
                        .foregroundStyle(Color.phTextHint)
                case .testing:
                    ProgressView()
                        .scaleEffect(0.8)
                case .ok:
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(Color.phGreen)
                case .failed(let msg):
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Color.phRed)
                }
            }
            if case .failed(let msg) = status {
                Text(msg)
                    .font(.phMicro)
                    .foregroundStyle(Color.phRed)
                    .lineLimit(2)
            }
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 12)
        .background(Color.phBackground)
        .clipShape(RoundedRectangle(cornerRadius: Theme.smallCorner))
    }

    private var resetPantrySection: some View {
        VStack(spacing: 16) {
            Text("Reset pantry")
                .font(.phHeadline)
                .foregroundStyle(Color.phTextPrimary)

            Text("Remove all \(pantryStore.items.count) items. Use for fresh test runs.")
                .font(.phCaption)
                .foregroundStyle(Color.phTextSecond)
                .multilineTextAlignment(.center)

            Button {
                pantryStore.clearAll()
                dismiss()
            } label: {
                HStack {
                    Image(systemName: "trash.fill")
                    Text("Clear All Items")
                }
                .font(.phHeadline)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(Color.phRed)
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }
        }
        .padding()
        .background(Color.phCard)
        .clipShape(RoundedRectangle(cornerRadius: Theme.cardCornerRadius))
        .padding(.horizontal)
    }

    private func runQuickTest() {
        status = .loading
        resultText = ""
        providerUsed = nil

        Task {
            do {
                let result = try await AIService.generateContent(
                    prompt: "Reply with exactly: PantryHub connected successfully."
                )
                await MainActor.run {
                    status = .success
                    resultText = result.text
                    providerUsed = result.provider.rawValue
                }
            } catch {
                await MainActor.run {
                    status = .failure(error.localizedDescription)
                }
            }
        }
    }

    private func runTestAll() {
        isTestingAll = true
        geminiStatus = .testing
        openAIStatus = .testing

        Task {
            // Test Gemini
            do {
                _ = try await GeminiService.generateContent(
                    prompt: "Reply with exactly: OK"
                )
                await MainActor.run { geminiStatus = .ok }
            } catch {
                await MainActor.run {
                    geminiStatus = .failed(error.localizedDescription)
                }
            }

            // Test OpenAI
            do {
                _ = try await OpenAIService.generateContent(
                    prompt: "Reply with exactly: OK"
                )
                await MainActor.run { openAIStatus = .ok }
            } catch {
                await MainActor.run {
                    openAIStatus = .failed(error.localizedDescription)
                }
            }

            await MainActor.run { isTestingAll = false }
        }
    }
}

#Preview {
    GeminiTestView()
        .environment(PantryStore.preview())
}
