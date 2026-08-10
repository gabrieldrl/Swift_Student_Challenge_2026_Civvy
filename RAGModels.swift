//
//  RAGModels.swift
//  sscc-2026
//
//  Created by Gabriel Lam on 15/10/2025.
//

import Foundation

// This struct is now shared between the app and the processor tool.
// We add Codable conformance to easily save/load it as JSON.
struct VectorChunk: Codable {
    let text: String
    let embedding: [Float]
    let source: String
}
