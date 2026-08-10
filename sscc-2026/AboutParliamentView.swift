//
//  AboutParliamentView.swift
//  sscc-2026
//
//  Created by Gabriel Lam on 11/10/2025.
//

import SwiftUI

struct AboutParliamentView: View {
    var body: some View {
        // All your home screen content goes here
        VStack(spacing: 20) {
            Image(systemName: "hand.wave.fill")
                .font(.system(size: 60))
                .foregroundStyle(.blue)
                .accessibilityHidden(true)
            
            Text("Your guide to voting and democracy in the UK")
                .font(.title2)
                .fontWeight(.semibold)
                .multilineTextAlignment(.center)
                .padding(.horizontal)
        }
    }
}
