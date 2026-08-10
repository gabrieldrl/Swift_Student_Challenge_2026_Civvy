//
//  ElectionLogisticsView.swift
//  sscc-2026
//
//  Created by Gabriel Lam on 12/10/2025.
//

import SwiftUI
import CoreLocation

struct ElectionLogisticsView: View {
    // This view receives all the data it needs to display.
    let election: ElectionDate
    let electoralServices: ElectoralServices?
    let pollingStationURL: URL?
    
    @Environment(\.dismiss) var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 20) {
                    pollingStationSection()
                    electoralServicesSection()
                    
                    if let url = pollingStationURL {
                        Link(destination: url) {
                            Label("Electoral Commission Website", systemImage: "safari.fill")
                                .fontWeight(.semibold)
                                .frame(maxWidth: .infinity)
                                .padding()
                        }
                        .buttonStyle(.bordered)
                        .accessibilityLabel("Open Electoral Commission website in Safari")
                    }
                }
                .padding()
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("Election Details")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .accessibilityHint("Closes election logistics.")
                }
            }
        }
    }
    
    @ViewBuilder
    private func pollingStationSection() -> some View {
        VStack(alignment: .leading) {
            Text("Your Polling Station")
                .font(.headline)
                .padding([.horizontal, .top])
            
            VStack(alignment: .leading, spacing: 8) {
                if election.pollingStation.pollingStationKnown, let station = election.pollingStation.station {
                    Text(station.properties.address)
                        .fontWeight(.semibold)
                    if let coordinate = station.coordinate {
                        Text("Coordinates: \(coordinate.latitude), \(coordinate.longitude)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Text("Polling station information not available for this election.")
                        .foregroundStyle(.secondary)
                }
            }
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(uiColor: .secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
    }
    
    @ViewBuilder
    private func electoralServicesSection() -> some View {
        if let services = electoralServices {
            VStack(alignment: .leading) {
                Text("Electoral Services")
                    .font(.headline)
                    .padding([.horizontal, .top])
                
                VStack(alignment: .leading, spacing: 12) {
                    Text(services.name)
                        .fontWeight(.semibold)
                    if let email = services.email, let url = URL(string: "mailto:\(email)") {
                        Link(destination: url) { Label(email, systemImage: "envelope.fill") }
                    }
                    if let phone = services.phone, let url = URL(string: "tel:\(phone.filter("0123456789".contains))") {
                        Link(destination: url) { Label(phone, systemImage: "phone.fill") }
                    }
                    if let website = services.website, let url = URL(string: website) {
                        Link(destination: url) { Label("Visit Website", systemImage: "safari.fill") }
                            .accessibilityLabel("Open electoral services website in Safari")
                    }
                }
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(uiColor: .secondarySystemGroupedBackground))
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }
        }
    }
}
