import Foundation

struct DemoElectionRecord: Codable {
    let resolvedHomeAddress: ResolvedHomeAddress
    let electionResponse: PostcodeResponse
}

struct DemoDataBundle: Codable {
    let defaultHomeAddress: ResolvedHomeAddress
    let records: [DemoElectionRecord]
    let candidateDetails: [PersonDetails]
}

final class DemoDataStore {
    static let shared = DemoDataStore()

    let defaultHomeAddress: ResolvedHomeAddress
    let records: [DemoElectionRecord]
    private let candidateDetailsByID: [Int: PersonDetails]

    private init(bundle: Bundle = .main) {
        let payload = Self.loadPayload(from: bundle) ?? Self.fallbackPayload
        self.defaultHomeAddress = payload.defaultHomeAddress
        self.records = payload.records
        self.candidateDetailsByID = Dictionary(payload.candidateDetails.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
    }

    func candidateDetails(for id: Int, fallbackName: String) -> PersonDetails {
        if let details = candidateDetailsByID[id] {
            return details
        }

        return PersonDetails(
            id: id,
            name: fallbackName,
            email: nil,
            gender: nil,
            birthDate: nil,
            thumbnail: nil
        )
    }

    private static func loadPayload(from bundle: Bundle) -> DemoDataBundle? {
        guard let url = bundle.url(forResource: "demo_election_data", withExtension: "json") else {
            print("Error: Could not locate demo_election_data.json in bundle.")
            return nil
        }

        do {
            let data = try Data(contentsOf: url)
            let decoder = JSONDecoder()
            return try decoder.decode(DemoDataBundle.self, from: data)
        } catch {
            print("Error: Failed to decode demo_election_data.json: \(error)")
            return nil
        }
    }

    private static let fallbackPayload = DemoDataBundle(
        defaultHomeAddress: ResolvedHomeAddress(
            displayAddress: "",
            postcode: "",
            slug: nil,
            latitude: nil,
            longitude: nil
        ),
        records: [],
        candidateDetails: []
    )
}
