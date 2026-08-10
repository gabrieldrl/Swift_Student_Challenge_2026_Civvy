//
//  Item.swift
//  sscc-2026
//
//  Created by Gabriel Lam on 11/10/2025.
//

import Foundation
import SwiftData

@Model
final class Item {
    var timestamp: Date
    
    init(timestamp: Date) {
        self.timestamp = timestamp
    }
}
