//
//  OpenAIService.swift
//  PantryHub
//
//  OpenAI API fallback for AI features. Routes through Supabase Edge Function.
//

import Foundation
import ClerkKit

enum OpenAIService {
    /// Locked: PantryHub fallback model
    private static let model = "gpt-5.2"

    /// Sends a prompt to OpenAI via the ai-generate edge function and returns the generated text.
    static func generateContent(prompt: String) async throws -> String {
        guard let token = try? await Clerk.shared.auth.getToken() else {
            throw OpenAIError.invalidResponse
        }

        let url = URL(string: "\(AppConfig.supabaseURL)/functions/v1/ai-generate")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        let body: [String: Any] = [
            "provider": "openai",
            "prompt": prompt,
            "model": model,
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw OpenAIError.invalidResponse
        }
        if httpResponse.statusCode == 429 {
            throw OpenAIError.apiError(statusCode: 429, message: "Rate limit exceeded. Please wait and try again.")
        }
        guard httpResponse.statusCode == 200 else {
            let errorBody = String(data: data, encoding: .utf8) ?? "Unknown"
            throw OpenAIError.apiError(statusCode: httpResponse.statusCode, message: errorBody)
        }
        return try parseResponsesAPI(data)
    }

    private static func parseResponsesAPI(_ data: Data) throws -> String {
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let outputItems = json["output"] as? [[String: Any]] else {
            throw OpenAIError.parseError
        }
        for item in outputItems {
            guard item["type"] as? String == "message",
                  let content = item["content"] as? [[String: Any]] else { continue }
            for part in content {
                if part["type"] as? String == "output_text",
                   let text = part["text"] as? String {
                    return text.trimmingCharacters(in: .whitespacesAndNewlines)
                }
            }
        }
        throw OpenAIError.parseError
    }
}

enum OpenAIError: LocalizedError {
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
