//
//  ContentView.swift
//  PantryHub
//
//  Created by Vaishnavi on 3/5/26.
//

import SwiftUI
import ClerkKit

struct ContentView: View {
    @Environment(AuthService.self) private var authService
    @Environment(Clerk.self) private var clerk
    @AppStorage("appColorScheme") private var colorSchemePreference: Int = 0

    private var preferredColorScheme: ColorScheme? {
        switch colorSchemePreference {
        case 1: return .light
        case 2: return .dark
        default: return nil
        }
    }

    var body: some View {
        Group {
            if !authService.isInitialized {
                ProgressView("Loading…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.phBackground)
            } else if clerk.user != nil {
                MainTabView()
            } else {
                AuthView()
            }
        }
        .preferredColorScheme(preferredColorScheme)
    }
}

#Preview {
    ContentView()
        .environment(AuthService())
}
