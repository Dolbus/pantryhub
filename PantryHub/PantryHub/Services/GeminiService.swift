//
//  GeminiService.swift
//  PantryHub
//
//  Connects to Gemini AI via Supabase Edge Functions (server-side API key).
//

import Foundation
import ClerkKit

enum GeminiService {
    /// Edge function base URL — routes through Supabase so API keys stay server-side.
    private static var edgeFunctionBase: String { "\(AppConfig.supabaseURL)/functions/v1" }

    /// Primary model for vision and general AI (multimodal).
    private static let model = "gemini-2.5-flash"
    /// Recipe model: stable model with grounding + JSON support for recipe generation.
    static let recipeModel = "gemini-3.1-flash-lite-preview"

    // MARK: - Auth

    private static func authToken() async throws -> String {
        guard let token = try? await Clerk.shared.auth.getToken() else {
            throw GeminiError.invalidResponse
        }
        return token
    }

    // MARK: - Text Generation

    /// Sends a prompt to Gemini and returns the generated text.
    static func generateContent(prompt: String, requestJSON: Bool = false, modelOverride: String? = nil) async throws -> String {
        let token = try await authToken()
        let url = URL(string: "\(edgeFunctionBase)/ai-generate")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        let body: [String: Any] = [
            "provider": "gemini",
            "action": "generateContent",
            "prompt": prompt,
            "model": modelOverride ?? model,
            "requestJSON": requestJSON,
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw GeminiError.invalidResponse
        }
        if httpResponse.statusCode == 429 {
            throw GeminiError.apiError(statusCode: 429, message: "Rate limit exceeded. Please wait and try again.")
        }
        guard httpResponse.statusCode == 200 else {
            let errorBody = String(data: data, encoding: .utf8) ?? "Unknown"
            throw GeminiError.apiError(statusCode: httpResponse.statusCode, message: errorBody)
        }
        return try parseResponse(data)
    }

    // MARK: - Vision (Multimodal)

    /// Sends a prompt with images to Gemini via the ai-vision edge function.
    static func generateContentWithImages(prompt: String, imageData: [Data], requestJSON: Bool = false) async throws -> String {
        let token = try await authToken()
        let url = URL(string: "\(edgeFunctionBase)/ai-vision")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        let images = imageData.map { data in
            ["mimeType": "image/jpeg", "data": data.base64EncodedString()]
        }

        let body: [String: Any] = [
            "prompt": prompt,
            "images": images,
            "model": model,
            "requestJSON": requestJSON,
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw GeminiError.invalidResponse
        }
        if httpResponse.statusCode == 429 {
            throw GeminiError.apiError(statusCode: 429, message: "Rate limit exceeded. Please wait and try again.")
        }
        guard httpResponse.statusCode == 200 else {
            let errorBody = String(data: data, encoding: .utf8) ?? "Unknown"
            throw GeminiError.apiError(statusCode: httpResponse.statusCode, message: errorBody)
        }
        return try parseResponse(data)
    }

    // MARK: - Multi-turn Chat

    /// Multi-turn chat: sends conversation history with alternating user/model roles.
    static func generateChat(
        messages: [ChatTurn],
        systemInstruction: String? = nil,
        requestJSON: Bool = false
    ) async throws -> String {
        let token = try await authToken()
        let url = URL(string: "\(edgeFunctionBase)/ai-generate")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 60
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        let chatMessages = messages.map { ["role": $0.role, "text": $0.text] }

        var body: [String: Any] = [
            "provider": "gemini",
            "action": "generateChat",
            "model": model,
            "messages": chatMessages,
            "requestJSON": requestJSON,
        ]
        if let system = systemInstruction {
            body["systemInstruction"] = system
        }

        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw GeminiError.invalidResponse
        }
        if httpResponse.statusCode == 429 {
            throw GeminiError.apiError(statusCode: 429, message: "Rate limit exceeded. Please wait and try again.")
        }
        guard httpResponse.statusCode == 200 else {
            let errorBody = String(data: data, encoding: .utf8) ?? "Unknown"
            throw GeminiError.apiError(statusCode: httpResponse.statusCode, message: errorBody)
        }
        return try parseResponse(data)
    }

    // MARK: - Grounding (Google Search)

    /// Sends a prompt with Google Search grounding for real-time web results.
    static func generateContentWithGrounding(prompt: String, requestJSON: Bool = false) async throws -> String {
        let token = try await authToken()
        let url = URL(string: "\(edgeFunctionBase)/ai-generate")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 60
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        let body: [String: Any] = [
            "provider": "gemini",
            "action": "generateContent",
            "prompt": prompt,
            "model": Self.recipeModel,
            "requestJSON": requestJSON,
            "useGrounding": true,
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else { throw GeminiError.invalidResponse }
        if httpResponse.statusCode == 429 {
            throw GeminiError.apiError(statusCode: 429, message: "Rate limit exceeded. Please wait and try again.")
        }
        guard httpResponse.statusCode == 200 else {
            let errorBody = String(data: data, encoding: .utf8) ?? "Unknown"
            throw GeminiError.apiError(statusCode: httpResponse.statusCode, message: errorBody)
        }
        return try parseResponse(data)
    }

    // MARK: - Response Parsing

    private static func parseResponse(_ data: Data) throws -> String {
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let candidates = json["candidates"] as? [[String: Any]],
              let first = candidates.first,
              let content = first["content"] as? [String: Any],
              let parts = content["parts"] as? [[String: Any]],
              let firstPart = parts.first,
              let text = firstPart["text"] as? String else {
            throw GeminiError.parseError
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

enum GeminiError: LocalizedError {
    case invalidResponse
    case apiError(statusCode: Int, message: String)
    case parseError

    var errorDescription: String? {
        switch self {
        case .invalidResponse:
            return "Invalid response from server"
        case .apiError(let code, let msg):
            return "API error (\(code)): \(msg)"
        case .parseError:
            return "Failed to parse API response"
        }
    }
}
