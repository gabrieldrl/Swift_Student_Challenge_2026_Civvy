//
//  ElectionDetailsView.swift
//  sscc-2026
//
//  Created by Gabriel Lam on 12/10/2025.
//

import SwiftUI
import CoreLocation
import SwiftData

// --- Codable structs to model the API response ---
struct PersonDetails: Codable {
    let id: Int
    let name: String
    let email: String?
    let gender: String?
    let birthDate: String?
    let thumbnail: String?
}

enum DemoCandidateDetailsProvider {
    static func details(for id: Int, fallbackName: String) -> PersonDetails {
        DemoDataStore.shared.candidateDetails(for: id, fallbackName: fallbackName)
    }
}

struct PickCandidateView: View {
    @EnvironmentObject var userDataStore: UserDataStore
    
    let election: ElectionDate
    
    @Environment(\.dismiss) var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 20) {
                    ForEach(election.ballots) { ballot in
                        VStack(alignment: .leading) {
                            Text("\(ballot.ballotTitle) (\(ballot.seatsContested) seat\(ballot.seatsContested > 1 ? "s" : ""))")
                                .font(.headline)
                                .padding([.horizontal, .top])
                            
                            VStack(spacing: 0) {
                                if let candidates = ballot.candidates, !candidates.isEmpty {
                                    ForEach(candidates) { candidate in
                                        CandidateRow(
                                            candidate: candidate,
                                            ballotPaperId: ballot.ballotPaperId,
                                            isSelected: userDataStore.currentElectionChoice?.pickedCandidateId == candidate.id
                                        )
                                        
                                        if candidate.id != candidates.last?.id {
                                            Divider()
                                        }
                                    }
                                } else {
                                    Text("Candidate information is not yet available for this ballot.")
                                        .foregroundStyle(.secondary)
                                        .padding()
                                }
                            }
                            .background(Color(uiColor: .secondarySystemGroupedBackground))
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                        }
                    }
                }
                .padding()
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("Pick Your Candidate")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .accessibilityHint("Saves your candidate choice and closes.")
                }
            }
            .onAppear {
                if let ballotId = election.ballots.first?.ballotPaperId {
                    userDataStore.fetchChoice(for: ballotId)
                }
            }
        }
    }
}

private struct CandidateRow: View {
    @EnvironmentObject var userDataStore: UserDataStore
    let candidate: Candidate
    let ballotPaperId: String
    let isSelected: Bool
    
    @State private var personDetails: PersonDetails? = nil
    @State private var isLoading = true

    var body: some View {
        Button {
            userDataStore.updatePickedCandidate(for: ballotPaperId, candidate: candidate)
        } label: {
        HStack(spacing: 12) {
            // --- COLUMN 1: Selection Checkmark ---
            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                .font(.title)
                .foregroundStyle(isSelected ? .blue : .secondary)
                .accessibilityHidden(true)
            
            // --- COLUMN 2: Profile Photo ---
            AsyncImage(url: URL(string: personDetails?.thumbnail ?? "")) { image in
                image.resizable()
                    .aspectRatio(contentMode: .fill)
            } placeholder: {
                Image(systemName: "person.circle.fill")
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .foregroundStyle(Color(uiColor: .systemGray4))
            }
            .frame(width: 50, height: 50)
            .clipShape(Circle())
            .accessibilityHidden(true)
            
            // --- COLUMN 3: Main Candidate Info ---
            VStack(alignment: .leading, spacing: 4) {
                Text(candidate.person.name)
                    .font(.headline)
                
                if isLoading {
                    ProgressView()
                } else if let details = personDetails {
                    HStack(alignment: .top, spacing: 20) {
                        VStack(alignment: .leading) {
                            Text(candidate.party.partyName)
                            if let email = details.email, !email.isEmpty, let url = URL(string: "mailto:\(email)") {
                                Link(email, destination: url)
                                    .lineLimit(1)
                            }
                        }
                        
                        VStack(alignment: .leading) {
                            if let age = calculateAge(from: details.birthDate) {
                                Text("Age: \(age)")
                            }
                            if let gender = details.gender, !gender.isEmpty {
                                Text(gender.capitalized)
                            }
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }
            
            Spacer()
            
            // --- COLUMN 4: Party Logo ---
            let logo = PartyAppearance.logoAssetName(for: candidate.party.partyName)
            if !logo.isEmpty {
                Image(logo)
                    .resizable()
                    .renderingMode(.original)
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 40, height: 40)
                    .accessibilityHidden(true)
            } else {
                Circle()
                    .fill(Color(uiColor: .systemGray5))
                    .frame(width: 40, height: 40)
                    .accessibilityHidden(true)
            }
        }
        .padding()
        .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(candidate.person.name), \(candidate.party.partyName). \(isSelected ? "Selected." : "Not selected.")")
        .accessibilityHint("Double tap to select this candidate.")
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
        .task {
            await fetchCandidateInfo()
        }
    }
    
    private func fetchCandidateInfo() async {
        guard personDetails == nil else {
            isLoading = false
            return
        }

        if UserDefaults.standard.bool(forKey: UserDataStore.demoModeDefaultsKey) {
            self.personDetails = DemoCandidateDetailsProvider.details(
                for: candidate.person.ynrId,
                fallbackName: candidate.person.name
            )
            isLoading = false
            return
        }
        
        let baseURL = "https://candidates.democracyclub.org.uk/api/v0.9"
        let urlString = "\(baseURL)/persons/\(candidate.person.ynrId)/"
        
        guard let url = URL(string: urlString) else {
            print("Error: Invalid URL for person \(candidate.person.ynrId)")
            isLoading = false
            return
        }
        
        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            let decoder = JSONDecoder()
            decoder.keyDecodingStrategy = .convertFromSnakeCase
            self.personDetails = try decoder.decode(PersonDetails.self, from: data)
        } catch {
            print("Error fetching or decoding person \(candidate.person.ynrId): \(error)")
        }
        isLoading = false
    }
    
    private func calculateAge(from birthYearString: String?) -> Int? {
        guard let yearString = birthYearString, let birthYear = Int(yearString) else { return nil }
        let currentYear = Calendar.current.component(.year, from: Date())
        return currentYear - birthYear
    }
    
}

#Preview {
    let candidate1 = Candidate(person: Person(ynrId: 10692, name: "Chris Hoare"), party: Party(partyId: "party:7931", partyName: "Reform UK"), listPosition: nil, previousPartyAffiliations: nil)
    let candidate2 = Candidate(person: Person(ynrId: 48679, name: "Keir Starmer"), party: Party(partyId: "party:22", partyName: "Labour Party"), listPosition: nil, previousPartyAffiliations: nil)
    let ballot = Ballot(ballotPaperId: "456", ballotTitle: "Example Ballot", candidates: [candidate1, candidate2], seatsContested: 1)
    let previewElection = ElectionDate(date: "2025-10-30", ballots: [ballot], pollingStation: PollingStation(pollingStationKnown: false, station: nil))
    
    return PickCandidateView(election: previewElection)
        .environmentObject(UserDataStore(modelContext: try! ModelContainer(for: UserProfile.self, ElectionChoice.self).mainContext))
}
