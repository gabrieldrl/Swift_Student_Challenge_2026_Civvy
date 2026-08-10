import CoreLocation
import MapKit
import Observation

@Observable
class LocationManager: NSObject, CLLocationManagerDelegate {
    private var locationManager: CLLocationManager
    private let electionAPIService = ElectionAPIService()
    private let demoElectionDataSource = DemoElectionDataSource()
    private var savedHomeAddressDisplay: String?
    private var savedHomeAddressPostcode: String?
    private var savedHomeAddressSlug: String?
    private var lastElectionFetchDate: Date?
    private var lastElectionFetchLocation: CLLocation?
    private var isElectionLookupActive: Bool = false
    
    var location: CLLocation?
    var status: Status = .idle
    var upcomingElection: ElectionDate?
    var electoralServices: ElectoralServices?
    var isFetchingElectionInfo: Bool = false
    
    enum Status: Equatable {
        case idle
        case updating
        case failed(errorMessage: String)
        
        static func == (lhs: Status, rhs: Status) -> Bool {
            switch (lhs, rhs) {
            case (.idle, .idle), (.updating, .updating):
                return true
            case (.failed, .failed):
                return true
            default:
                return false
            }
        }
    }
    
    override init() {
        self.locationManager = CLLocationManager()
        super.init()
        self.locationManager.delegate = self
    }
    
    func startUpdatingLocation() {
        self.status = .updating
        locationManager.startUpdatingLocation()
    }
    
    func stopUpdatingLocation() {
        self.status = .idle
        locationManager.stopUpdatingLocation()
    }
    
    func requestLocationIfAuthorized() {
        guard isElectionLookupActive else { return }
        
        if shouldUseMockLocationAndElectoralData {
            self.status = .updating
            let seedLocation = CLLocation(
                latitude: DemoElectionDataSource.defaultHomeAddress.latitude ?? 54.5,
                longitude: DemoElectionDataSource.defaultHomeAddress.longitude ?? -2.5
            )
            fetchElectionInfo(for: seedLocation)
            return
        }
        
        switch locationManager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            self.status = .updating
            locationManager.requestLocation()
        case .notDetermined:
            locationManager.requestWhenInUseAuthorization()
        case .denied, .restricted:
            self.status = .failed(errorMessage: "Location permission was denied. Please enable it in the Settings app to use this feature.")
        @unknown default:
            break
        }
    }
    
    func configureHomeAddress(from userProfile: UserProfile?) {
        savedHomeAddressDisplay = userProfile?.homeAddressDisplay
        savedHomeAddressPostcode = userProfile?.homeAddressPostcode
        savedHomeAddressSlug = userProfile?.homeAddressSlug
    }

    func setElectionLookupActive(_ isActive: Bool) {
        isElectionLookupActive = isActive
    }
    
    private func fetchElectionInfo(for location: CLLocation) {
        guard isElectionLookupActive else { return }
        guard !isFetchingElectionInfo else { return }
        if shouldSkipFetch(for: location) { return }
        isFetchingElectionInfo = true
        
        Task { @MainActor in
            defer { self.isFetchingElectionInfo = false }
            
            do {
                let dataSource = currentDataSource()
                
                if shouldUseMockLocationAndElectoralData {
                    let currentSlug = savedHomeAddressSlug ?? ""
                    let hasDemoAddress = demoElectionDataSource.resolvedHomeAddress(for: currentSlug) != nil
                    if !hasDemoAddress {
                        savedHomeAddressDisplay = DemoElectionDataSource.defaultHomeAddress.displayAddress
                        savedHomeAddressPostcode = DemoElectionDataSource.defaultHomeAddress.postcode
                        savedHomeAddressSlug = DemoElectionDataSource.defaultHomeAddress.slug
                    }
                }
                
                if let savedHomeAddressSlug, !savedHomeAddressSlug.isEmpty {
                    if let response = try await dataSource.fetchAddressData(for: savedHomeAddressSlug) {
                        self.electoralServices = response.electoralServices
                        self.upcomingElection = response.dates.first
                        self.markFetchCompleted(at: location)
                        self.status = .idle
                        return
                    }
                }
                
                if let savedHomeAddressPostcode, !savedHomeAddressPostcode.isEmpty {
                    if let response = try await dataSource.fetchPostcodeData(for: savedHomeAddressPostcode) {
                        let resolved = try await resolveAddressIfNeeded(
                            response,
                            preferredAddress: savedHomeAddressDisplay,
                            dataSource: dataSource
                        )
                        self.electoralServices = resolved.electoralServices ?? response.electoralServices
                        self.upcomingElection = resolved.dates.first
                        self.markFetchCompleted(at: location)
                        self.status = .idle
                        return
                    }
                }

                self.upcomingElection = nil
                self.electoralServices = nil
                self.markFetchCompleted(at: location)
                self.status = .failed(errorMessage: "Home address is missing or incomplete. Please set your home address in onboarding/profile.")
            } catch {
                self.upcomingElection = nil
                self.markFetchCompleted(at: location)
                self.status = .failed(errorMessage: "Could not fetch election info.")
            }
        }
    }
    
    private func resolveAddressIfNeeded(
        _ response: PostcodeResponse,
        preferredAddress: String?,
        dataSource: ElectionLookupProviding
    ) async throws -> PostcodeResponse {
        guard response.dates.isEmpty,
              response.addressPicker == true,
              let addresses = response.addresses,
              !addresses.isEmpty else {
            return response
        }
        
        print("Postcode lookup requires address selection (\(addresses.count) addresses).")
        
        let selectedAddress = dataSource.selectBestAddress(
            from: addresses,
            placemark: nil,
            preferredDisplayAddress: preferredAddress
        ) ?? addresses.first
        guard let selectedAddress else { return response }
        
        print("Auto-selecting address: \(selectedAddress.address) [\(selectedAddress.slug)]")
        guard let addressResponse = try await dataSource.fetchAddressData(for: selectedAddress.slug) else {
            return response
        }
        
        // Persist the best-known saved home address fields in-memory for this session.
        savedHomeAddressSlug = selectedAddress.slug
        savedHomeAddressPostcode = selectedAddress.postcode ?? savedHomeAddressPostcode
        savedHomeAddressDisplay = selectedAddress.address
        
        return addressResponse
    }
    
    private func shouldSkipFetch(for location: CLLocation) -> Bool {
        guard let lastElectionFetchDate, let lastElectionFetchLocation else { return false }
        let isRecent = Date().timeIntervalSince(lastElectionFetchDate) < 20
        let isNearby = location.distance(from: lastElectionFetchLocation) < 35
        return isRecent && isNearby
    }
    
    private func markFetchCompleted(at location: CLLocation) {
        lastElectionFetchDate = Date()
        lastElectionFetchLocation = location
    }
    
    private func currentDataSource() -> ElectionLookupProviding {
        shouldUseMockLocationAndElectoralData ? demoElectionDataSource : electionAPIService
    }
    
    private var shouldUseMockLocationAndElectoralData: Bool {
        let isDemo = UserDefaults.standard.bool(forKey: UserDataStore.demoModeDefaultsKey)
        guard isDemo else { return false }
        if UserDefaults.standard.object(forKey: UserDataStore.useMockLocationAndElectoralDataDefaultsKey) == nil { return true }
        return UserDefaults.standard.bool(forKey: UserDataStore.useMockLocationAndElectoralDataDefaultsKey)
    }
    
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        if shouldUseMockLocationAndElectoralData {
            if isElectionLookupActive {
                requestLocationIfAuthorized()
            }
            return
        }
        
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            if isElectionLookupActive {
                requestLocationIfAuthorized()
            }
        case .denied, .restricted:
            Task { @MainActor in
                self.status = .failed(errorMessage: "Location permission was denied. Please enable it in the Settings app to use this feature.")
            }
        case .notDetermined:
            // Still waiting for user to respond
            break
        @unknown default:
            break
        }
    }
    
    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        Task { @MainActor in
            self.location = location
            self.status = .idle
            self.stopUpdatingLocation()
            self.fetchElectionInfo(for: location)
        }
    }
    
    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in
            self.status = .failed(errorMessage: error.localizedDescription)
        }
    }
}
