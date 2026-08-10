import SwiftUI
import MapKit
import Combine
import CoreLocation

private func extractPostcode(from mapItem: MKMapItem) -> String? {
    let full = mapItem.address?.fullAddress
        ?? mapItem.addressRepresentations?.fullAddress(includingRegion: true, singleLine: true)
    guard let full else { return nil }
    let pattern = #"[A-Za-z]{1,2}[0-9][0-9A-Za-z]?\s*[0-9][A-Za-z]{2}\b"#
    guard let regex = try? Regex(pattern),
          let match = full.firstMatch(of: regex) else { return nil }
    return String(full[match.range]).trimmingCharacters(in: .whitespaces)
}

@MainActor
final class AddressSearchViewModel: NSObject, ObservableObject, MKLocalSearchCompleterDelegate {
    @Published var query: String = ""
    @Published var completions: [MKLocalSearchCompletion] = []
    @Published var isSearching: Bool = false
    
    private let completer = MKLocalSearchCompleter()
    
    override init() {
        super.init()
        completer.delegate = self
        completer.resultTypes = [.address]
        // UK-centred bias improves suggestion quality for this app.
        completer.region = MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 54.5, longitude: -2.5),
            span: MKCoordinateSpan(latitudeDelta: 9, longitudeDelta: 9)
        )
    }
    
    func updateQuery(_ newValue: String) {
        query = newValue
        let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 3 else {
            completions = []
            return
        }
        isSearching = true
        completer.queryFragment = trimmed
    }
    
    func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        completions = completer.results
        isSearching = false
    }
    
    func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        print("Address completer error: \(error.localizedDescription)")
        completions = []
        isSearching = false
    }
    
    func resolve(_ completion: MKLocalSearchCompletion) async -> MKMapItem? {
        let request = MKLocalSearch.Request(completion: completion)
        guard let response = try? await MKLocalSearch(request: request).start() else {
            return nil
        }
        return response.mapItems.first
    }
}

@MainActor
final class OneShotLocationProvider: NSObject, ObservableObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var continuation: CheckedContinuation<CLLocation, Error>?
    
    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
    }
    
    func requestLocation() async throws -> CLLocation {
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            break
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .restricted, .denied:
            throw CLError(.denied)
        @unknown default:
            throw CLError(.locationUnknown)
        }
        
        return try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            manager.requestLocation()
        }
    }

    func cancelPendingRequest() {
        manager.stopUpdatingLocation()
        guard let continuation else { return }
        self.continuation = nil
        continuation.resume(throwing: CancellationError())
    }
    
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        switch manager.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse:
            if continuation != nil {
                manager.requestLocation()
            }
        case .denied, .restricted:
            if let continuation {
                self.continuation = nil
                continuation.resume(throwing: CLError(.denied))
            }
        case .notDetermined:
            break
        @unknown default:
            if let continuation {
                self.continuation = nil
                continuation.resume(throwing: CLError(.locationUnknown))
            }
        }
    }
    
    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last, let continuation else { return }
        self.continuation = nil
        continuation.resume(returning: location)
    }
    
    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        guard let continuation else { return }
        self.continuation = nil
        continuation.resume(throwing: error)
    }
}

struct HomeAddressPickerView: View {
    @EnvironmentObject var userDataStore: UserDataStore
    
    let title: String
    let onAddressResolved: (ResolvedHomeAddress) -> Void
    let onAddressCleared: (() -> Void)?
    
    @StateObject private var searchModel = AddressSearchViewModel()
    @StateObject private var locationProvider = OneShotLocationProvider()
    @State private var selectedAddress: ResolvedHomeAddress?
    @State private var inputText = ""
    @State private var isResolving = false
    @State private var isLoadingNearbyAddresses = false
    @State private var didAttemptNearbyLookup = false
    @State private var nearbyAddresses: [ElectionAddress] = []
    @State private var nearbyPostcode: String?
    @State private var nearbyCoordinate: CLLocationCoordinate2D?
    @State private var errorMessage: String?
    @State private var nearbyErrorMessage: String?
    @State private var demoSearchResults: [ElectionAddress] = []
    @State private var nearbyLookupTask: Task<Void, Never>?
    @State private var resolveTask: Task<Void, Never>?
    
    @State private var electionAPI = ElectionAPIService()
    @State private var demoElectionDataSource = DemoElectionDataSource()
    
    init(
        title: String,
        onAddressResolved: @escaping (ResolvedHomeAddress) -> Void,
        onAddressCleared: (() -> Void)? = nil
    ) {
        self.title = title
        self.onAddressResolved = onAddressResolved
        self.onAddressCleared = onAddressCleared
    }
    
    private var trimmedSearchQuery: String {
        searchModel.query.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    
    private var isDemoMode: Bool {
        userDataStore.shouldUseMockLocationAndElectoralData
    }
    
    private var shouldShowManualDropdown: Bool {
        if isDemoMode {
            return !trimmedSearchQuery.isEmpty || !demoSearchResults.isEmpty
        }
        return searchModel.isSearching || !searchModel.completions.isEmpty || trimmedSearchQuery.count >= 3
    }
    
    private var locationAuthorizationStatus: CLAuthorizationStatus {
        CLLocationManager().authorizationStatus
    }
    
    private var canUseCurrentLocation: Bool {
        switch locationAuthorizationStatus {
        case .denied, .restricted:
            return false
        case .authorizedAlways, .authorizedWhenInUse, .notDetermined:
            return true
        @unknown default:
            return true
        }
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.headline)
            if let selectedAddress {
                selectedAddressCard(selectedAddress)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    Button {
                        loadNearbyAddresses()
                    } label: {
                        Label(
                            isDemoMode ? "Choose from demo addresses" : "Use my current location",
                            systemImage: isDemoMode ? "list.bullet" : "location.fill"
                        )
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                    }
                    .buttonStyle(.plain)
                    .disabled(isResolving || isLoadingNearbyAddresses || (!isDemoMode && !canUseCurrentLocation))
                    .modifier(GlassPillStyle())
                    
                    if !isDemoMode, let nearbyPostcode, !nearbyPostcode.isEmpty {
                        Text("Nearby postcode: \(nearbyPostcode)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    
                    if isLoadingNearbyAddresses || !nearbyAddresses.isEmpty || nearbyErrorMessage != nil || didAttemptNearbyLookup {
                        AddressDropdownContainer {
                            if isLoadingNearbyAddresses {
                                HStack(spacing: 8) {
                                    ProgressView()
                                    Text("Finding addresses near you...")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 4)
                            } else if !nearbyAddresses.isEmpty {
                                ScrollView {
                                    LazyVStack(spacing: 8) {
                                        ForEach(nearbyAddresses) { address in
                                            Button {
                                                selectNearbyAddress(address)
                                            } label: {
                                                VStack(alignment: .leading, spacing: 2) {
                                                    Text(address.address)
                                                        .font(.subheadline.weight(.semibold))
                                                    if let postcode = address.postcode, !postcode.isEmpty {
                                                        Text(postcode)
                                                            .font(.caption)
                                                            .foregroundStyle(.secondary)
                                                    }
                                                }
                                                .frame(maxWidth: .infinity, alignment: .leading)
                                                .padding(10)
                                                .modifier(GlassRowStyle())
                                            }
                                            .buttonStyle(.plain)
                                            .disabled(isResolving)
                                        }
                                    }
                                }
                                .frame(maxHeight: 220)
                            } else if let nearbyErrorMessage {
                                Text(nearbyErrorMessage)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal, 4)
                            } else {
                                Text("No nearby addresses found.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal, 4)
                            }
                        }
                    }
                    
                    if !isDemoMode {
                        Text("Or search manually")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                
                if !isDemoMode {
                    TextField("Start typing your address...", text: $inputText)
                        .textInputAutocapitalization(.words)
                        .autocorrectionDisabled()
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .modifier(GlassPillStyle())
                        .onChange(of: inputText) { _, newValue in
                            searchModel.updateQuery(newValue)
                        }
                }
                
                if isResolving {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text("Resolving selected address...")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                
                if let errorMessage {
                    Text(errorMessage)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
                
                if !isDemoMode, shouldShowManualDropdown {
                    AddressDropdownContainer {
                        if searchModel.isSearching {
                            HStack(spacing: 8) {
                                ProgressView()
                                Text("Searching addresses...")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 4)
                        } else if !searchModel.completions.isEmpty {
                            ScrollView {
                                LazyVStack(spacing: 8) {
                                    ForEach(searchModel.completions, id: \.self) { completion in
                                        Button {
                                            resolveCompletion(completion)
                                        } label: {
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(completion.title)
                                                    .font(.subheadline.weight(.semibold))
                                                if !completion.subtitle.isEmpty {
                                                    Text(completion.subtitle)
                                                        .font(.caption)
                                                        .foregroundStyle(.secondary)
                                                }
                                            }
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .padding(10)
                                            .modifier(GlassRowStyle())
                                        }
                                        .buttonStyle(.plain)
                                        .disabled(isResolving)
                                    }
                                }
                            }
                            .frame(maxHeight: 220)
                        } else {
                            Text("No results")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 4)
                        }
                    }
                }
            }
        }
        .task {
            guard selectedAddress == nil, !didAttemptNearbyLookup, !isLoadingNearbyAddresses else { return }
            if !isDemoMode && !canUseCurrentLocation { return }
            loadNearbyAddresses()
        }
        .onChange(of: userDataStore.isDemoModeEnabled) { _, _ in
            cancelInFlightRequests()
            clearSelection()
        }
        .onChange(of: userDataStore.useMockLocationAndElectoralData) { _, _ in
            cancelInFlightRequests()
            clearSelection()
        }
        .onDisappear {
            cancelInFlightRequests()
        }
    }
    
    @ViewBuilder
    private func selectedAddressCard(_ address: ResolvedHomeAddress) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Selected Home Address")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(address.displayAddress)
                    .font(.subheadline.weight(.semibold))
                if !address.postcode.isEmpty {
                    Text(address.postcode)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            
            Spacer(minLength: 8)
            
            Button {
                clearSelection()
            } label: {
                Image(systemName: "pencil")
                    .font(.headline)
                    .padding(10)
                    .modifier(GlassRowStyle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Edit home address")
        }
        .padding(12)
        .modifier(GlassCardStyle())
    }
    
    private func loadNearbyAddresses() {
        guard !isResolving && !isLoadingNearbyAddresses else { return }
        cancelInFlightRequests()
        
        if isDemoMode {
            isLoadingNearbyAddresses = false
            didAttemptNearbyLookup = true
            nearbyErrorMessage = nil
            nearbyPostcode = DemoElectionDataSource.defaultHomeAddress.postcode
            nearbyAddresses = demoElectionDataSource.singleDefaultAddressForDemoMode
            return
        }
        
        guard canUseCurrentLocation else {
            nearbyErrorMessage = "Location access is required to load nearby addresses."
            nearbyAddresses = []
            return
        }
        
        isLoadingNearbyAddresses = true
        didAttemptNearbyLookup = true
        nearbyErrorMessage = nil
        nearbyAddresses = []
        
        nearbyLookupTask = Task {
            defer {
                Task { @MainActor in
                    isLoadingNearbyAddresses = false
                    nearbyLookupTask = nil
                }
            }
            
            do {
                let location = try await locationProvider.requestLocation()
                guard !Task.isCancelled, !isDemoMode else { return }
                nearbyCoordinate = location.coordinate
                
                guard let request = MKReverseGeocodingRequest(location: location) else {
                    guard !Task.isCancelled else { return }
                    await MainActor.run {
                        nearbyErrorMessage = "Could not determine postcode for your location."
                        nearbyAddresses = []
                        nearbyPostcode = nil
                    }
                    return
                }
                let mapItems = try await request.mapItems
                guard !Task.isCancelled, !isDemoMode else { return }
                guard let firstItem = mapItems.first else {
                    guard !Task.isCancelled else { return }
                    await MainActor.run {
                        nearbyErrorMessage = "Could not determine postcode for your location."
                        nearbyAddresses = []
                        nearbyPostcode = nil
                    }
                    return
                }
                guard let postcode = extractPostcode(from: firstItem),
                      !postcode.isEmpty else {
                    guard !Task.isCancelled else { return }
                    await MainActor.run {
                        nearbyErrorMessage = "Could not determine postcode for your location."
                        nearbyAddresses = []
                        nearbyPostcode = nil
                    }
                    return
                }
                
                guard let response = try await electionAPI.fetchPostcodeData(for: postcode) else {
                    guard !Task.isCancelled else { return }
                    await MainActor.run {
                        nearbyErrorMessage = "Could not fetch addresses for your postcode."
                        nearbyAddresses = []
                        nearbyPostcode = nil
                    }
                    return
                }
                guard !Task.isCancelled, !isDemoMode else { return }
                
                let addresses = response.addresses ?? []
                let orderedAddresses = prioritizeNearbyAddresses(addresses, mapItemName: firstItem.name)
                
                await MainActor.run {
                    nearbyPostcode = postcode
                    nearbyAddresses = orderedAddresses
                    nearbyErrorMessage = nil
                }
            } catch {
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    nearbyErrorMessage = "Could not load nearby addresses. Try searching manually."
                    nearbyAddresses = []
                    nearbyPostcode = nil
                }
            }
        }
    }
    
    private func prioritizeNearbyAddresses(
        _ addresses: [ElectionAddress],
        mapItemName: String?
    ) -> [ElectionAddress] {
        guard !addresses.isEmpty, let name = mapItemName?.uppercased(), !name.isEmpty else {
            return addresses
        }
        if let idx = addresses.firstIndex(where: { $0.address.uppercased().contains(name) }) {
            var reordered = addresses
            let best = reordered.remove(at: idx)
            reordered.insert(best, at: 0)
            return reordered
        }
        return addresses
    }
    
    private func selectNearbyAddress(_ address: ElectionAddress) {
        guard !isResolving else { return }
        
        if isDemoMode, let resolved = demoElectionDataSource.resolvedHomeAddress(for: address.slug) {
            errorMessage = nil
            inputText = resolved.displayAddress
            searchModel.updateQuery("")
            demoSearchResults = []
            nearbyAddresses = []
            nearbyErrorMessage = nil
            selectedAddress = resolved
            onAddressResolved(resolved)
            return
        }
        
        let fallbackPostcode = nearbyPostcode?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let postcode = (address.postcode?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
            ? (address.postcode ?? "")
            : fallbackPostcode
        
        guard !postcode.isEmpty else {
            errorMessage = "Could not map this address to electoral lookup data."
            return
        }
        
        errorMessage = nil
        inputText = address.address
        searchModel.updateQuery("")
        nearbyAddresses = []
        nearbyErrorMessage = nil
        
        let resolved = ResolvedHomeAddress(
            displayAddress: address.address,
            postcode: postcode,
            slug: address.slug,
            latitude: nearbyCoordinate?.latitude,
            longitude: nearbyCoordinate?.longitude
        )
        selectedAddress = resolved
        onAddressResolved(resolved)
    }
    
    private func resolveCompletion(_ completion: MKLocalSearchCompletion) {
        if isDemoMode { return }
        guard !isResolving else { return }
        resolveTask?.cancel()
        
        isResolving = true
        errorMessage = nil
        
        let displayAddress = completion.subtitle.isEmpty
            ? completion.title
            : "\(completion.title), \(completion.subtitle)"
        
        resolveTask = Task {
            defer {
                Task { @MainActor in
                    self.isResolving = false
                    self.resolveTask = nil
                }
            }
            
            guard let mapItem = await searchModel.resolve(completion) else {
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    errorMessage = "Could not resolve that address. Please choose another result."
                }
                return
            }
            guard !Task.isCancelled, !isDemoMode else { return }
            
            guard let postcode = extractPostcode(from: mapItem) else {
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    errorMessage = "Could not map this address to electoral lookup data."
                }
                return
            }
            
            guard let postcodeResponse = try? await electionAPI.fetchPostcodeData(for: postcode) else {
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    errorMessage = "Could not map this address to electoral lookup data."
                }
                return
            }
            guard !Task.isCancelled, !isDemoMode else { return }
            
            let addresses = postcodeResponse.addresses ?? []
            let bestMatch = addresses.first { addr in
                let norm = displayAddress.uppercased()
                return addr.address.uppercased().contains(norm) || norm.contains(addr.address.uppercased())
            } ?? addresses.first
            
            let resolved = ResolvedHomeAddress(
                displayAddress: bestMatch?.address ?? displayAddress,
                postcode: postcode,
                slug: bestMatch?.slug,
                latitude: mapItem.location.coordinate.latitude,
                longitude: mapItem.location.coordinate.longitude
            )
            
            await MainActor.run {
                inputText = resolved.displayAddress
                searchModel.updateQuery("")
                nearbyAddresses = []
                nearbyErrorMessage = nil
                selectedAddress = resolved
                onAddressResolved(resolved)
            }
        }
    }
    
    private func cancelInFlightRequests() {
        nearbyLookupTask?.cancel()
        nearbyLookupTask = nil
        resolveTask?.cancel()
        resolveTask = nil
        locationProvider.cancelPendingRequest()
        isLoadingNearbyAddresses = false
        isResolving = false
    }
    
    private func clearSelection() {
        selectedAddress = nil
        inputText = ""
        searchModel.updateQuery("")
        demoSearchResults = []
        errorMessage = nil
        nearbyErrorMessage = nil
        nearbyAddresses = []
        nearbyPostcode = nil
        didAttemptNearbyLookup = false
        onAddressCleared?()
        
        if isDemoMode || canUseCurrentLocation {
            loadNearbyAddresses()
        }
    }
}

private struct AddressDropdownContainer<Content: View>: View {
    let content: Content
    
    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }
    
    var body: some View {
        if #available(iOS 26.0, *) {
            content
                .padding(8)
                .glassEffect(.regular, in: .rect(cornerRadius: 14))
        } else {
            content
                .padding(8)
                .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14))
        }
    }
}

private struct GlassRowStyle: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 10))
        } else {
            content
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10))
        }
    }
}

private struct GlassPillStyle: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .glassEffect(.regular.interactive(), in: .capsule)
        } else {
            content
                .background(.thinMaterial, in: Capsule())
        }
    }
}

private struct GlassCardStyle: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .glassEffect(.regular, in: .rect(cornerRadius: 14))
        } else {
            content
                .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14))
        }
    }
}
