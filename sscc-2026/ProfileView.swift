//
//  ProfileView.swift
//  sscc-2026
//
//  Created by Gabriel Lam on 11/10/2025.
//

import SwiftUI

struct ProfileView: View {
    // Get the central store from the environment.
    @EnvironmentObject var userDataStore: UserDataStore
    
    // Local state for editing.
    @State private var name: String = ""
    @State private var age: Int = 16
    @State private var isEditing: Bool = false
    @State private var isShowingAddressPicker = false
    @State private var isShowingResetConfirmation = false

    private let ageFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .none
        formatter.minimum = 16
        formatter.maximum = 120
        return formatter
    }()

    var body: some View {
        Form {
            Section(header: Text("Personal Information")) {
                if isEditing {
                    HStack {
                        Text("Name").frame(width: 80, alignment: .leading)
                        TextField("Enter your name", text: $name)
                    }
                    HStack {
                        Text("Age").frame(width: 80, alignment: .leading)
                        TextField("Enter your age", value: $age, formatter: ageFormatter)
                            .keyboardType(.numberPad)
                    }
                } else {
                    HStack {
                        Text("Name")
                        Spacer()
                        Text(name).foregroundStyle(.secondary)
                    }
                    HStack {
                        Text("Age")
                        Spacer()
                        Text("\(age)").foregroundStyle(.secondary)
                    }
                }
                
                HStack(alignment: .top) {
                    Text("Address")
                    Spacer()
                    VStack(alignment: .trailing, spacing: 4) {
                        if let address = userDataStore.userProfile?.homeAddressDisplay, !address.isEmpty {
                            Text(address)
                                .multilineTextAlignment(.trailing)
                                .foregroundStyle(.secondary)
                                .font(.subheadline)
                            if let postcode = userDataStore.userProfile?.homeAddressPostcode, !postcode.isEmpty {
                                Text(postcode)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        } else {
                            Text("Not set")
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                
                Button("Update Address") {
                    isShowingAddressPicker = true
                }
                .accessibilityHint("Opens address picker.")
            }
            
            Section {
                Button("Reset Data", role: .destructive) {
                    isShowingResetConfirmation = true
                }
                .accessibilityHint("Asks for confirmation before deleting all app data.")
            }
        }
        .navigationTitle("Profile")
        .confirmationDialog(
            "Are you sure you want to delete all app data?",
            isPresented: $isShowingResetConfirmation,
            titleVisibility: .visible
        ) {
            Button("Delete All Data", role: .destructive) {
                userDataStore.clearAllData()
                UserDefaults.standard.set(false, forKey: "hasCompletedOnboarding")
                loadData()
            }
            Button("Cancel", role: .cancel) {}
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(isEditing ? "Done" : "Edit") {
                    if isEditing {
                        saveData()
                    }
                    isEditing.toggle()
                }
                .accessibilityHint(isEditing ? "Saves and exits edit mode." : "Double tap to edit your name and age.")
            }
        }
        .onAppear {
            loadData()
        }
        .sheet(isPresented: $isShowingAddressPicker) {
            NavigationStack {
                ScrollView {
                    HomeAddressPickerView(
                        title: "Choose your home address",
                        onAddressResolved: { resolved in
                            userDataStore.saveHomeAddress(resolved)
                            isShowingAddressPicker = false
                        }
                    )
                    .padding()
                }
                .navigationTitle("Home Address")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Close") {
                            isShowingAddressPicker = false
                        }
                        .accessibilityHint("Closes address picker.")
                    }
                }
            }
        }
    }

    private func loadData() {
        if let profile = userDataStore.userProfile {
            self.name = profile.name
            self.age = profile.age
        } else {
            self.name = ""
            self.age = 16
        }
    }
    
    private func saveData() {
        userDataStore.saveUserProfile(name: name, age: age)
    }
    
}
