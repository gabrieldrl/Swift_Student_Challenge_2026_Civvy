//
//  QuizModels.swift
//  sscc-2026
//
//  Created by Gabriel Lam on 12/10/2025.
//

import Foundation

struct QuizQuestion: Codable, Identifiable {
    let id: Int
    let category: String
    let questionText: String
    let labourScore: Int
    let libDemScore: Int
    let greenScore: Int
    let reformScore: Int
    let conservativeScore: Int
    let simpleExplanation: String
    let howItAffectsYou: String
    let sources: String
    let detailedContext: String
    
    enum CodingKeys: String, CodingKey {
        case id = "Question_Number"
        case category = "Category"
        case questionText = "Question_Text"
        case labourScore = "Labour_Score"
        case libDemScore = "LibDem_Score"
        case greenScore = "Green_Score"
        case reformScore = "Reform_Score"
        case conservativeScore = "Conservative_Score"
        case simpleExplanation = "Simple_Explanation"
        case howItAffectsYou = "How_It_Affects_You"
        case sources = "Sources"
        case detailedContext = "Detailed_Context"
    }
    
    init(id: Int, category: String, questionText: String, labourScore: Int, libDemScore: Int, greenScore: Int, reformScore: Int, conservativeScore: Int, simpleExplanation: String, howItAffectsYou: String, sources: String, detailedContext: String) {
        self.id = id
        self.category = category
        self.questionText = questionText
        self.labourScore = labourScore
        self.libDemScore = libDemScore
        self.greenScore = greenScore
        self.reformScore = reformScore
        self.conservativeScore = conservativeScore
        self.simpleExplanation = simpleExplanation
        self.howItAffectsYou = howItAffectsYou
        self.sources = sources
        self.detailedContext = detailedContext
    }
    
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        
        id = try container.decode(Int.self, forKey: .id)
        category = try container.decode(String.self, forKey: .category)
        questionText = try container.decode(String.self, forKey: .questionText)
        simpleExplanation = try container.decode(String.self, forKey: .simpleExplanation)
        howItAffectsYou = try container.decode(String.self, forKey: .howItAffectsYou)
        sources = try container.decode(String.self, forKey: .sources)
        detailedContext = try container.decode(String.self, forKey: .detailedContext)
        
        func decodeScore(forKey key: CodingKeys) throws -> Int {
            if let intValue = try? container.decode(Int.self, forKey: key) {
                return intValue
            }
            if let stringValue = try? container.decode(String.self, forKey: key) {
                return Int(stringValue) ?? 0
            }
            return 0
        }
        
        labourScore = try decodeScore(forKey: .labourScore)
        libDemScore = try decodeScore(forKey: .libDemScore)
        greenScore = try decodeScore(forKey: .greenScore)
        reformScore = try decodeScore(forKey: .reformScore)
        conservativeScore = try decodeScore(forKey: .conservativeScore)
    }
}
