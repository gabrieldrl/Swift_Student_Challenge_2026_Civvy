//
//  InteractiveComponentView.swift
//  sscc-2026
//

import SwiftUI

/// Renders an interactive lesson component by ID. Add new components here when extending lessons.
struct InteractiveComponentView: View {
    let componentId: String

    var body: some View {
        switch componentId {
        case "house-of-commons-slider":
            HouseOfCommonsView()
        case "fptp-vs-pr-flourish":
            FPTPvsPRFlourishView()
        default:
            Text("Unknown component: \(componentId)")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }
}

#Preview("House of Commons") {
    InteractiveComponentView(componentId: "house-of-commons-slider")
}

#Preview("Unknown") {
    InteractiveComponentView(componentId: "unknown")
}
