//
//  ElectionAPIService.swift
//  sscc-2026
//
//  Created by Gabriel Lam on 12/10/2025.
//

import Foundation
import CoreLocation

protocol ElectionLookupProviding {
    func fetchPostcodeData(for postcode: String) async throws -> PostcodeResponse?
    func fetchAddressData(for slug: String) async throws -> PostcodeResponse?
    func selectBestAddress(
        from addresses: [ElectionAddress],
        placemark: CLPlacemark?,
        preferredDisplayAddress: String?
    ) -> ElectionAddress?
}

// MARK: - Data Models
// All structs now conform to Equatable.

struct ResolvedHomeAddress: Codable, Equatable {
    let displayAddress: String
    let postcode: String
    let slug: String?
    let latitude: Double?
    let longitude: Double?
}

struct PostcodeResponse: Codable, Equatable {
    let dates: [ElectionDate]
    let electoralServices: ElectoralServices?
    let addressPicker: Bool?
    let addresses: [ElectionAddress]?
    
    enum CodingKeys: String, CodingKey {
        case dates
        case electoralServices = "electoral_services"
        case addressPicker = "address_picker"
        case addresses
    }
}

struct ElectionAddress: Codable, Equatable, Identifiable {
    let address: String
    let postcode: String?
    let slug: String
    let url: String?
    
    var id: String { slug }
}

struct ElectoralServices: Codable, Equatable {
    let name: String
    let email: String?
    let phone: String?
    let website: String?
    let postcode: String?
}

struct ElectionDate: Codable, Identifiable, Equatable {
    let date: String
    let ballots: [Ballot]
    let pollingStation: PollingStation
    
    var id: String { ballots.first?.ballotPaperId ?? date }
    
    enum CodingKeys: String, CodingKey {
        case date, ballots
        case pollingStation = "polling_station"
    }
}

struct PollingStation: Codable, Equatable {
    let pollingStationKnown: Bool
    let station: Station?
    
    enum CodingKeys: String, CodingKey {
        case pollingStationKnown = "polling_station_known"
        case station
    }
}

struct Station: Codable, Identifiable, Equatable {
    let id: String
    let properties: StationProperties
    let geometry: Geometry?
    
    var coordinate: CLLocationCoordinate2D? {
        guard let geom = geometry, geom.coordinates.count >= 2 else { return nil }
        return CLLocationCoordinate2D(latitude: geom.coordinates[1], longitude: geom.coordinates[0])
    }
}

struct StationProperties: Codable, Equatable {
    let address: String
}

struct Geometry: Codable, Equatable {
    let coordinates: [Double]
}

struct Ballot: Codable, Identifiable, Equatable {
    let ballotPaperId: String
    let ballotTitle: String
    let candidates: [Candidate]?
    let seatsContested: Int
    
    var id: String { ballotPaperId }
    
    enum CodingKeys: String, CodingKey {
        case ballotPaperId = "ballot_paper_id"
        case ballotTitle = "ballot_title"
        case candidates
        case seatsContested = "seats_contested"
    }
    
    init(ballotPaperId: String, ballotTitle: String, candidates: [Candidate]?, seatsContested: Int) {
        self.ballotPaperId = ballotPaperId
        self.ballotTitle = ballotTitle
        self.candidates = candidates
        self.seatsContested = seatsContested
    }
    
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.ballotPaperId = try container.decode(String.self, forKey: .ballotPaperId)
        self.ballotTitle = try container.decode(String.self, forKey: .ballotTitle)
        self.candidates = try container.decodeIfPresent([Candidate].self, forKey: .candidates)
        self.seatsContested = try container.decode(Int.self, forKey: .seatsContested)
    }
}

struct Candidate: Codable, Identifiable, Equatable {
    let person: Person
    let party: Party
    let listPosition: Int?
    let previousPartyAffiliations: [Party]?
    var id: Int { person.ynrId }
    
    enum CodingKeys: String, CodingKey {
        case person, party
        case listPosition = "list_position"
        case previousPartyAffiliations = "previous_party_affiliations"
    }
}

struct Person: Codable, Equatable {
    let ynrId: Int
    let name: String
    
    enum CodingKeys: String, CodingKey {
        case ynrId = "ynr_id"
        case name
    }
}

struct Party: Codable, Equatable {
    let partyId: String
    let partyName: String
    
    enum CodingKeys: String, CodingKey {
        case partyId = "party_id"
        case partyName = "party_name"
    }
}

// MARK: - API Service
class ElectionAPIService {
    private var apiKey: String? {
        valueForAPIKey(named: "ApiKey")
    }
    
    private func valueForAPIKey(named keyname: String) -> String? {
        guard let filePath = Bundle.main.path(forResource: "Secrets", ofType: "plist") else {
            print("Error: Secrets.plist not found.")
            return nil
        }
        let plist = NSDictionary(contentsOfFile: filePath)
        let value = plist?.object(forKey: keyname) as? String
        return value
    }

    func fetchPostcodeData(for postcode: String) async throws -> PostcodeResponse? {
        let sanitizedPostcode = postcode.replacingOccurrences(of: " ", with: "")
        guard var components = URLComponents(string: "https://api.electoralcommission.org.uk/api/v1/postcode/\(sanitizedPostcode)") else {
            throw URLError(.badURL)
        }
        components.queryItems = [
            URLQueryItem(name: "token", value: apiKey)
        ]
        guard let url = components.url else {
            throw URLError(.badURL)
        }
        let (data, _) = try await URLSession.shared.data(from: url)
        
        #if DEBUG
        print("--- API Response (for debugging) ---")
        print(String(data: data, encoding: .utf8) ?? "Could not print data")
        print("-----------------------------------")
        #endif
        
        let response = try JSONDecoder().decode(PostcodeResponse.self, from: data)
        return response
    }
    
    func fetchAddressData(for slug: String) async throws -> PostcodeResponse? {
        guard var components = URLComponents(string: "https://api.electoralcommission.org.uk/api/v1/address/\(slug)/") else {
            throw URLError(.badURL)
        }
        components.queryItems = [
            URLQueryItem(name: "token", value: apiKey)
        ]
        guard let url = components.url else {
            throw URLError(.badURL)
        }
        
        let (data, _) = try await URLSession.shared.data(from: url)
        
        #if DEBUG
        print("--- Address API Response (for debugging) ---")
        print(String(data: data, encoding: .utf8) ?? "Could not print data")
        print("-------------------------------------------")
        #endif
        
        let response = try JSONDecoder().decode(PostcodeResponse.self, from: data)
        return response
    }
    
    func resolveHomeAddress(
        from placemark: CLPlacemark,
        preferredDisplayAddress: String? = nil
    ) async throws -> ResolvedHomeAddress? {
        guard let postcode = placemark.postalCode?.trimmingCharacters(in: .whitespacesAndNewlines),
              !postcode.isEmpty else {
            return nil
        }
        
        let postcodeResponse = try await fetchPostcodeData(for: postcode)
        let addresses = postcodeResponse?.addresses ?? []
        
        let selectedAddress = selectBestAddress(
            from: addresses,
            placemark: placemark,
            preferredDisplayAddress: preferredDisplayAddress
        )
        
        let displayAddress = selectedAddress?.address
            ?? preferredDisplayAddress
            ?? placemark.name
            ?? postcode
        
        return ResolvedHomeAddress(
            displayAddress: displayAddress,
            postcode: postcode,
            slug: selectedAddress?.slug,
            latitude: placemark.location?.coordinate.latitude,
            longitude: placemark.location?.coordinate.longitude
        )
    }
    
    func selectBestAddress(
        from addresses: [ElectionAddress],
        placemark: CLPlacemark?,
        preferredDisplayAddress: String? = nil
    ) -> ElectionAddress? {
        guard !addresses.isEmpty else { return nil }
        
        // First try direct text match against a known display address.
        if let preferredDisplayAddress,
           let directMatch = bestTextMatchAddress(in: addresses, query: preferredDisplayAddress) {
            return directMatch
        }
        
        guard let placemark else { return addresses.first }
        
        let houseNumber = placemark.subThoroughfare?.uppercased() ?? ""
        let street = placemark.thoroughfare?.uppercased() ?? ""
        let placeName = placemark.name?.uppercased() ?? ""
        
        var bestMatch: ElectionAddress?
        var bestScore = Int.min
        
        for address in addresses {
            let full = address.address.uppercased()
            var score = 0
            
            if !houseNumber.isEmpty && full.contains(houseNumber) {
                score += 3
            }
            if !street.isEmpty && full.contains(street) {
                score += 2
            }
            if !placeName.isEmpty && full.contains(placeName) {
                score += 1
            }
            
            if score > bestScore {
                bestScore = score
                bestMatch = address
            }
        }
        
        return bestScore > 0 ? bestMatch : addresses.first
    }
    
    private func bestTextMatchAddress(
        in addresses: [ElectionAddress],
        query: String
    ) -> ElectionAddress? {
        let normalizedQuery = normalizeAddress(query)
        guard !normalizedQuery.isEmpty else { return nil }
        
        var best: ElectionAddress?
        var bestScore = Int.min
        
        for address in addresses {
            let normalizedAddress = normalizeAddress(address.address)
            var score = 0
            
            if normalizedAddress == normalizedQuery {
                score += 100
            }
            if normalizedAddress.contains(normalizedQuery) || normalizedQuery.contains(normalizedAddress) {
                score += 50
            }
            
            // Token overlap as fallback.
            let queryTokens = Set(normalizedQuery.split(separator: " ").map(String.init))
            let addressTokens = Set(normalizedAddress.split(separator: " ").map(String.init))
            let overlap = queryTokens.intersection(addressTokens).count
            score += overlap
            
            if score > bestScore {
                bestScore = score
                best = address
            }
        }
        
        return bestScore > 0 ? best : nil
    }
    
    private func normalizeAddress(_ value: String) -> String {
        let upper = value.uppercased()
        let allowed = CharacterSet.alphanumerics.union(.whitespaces)
        let filteredScalars = upper.unicodeScalars.map { scalar in
            allowed.contains(scalar) ? Character(scalar) : " "
        }
        return String(filteredScalars)
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
    }
}

extension ElectionAPIService: ElectionLookupProviding {}

final class DemoElectionDataSource: ElectionLookupProviding {
    static var defaultHomeAddress: ResolvedHomeAddress {
        DemoDataStore.shared.defaultHomeAddress
    }

    private struct DemoAddressRecord {
        let resolved: ResolvedHomeAddress
        let electionResponse: PostcodeResponse
    }

    private let dataStore = DemoDataStore.shared

    private lazy var recordsBySlug: [String: DemoAddressRecord] = {
        dataStore.records.reduce(into: [:]) { result, record in
            guard let slug = record.resolvedHomeAddress.slug, !slug.isEmpty else { return }
            result[slug] = DemoAddressRecord(
                resolved: record.resolvedHomeAddress,
                electionResponse: record.electionResponse
            )
        }
    }()

    var demoAddresses: [ElectionAddress] {
        recordsBySlug.values
            .map {
                ElectionAddress(
                    address: $0.resolved.displayAddress,
                    postcode: $0.resolved.postcode,
                    slug: $0.resolved.slug ?? "",
                    url: nil
                )
            }
            .sorted { $0.address < $1.address }
    }

    /// Single default address for demo mode (e.g. Swift Student Challenge judging) so the user has one tap to choose.
    var singleDefaultAddressForDemoMode: [ElectionAddress] {
        let r = dataStore.defaultHomeAddress
        return [
            ElectionAddress(
                address: r.displayAddress,
                postcode: r.postcode,
                slug: r.slug ?? "",
                url: nil
            )
        ]
    }

    func addressOptions(matching query: String?) -> [ElectionAddress] {
        guard let query, !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return demoAddresses
        }

        let normalized = normalize(query)
        return demoAddresses.filter {
            normalize($0.address).contains(normalized) ||
            normalize($0.postcode ?? "").contains(normalized)
        }
    }

    func resolvedHomeAddress(for slug: String) -> ResolvedHomeAddress? {
        recordsBySlug[slug]?.resolved
    }

    func fetchPostcodeData(for postcode: String) async throws -> PostcodeResponse? {
        let normalized = normalize(postcode).replacingOccurrences(of: " ", with: "")
        let matchingRecords = recordsBySlug.values.filter {
            normalize($0.resolved.postcode).replacingOccurrences(of: " ", with: "") == normalized
        }

        let matchingAddresses = matchingRecords.map {
            ElectionAddress(
                address: $0.resolved.displayAddress,
                postcode: $0.resolved.postcode,
                slug: $0.resolved.slug ?? "",
                url: nil
            )
        }

        guard !matchingAddresses.isEmpty else { return nil }

        return PostcodeResponse(
            dates: [],
            electoralServices: matchingRecords.first?.electionResponse.electoralServices,
            addressPicker: true,
            addresses: matchingAddresses
        )
    }

    func fetchAddressData(for slug: String) async throws -> PostcodeResponse? {
        recordsBySlug[slug]?.electionResponse
    }

    func selectBestAddress(
        from addresses: [ElectionAddress],
        placemark: CLPlacemark?,
        preferredDisplayAddress: String?
    ) -> ElectionAddress? {
        guard !addresses.isEmpty else { return nil }

        if let preferredDisplayAddress {
            let normalizedPreferred = normalize(preferredDisplayAddress)
            if let exactMatch = addresses.first(where: { normalize($0.address) == normalizedPreferred }) {
                return exactMatch
            }
            if let containsMatch = addresses.first(where: { normalize($0.address).contains(normalizedPreferred) }) {
                return containsMatch
            }
        }

        return addresses.first
    }

    private func normalize(_ value: String) -> String {
        value
            .uppercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .joined(separator: " ")
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
    }
}
