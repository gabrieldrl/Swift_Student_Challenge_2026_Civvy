//
//  RegisterToVoteView.swift
//  sscc-2026
//
//  Created by Gabriel Lam on 11/10/2025.
//

import SwiftUI
import MapKit

struct YourElectionsView: View {
    @EnvironmentObject var userDataStore: UserDataStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let locationManager: LocationManager
    let isActive: Bool
    
    @State private var electionForCandidatePicker: ElectionDate?
    @State private var electionForLogisticsDetails: ElectionDate?
    @State private var isPollingStationTooltipVisible: Bool = false
    @State private var isHomeTooltipVisible: Bool = false
    @State private var pollingStationTravelTimes: PollingStationTravelTimes?
    @State private var isLoadingPollingStationTravelTimes: Bool = false
    @State private var pollingStationTravelTask: Task<Void, Never>?
    
    private var isUpdating: Bool {
        if case .updating = locationManager.status { return true }
        return false
    }
    
    @State private var cameraPosition: MapCameraPosition = .automatic
    private var defaultRegion: MKCoordinateRegion {
        MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 54.5, longitude: -3.0),
            span: MKCoordinateSpan(latitudeDelta: 10, longitudeDelta: 10)
        )
    }
    
    private var pollingStation: Station? {
        guard let election = locationManager.upcomingElection,
              election.pollingStation.pollingStationKnown,
              let station = election.pollingStation.station else {
            return nil
        }
        return station
    }
    
    private var pollingStationCoordinate: CLLocationCoordinate2D? {
        pollingStation?.coordinate
    }
    
    private var homeAddressDisplay: String? {
        userDataStore.userProfile?.homeAddressDisplay?.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    
    private var homeAddressCoordinate: CLLocationCoordinate2D? {
        guard let latitude = userDataStore.userProfile?.homeLatitude,
              let longitude = userDataStore.userProfile?.homeLongitude else {
            return nil
        }
        return CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
    
    private var travelSourceCoordinate: CLLocationCoordinate2D? {
        homeAddressCoordinate
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            Map(position: $cameraPosition) {
                UserAnnotation()
                if let homeCoordinate = homeAddressCoordinate,
                   let homeAddressDisplay,
                   !homeAddressDisplay.isEmpty {
                    Annotation("Home Address", coordinate: homeCoordinate, anchor: .bottom) {
                        HomeAddressAnnotationView(
                            address: homeAddressDisplay,
                            isTooltipVisible: isHomeTooltipVisible,
                            onMarkerTap: {
                                withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) {
                                    isHomeTooltipVisible.toggle()
                                    if isHomeTooltipVisible {
                                        isPollingStationTooltipVisible = false
                                    }
                                }
                            }
                        )
                    }
                }
                if let station = pollingStation, let coordinate = station.coordinate {
                    Annotation("Polling Station", coordinate: coordinate, anchor: .bottom) {
                        PollingStationAnnotationView(
                            address: station.properties.address,
                            isTooltipVisible: isPollingStationTooltipVisible,
                            travelTimes: pollingStationTravelTimes,
                            isLoadingTravelTimes: isLoadingPollingStationTravelTimes,
                            onMarkerTap: {
                                withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) {
                                    isPollingStationTooltipVisible.toggle()
                                    if isPollingStationTooltipVisible {
                                        isHomeTooltipVisible = false
                                    }
                                }
                            },
                            onDirectionsTap: {
                                openDirectionsInAppleMaps(to: station)
                            }
                        )
                    }
                }
            }
            .gesture(
                TapGesture().onEnded {
                    dismissAllTooltips()
                },
                including: .gesture
            )
            .onAppear {
                updateCameraPosition(animated: false)
                refreshPollingStationTravelTimes()
            }
            .onChange(of: locationManager.location) { _, newLocation in
                guard newLocation != nil else { return }
                updateCameraPosition(animated: true)
                refreshPollingStationTravelTimes()
            }
            .onChange(of: locationManager.upcomingElection?.id) { _, _ in
                isPollingStationTooltipVisible = false
                isHomeTooltipVisible = false
                updateCameraPosition(animated: true)
                refreshPollingStationTravelTimes()
            }
            .ignoresSafeArea()

            VStack(spacing: 0) {
                Spacer()
                
                if locationManager.upcomingElection != nil ||
                    locationManager.isFetchingElectionInfo ||
                    locationManager.electoralServices != nil {
                    ElectionInfoPanelView(
                        locationManager: locationManager,
                        onShowCandidatePicker: { election in
                            electionForCandidatePicker = election
                        },
                        onShowDetails: { election in
                            electionForLogisticsDetails = election
                        }
                    )
                    .padding(.bottom, 12)
                } else {
                    VStack(alignment: .center, spacing: 12) {
                        if case .failed(let errorMessage) = locationManager.status {
                            Label("Location unavailable", systemImage: "exclamationmark.triangle.fill")
                                .font(.headline)
                                .foregroundStyle(.orange)
                            Text(errorMessage)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        } else {
                            ProgressView()
                                .controlSize(.large)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding()
                    .modifier(MapStatusPanelBackground())
                    .shadow(radius: 5)
                    .padding()
                }
            }
        }
        .sheet(item: $electionForCandidatePicker) { election in
            PickCandidateView(election: election)
        }
        .sheet(item: $electionForLogisticsDetails) { election in
            ElectionLogisticsView(
                election: election,
                electoralServices: locationManager.electoralServices,
                pollingStationURL: nil
            )
        }
        .animation(reduceMotion ? nil : .spring(), value: isUpdating)
        .onAppear {
            locationManager.configureHomeAddress(from: userDataStore.userProfile)
            locationManager.setElectionLookupActive(isActive)
            if isActive {
                locationManager.requestLocationIfAuthorized()
            }
        }
        .onChange(of: isActive) { _, active in
            locationManager.setElectionLookupActive(active)
            if active {
                locationManager.requestLocationIfAuthorized()
            }
        }
        .onDisappear {
            locationManager.setElectionLookupActive(false)
            pollingStationTravelTask?.cancel()
            pollingStationTravelTask = nil
            isLoadingPollingStationTravelTimes = false
        }
        .onReceive(userDataStore.$userProfile) { newProfile in
            locationManager.configureHomeAddress(from: newProfile)
            refreshPollingStationTravelTimes()
        }
    }
    
    private func updateCameraPosition(animated: Bool) {
        let update = {
            let primaryCoordinate = locationManager.location?.coordinate ?? homeAddressCoordinate
            if let primaryCoordinate, let stationCoordinate = pollingStationCoordinate {
                // Frame both user and polling station to keep the point-of-interest visible.
                let center = CLLocationCoordinate2D(
                    latitude: (primaryCoordinate.latitude + stationCoordinate.latitude) / 2,
                    longitude: (primaryCoordinate.longitude + stationCoordinate.longitude) / 2
                )
                let latitudeDelta = max(abs(primaryCoordinate.latitude - stationCoordinate.latitude) * 2.8, 0.02)
                let longitudeDelta = max(abs(primaryCoordinate.longitude - stationCoordinate.longitude) * 2.8, 0.02)
                cameraPosition = .region(
                    MKCoordinateRegion(
                        center: center,
                        span: MKCoordinateSpan(latitudeDelta: latitudeDelta, longitudeDelta: longitudeDelta)
                    )
                )
            } else if let primaryCoordinate {
                cameraPosition = .region(
                    MKCoordinateRegion(
                        center: primaryCoordinate,
                        span: MKCoordinateSpan(latitudeDelta: 0.05, longitudeDelta: 0.05)
                    )
                )
            } else {
                cameraPosition = .region(defaultRegion)
            }
        }
        
        if animated {
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.35)) {
                update()
            }
        } else {
            update()
        }
    }
    
    private func openDirectionsInAppleMaps(to station: Station) {
        guard let coordinate = station.coordinate else { return }
        let destination: MKMapItem
        if #available(iOS 26.0, *) {
            destination = MKMapItem(
                location: CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude),
                address: nil
            )
        } else {
            destination = MKMapItem(placemark: MKPlacemark(coordinate: coordinate))
        }
        destination.name = "Polling Station"
        
        let launchOptions = [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeWalking]
        if locationManager.location != nil {
            MKMapItem.openMaps(with: [MKMapItem.forCurrentLocation(), destination], launchOptions: launchOptions)
        } else {
            destination.openInMaps(launchOptions: launchOptions)
        }
    }
    
    private func refreshPollingStationTravelTimes() {
        pollingStationTravelTask?.cancel()
        pollingStationTravelTask = nil
        pollingStationTravelTimes = nil
        isLoadingPollingStationTravelTimes = false
        
        guard let destinationCoordinate = pollingStationCoordinate,
              let sourceCoordinate = travelSourceCoordinate else {
            return
        }
        
        isLoadingPollingStationTravelTimes = true
        pollingStationTravelTask = Task {
            async let carMinutes = estimateTravelMinutes(
                from: sourceCoordinate,
                to: destinationCoordinate,
                transportType: .automobile
            )
            async let walkingMinutes = estimateTravelMinutes(
                from: sourceCoordinate,
                to: destinationCoordinate,
                transportType: .walking
            )
            
            let times = PollingStationTravelTimes(
                carMinutes: await carMinutes,
                walkMinutes: await walkingMinutes
            )
            
            guard !Task.isCancelled else { return }
            await MainActor.run {
                isLoadingPollingStationTravelTimes = false
                pollingStationTravelTimes = times.hasAnyTime ? times : nil
            }
        }
    }
    
    private func dismissAllTooltips() {
        guard isPollingStationTooltipVisible || isHomeTooltipVisible else { return }
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.2)) {
            isPollingStationTooltipVisible = false
            isHomeTooltipVisible = false
        }
    }
    
    private func estimateTravelMinutes(
        from sourceCoordinate: CLLocationCoordinate2D,
        to destinationCoordinate: CLLocationCoordinate2D,
        transportType: MKDirectionsTransportType
    ) async -> Int? {
        let request = MKDirections.Request()
        if #available(iOS 26.0, *) {
            request.source = MKMapItem(
                location: CLLocation(latitude: sourceCoordinate.latitude, longitude: sourceCoordinate.longitude),
                address: nil
            )
            request.destination = MKMapItem(
                location: CLLocation(latitude: destinationCoordinate.latitude, longitude: destinationCoordinate.longitude),
                address: nil
            )
        } else {
            request.source = MKMapItem(placemark: MKPlacemark(coordinate: sourceCoordinate))
            request.destination = MKMapItem(placemark: MKPlacemark(coordinate: destinationCoordinate))
        }
        request.transportType = transportType
        
        do {
            let response = try await MKDirections(request: request).calculateETA()
            let minutes = max(1, Int((response.expectedTravelTime / 60).rounded()))
            return minutes
        } catch {
            return nil
        }
    }
}

private struct PollingStationTravelTimes: Equatable {
    let carMinutes: Int?
    let walkMinutes: Int?
    
    var hasAnyTime: Bool {
        carMinutes != nil || walkMinutes != nil
    }
}

private struct PollingStationAnnotationView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let address: String
    let isTooltipVisible: Bool
    let travelTimes: PollingStationTravelTimes?
    let isLoadingTravelTimes: Bool
    let onMarkerTap: () -> Void
    let onDirectionsTap: () -> Void
    
    var body: some View {
        Group {
            if #available(iOS 26.0, *) {
                GlassEffectContainer(spacing: 8) {
                    annotationContent
                }
            } else {
                annotationContent
            }
        }
    }
    
    @ViewBuilder
    private var annotationContent: some View {
        VStack(spacing: 8) {
            if isTooltipVisible {
                tooltipContent
                    .transition(reduceMotion ? .identity : .move(edge: .bottom).combined(with: .opacity))
            }
            
            Button(action: onMarkerTap) {
                markerIcon
                    .shadow(color: .black.opacity(0.25), radius: 5, x: 0, y: 3)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Polling Station")
            .accessibilityHint(isTooltipVisible ? "Double tap to hide address and directions." : "Double tap to show address and directions.")
        }
    }
    
    @ViewBuilder
    private var tooltipContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Polling Station")
                .font(.caption.weight(.semibold))
            
            Text(address)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(3)
            
            if isLoadingTravelTimes {
                HStack(spacing: 6) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Estimating travel time...")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            } else if let travelTimes, travelTimes.hasAnyTime {
                HStack(spacing: 10) {
                    if let carMinutes = travelTimes.carMinutes {
                        Label("\(carMinutes) min", systemImage: "car.fill")
                            .font(.caption2.weight(.semibold))
                    }
                    if let walkMinutes = travelTimes.walkMinutes {
                        Label("\(walkMinutes) min", systemImage: "figure.walk")
                            .font(.caption2.weight(.semibold))
                    }
                }
                .foregroundStyle(.primary)
            }
            
            Button(action: onDirectionsTap) {
                Label("Open in Maps", systemImage: "arrow.triangle.turn.up.right.diamond.fill")
                    .font(.caption.weight(.semibold))
            }
            .modifier(TooltipDirectionsButtonStyle())
            .controlSize(.small)
            .accessibilityHint("Opens Apple Maps for directions to polling station.")
        }
        .padding(10)
        .frame(width: 220, alignment: .leading)
        .modifier(TooltipSurfaceStyle())
        .shadow(color: .black.opacity(0.18), radius: 8, x: 0, y: 4)
    }
    
    @ViewBuilder
    private var markerIcon: some View {
        Image(systemName: "building.columns.fill")
            .font(.headline)
            .foregroundStyle(.white)
            .frame(width: 40, height: 40)
            .modifier(MarkerSurfaceStyle())
    }
}

private struct HomeAddressAnnotationView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let address: String
    let isTooltipVisible: Bool
    let onMarkerTap: () -> Void
    
    var body: some View {
        Group {
            if #available(iOS 26.0, *) {
                GlassEffectContainer(spacing: 8) {
                    annotationContent
                }
            } else {
                annotationContent
            }
        }
    }
    
    @ViewBuilder
    private var annotationContent: some View {
        VStack(spacing: 8) {
            if isTooltipVisible {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Home Address")
                        .font(.caption.weight(.semibold))
                    Text(address)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                }
                .padding(10)
                .frame(width: 220, alignment: .leading)
                .modifier(TooltipSurfaceStyle())
                .shadow(color: .black.opacity(0.18), radius: 8, x: 0, y: 4)
                .transition(reduceMotion ? .identity : .move(edge: .bottom).combined(with: .opacity))
            }
            
            Button(action: onMarkerTap) {
                Image(systemName: "house.fill")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .modifier(HomeMarkerSurfaceStyle())
                    .shadow(color: .black.opacity(0.25), radius: 5, x: 0, y: 3)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Home Address")
            .accessibilityHint(isTooltipVisible ? "Double tap to hide address." : "Double tap to show address.")
        }
    }
}

extension CLLocationCoordinate2D: @retroactive Equatable {
    public static func == (lhs: CLLocationCoordinate2D, rhs: CLLocationCoordinate2D) -> Bool {
        lhs.latitude == rhs.latitude && lhs.longitude == rhs.longitude
    }
}

private struct MapStatusPanelBackground: ViewModifier {
    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .glassEffect(.regular, in: .rect(cornerRadius: 16))
        } else {
            content
                .background(.thinMaterial)
                .clipShape(.rect(cornerRadius: 16))
        }
    }
}

private struct TooltipSurfaceStyle: ViewModifier {
    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .glassEffect(.regular, in: .rect(cornerRadius: 14))
        } else {
            content
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }
}

private struct MarkerSurfaceStyle: ViewModifier {
    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .glassEffect(.regular.tint(Color.blue).interactive(), in: .circle)
        } else {
            content
                .background(Circle().fill(.blue.gradient))
        }
    }
}

private struct HomeMarkerSurfaceStyle: ViewModifier {
    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .glassEffect(.regular.tint(Color.green).interactive(), in: .circle)
        } else {
            content
                .background(Circle().fill(.green.gradient))
        }
    }
}

private struct TooltipDirectionsButtonStyle: ViewModifier {
    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .buttonStyle(.glassProminent)
        } else {
            content
                .buttonStyle(.borderedProminent)
        }
    }
}

#Preview {
    let manager = LocationManager()
    manager.status = .idle
    manager.startUpdatingLocation()
    return YourElectionsView(locationManager: manager, isActive: true)
}
