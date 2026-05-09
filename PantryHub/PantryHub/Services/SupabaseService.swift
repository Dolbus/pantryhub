//
//  SupabaseService.swift
//  PantryHub
//
//  Supabase client. Uses URL and anon key from Config/Secrets.plist.
//  Passes Clerk session token for auth (RLS uses auth.jwt()->>'sub').
//

import Foundation
import Supabase
import ClerkKit

enum SupabaseService {
    private static let urlKey = "SUPABASE_URL"
    private static let anonKey = "SUPABASE_ANON_KEY"

    /// Shared Supabase client. Returns nil if URL or key are invalid/placeholder.
    /// Uses Clerk session token for authenticated requests.
    static var client: SupabaseClient? {
        guard let urlString = loadSecret(key: urlKey),
              let url = URL(string: urlString),
              !urlString.contains("YOUR_PROJECT_REF"),
              !urlString.contains("YOUR_KEY_HERE"),
              !urlString.contains("REPLACE_WITH") else {
            return nil
        }
        guard let key = loadSecret(key: anonKey),
              !key.contains("your-anon-key-from-supabase"),
              key != "YOUR_KEY_HERE",
              !key.contains("REPLACE_WITH") else {
            return nil
        }
        let options = SupabaseClientOptions(
            auth: .init(
                accessToken: {
                    try await Clerk.shared.auth.getToken()
                }
            )
        )
        return SupabaseClient(supabaseURL: url, supabaseKey: key, options: options)
    }

    /// Whether Supabase is configured with real credentials.
    static var isConfigured: Bool {
        client != nil
    }

    private static func loadSecret(key: String) -> String? {
        let url = Bundle.main.url(forResource: "Secrets", withExtension: "plist", subdirectory: "Config")
            ?? Bundle.main.url(forResource: "Secrets", withExtension: "plist")
        guard let plistURL = url,
              let dict = NSDictionary(contentsOf: plistURL) as? [String: Any],
              let raw = dict[key] as? String else {
            return nil
        }
        return raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
