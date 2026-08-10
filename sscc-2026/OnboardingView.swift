//
//  OnboardingView.swift
//  sscc-2026
//
//  Created by Gabriel Lam on 12/10/2025.
//

import SwiftUI
import CoreLocation
import EventKit
import Combine
import UIKit

struct OnboardingView: View {
    // Get the central store from the environment.
    @EnvironmentObject var userDataStore: UserDataStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var name: String = ""
    @State private var age: Int = 14
    @State private var step: OnboardingStep = .profile
    @State private var selectedHomeAddress: ResolvedHomeAddress?
    @StateObject private var locationPermission = OnboardingLocationPermissionManager()
    @StateObject private var calendarPermission = OnboardingCalendarPermissionManager()
    @Environment(\.dismiss) var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    
    private var hasValidHomeAddress: Bool {
        guard let selectedHomeAddress else { return false }
        return !(selectedHomeAddress.slug?.isEmpty ?? true)
    }

    private var stepIndicatorText: String {
        switch step {
        case .profile: return "Step 1 of 2"
        case .locationAndAddress: return "Step 2 of 2"
        case .demoConfirm: return "Step 2 of 2"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Welcome")
                    .font(.largeTitle)
                    .bold()
                Text(stepIndicatorText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Welcome. \(stepIndicatorText)")

            stepContent
        }
        .padding(30)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.35), value: step)
        .onAppear {
            locationPermission.refreshStatus()
            calendarPermission.refreshStatus()
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                locationPermission.refreshStatus()
                calendarPermission.refreshStatus()
            }
        }
    }
    
    @ViewBuilder
    private var stepContent: some View {
        let transition: AnyTransition = reduceMotion
            ? .opacity
            : .asymmetric(
                insertion: .move(edge: .trailing).combined(with: .opacity),
                removal: .move(edge: .leading).combined(with: .opacity)
            )
        switch step {
        case .profile:
            profileStep.transition(transition)
        case .locationAndAddress:
            locationStep.transition(transition)
        case .demoConfirm:
            demoConfirmStep.transition(transition)
        }
    }
    
    private var profileStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 16) {
                Text("Tell us a little about yourself.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                
                VStack(alignment: .leading) {
                    Text("What's your first name?").font(.headline)
                    TextField("Enter your name", text: $name)
                        .padding()
                        .background(Color(uiColor: .secondarySystemGroupedBackground))
                        .clipShape(.rect(cornerRadius: 12))
                }
                
                VStack(alignment: .leading) {
                    Text("How old are you?").font(.headline)
                    Picker("Age", selection: $age) {
                        ForEach(14...100, id: \.self) { number in
                            Text("\(number)").tag(number)
                        }
                    }
                    .pickerStyle(.wheel)
                    .accessibilityHint("Swipe up or down to change age.")
                }

                // Prominent call-out so judges turn demo mode on
                VStack(alignment: .leading, spacing: 10) {
                    Label("Judges: turn Demo mode ON", systemImage: "exclamationmark.triangle.fill")
                        .font(.headline)
                        .foregroundStyle(.orange)
                        .accessibilityHidden(true)
                    Text("The app works offline and without Apple Intelligence when Demo mode is on. Turn it on below to use prefilled data and simulated responses.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.orange.opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Judges: turn Demo mode ON. The app works offline and without Apple Intelligence when Demo mode is on. Turn it on below to use prefilled data and simulated responses.")

                Toggle(
                    isOn: Binding(
                        get: { userDataStore.isDemoModeEnabled },
                        set: { isEnabled in
                            userDataStore.setDemoModeEnabled(isEnabled)
                            if isEnabled {
                                name = name.isEmpty ? "Gabriel" : name
                                age = 16
                            }
                        }
                    )
                ) {
                    Text("Demo mode (for judges)")
                        .font(.headline)
                        .bold()
                }
                .toggleStyle(.switch)

                if userDataStore.isDemoModeEnabled {
                    Text("Prefill app with sample data and London address. You’ll answer the last 2 quiz questions (48 of 50 done).")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            
            Spacer(minLength: 24)
            
            Button {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.35)) {
                    step = userDataStore.isDemoModeEnabled ? .demoConfirm : .locationAndAddress
                }
            } label: {
                Label("Continue", systemImage: "arrow.right.circle.fill")
                    .font(.headline.weight(.semibold))
                    .frame(maxWidth: .infinity)
            }
            .modifier(OnboardingPrimaryButtonStyleModifier())
            .controlSize(.large)
            .disabled(name.isEmpty)
            .accessibilityHint("Continue to next step.")
        }
    }

    private var demoConfirmStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("App set up for demo mode")
                .font(.title2)
                .bold()
            Text("Tap Finish Setup to set the following demo mode details.")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 8) {
                Label("Profile: \(name), age \(age)", systemImage: "person.fill")
                Label("Home address: London demo address (Bermondsey)", systemImage: "house.fill")
                Label("Quiz: 48 of 50 questions already answered — you’ll do the last 2 then see results", systemImage: "checklist")
                Label("Apple Foundation Models are not used here; questions and responses are simulated but the app still simulates a response. AFMs work as usual — run the app on a device that supports Apple Intelligence to use the full on-device retrieval pipeline live.", systemImage: "cpu")
            }
            .font(.subheadline)

            Spacer(minLength: 24)

            Button {
                userDataStore.setUseMockLocationAndElectoralData(true)
                userDataStore.setSimulateOnDeviceAIFeatures(true)
                userDataStore.applyDemoModePrefills(demoName: name, demoAge: age)
                UserDefaults.standard.set(true, forKey: "hasCompletedOnboarding")
                dismiss()
            } label: {
                Label("Finish Setup", systemImage: "checkmark.circle.fill")
                    .font(.headline.weight(.semibold))
                    .frame(maxWidth: .infinity)
            }
            .modifier(OnboardingPrimaryButtonStyleModifier())
            .controlSize(.large)
            .accessibilityHint("Finish setup and close onboarding.")

            Button {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.35)) {
                    step = .profile
                }
            } label: {
                Label("Back", systemImage: "chevron.left.circle.fill")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
            }
            .modifier(OnboardingSecondaryButtonStyleModifier())
            .controlSize(.large)
            .accessibilityHint("Return to previous step.")
        }
    }
    
    private var locationStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Enable permissions and set home address")
                    .font(.headline)
                Text(
                    userDataStore.isDemoModeEnabled
                        ? "Demo mode uses bundled UK election data offline. Calendar access can still be enabled for reminders."
                        : "Grant location and calendar access, then choose your home address in this same step."
                )
                .font(.subheadline)
                .foregroundStyle(.secondary)
                
                Toggle(
                    "Use Offline Demo Mode",
                    isOn: Binding(
                        get: { userDataStore.isDemoModeEnabled },
                        set: { isEnabled in
                            userDataStore.setDemoModeEnabled(isEnabled)
                            selectedHomeAddress = nil
                        }
                    )
                )
                .toggleStyle(.switch)
                
                if userDataStore.isDemoModeEnabled {
                    Text("Demo mode uses bundled UK election data and works offline.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                
                if !userDataStore.isDemoModeEnabled && !locationPermission.isGranted {
                    Text(locationPermission.statusDescription)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            
            if !userDataStore.isDemoModeEnabled {
                Button {
                    guard !locationPermission.isGranted else { return }
                    if locationPermission.shouldOpenSettings {
                        guard let settingsURL = URL(string: UIApplication.openSettingsURLString) else { return }
                        openURL(settingsURL)
                    } else {
                        locationPermission.requestPermission()
                    }
                } label: {
                    Label(
                        locationPermission.isGranted
                            ? "Access Granted"
                            : (locationPermission.shouldOpenSettings ? "Open Settings" : "Enable Location Access"),
                        systemImage: locationPermission.isGranted ? "checkmark.circle.fill" : "location.fill"
                    )
                    .font(.headline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                }
                .modifier(OnboardingPrimaryButtonStyleModifier())
                .controlSize(.large)
                .disabled(locationPermission.isGranted)
                .accessibilityHint(locationPermission.shouldOpenSettings ? "Opens Settings to enable location." : "Request location permission.")
            }
            
            VStack(alignment: .leading, spacing: 8) {
                if !calendarPermission.isGranted {
                    Text(calendarPermission.statusDescription)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                
                Button {
                    guard !calendarPermission.isGranted else { return }
                    if calendarPermission.shouldOpenSettings {
                        guard let settingsURL = URL(string: UIApplication.openSettingsURLString) else { return }
                        openURL(settingsURL)
                    } else {
                        calendarPermission.requestPermission()
                    }
                } label: {
                    Label(
                        calendarPermission.isGranted
                            ? "Access Granted"
                            : (calendarPermission.shouldOpenSettings ? "Open Settings" : "Enable Calendar Access"),
                        systemImage: calendarPermission.isGranted ? "checkmark.circle.fill" : "calendar.badge.plus"
                    )
                    .font(.headline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                }
                .modifier(OnboardingPrimaryButtonStyleModifier())
                .controlSize(.large)
                .disabled(calendarPermission.isGranted)
                .accessibilityHint(calendarPermission.shouldOpenSettings ? "Opens Settings to enable calendar." : "Request calendar permission.")
            }
            
            if !userDataStore.isDemoModeEnabled && locationPermission.status == .notDetermined {
                Text("After responding to location permission, search and select your home address below.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                HomeAddressPickerView(
                    title: "Set your home address",
                    onAddressResolved: { resolved in
                        selectedHomeAddress = resolved
                    },
                    onAddressCleared: {
                        selectedHomeAddress = nil
                    }
                )
            }
            
            Spacer(minLength: 24)
            
            VStack(spacing: 12) {
                Button {
                    saveOnboardingData()
                } label: {
                    Label("Finish Setup", systemImage: "checkmark.circle.fill")
                        .font(.headline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                }
                .modifier(OnboardingPrimaryButtonStyleModifier())
                .controlSize(.large)
                .disabled(!hasValidHomeAddress)
                .accessibilityHint("Saves your details and closes onboarding.")

                Button {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.35)) {
                        step = .profile
                    }
                } label: {
                    Label("Back", systemImage: "chevron.left.circle.fill")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                }
                .modifier(OnboardingSecondaryButtonStyleModifier())
                .controlSize(.large)
                .accessibilityHint("Return to previous step.")
            }
        }
    }
    
    func saveOnboardingData() {
        // Save the profile using the central store.
        userDataStore.saveUserProfile(name: name, age: age)
        if let selectedHomeAddress {
            userDataStore.saveHomeAddress(selectedHomeAddress)
        }
        
        // We still use UserDefaults for the "has completed" flag.
        UserDefaults.standard.set(true, forKey: "hasCompletedOnboarding")
        
        dismiss()
    }
}

// MARK: - Onboarding button styles (native glass / bordered, applied to Button so full area is tappable)

private struct OnboardingPrimaryButtonStyleModifier: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.buttonStyle(.glassProminent)
        } else {
            content.buttonStyle(.borderedProminent)
        }
    }
}

private struct OnboardingSecondaryButtonStyleModifier: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.buttonStyle(.glass)
        } else {
            content.buttonStyle(.bordered)
        }
    }
}

private enum OnboardingStep: Int {
    case profile = 1
    case locationAndAddress = 2
    case demoConfirm = 3
}

@MainActor
private final class OnboardingLocationPermissionManager: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var status: CLAuthorizationStatus = .notDetermined
    
    private let manager = CLLocationManager()
    
    override init() {
        super.init()
        manager.delegate = self
        status = manager.authorizationStatus
    }
    
    var statusDescription: String {
        switch status {
        case .authorizedAlways, .authorizedWhenInUse:
            return "Location access enabled."
        case .denied, .restricted:
            return "Location denied. Open Settings to allow access."
        case .notDetermined:
            return "Location permission not decided yet."
        @unknown default:
            return "Location status unavailable."
        }
    }
    
    var isGranted: Bool {
        switch status {
        case .authorizedAlways, .authorizedWhenInUse:
            return true
        default:
            return false
        }
    }
    
    var shouldOpenSettings: Bool {
        switch status {
        case .denied, .restricted:
            return true
        default:
            return false
        }
    }
    
    func requestPermission() {
        manager.requestWhenInUseAuthorization()
    }
    
    func refreshStatus() {
        status = manager.authorizationStatus
    }
    
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        status = manager.authorizationStatus
    }
}

@MainActor
private final class OnboardingCalendarPermissionManager: ObservableObject {
    @Published private(set) var status: EKAuthorizationStatus = EKEventStore.authorizationStatus(for: .event)
    
    var statusDescription: String {
        switch status {
        case .fullAccess, .writeOnly:
            return "Calendar access enabled."
        case .authorized:
            return "Calendar access enabled."
        case .denied, .restricted:
            return "Calendar denied. Open Settings to allow access."
        case .notDetermined:
            return "Calendar permission not decided yet."
        @unknown default:
            return "Calendar status unavailable."
        }
    }
    
    var isGranted: Bool {
        switch status {
        case .fullAccess, .writeOnly, .authorized:
            return true
        default:
            return false
        }
    }
    
    var shouldOpenSettings: Bool {
        switch status {
        case .denied, .restricted:
            return true
        default:
            return false
        }
    }
    
    func requestPermission() {
        CalendarManager.shared.requestAccess { [weak self] _ in
            Task { @MainActor in
                self?.status = EKEventStore.authorizationStatus(for: .event)
            }
        }
    }
    
    func refreshStatus() {
        status = EKEventStore.authorizationStatus(for: .event)
    }
}
