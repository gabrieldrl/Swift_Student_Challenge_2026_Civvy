//
//  sscc_2026App.swift
//  sscc-2026
//
//  Created by Gabriel Lam on 11/10/2025.
//

import SwiftUI
import SwiftData

@main
struct sscc_2026App: App {
    // Create the shared data store as a state object.
    @StateObject private var userDataStore: UserDataStore

    // The SwiftData model container
    let container: ModelContainer
    
    init() {
            do {
                // Add QuizResult.self to the container's list of models.
                container = try ModelContainer(for: UserProfile.self, ElectionChoice.self, QuizResult.self)
                
                let store = UserDataStore(modelContext: container.mainContext)
                _userDataStore = StateObject(wrappedValue: store)
            } catch {
                fatalError("Failed to create ModelContainer: \(error)")
            }
        }

    var body: some Scene {
        WindowGroup {
            ContentView()
                // Inject the user data store into the environment for all child views to access.
                .environmentObject(userDataStore)
        }
    }
}
