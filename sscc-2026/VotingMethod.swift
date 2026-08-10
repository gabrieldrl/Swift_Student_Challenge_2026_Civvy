//
//  VotingMethod.swift
//  sscc-2026
//
//  Created by Gabriel Lam on 12/10/2025.
//

import Foundation
import SwiftUI

enum VotingMethod: String, CaseIterable, Identifiable, Codable {
    case inPerson = "In Person"
    case byPost = "By Post"
    
    var id: Self { self }
    
    var iconName: String {
        switch self {
        case .inPerson: return "person.crop.circle.badge.checkmark"
        case .byPost: return "envelope.fill"
        }
    }
}

// MARK: - Shared party display helpers

enum PartyAppearance {
    nonisolated static func color(for partyName: String) -> Color {
        let name = partyName.lowercased()
        if name.contains("labour") { return .red }
        if name.contains("liberal democrat") { return .orange }
        if name.contains("green") { return .green }
        if name.contains("conservative") { return .blue }
        if name.contains("reform") { return .cyan }
        return .gray
    }
    
    nonisolated static func logoAssetName(for partyName: String) -> String {
        let name = partyName.lowercased()
        if name.contains("labour") { return "labour-logo" }
        if name.contains("liberal democrat") { return "lib-dem-logo" }
        if name.contains("green") { return "green-logo" }
        if name.contains("conservative") { return "conservative-logo" }
        if name.contains("reform") { return "reform-uk-logo" }
        return ""
    }
}

// MARK: - Shared date formatting

enum ElectionDateFormatting {
    private static let isoFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()
    
    private static let displayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .long
        f.timeStyle = .none
        return f
    }()
    
    static func parse(_ isoString: String) -> Date? {
        isoFormatter.date(from: isoString)
    }
    
    static func displayString(from isoString: String) -> String {
        guard let date = parse(isoString) else { return isoString }
        return displayFormatter.string(from: date)
    }
}
