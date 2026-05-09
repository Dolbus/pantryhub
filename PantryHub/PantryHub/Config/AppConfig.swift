//
//  AppConfig.swift
//  PantryHub
//
//  Reads config from Secrets.plist. AI keys are server-side only (edge functions).
//

import Foundation

enum AppConfig {
    // Client-side keys (designed to be public)
    static let supabaseURL: String = loadSecret(key: "SUPABASE_URL")
    static let supabaseAnonKey: String = loadSecret(key: "SUPABASE_ANON_KEY")
    /// Clerk publishable key
    static let clerkPublishableKey: String? = loadSecretOptional(key: "CLERK_PUBLISHABLE_KEY")

    /// Voice proxy WebSocket URL. Use `wss://...` in production (Cloud Run).
    /// In Debug, falls back to `ws://localhost:3001` so the simulator works
    /// against a locally running `server-voice/`.
    static var voiceProxyURL: String {
        if let configured = loadSecretOptional(key: "VOICE_PROXY_URL") {
            return configured
        }
        #if DEBUG
        return "ws://localhost:3001/api/live-cooking"
        #else
        // Release without VOICE_PROXY_URL configured — return empty so the
        // service can surface a clear error instead of silently dialing localhost.
        return ""
        #endif
    }

    private static func loadSecret(key: String) -> String {
        let url = Bundle.main.url(forResource: "Secrets", withExtension: "plist", subdirectory: "Config")
            ?? Bundle.main.url(forResource: "Secrets", withExtension: "plist")
        guard let plistURL = url,
              let dict = NSDictionary(contentsOf: plistURL) as? [String: Any],
              let raw = dict[key] as? String else {
            fatalError(
                """
                Secrets.plist not found or missing key '\(key)'.
                Create Config/Secrets.plist with your API keys (see Secrets.example.plist for structure).
                """,
                file: #file,
                line: #line
            )
        }
        return raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func loadSecretOptional(key: String) -> String? {
        let url = Bundle.main.url(forResource: "Secrets", withExtension: "plist", subdirectory: "Config")
            ?? Bundle.main.url(forResource: "Secrets", withExtension: "plist")
        guard let plistURL = url,
              let dict = NSDictionary(contentsOf: plistURL) as? [String: Any],
              let raw = dict[key] as? String else {
            return nil
        }
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty,
              !value.contains("your-"),
              !value.contains("pk_test_your-") else {
            return nil
        }
        return value
    }
}
