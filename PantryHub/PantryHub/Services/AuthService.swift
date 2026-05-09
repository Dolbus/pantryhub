//
//  AuthService.swift
//  PantryHub
//
//  Manages auth state via Clerk. Observes Clerk.shared.user.
//

import Foundation
import ClerkKit

@Observable
final class AuthService {
    /// Clerk user ID (e.g. user_2abc123). Nil when signed out.
    var currentUserId: String? { Clerk.shared.user?.id }
    var isSignedIn: Bool { Clerk.shared.user != nil }
    var errorMessage: String?
    /// False until Clerk has finished loading.
    var isInitialized = false

    init() {
        Task { @MainActor in
            // Poll Clerk readiness with 100ms intervals, max 3 seconds
            for _ in 0..<30 {
                if Clerk.shared.user != nil || Clerk.shared.session != nil {
                    break
                }
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
            self.isInitialized = true
        }
    }

    /// Returns the persisted Clerk user ID without requiring an @Observable instance.
    /// Useful for background tasks where the full AuthService isn't available.
    static func persistedUserId() -> String? {
        Clerk.shared.user?.id
    }

    func signOut() async {
        try? await Clerk.shared.auth.signOut()
    }
}
