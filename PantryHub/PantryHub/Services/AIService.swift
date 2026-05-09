//
//  AIService.swift
//  PantryHub
//
//  Unified AI service: tries Gemini first, falls back to OpenAI.
//

import Foundation

enum AIService {
    /// Sends a prompt and returns the response. Tries Gemini first, falls back to OpenAI on failure.
    static func generateContent(prompt: String) async throws -> AIServiceResult {
        do {
            let text = try await GeminiService.generateContent(prompt: prompt)
            return AIServiceResult(text: text, provider: .gemini)
        } catch {
            let text = try await OpenAIService.generateContent(prompt: prompt)
            return AIServiceResult(text: text, provider: .openAI)
        }
    }
}

struct AIServiceResult {
    let text: String
    let provider: Provider

    enum Provider: String {
        case gemini = "Gemini"
        case openAI = "OpenAI (fallback)"
    }
}
