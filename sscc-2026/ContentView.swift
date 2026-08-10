//
//  ContentView.swift
//  sscc-2026
//
//  Created by Gabriel Lam on 11/10/2025.
//

import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var userDataStore: UserDataStore
    @State private var locationManager = LocationManager()
    @State private var isShowingOnboarding = false
    @State private var showProfileSheet = false
    @State private var selectedTab: AppTab = .home
    @AppStorage("hasCompletedOnboarding") private var hasCompletedOnboarding = false

    var body: some View {
        TabView(selection: $selectedTab) {
            Tab("Home", systemImage: "house.fill", value: .home) {
                HomeView(
                    locationManager: locationManager,
                    onSwitchTab: { selectedTab = $0 },
                    onOpenProfile: { showProfileSheet = true }
                )
            }

            Tab("My Elections", systemImage: "doc.text.fill", value: .elections) {
                YourElectionsView(
                    locationManager: locationManager,
                    isActive: selectedTab == .elections
                )
            }

            Tab("Quiz", systemImage: "checklist", value: .quiz) {
                QuizView(onOpenChatQuestion: { question in
                    userDataStore.queuePendingChatQuestion(question)
                    selectedTab = .chat
                })
            }

            Tab("Learn", systemImage: "book.fill", value: .learn) {
                NavigationStack {
                    LearnView()
                        .navigationTitle("Learn about democracy")
                }
            }

            Tab("Chat", systemImage: "bubble.left.and.bubble.right.fill", value: .chat, role: .search) {
                NavigationStack {
                    ChatView(onOpenMyElections: {
                        selectedTab = .elections
                    })
                }
            }
        }
        .onAppear {
            isShowingOnboarding = !hasCompletedOnboarding
        }
        .onChange(of: hasCompletedOnboarding) { _, newValue in
            isShowingOnboarding = !newValue
        }
        .sheet(isPresented: $isShowingOnboarding) {
            OnboardingView()
                .interactiveDismissDisabled()
        }
        .sheet(isPresented: $showProfileSheet) {
            NavigationStack {
                ProfileView()
                    .navigationTitle("Profile")
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Done") { showProfileSheet = false }
                                .accessibilityHint("Closes profile")
                        }
                    }
            }
        }
    }
}

enum AppTab: Hashable {
    case home
    case elections
    case quiz
    case learn
    case chat
}
