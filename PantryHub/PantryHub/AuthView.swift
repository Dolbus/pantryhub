//
//  AuthView.swift
//  PantryHub
//
//  Sign in via Clerk (email, Apple, Google).
//

import SwiftUI
import ClerkKit
import ClerkKitUI

struct AuthView: View {
    @Environment(Clerk.self) private var clerk

    var body: some View {
        ZStack {
            Color.phBackground.ignoresSafeArea()
            if !isConfigured {
                configHintSection
            } else {
                signInSection
            }
        }
    }

    private var isConfigured: Bool {
        SupabaseService.isConfigured && AppConfig.clerkPublishableKey != nil
    }

    private var configHintSection: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 32) {
                Spacer().frame(height: 40)
                AppLogoView(size: 80)
                Text("PantryHub")
                    .font(.phTitle)
                    .foregroundStyle(Color.phTextPrimary)
                Text("Sign in to sync your pantry across devices")
                    .font(.phBody)
                    .foregroundStyle(Color.phTextSecond)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 40)

                Spacer().frame(height: 32)

                VStack(spacing: 16) {
                    Image(systemName: "gearshape.2.fill")
                        .font(.system(size: 40))
                        .foregroundStyle(Color.phGreenMid)
                    Text("Configuration needed")
                        .font(.phTitle2)
                        .foregroundStyle(Color.phTextPrimary)
                    Text(configHintText)
                        .font(.phCaption)
                        .foregroundStyle(Color.phTextSecond)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                }
                .padding(24)

                Spacer().frame(height: 60)
            }
        }
    }

    private var configHintText: String {
        var missing: [String] = []
        if !SupabaseService.isConfigured {
            missing.append("SUPABASE_URL, SUPABASE_ANON_KEY")
        }
        if AppConfig.clerkPublishableKey == nil {
            missing.append("CLERK_PUBLISHABLE_KEY")
        }
        return "Add to Config/Secrets.plist:\n\n• \(missing.joined(separator: "\n• "))"
    }

    private var signInSection: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 32) {
                Spacer().frame(height: 40)
                AppLogoView(size: 80)
                Text("PantryHub")
                    .font(.phTitle)
                    .foregroundStyle(Color.phTextPrimary)
                Text("Sign in to sync your pantry across devices")
                    .font(.phBody)
                    .foregroundStyle(Color.phTextSecond)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 40)

                Spacer().frame(height: 32)

                ClerkKitUI.AuthView()
                    .prefetchClerkImages()
                    .frame(minHeight: 400)

                Spacer().frame(height: 60)
            }
        }
    }
}

#Preview {
    AuthView()
        .environment(Clerk.shared)
}
