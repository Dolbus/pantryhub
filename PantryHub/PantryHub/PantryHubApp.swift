//
//  PantryHubApp.swift
//  PantryHub
//
//  Created by Vaishnavi on 3/5/26.
//

import SwiftUI
import ClerkKit

@main
struct PantryHubApp: App {
    @State private var authService = AuthService()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        if let key = AppConfig.clerkPublishableKey {
            Clerk.configure(publishableKey: key)
        }
        URLCache.shared = URLCache(
            memoryCapacity: 50 * 1024 * 1024,
            diskCapacity: 200 * 1024 * 1024
        )

        // Register background task for midnight recommendation generation
        BackgroundRecommendationTask.register()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(authService)
                .environment(Clerk.shared)
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .background {
                BackgroundRecommendationTask.scheduleNextRefresh()
            }
        }
    }
}
