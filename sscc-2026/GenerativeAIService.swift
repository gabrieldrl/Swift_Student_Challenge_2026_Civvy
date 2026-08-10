//
//  GenerativeAIService.swift
//  sscc-2026
//
//  Created by Gabriel Lam on 12/10/2025.
//

import Foundation
import FoundationModels
import Combine
import NaturalLanguage

// --- The custom on-device text embedding helper using NaturalLanguage ---
struct TextEmbeddingResult { let vector: [Float] }
enum TextEmbedderError: Error { case embeddingUnavailable(String) }

struct TextEmbedder {
    static let shared = TextEmbedder()
    private init() {}
    
    func embedding(for text: String) async throws -> TextEmbeddingResult {
        guard let embedding = NLEmbedding.sentenceEmbedding(for: .english) else {
            #if targetEnvironment(simulator)
            throw TextEmbedderError.embeddingUnavailable("On-device embeddings are not available in the iOS Simulator. Please run on a physical device.")
            #else
            throw TextEmbedderError.embeddingUnavailable("The on-device embedding model could not be loaded. It may still be downloading.")
            #endif
        }
        
        guard let vectorDoubles = embedding.vector(for: text) else {
            throw TextEmbedderError.embeddingUnavailable("Failed to generate a vector for the given text. The text might be empty or invalid.")
        }
        
        let vector = vectorDoubles.map { Float($0) }
        return TextEmbeddingResult(vector: vector)
    }
    
    func embeddings(for texts: [String]) async throws -> [TextEmbeddingResult] {
        try await withThrowingTaskGroup(of: (index: Int, result: TextEmbeddingResult).self, returning: [TextEmbeddingResult].self) { group in
            for (index, text) in texts.enumerated() {
                group.addTask {
                    let result = try await self.embedding(for: text)
                    return (index, result)
                }
            }
            var resultsByIndex: [(index: Int, result: TextEmbeddingResult)] = []
            resultsByIndex.reserveCapacity(texts.count)
            for try await pair in group {
                resultsByIndex.append(pair)
            }
            resultsByIndex.sort { $0.index < $1.index }
            return resultsByIndex.map { $0.result }
        }
    }
}

private enum PartyCatalog {
    static let displayById: [String: String] = [
        "labour": "Labour",
        "reform": "Reform UK",
        "conservative": "Conservative",
        "libdem": "Liberal Democrats",
        "green": "Green"
    ]
    
    static let aliasToId: [(alias: String, id: String)] = [
        ("labour", "labour"),
        ("labor", "labour"),
        ("reform uk", "reform"),
        ("reform", "reform"),
        ("conservatives", "conservative"),
        ("conservative", "conservative"),
        ("tories", "conservative"),
        ("tory", "conservative"),
        ("liberal democrats", "libdem"),
        ("liberal democrat", "libdem"),
        ("lib dems", "libdem"),
        ("lib dem", "libdem"),
        ("green party", "green"),
        ("greens", "green"),
        ("green", "green")
    ]
    
    static func canonicalId(from value: String) -> String? {
        let lower = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if displayById[lower] != nil {
            return lower
        }
        for entry in aliasToId where lower.contains(entry.alias) {
            return entry.id
        }
        return nil
    }
    
    static func displayName(fromPartyId id: String?) -> String? {
        guard let id else { return nil }
        return displayById[id]
    }
    
    static func normalizedDisplayName(from value: String) -> String? {
        guard let id = canonicalId(from: value) else { return nil }
        return displayById[id]
    }
}

struct KnowledgePolicyArea: Codable, Sendable {
    let id: String
    let label: String
}

struct KnowledgeTopic: Codable, Sendable {
    let topicId: String
    let label: String
    let policyArea: String
    let aliases: [String]?
}

struct KnowledgeSource: Codable, Sendable {
    let sourceId: String
    let title: String
    let url: String
    let publisher: String?
    let publishedAt: String?
}

struct KnowledgeSourceRef: Codable, Sendable {
    let refId: String
    let sourceId: String
    let evidenceSnippet: String
}

struct KnowledgeChunk: Codable, Sendable {
    let chunkId: String
    let party: String?
    let policyArea: String?
    let topicIds: [String]
    let text: String
    let keywords: [String]?
    let confidence: Double?
    let sourceRefs: [KnowledgeSourceRef]
    let citationMap: [String: [String]]?
    let embeddingRef: String
    let updatedAt: String?
    let createdAt: String?
}

struct KnowledgeBaseDocument: Codable, Sendable {
    let schemaVersion: String
    let generatedAt: String
    let policyAreas: [KnowledgePolicyArea]
    let topics: [KnowledgeTopic]
    let sources: [KnowledgeSource]
    let chunks: [KnowledgeChunk]
}

struct KnowledgeEmbeddingEntry: Codable, Sendable {
    let embeddingRef: String
    let vector: [Float]
}

struct KnowledgeEmbeddingsDocument: Codable, Sendable {
    let schemaVersion: String
    let generatedAt: String
    let embeddingModel: String?
    let embeddingDimension: Int?
    let vectors: [KnowledgeEmbeddingEntry]
}

struct KnowledgeSchemaManifest: Codable, Sendable {
    let schemaVersion: String
    let knowledgeBaseFile: String
    let embeddingsFile: String
    let knowledgeBaseSha256: String?
    let embeddingsSha256: String?
    let generatedAt: String?
}

struct KnowledgeTaxonomySnapshot: Sendable {
    let policyAreas: [KnowledgePolicyArea]
    let topics: [KnowledgeTopic]
    let partyDisplayNames: [String]
}

struct PlannerRetrievalPreviewChunk: Sendable {
    let chunkId: String
    let source: String
    let text: String
    let sourceLinks: [PlannerSourceLink]
}

struct PlannerSourceLink: Identifiable, Sendable, Hashable {
    let sourceId: String
    let title: String
    let url: String
    
    var id: String { "\(sourceId)|\(url)" }
}

struct PlannerRetrievalPreviewRun: Identifiable, Sendable {
    let id: String
    let party: String?
    let query: String
    let topicIds: [String]
    let chunks: [PlannerRetrievalPreviewChunk]
}

struct PlannerRetrievalPreview: Sendable {
    let plannerJSON: String
    let runs: [PlannerRetrievalPreviewRun]
    let dedupedChunks: [PlannerRetrievalPreviewChunk]
    let step5SelectionJSON: String
    let step6Response: String
    let step6Sources: [PlannerSourceLink]
}

struct PlannerRetrievalPreviewResult: Sendable {
    let preview: PlannerRetrievalPreview?
    let rawError: String?
    
    static func success(_ preview: PlannerRetrievalPreview) -> PlannerRetrievalPreviewResult {
        PlannerRetrievalPreviewResult(preview: preview, rawError: nil)
    }
    
    static func failure(_ rawError: String) -> PlannerRetrievalPreviewResult {
        PlannerRetrievalPreviewResult(preview: nil, rawError: rawError)
    }
}

struct VectorChunk: Codable, Sendable {
    let chunkId: String
    let text: String
    let embedding: [Float]
    let source: String
    let party: String?
    let policyArea: String?
    let topicIds: [String]
    let keywords: [String]
    let sourceRefs: [KnowledgeSourceRef]
    let confidence: Double?
}


@MainActor
class OnDeviceVectorStore {
    static let shared = OnDeviceVectorStore()
    static let defaultDatabaseName = "knowledge_base"
    
    private var chunks: [VectorChunk] = []
    private var indexedChunks: [IndexedChunk] = []
    private var tokenDocumentFrequency: [String: Int] = [:]
    private var policyAreas: [KnowledgePolicyArea] = []
    private var topics: [KnowledgeTopic] = []
    private var sourcesById: [String: KnowledgeSource] = [:]
    private var policyAreaLabelById: [String: String] = [:]
    private var topicLabelById: [String: String] = [:]
    
    private let rrfConstant = 60.0
    private let retrievalTopKPerSubquery = 36
    private let defaultSchemaFileName = "knowledge_schema_version"
    
    private init() {}
    
    private struct IndexedChunk {
        let chunk: VectorChunk
        let lowerText: String
        let tokenCounts: [String: Int]
        let uniqueTokens: Set<String>
        let keywordSet: Set<String>
        let topicSet: Set<String>
    }
    
    private struct ChunkScore {
        let index: Int
        var denseScore: Double = 0
        var lexicalScore: Double = 0
        var fusedScore: Double = 0
    }
    
    private let stopWords: Set<String> = [
        "a", "an", "and", "any", "are", "as", "at", "be", "between", "both", "by",
        "can", "do", "for", "from", "how", "in", "into", "is", "it", "its", "of",
        "on", "or", "s", "that", "the", "their", "them", "these", "they", "this",
        "to", "what", "which", "who", "why", "with", "would"
    ]
    
    func taxonomySnapshot() -> KnowledgeTaxonomySnapshot {
        KnowledgeTaxonomySnapshot(
            policyAreas: policyAreas,
            topics: topics,
            partyDisplayNames: PartyCatalog.displayById.values.sorted()
        )
    }
    
    func sourceURL(for sourceId: String) -> String? {
        sourcesById[sourceId]?.url
    }
    
    func sourceTitle(for sourceId: String) -> String? {
        sourcesById[sourceId]?.title
    }
    
    func policyAreaLabel(for policyAreaId: String?) -> String? {
        guard let policyAreaId else { return nil }
        return policyAreaLabelById[policyAreaId.lowercased()]
    }
    
    func topicLabel(for topicId: String) -> String? {
        topicLabelById[topicId.lowercased()]
    }
    
    func loadFromBundle(jsonFileName: String) {
        guard chunks.isEmpty else {
            print("Vector store already loaded.")
            return
        }
        
        print("Loading structured knowledge base...")
        
        let manifest = loadBundledJSON(KnowledgeSchemaManifest.self, resourceName: defaultSchemaFileName)
        let manifestKnowledgeBaseName = manifest?.knowledgeBaseFile.replacingOccurrences(of: ".json", with: "")
        let manifestEmbeddingsName = manifest?.embeddingsFile.replacingOccurrences(of: ".json", with: "")
        
        let knowledgeBaseCandidates = uniqueStringsPreservingOrder([
            manifestKnowledgeBaseName,
            jsonFileName,
            "knowledge_base",
            "knowledge_base_2026_phase1_added"
        ].compactMap { $0 })
        
        let embeddingCandidates = uniqueStringsPreservingOrder([
            manifestEmbeddingsName,
            "knowledge_embeddings"
        ].compactMap { $0 })
        
        guard let knowledgeBaseLoad = loadFirstBundledJSON(
            KnowledgeBaseDocument.self,
            resourceNames: knowledgeBaseCandidates
        ) else {
            let available = bundleJSONResourceNames()
                .filter { $0.contains("knowledge") || $0.contains("vector") }
                .sorted()
            print("Error: Could not load structured knowledge base. Tried: \(knowledgeBaseCandidates). Available JSON resources: \(available)")
            return
        }
        
        guard let embeddingLoad = loadFirstBundledJSON(
            KnowledgeEmbeddingsDocument.self,
            resourceNames: embeddingCandidates
        ) else {
            let available = bundleJSONResourceNames()
                .filter { $0.contains("knowledge") || $0.contains("vector") }
                .sorted()
            print("Error: Could not load embeddings file. Tried: \(embeddingCandidates). Available JSON resources: \(available)")
            return
        }
        
        let knowledgeBase = knowledgeBaseLoad.value
        let embeddings = embeddingLoad.value
        print("Using knowledge file '\(knowledgeBaseLoad.resource).json' and embeddings file '\(embeddingLoad.resource).json'.")
        
        let vectorByRef = Dictionary(uniqueKeysWithValues: embeddings.vectors.map { ($0.embeddingRef, $0.vector) })
        let sources = Dictionary(uniqueKeysWithValues: knowledgeBase.sources.map { ($0.sourceId, $0) })
        
        var loadedChunks: [VectorChunk] = []
        loadedChunks.reserveCapacity(knowledgeBase.chunks.count)
        var skippedCount = 0
        
        for rawChunk in knowledgeBase.chunks {
            if isTestKnowledgeChunk(rawChunk) {
                continue
            }
            
            guard let vector = vectorByRef[rawChunk.embeddingRef], !vector.isEmpty else {
                skippedCount += 1
                continue
            }
            
            let sourceLabel = buildSourceLabel(for: rawChunk, sources: sources)
            loadedChunks.append(
                VectorChunk(
                    chunkId: rawChunk.chunkId,
                    text: rawChunk.text,
                    embedding: vector,
                    source: sourceLabel,
                    party: rawChunk.party,
                    policyArea: rawChunk.policyArea,
                    topicIds: rawChunk.topicIds,
                    keywords: rawChunk.keywords ?? [],
                    sourceRefs: rawChunk.sourceRefs,
                    confidence: rawChunk.confidence
                )
            )
        }
        
        chunks = loadedChunks
        policyAreas = knowledgeBase.policyAreas
        topics = knowledgeBase.topics
        sourcesById = sources
        policyAreaLabelById = Dictionary(
            uniqueKeysWithValues: knowledgeBase.policyAreas.map { ($0.id.lowercased(), $0.label) }
        )
        topicLabelById = Dictionary(
            uniqueKeysWithValues: knowledgeBase.topics.map { ($0.topicId.lowercased(), $0.label) }
        )
        indexedChunks = loadedChunks.map(indexChunk)
        rebuildDocumentFrequencies()
        
        print("Successfully loaded \(chunks.count) chunks with embeddings (\(skippedCount) skipped).")
    }
    
    func unloadVectorStore() {
        guard !chunks.isEmpty else { return }
        chunks = []
        indexedChunks = []
        tokenDocumentFrequency = [:]
        policyAreas = []
        topics = []
        sourcesById = [:]
        policyAreaLabelById = [:]
        topicLabelById = [:]
        print("Unloaded vector database from memory.")
    }
    
    func isLoaded() -> Bool {
        !chunks.isEmpty
    }
    
    func findSimilarChunks(
        to query: String,
        limit: Int,
        partyFilter: String? = nil,
        policyAreaFilter: String? = nil,
        topicFilters: [String] = []
    ) async -> [VectorChunk] {
        guard !indexedChunks.isEmpty else {
            return []
        }
        
        let boundedLimit = max(3, min(limit, 18))
        let normalizedTopics = Set(topicFilters.map { $0.lowercased() })
        let searchableIndices = searchableChunkIndices(
            partyFilter: partyFilter,
            policyAreaFilter: policyAreaFilter,
            topicFilters: normalizedTopics
        )
        
        guard !searchableIndices.isEmpty else {
            print("No chunks matched retrieval scope.")
            return []
        }
        
        print(
            "RAG retrieval scope: party=\(partyFilter ?? "none") policyArea=\(policyAreaFilter ?? "none") topics=\(Array(normalizedTopics).sorted()) candidates=\(searchableIndices.count)"
        )
        
        var scoreByIndex: [Int: ChunkScore] = [:]

        let denseRanking = await denseRanking(for: query, indices: searchableIndices)
        let lexicalRanking = lexicalRanking(for: query, indices: searchableIndices)
        
        for (rank, item) in denseRanking.prefix(retrievalTopKPerSubquery).enumerated() {
            var existing = scoreByIndex[item.index] ?? ChunkScore(index: item.index)
            existing.denseScore = max(existing.denseScore, Double(item.score))
            existing.fusedScore += 1.0 / (rrfConstant + Double(rank + 1))
            scoreByIndex[item.index] = existing
        }
        
        for (rank, item) in lexicalRanking.prefix(retrievalTopKPerSubquery).enumerated() {
            var existing = scoreByIndex[item.index] ?? ChunkScore(index: item.index)
            existing.lexicalScore = max(existing.lexicalScore, item.score)
            existing.fusedScore += 0.85 / (rrfConstant + Double(rank + 1))
            scoreByIndex[item.index] = existing
        }
        
        guard !scoreByIndex.isEmpty else {
            print("No retrievable chunks after scoring.")
            return []
        }
        
        let rankedIndices = scoreByIndex.values.sorted {
            if $0.fusedScore == $1.fusedScore {
                let lhsTieBreak = $0.denseScore + $0.lexicalScore
                let rhsTieBreak = $1.denseScore + $1.lexicalScore
                return lhsTieBreak > rhsTieBreak
            }
            return $0.fusedScore > $1.fusedScore
        }
        .map(\.index)
        
        return Array(rankedIndices.prefix(boundedLimit)).map { indexedChunks[$0].chunk }
    }
    
    private func denseRanking(for query: String, indices: [Int]) async -> [(index: Int, score: Float)] {
        guard let queryEmbedding = try? await TextEmbedder.shared.embedding(for: query) else {
            return []
        }
        
        let scored = indices.map { index in
            (index: index, score: cosineSimilarity(a: queryEmbedding.vector, b: indexedChunks[index].chunk.embedding))
        }
        .sorted { $0.score > $1.score }
        
        return Array(scored.prefix(retrievalTopKPerSubquery))
    }
    
    private func lexicalRanking(for query: String, indices: [Int]) -> [(index: Int, score: Double)] {
        let queryTokens = meaningfulTokens(from: query)
        guard !queryTokens.isEmpty else {
            return []
        }
        
        let totalDocuments = Double(max(indexedChunks.count, 1))
        var scored: [(index: Int, score: Double)] = []
        
        for index in indices {
            let candidate = indexedChunks[index]
            var score = 0.0
            
            for token in queryTokens {
                guard let tf = candidate.tokenCounts[token], tf > 0 else { continue }
                let df = Double(tokenDocumentFrequency[token] ?? 1)
                let idf = log(1.0 + totalDocuments / (df + 1.0))
                score += Double(tf) * idf
                if candidate.keywordSet.contains(token) {
                    score += 0.35
                }
            }
            
            if score == 0 {
                continue
            }
            scored.append((index: index, score: score))
        }
        
        return scored.sorted { $0.score > $1.score }
    }

    private func searchableChunkIndices(
        partyFilter: String?,
        policyAreaFilter: String?,
        topicFilters: Set<String>
    ) -> [Int] {
        var baseIndices = Array(indexedChunks.indices)
        
        let partyFilters = parsePartyFilters(from: partyFilter)
        if !partyFilters.isEmpty {
            print("Applying party filter: '\(partyFilters)'")
            let partySet = Set(partyFilters)
            baseIndices = baseIndices.filter { idx in
                guard let partyId = indexedChunks[idx].chunk.party else { return false }
                return partySet.contains(partyId)
            }
        }
        
        if let policyAreaFilter, !policyAreaFilter.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let normalizedPolicyArea = policyAreaFilter.lowercased()
            print("Applying policy area filter: '\(normalizedPolicyArea)'")
            baseIndices = baseIndices.filter { idx in
                indexedChunks[idx].chunk.policyArea?.lowercased() == normalizedPolicyArea
            }
        }
        
        if !topicFilters.isEmpty {
            print("Applying topic filters: '\(Array(topicFilters).sorted())'")
            baseIndices = baseIndices.filter { idx in
                !indexedChunks[idx].topicSet.isDisjoint(with: topicFilters)
            }
        }
        return baseIndices
    }
    
    private func parsePartyFilters(from filter: String?) -> [String] {
        guard let filter, !filter.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return []
        }
        
        let normalized = filter
            .replacingOccurrences(of: "&", with: ",")
            .replacingOccurrences(of: " and ", with: ",", options: .caseInsensitive)
            .replacingOccurrences(of: "/", with: ",")
        
        let parsed = normalized
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .compactMap(PartyCatalog.canonicalId(from:))
        
        return uniqueStringsPreservingOrder(parsed)
    }
    
    private func meaningfulTokens(from text: String) -> [String] {
        let rawTokens = text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        return rawTokens.filter { token in
            token.count > 2 && !stopWords.contains(token)
        }
    }
    
    private func tokenCounts(for text: String) -> [String: Int] {
        var counts: [String: Int] = [:]
        for token in meaningfulTokens(from: text) {
            counts[token, default: 0] += 1
        }
        return counts
    }
    
    private func indexChunk(_ chunk: VectorChunk) -> IndexedChunk {
        let lowerText = chunk.text.lowercased()
        let counts = tokenCounts(for: chunk.text)
        let uniqueTokens = Set(counts.keys)
        let keywordSet = Set(chunk.keywords.map { $0.lowercased() })
        let topicSet = Set(chunk.topicIds.map { $0.lowercased() })
        return IndexedChunk(
            chunk: chunk,
            lowerText: lowerText,
            tokenCounts: counts,
            uniqueTokens: uniqueTokens,
            keywordSet: keywordSet,
            topicSet: topicSet
        )
    }
    
    private func rebuildDocumentFrequencies() {
        var frequencies: [String: Int] = [:]
        for chunk in indexedChunks {
            for token in chunk.uniqueTokens {
                frequencies[token, default: 0] += 1
            }
        }
        tokenDocumentFrequency = frequencies
    }
    
    private func isTestKnowledgeChunk(_ chunk: KnowledgeChunk) -> Bool {
        let lowerChunkId = chunk.chunkId.lowercased()
        if lowerChunkId.contains("test_knowledge") || lowerChunkId.contains("test_chunk") {
            return true
        }
        return chunk.sourceRefs.contains { $0.sourceId.lowercased().contains("test_knowledge") }
    }
    
    private func buildSourceLabel(for chunk: KnowledgeChunk, sources: [String: KnowledgeSource]) -> String {
        let partyLabel = PartyCatalog.displayName(fromPartyId: chunk.party)
        let firstSourceTitle = chunk.sourceRefs.first.flatMap { sources[$0.sourceId]?.title }
        let sourceParts = [partyLabel, firstSourceTitle].compactMap { $0 }
        if !sourceParts.isEmpty {
            return sourceParts.joined(separator: " | ")
        }
        return partyLabel ?? chunk.chunkId
    }
    
    private func loadBundledJSON<T: Decodable>(_ type: T.Type, resourceName: String) -> T? {
        guard let url = Bundle.main.url(forResource: resourceName, withExtension: "json") else {
            return nil
        }
        guard let data = try? Data(contentsOf: url) else {
            return nil
        }
        return try? JSONDecoder().decode(T.self, from: data)
    }
    
    private func loadFirstBundledJSON<T: Decodable>(
        _ type: T.Type,
        resourceNames: [String]
    ) -> (resource: String, value: T)? {
        for resource in resourceNames {
            if let decoded = loadBundledJSON(type, resourceName: resource) {
                return (resource: resource, value: decoded)
            }
        }
        return nil
    }
    
    private func bundleJSONResourceNames() -> [String] {
        Bundle.main.paths(forResourcesOfType: "json", inDirectory: nil).map {
            URL(fileURLWithPath: $0).deletingPathExtension().lastPathComponent
        }
    }
    
    private func uniqueStringsPreservingOrder(_ values: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for value in values {
            if seen.insert(value).inserted {
                result.append(value)
            }
        }
        return result
    }
    
    private func cosineSimilarity(a: [Float], b: [Float]) -> Float {
        let dotProduct = zip(a, b).map(*).reduce(0, +)
        let magnitudeA = sqrt(a.map { $0 * $0 }.reduce(0, +))
        let magnitudeB = sqrt(b.map { $0 * $0 }.reduce(0, +))
        return (magnitudeA > 0 && magnitudeB > 0) ? dotProduct / (magnitudeA * magnitudeB) : 0
    }
}


@Generable
enum StructuredParty: String, CaseIterable {
    case labour = "Labour"
    case reformUK = "Reform UK"
    case conservative = "Conservative"
    case liberalDemocrats = "Liberal Democrats"
    case green = "Green"
}

@Generable
enum StructuredPolicyAreaId: String, CaseIterable {
    case economy = "economy"
    case healthcare = "healthcare"
    case environment = "environment"
    case immigration = "immigration"
    case social = "social"
}

@Generable
enum StructuredTopicId: String, CaseIterable {
    case economyTaxationIncomeTax = "economy.taxation.income_tax"
    case economyTaxationVAT = "economy.taxation.vat"
    case economyTaxationWealthTax = "economy.taxation.wealth_tax"
    case economyCostOfLiving = "economy.cost_of_living"
    case economyEmployment = "economy.employment"
    case economyPublicSpending = "economy.public_spending"
    case healthcareNHSFunding = "healthcare.nhs_funding"
    case healthcareWaitingTimes = "healthcare.waiting_times"
    case healthcareWorkforce = "healthcare.workforce"
    case healthcarePrimaryCare = "healthcare.primary_care"
    case healthcareSocialCare = "healthcare.social_care"
    case immigrationNetMigration = "immigration.net_migration"
    case immigrationBorderSecurity = "immigration.border_security"
    case immigrationAsylum = "immigration.asylum"
    case immigrationEnforcement = "immigration.enforcement"
    case environmentNetZero = "environment.net_zero"
    case environmentEnergy = "environment.energy"
    case socialHousing = "social.housing"
    case socialEducation = "social.education"
    case socialCrime = "social.crime"
    case socialDefense = "social.defense"
    case socialLocalGovernment = "social.local_government"
    case socialConstitutional = "social.constitutional"
    case socialForeignPolicy = "social.foreign_policy"
    case socialTransport = "social.transport"
    case socialWelfare = "social.welfare"
    case socialEquality = "social.equality"
}

@Generable
struct PlannerPreviewSubquery {
    @Guide(description: "A broad, reusable natural-language retrieval query. Do not include party names.")
    var query: String
    
    @Guide(description: "Topic IDs to scope this subquery. Use exact IDs from the provided taxonomy.")
    var topicIds: [StructuredTopicId]
}

@Generable
struct PlannerPreviewWorkflow {
    @Guide(description: "Planner intent label such as lookup or compare.")
    var intent: String
    
    @Guide(description: "Top-level party targets parsed from the user request.")
    var targetParties: [StructuredParty]
    
    @Guide(description: "Top-level policy area IDs parsed from the user request.")
    var policyAreaIds: [StructuredPolicyAreaId]
    
    @Guide(description: "Broad party-agnostic subqueries for retrieval fan-out.")
    var subqueries: [PlannerPreviewSubquery]
}

@Generable
struct PlannerStep5ChunkSelection {
    @Guide(description: "1-based indexes into Step 4 deduped chunks that are relevant to answer the user question.")
    var selectedChunkIndexes: [Int]
}

@Generable
struct CandidateQuestionSuggestionSet {
    @Guide(description: "Up to 4 concise, neutral user-facing questions about the candidate's positions. Each item should be one sentence ending with a question mark.")
    var questions: [String]
}

@Generable
struct RecommendedQuestionSuggestionSet {
    @Guide(description: "Exactly 3 short, neutral suggested questions based on the provided context. Each item ends with a question mark.")
    var questions: [String]
}

@Generable
struct QuizSummaryHighlight {
    @Guide(description: "A single political term from the summary text that may be unfamiliar to a 16 or 17 year old.")
    var word: String
    
    @Guide(description: "A concise follow-up question the user can ask to learn this term.")
    var question: String
}

@Generable
struct QuizBeliefsSummaryStructured {
    @Guide(description: "A single sentence starting with 'Your answers suggest...' summarizing the user's political profile.")
    var summaryText: String
    
    @Guide(description: "2 to 5 highlight entries. Each word must appear verbatim in summaryText.")
    var highlights: [QuizSummaryHighlight]
}

@Generable
struct QuizHighlightsOnlyResponse {
    @Guide(description: "Max 3 highlight terms found in the provided text.")
    var highlights: [QuizSummaryHighlight]
}

private enum PlannerWorkflowPlanningError: Error {
    case failed(String)
    
    var rawMessage: String {
        switch self {
        case .failed(let message):
            return message
        }
    }
}

@MainActor
class GenerativeAIService: ObservableObject {
    private let model = SystemLanguageModel.default
    
    private var quizChatSession: LanguageModelSession?
    private var quizChatStatementID: Int?
    private var genericUserInputHistory: [String] = []
    private let maxTrackedUserInputs = 24
    private let plannerRecentUserInputWindow = 6
    
    // --- THIS IS THE NEW ERROR MESSAGE ---
    private let unavailableErrorMessage = "Apple Intelligence is not available. AI features cannot run on this device."
    
    var isAvailable: Bool {
        model.availability == .available
    }
    
    private func logQuizSummaryDebug(_ message: String) {
        #if DEBUG
        print("[QuizSummaryDebug] \(message)")
        #endif
    }

    private func quizChatInstructions(for statement: QuizQuestion) -> String {
        """
        You are a helpful, neutral political expert. Your role is to explain UK political policies to a 16-year-old in simple terms. Your context is limited to the single policy statement provided. Do not use external knowledge.
        
        Initial Context:
        Statement: "\(statement.questionText)"
        How it affects you: "\(statement.howItAffectsYou)"
        Detailed Context: "\(statement.detailedContext)"
        """
    }
    
    func beginQuizChatSession(for statement: QuizQuestion) {
        if quizChatSession != nil, quizChatStatementID == statement.id { return }
        quizChatSession = LanguageModelSession(instructions: quizChatInstructions(for: statement))
        quizChatStatementID = statement.id
    }

    func sendQuizChatMessage(message: String, statement: QuizQuestion) async -> String? {
        guard isAvailable else { return unavailableErrorMessage }
        beginQuizChatSession(for: statement)
        guard let session = quizChatSession else { return nil }
        do {
            let response = try await session.respond(to: message)
            return response.content.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines)
        } catch {
            print("Error sending quiz chat message: \(error)")
            return "Sorry, I encountered an error. Please try again."
        }
    }
    
    // Planner-only stage for the dedicated Chat view.
    // This intentionally runs only structured planning and returns the raw planner object as formatted JSON.
    func generatePlannerPreview(message: String) async -> String? {
        guard isAvailable else { return unavailableErrorMessage }
        
        OnDeviceVectorStore.shared.loadFromBundle(jsonFileName: OnDeviceVectorStore.defaultDatabaseName)
        let taxonomy = OnDeviceVectorStore.shared.taxonomySnapshot()
        guard !taxonomy.topics.isEmpty else {
            return "The local knowledge base failed to load, so planning cannot run yet."
        }
        
        let plannerContext = plannerInput(
            latestUserMessage: message,
            priorUserMessages: genericUserInputHistory
        )
        
        let plannedWorkflowResult = await planPreviewStructuredWorkflow(
            for: plannerContext,
            taxonomy: taxonomy
        )
        let rawPlannedWorkflow: PlannerPreviewWorkflow
        switch plannedWorkflowResult {
        case .success(let workflow):
            rawPlannedWorkflow = workflow
        case .failure(let error):
            return error.rawMessage
        }
        
        guard let plannedWorkflow = sanitizePreviewWorkflow(rawPlannedWorkflow) else {
            return "Planner produced invalid subqueries after sanitization. Try rephrasing."
        }
        
        recordUserInput(message)
        let plannerJSON = previewWorkflowJSONString(plannedWorkflow)
        print("Structured planner preview produced \(plannedWorkflow.subqueries.count) subqueries.")
        print("Planner raw output:\n\(plannerJSON)")
        return plannerJSON
    }
    
    // Planner + retrieval preview for Chat step 2:
    // fan-out each subquery across each target party and return top-k chunks per run.
    func generatePlannerRetrievalPreview(message: String, topK: Int = 3) async -> PlannerRetrievalPreviewResult {
        guard isAvailable else {
            return .failure("Apple Intelligence is not available on this device.")
        }
        
        OnDeviceVectorStore.shared.loadFromBundle(jsonFileName: OnDeviceVectorStore.defaultDatabaseName)
        let taxonomy = OnDeviceVectorStore.shared.taxonomySnapshot()
        guard !taxonomy.topics.isEmpty else {
            let rawError = "Planner retrieval preview failed: taxonomy missing."
            print(rawError)
            return .failure(rawError)
        }
        
        let plannerContext = plannerInput(
            latestUserMessage: message,
            priorUserMessages: genericUserInputHistory
        )
        
        let plannedWorkflowResult = await planPreviewStructuredWorkflow(
            for: plannerContext,
            taxonomy: taxonomy
        )
        
        let rawPlannedWorkflow: PlannerPreviewWorkflow
        switch plannedWorkflowResult {
        case .success(let workflow):
            rawPlannedWorkflow = workflow
        case .failure(let error):
            return .failure(error.rawMessage)
        }
        
        guard let plannedWorkflow = sanitizePreviewWorkflow(rawPlannedWorkflow) else {
            let rawError = "Planner retrieval preview failed: planner workflow became invalid after sanitization."
            print(rawError)
            return .failure(rawError)
        }
        
        recordUserInput(message)
        let plannerJSON = previewWorkflowJSONString(plannedWorkflow)
        print("Structured planner preview produced \(plannedWorkflow.subqueries.count) subqueries.")
        print("Planner raw output:\n\(plannerJSON)")
        
        let boundedTopK = max(1, min(topK, 6))
        let targetParties = plannedWorkflow.targetParties.map(\.rawValue)
        let partyScopes: [String?] = targetParties.isEmpty ? [nil] : targetParties.map { Optional($0) }
        var runs: [PlannerRetrievalPreviewRun] = []
        var allPreviewChunks: [PlannerRetrievalPreviewChunk] = []
        
        for party in partyScopes {
            for subquery in plannedWorkflow.subqueries {
                let topicIds = subquery.topicIds.map(\.rawValue)
                print(
                    "Preview retrieval run: party='\(party ?? "none")' query='\(subquery.query)' topics=\(topicIds)"
                )
                
                let chunks = await OnDeviceVectorStore.shared.findSimilarChunks(
                    to: subquery.query,
                    limit: boundedTopK,
                    partyFilter: party,
                    policyAreaFilter: nil,
                    topicFilters: topicIds
                )
                
                let topChunks = Array(chunks.prefix(boundedTopK)).map { chunk in
                    PlannerRetrievalPreviewChunk(
                        chunkId: chunk.chunkId,
                        source: chunk.source,
                        text: chunk.text,
                        sourceLinks: buildSourceLinks(for: chunk)
                    )
                }
                allPreviewChunks.append(contentsOf: topChunks)
                
                if topChunks.isEmpty {
                    print("Preview top-\(boundedTopK) for party='\(party ?? "none")' query='\(subquery.query)': no results")
                } else {
                    print("Preview top-\(boundedTopK) for party='\(party ?? "none")' query='\(subquery.query)':")
                    for (rank, chunk) in topChunks.enumerated() {
                        let snippet = chunk.text.replacingOccurrences(of: "\n", with: " ")
                        print("  [\(rank + 1)] chunkId=\(chunk.chunkId) source=\(chunk.source) snippet=\"\(String(snippet.prefix(160)))\"")
                    }
                }
                
                let runId = "\(party ?? "none")|\(subquery.query)|\(topicIds.joined(separator: ","))"
                runs.append(
                    PlannerRetrievalPreviewRun(
                        id: runId,
                        party: party,
                        query: subquery.query,
                        topicIds: topicIds,
                        chunks: topChunks
                    )
                )
            }
        }
        
        var dedupeSeen = Set<String>()
        let dedupedChunks = allPreviewChunks.filter { chunk in
            let key = chunk.chunkId.isEmpty ? "\(chunk.source)|\(chunk.text)" : chunk.chunkId
            return dedupeSeen.insert(key).inserted
        }
        
        print("Preview dedupe: \(allPreviewChunks.count) -> \(dedupedChunks.count) chunks.")
        for (index, chunk) in dedupedChunks.enumerated() {
            let snippet = chunk.text.replacingOccurrences(of: "\n", with: " ")
            print("  Deduped [\(index + 1)] chunkId=\(chunk.chunkId) source=\(chunk.source) snippet=\"\(String(snippet.prefix(160)))\"")
        }
        
        let selectedIndexes = await runStep5ChunkSelection(
            userQuery: message,
            dedupedChunks: dedupedChunks
        )
        let step5SelectionJSON = step5SelectionJSONString(selectedIndexes: selectedIndexes)
        print("Step 5 structured output:\n\(step5SelectionJSON)")
        
        let selectedChunksForStep6: [PlannerRetrievalPreviewChunk] = selectedIndexes.compactMap { oneBasedIndex -> PlannerRetrievalPreviewChunk? in
            let zeroBasedIndex = oneBasedIndex - 1
            guard dedupedChunks.indices.contains(zeroBasedIndex) else { return nil }
            return dedupedChunks[zeroBasedIndex]
        }
        print("Step 6 input chunk count: \(selectedChunksForStep6.count)")
        let step6Response = await runStep6FinalExplainer(
            userQuery: message,
            selectedChunks: selectedChunksForStep6
        )
        print("Step 6 response:\n\(step6Response)")
        
        let step6Sources = uniqueSourceLinks(
            from: selectedChunksForStep6.flatMap(\.sourceLinks)
        )
        
        let preview = PlannerRetrievalPreview(
            plannerJSON: plannerJSON,
            runs: runs,
            dedupedChunks: dedupedChunks,
            step5SelectionJSON: step5SelectionJSON,
            step6Response: step6Response,
            step6Sources: step6Sources
        )
        return .success(preview)
    }
    
    func generateCandidateQuestionSuggestions(
        candidateName: String,
        candidateParty: String,
        electionName: String,
        electionDate: String,
        maxCount: Int = 3
    ) async -> [String] {
        guard isAvailable else { return [] }

        let rawInput = """
        Mode: Candidate-focused suggested questions for a UK politics chat.
        Candidate context:
        - Candidate: \(candidateName)
        - Party: \(candidateParty)
        - Election: \(electionName)
        - Election date: \(electionDate)
        
        Generate 3 neutral questions the user could ask about this candidate's policies and priorities.
        Refer to the candidate strictly in third person (for example, "What does \(candidateName) ...", not "you").
        Keep representation fair and non-partisan.
        """

        return await generateRecommendedQuestions(
            from: rawInput,
            maxCount: min(maxCount, 3)
        )
    }
    
    func generateFollowUpQuestions(
        previousUserQuestion: String,
        maxCount: Int = 3
    ) async -> [String] {
        guard isAvailable else { return [] }
        
        let cleanedQuestion = previousUserQuestion.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanedQuestion.isEmpty else { return [] }
        
        let rawInput = """
        Mode: Follow-up questions for a UK politics chat.
        Previous user question:
        \(cleanedQuestion)
        
        Generate 3 follow-up questions that help the user explore this same topic in more depth.
        Do not repeat the user's exact question.
        """
        
        return await generateRecommendedQuestions(
            from: rawInput,
            maxCount: maxCount
        )
    }
    
    func generateRecommendedQuestions(
        from rawInput: String,
        maxCount: Int = 3
    ) async -> [String] {
        guard isAvailable else { return [] }
        
        let cleanedInput = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanedInput.isEmpty else { return [] }
        
        let targetCount = max(1, min(maxCount, 3))
        
        let instructions = """
        Generate concise, neutral suggested questions for a UK politics app.
        Return structured output only.
        Rules:
        - Return exactly 3 unique questions.
        - Keep each question clear and specific.
        - Each question should be 6 to 16 words.
        - End each question with a question mark.
        - Avoid repeating wording from the input verbatim.
        """
        
        let prompt = """
        Input context:
        \(cleanedInput)
        
        Return 3 recommended next questions.
        """
        
        do {
            let session = LanguageModelSession(instructions: instructions)
            let response = try await session.respond(
                to: prompt,
                generating: RecommendedQuestionSuggestionSet.self
            )
            let cleaned = sanitizeRecommendedQuestions(
                response.content.questions,
                targetCount: targetCount
            )
            if cleaned.count == targetCount {
                return cleaned
            }
        } catch {
            print("Recommended question generation failed: \(error)")
        }
        
        return fallbackRecommendedQuestions(targetCount: targetCount)
    }

    private func previewWorkflowJSONString(_ workflow: PlannerPreviewWorkflow) -> String {
        func q(_ value: String) -> String {
            let escaped = value
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "\"", with: "\\\"")
                .replacingOccurrences(of: "\n", with: "\\n")
            return "\"\(escaped)\""
        }
        
        func stringArray(_ values: [String]) -> String {
            "[\(values.map(q).joined(separator: ", "))]"
        }
        
        func enumArray<T: RawRepresentable>(_ values: [T]) -> String where T.RawValue == String {
            stringArray(values.map(\.rawValue))
        }
        
        let subqueries = workflow.subqueries.enumerated().map { _, subquery in
            """
              {
                "query": \(q(subquery.query)),
                "topicIds": \(enumArray(subquery.topicIds))
              }
            """
        }.joined(separator: ",\n")
        
        return "{\n" +
            "  \"intent\": \(q(workflow.intent)),\n" +
            "  \"targetParties\": \(enumArray(workflow.targetParties)),\n" +
            "  \"policyAreaIds\": \(enumArray(workflow.policyAreaIds)),\n" +
            "  \"subqueries\": [\n" +
            "\(subqueries)\n" +
            "  ]\n" +
            "}"
    }
    
    private func runStep5ChunkSelection(
        userQuery: String,
        dedupedChunks: [PlannerRetrievalPreviewChunk]
    ) async -> [Int] {
        guard !dedupedChunks.isEmpty else { return [] }
        
        let candidateText = dedupedChunks.enumerated().map { index, chunk in
            let snippet = chunk.text.replacingOccurrences(of: "\n", with: " ")
            return "[\(index + 1)] chunkId=\(chunk.chunkId) source=\(chunk.source) snippet=\"\(String(snippet.prefix(240)))\""
        }.joined(separator: "\n\n")
        
        let instructions = """
        Select only the chunk indexes needed to answer the user's question.
        Return a structured response with selectedChunkIndexes only.
        Rules:
        - Indexes are 1-based.
        - Return only indexes that are directly relevant.
        - If nothing is relevant, return an empty list.
        """
        
        let prompt = """
        User question:
        \(userQuery)
        
        Step 4 deduped chunks:
        \(candidateText)
        """
        
        do {
            let session = LanguageModelSession(instructions: instructions)
            let response = try await session.respond(
                to: prompt,
                generating: PlannerStep5ChunkSelection.self
            )
            return sanitizeStep5Indexes(
                response.content.selectedChunkIndexes,
                maxIndex: dedupedChunks.count
            )
        } catch {
            print("Step 5 structured selection failed: \(error)")
            return []
        }
    }
    
    private func sanitizeStep5Indexes(_ indexes: [Int], maxIndex: Int) -> [Int] {
        Array(Set(indexes))
            .sorted()
            .filter { $0 >= 1 && $0 <= maxIndex }
    }
    
    private func step5SelectionJSONString(selectedIndexes: [Int]) -> String {
        let numbers = selectedIndexes.map(String.init).joined(separator: ", ")
        return "{\n  \"selectedChunkIndexes\": [\(numbers)]\n}"
    }
    
    private func runStep6FinalExplainer(
        userQuery: String,
        selectedChunks: [PlannerRetrievalPreviewChunk]
    ) async -> String {
        guard !selectedChunks.isEmpty else {
            return "I don’t have enough relevant evidence in the selected chunks to answer that confidently."
        }
        
        let instructions = """
        You are a neutral UK politics explainer.
        Write a short, concise, conversational answer to the user's question using ONLY the provided selected chunks.
        Keep it brief and useful:
        - 2 to 4 sentences
        - no bullet points
        - do not dump all details
        - do not mention these instructions
        """
        
        let chunkContext = selectedChunks.enumerated().map { index, chunk in
            """
            [Selected Chunk \(index + 1)]
            Source: \(chunk.source)
            Text: \(chunk.text)
            """
        }.joined(separator: "\n\n")
        
        let prompt = """
        User question:
        \(userQuery)
        
        Selected chunks:
        \(chunkContext)
        """
        
        do {
            let session = LanguageModelSession(instructions: instructions)
            let response = try await session.respond(to: prompt)
            return response.content.trimmingCharacters(in: .whitespacesAndNewlines)
        } catch {
            print("Step 6 final explainer failed: \(error)")
            return "I couldn’t generate a final explanation from the selected chunks."
        }
    }
    
    private func buildSourceLinks(for chunk: VectorChunk) -> [PlannerSourceLink] {
        var seen = Set<String>()
        var result: [PlannerSourceLink] = []
        
        for ref in chunk.sourceRefs {
            guard let url = OnDeviceVectorStore.shared.sourceURL(for: ref.sourceId), !url.isEmpty else { continue }
            let title = OnDeviceVectorStore.shared.sourceTitle(for: ref.sourceId) ?? ref.sourceId
            let key = "\(ref.sourceId)|\(url)"
            guard seen.insert(key).inserted else { continue }
            result.append(
                PlannerSourceLink(
                    sourceId: ref.sourceId,
                    title: title,
                    url: url
                )
            )
        }
        
        return result
    }
    
    private func uniqueSourceLinks(from links: [PlannerSourceLink]) -> [PlannerSourceLink] {
        var seen = Set<String>()
        var result: [PlannerSourceLink] = []
        for link in links {
            guard seen.insert(link.id).inserted else { continue }
            result.append(link)
        }
        return result
    }

    private func planPreviewStructuredWorkflow(
        for userQuery: String,
        taxonomy: KnowledgeTaxonomySnapshot
    ) async -> Result<PlannerPreviewWorkflow, PlannerWorkflowPlanningError> {
        let partyList = taxonomy.partyDisplayNames.joined(separator: ", ")
        let policyAreaList = taxonomy.policyAreas.map(\.id).sorted().joined(separator: ", ")
        let topicsByArea = Dictionary(grouping: taxonomy.topics, by: \.policyArea)
            .map { area, topics in
                "- \(area): \(topics.map(\.topicId).sorted().joined(separator: ", "))"
            }
            .sorted()
            .joined(separator: "\n")
        
        let plannerInstructions = """
        Create a structured retrieval plan for an offline UK politics knowledge base.
        Valid parties: \(partyList)
        Valid policyAreaIds: \(policyAreaList)
        Valid topicIds by policy area:
        \(topicsByArea)

        Rules:
        - Return 2 to 5 subqueries.
        - targetParties and policyAreaIds are top-level outputs.
        - Each subquery only contains: query and topicIds.
        - Subqueries are run per target party automatically; do not include party names in subquery.query.
        - HARD CONSTRAINT: subquery.query MUST NOT contain any party name.
        - Forbidden in subquery.query: Labour, Reform UK, Conservative, Liberal Democrats, Green, Tory, Tories, Lib Dem.
        - Do not use direct comparison wording in subquery.query (avoid compare, comparison, vs, better, worse, differences).
        - Keep subquery.query broad and retrieval-friendly.
        - Use different angles across subqueries, such as:
          1) policy measures
          2) eligibility / who is affected
          3) implementation / timeline
          4) funding / fiscal impact
        - Keep subqueries distinct (not paraphrases of each other).
        - Use only exact topicIds from the valid list.
        - policyAreaIds must be policy area IDs only, never topic IDs.
        - Before returning, run a final self-check: if any subquery.query contains a forbidden party term, rewrite it.
        - Treat CURRENT USER QUESTION as authoritative. Use prior user inputs only to resolve references.
        """
        
        let plannerPrompt = """
        User question: "\(userQuery)"
        """
        
        do {
            let plannerSession = LanguageModelSession(instructions: plannerInstructions)
            let response = try await plannerSession.respond(
                to: plannerPrompt,
                generating: PlannerPreviewWorkflow.self
            )
            return .success(response.content)
        } catch {
            let rawError = "Planner preview structured planning failed. Error: \(error)"
            print(rawError)
            return .failure(.failed(rawError))
        }
    }
    
    private func plannerInput(latestUserMessage: String, priorUserMessages: [String]) -> String {
        let recentMessages = priorUserMessages
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .suffix(plannerRecentUserInputWindow)
        
        guard !recentMessages.isEmpty else {
            return latestUserMessage
        }
        
        let priorSection = recentMessages.enumerated().map { index, message in
            "{user input \(index + 1)}: \(message)"
        }.joined(separator: "\n")
        
        return """
        PRIOR USER INPUTS (context only):
        \(priorSection)
        
        CURRENT USER QUESTION (authoritative):
        \(latestUserMessage)
        """
    }
    
    private func recordUserInput(_ userMessage: String) {
        let cleaned = userMessage.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        genericUserInputHistory.append(cleaned)
        if genericUserInputHistory.count > maxTrackedUserInputs {
            genericUserInputHistory = Array(genericUserInputHistory.suffix(maxTrackedUserInputs))
        }
    }
    
    private func sanitizePreviewWorkflow(_ workflow: PlannerPreviewWorkflow) -> PlannerPreviewWorkflow? {
        let bannedPartyTerms = disallowedPartyTerms()
        var deduped: [PlannerPreviewSubquery] = []
        var seen = Set<String>()
        
        for subquery in workflow.subqueries {
            let originalQuery = subquery.query.trimmingCharacters(in: .whitespacesAndNewlines)
            var topicIds = uniqueStringsPreservingOrder(subquery.topicIds.map(\.rawValue))
                .compactMap(StructuredTopicId.init(rawValue:))
            topicIds = Array(topicIds.prefix(2))
            
            let query = sanitizedSubqueryQuery(
                originalQuery,
                bannedPartyTerms: bannedPartyTerms,
                fallbackTopicIds: topicIds.map(\.rawValue)
            )
            if query != originalQuery {
                print("Sanitized subquery text (preview): '\(originalQuery)' -> '\(query)'")
            }
            guard !query.isEmpty else { continue }
            
            let key = "\(query.lowercased())|\(topicIds.map(\.rawValue).joined(separator: ","))"
            guard seen.insert(key).inserted else { continue }
            deduped.append(
                PlannerPreviewSubquery(
                    query: query,
                    topicIds: topicIds
                )
            )
            if deduped.count >= 5 { break }
        }
        
        if deduped.count < 2 {
            let fallbackTopicIds = Array((workflow.subqueries.first?.topicIds ?? []).prefix(2))
            let fallbackQueries = [
                "policy measures and intended outcomes",
                "eligibility, implementation timeline, and funding impact"
            ]
            for fallback in fallbackQueries {
                let query = sanitizedSubqueryQuery(
                    fallback,
                    bannedPartyTerms: bannedPartyTerms,
                    fallbackTopicIds: fallbackTopicIds.map(\.rawValue)
                )
                let key = "\(query.lowercased())|\(fallbackTopicIds.map(\.rawValue).joined(separator: ","))"
                guard seen.insert(key).inserted else { continue }
                deduped.append(
                    PlannerPreviewSubquery(
                        query: query,
                        topicIds: fallbackTopicIds
                    )
                )
                if deduped.count >= 2 { break }
            }
        }
        
        guard !deduped.isEmpty else { return nil }
        
        return PlannerPreviewWorkflow(
            intent: workflow.intent,
            targetParties: workflow.targetParties,
            policyAreaIds: workflow.policyAreaIds,
            subqueries: deduped
        )
    }
    
    private func disallowedPartyTerms() -> [String] {
        let aliases = PartyCatalog.aliasToId.map(\.alias)
        let displayNames = PartyCatalog.displayById.values.map { $0.lowercased() }
        
        // Avoid stripping the adjective "green" from non-party environmental phrasing.
        let combined = aliases + displayNames
        let filtered = combined.filter { !$0.isEmpty && $0 != "green" }
        return uniqueStringsPreservingOrder(filtered)
    }
    
    private func sanitizedSubqueryQuery(
        _ query: String,
        bannedPartyTerms: [String],
        fallbackTopicIds: [String]
    ) -> String {
        var cleaned = query.trimmingCharacters(in: .whitespacesAndNewlines)
        
        for term in bannedPartyTerms.sorted(by: { $0.count > $1.count }) {
            let escaped = NSRegularExpression.escapedPattern(for: term)
            let pattern = "\\b\(escaped)\\b"
            cleaned = cleaned.replacingOccurrences(
                of: pattern,
                with: " ",
                options: [.regularExpression, .caseInsensitive]
            )
        }
        
        let cleanupPatterns = [
            "\\b(vs?|versus|against)\\b",
            "\\b(compare|comparison|differences?|better|worse)\\b",
            "\\b'?s\\b"
        ]
        for pattern in cleanupPatterns {
            cleaned = cleaned.replacingOccurrences(
                of: pattern,
                with: " ",
                options: [.regularExpression, .caseInsensitive]
            )
        }
        
        cleaned = cleaned.replacingOccurrences(of: "[\\p{Punct}&&[^\\-]]+", with: " ", options: [.regularExpression])
        cleaned = cleaned.replacingOccurrences(of: "\\s+", with: " ", options: [.regularExpression])
        cleaned = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
        
        if cleaned.count >= 12 {
            return cleaned
        }
        
        let topicPhrase = fallbackTopicIds
            .prefix(2)
            .map { topicId in
                let components = topicId.split(separator: ".").map(String.init)
                if components.count > 1 {
                    return components.dropFirst().joined(separator: " ").replacingOccurrences(of: "_", with: " ")
                }
                return topicId.replacingOccurrences(of: "_", with: " ")
            }
            .joined(separator: " and ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        
        if !topicPhrase.isEmpty {
            return "\(topicPhrase) policy measures and implementation"
        }
        return "policy measures, eligibility, implementation timeline, and funding impact"
    }
    
    private func uniqueStringsPreservingOrder(_ values: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for value in values {
            if seen.insert(value).inserted {
                result.append(value)
            }
        }
        return result
    }
    
    private func sanitizeCandidateQuestionSuggestions(
        _ suggestions: [String],
        maxCount: Int
    ) -> [String] {
        let cap = max(1, min(maxCount, 4))
        var seen = Set<String>()
        var cleaned: [String] = []
        
        for item in suggestions {
            var question = item.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !question.isEmpty else { continue }
            if !question.hasSuffix("?") {
                question += "?"
            }
            let key = question.lowercased()
            guard seen.insert(key).inserted else { continue }
            cleaned.append(question)
            if cleaned.count >= cap { break }
        }
        
        return cleaned
    }
    
    private func fallbackCandidateQuestionSuggestions(
        candidateName: String,
        candidateParty: String,
        maxCount: Int
    ) -> [String] {
        let templates = [
            "What are \(candidateName)'s top three policy priorities for local residents?",
            "How would \(candidateName) deliver \(candidateParty) promises in this area?",
            "What does \(candidateName) plan to change first if elected?",
            "How would \(candidateName)'s plans affect young people and first-time voters?"
        ]
        return Array(templates.prefix(max(1, min(maxCount, 4))))
    }
    
    private func sanitizeRecommendedQuestions(
        _ suggestions: [String],
        targetCount: Int
    ) -> [String] {
        var seen = Set<String>()
        var cleaned: [String] = []
        
        for item in suggestions {
            var question = item.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !question.isEmpty else { continue }
            if !question.hasSuffix("?") {
                question += "?"
            }
            let key = question.lowercased()
            guard seen.insert(key).inserted else { continue }
            cleaned.append(question)
            if cleaned.count >= targetCount { break }
        }
        
        if cleaned.count < targetCount {
            let fallbacks = fallbackRecommendedQuestions(targetCount: targetCount)
            for question in fallbacks {
                let key = question.lowercased()
                guard seen.insert(key).inserted else { continue }
                cleaned.append(question)
                if cleaned.count >= targetCount { break }
            }
        }
        
        return cleaned
    }
    
    private func fallbackRecommendedQuestions(targetCount: Int) -> [String] {
        let templates = [
            "What are the main policy trade-offs behind this issue?",
            "How could this affect young voters in the next election?",
            "Which official sources can verify these claims and positions?"
        ]
        return Array(templates.prefix(max(1, min(targetCount, 3))))
    }
        
    func endQuizChatSession() {
        guard quizChatSession != nil else { return }
        quizChatSession = nil
        quizChatStatementID = nil
    }
    
    func endGenericChatSession() async {
        genericUserInputHistory = []
        print("Generic chat session ended.")
        
        OnDeviceVectorStore.shared.unloadVectorStore()
    }

    func generateUserBeliefsSummaryStructured(
        questions: [QuizQuestion],
        userAnswers: [Int: Int]
    ) async -> QuizBeliefsSummaryStructured? {
        logQuizSummaryDebug(
            "Generating structured summary. Questions: \(questions.count), Answers: \(userAnswers.count)"
        )
        
        guard isAvailable else {
            logQuizSummaryDebug("AI unavailable. Returning fallback summary text.")
            return QuizBeliefsSummaryStructured(summaryText: unavailableErrorMessage, highlights: [])
        }
        
        // Step 1: Generate the summary statement
        let summaryInstructions = """
        You are a helpful, neutral political analyst for teenagers.
        Your task is to summarize the user's political views based on their quiz answers.
        Rules:
        - Write exactly one sentence. Be concise.
        - Address the user as "you". Begin with "Your answers suggest..."
        - Keep language clear for a 16-17 year old.
        """
        
        let summaryPrompt = """
        Here are the user's quiz answers:
        
        \(quizSummaryContext(questions: questions, userAnswers: userAnswers))
        
        Produce one concise sentence addressing the user as "you".
        """
        
        var generatedSummaryText = ""
        
        do {
            let session = LanguageModelSession(instructions: summaryInstructions)
            let response = try await session.respond(to: summaryPrompt)
            generatedSummaryText = response.content.trimmingCharacters(in: .whitespacesAndNewlines)
            logQuizSummaryDebug("Step 1 Summary Generated: \"\(generatedSummaryText)\"")
        } catch {
            if let genError = error as? LanguageModelSession.GenerationError, case .guardrailViolation = genError {
                print("Guardrail violation for user beliefs structured summary.")
                logQuizSummaryDebug("Guardrail violation while generating structured summary.")
                return QuizBeliefsSummaryStructured(
                    summaryText: "This summary could not be generated due to content safety guidelines.",
                    highlights: []
                )
            }
            print("Error generating structured user beliefs summary: \(error)")
            logQuizSummaryDebug("Error generating structured summary: \(error.localizedDescription)")
            return QuizBeliefsSummaryStructured(
                summaryText: "An error occurred while generating this summary.",
                highlights: []
            )
        }
        
        // Step 2: Generate highlights from the statement
        let highlights = await generateQuizSummaryHighlights(
            for: generatedSummaryText,
            questions: questions,
            userAnswers: userAnswers
        )
        
        let result = QuizBeliefsSummaryStructured(
            summaryText: generatedSummaryText,
            highlights: highlights
        )
        
        let sanitized = sanitizeQuizBeliefsSummary(result)
        logQuizSummaryDebug(
            "Sanitized structured summary ready. Summary: \"\(sanitized.summaryText)\". Highlights: \(sanitized.highlights.map(\.word))"
        )
        return sanitized
    }
    
    func generateQuizSummaryHighlights(
        for summaryText: String,
        questions: [QuizQuestion],
        userAnswers: [Int: Int]
    ) async -> [QuizSummaryHighlight] {
        guard isAvailable else { return [] }
        
        let trimmedSummary = summaryText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedSummary.isEmpty else { return [] }
        logQuizSummaryDebug(
            "Generating highlights for saved summary: \"\(trimmedSummary)\""
        )
        
        let instructions = """
        You extract learning highlights from a political quiz summary for teenagers.
        Return structured output only. Keep all responses concise.
        Rules:
        - Return up to 3 highlights found directly in the text.
        - The 'word' field MUST be a substring found exactly in the provided summary text.
        - Do not generate new terms. If no suitable terms are found in the text, return an empty list.
        - Select terms that may be unfamiliar to a 16-17 year old.
        - Each highlight.question must be one short, concise follow-up question. Address the user as "you" where natural.
        """
        
        let prompt = """
        Summary text:
        \(trimmedSummary)
        """
        
        do {
            let session = LanguageModelSession(instructions: instructions)
            let response = try await session.respond(
                to: prompt,
                generating: QuizHighlightsOnlyResponse.self
            )
            logQuizSummaryDebug(
                "Model highlight extraction response. Raw highlights: \(response.content.highlights.map(\.word))"
            )
            let sanitized = sanitizeQuizHighlights(
                response.content.highlights,
                summaryText: trimmedSummary
            )
            logQuizSummaryDebug(
                "Sanitized highlights for saved summary: \(sanitized.map(\.word))"
            )
            return sanitized
        } catch {
            print("Error generating quiz summary highlights: \(error)")
            logQuizSummaryDebug("Error generating highlights: \(error.localizedDescription)")
            return []
        }
    }
    
    func generateUserBeliefsSummary(
        questions: [QuizQuestion],
        userAnswers: [Int: Int]
    ) async -> String? {
        let structured = await generateUserBeliefsSummaryStructured(
            questions: questions,
            userAnswers: userAnswers
        )
        return structured?.summaryText
    }
    
    private func quizSummaryContext(
        questions: [QuizQuestion],
        userAnswers: [Int: Int]
    ) -> String {
        let answerMap: [Int: String] = [-2: "Strongly Disagree", -1: "Disagree", 0: "Neutral", 1: "Agree", 2: "Strongly Agree"]
        return questions.map { question in
            let userAnswerValue = userAnswers[question.id, default: 0]
            let userAnswerText = answerMap[userAnswerValue, default: "Neutral"]
            return """
            Category: \(question.category)
            Statement: "\(question.questionText)"
            User's Answer: \(userAnswerValue) (\(userAnswerText))
            """
        }.joined(separator: "\n\n")
    }
    
    private func sanitizeQuizBeliefsSummary(_ summary: QuizBeliefsSummaryStructured) -> QuizBeliefsSummaryStructured {
        let cleanedText = summary.summaryText.trimmingCharacters(in: .whitespacesAndNewlines)
        let prefixedText: String
        if cleanedText.lowercased().hasPrefix("your answers suggest") {
            prefixedText = cleanedText
        } else if cleanedText.isEmpty {
            prefixedText = "Your answers suggest your views are still developing across several key issues."
        } else {
            prefixedText = "Your answers suggest \(cleanedText.prefix(1).lowercased() + String(cleanedText.dropFirst()))"
        }
        
        let cleanedHighlights = sanitizeQuizHighlights(
            summary.highlights,
            summaryText: prefixedText
        )
        let hasExpectedPrefix = prefixedText.lowercased().hasPrefix("your answers suggest")
        
        logQuizSummaryDebug(
            "sanitizeQuizBeliefsSummary completed. Text startsWithPrefix: \(hasExpectedPrefix), Highlight count: \(cleanedHighlights.count)"
        )
        
        return QuizBeliefsSummaryStructured(
            summaryText: prefixedText,
            highlights: cleanedHighlights
        )
    }
    
    private func sanitizeQuizHighlights(
        _ highlights: [QuizSummaryHighlight],
        summaryText: String
    ) -> [QuizSummaryHighlight] {
        var seenWords = Set<String>()
        var cleaned: [QuizSummaryHighlight] = []
        
        logQuizSummaryDebug(
            "sanitizeQuizHighlights start. Input highlight count: \(highlights.count). Summary: \"\(summaryText)\""
        )
        
        for highlight in highlights {
            let word = highlight.word.trimmingCharacters(in: .whitespacesAndNewlines)
            let question = highlight.question.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !word.isEmpty, !question.isEmpty else {
                logQuizSummaryDebug("Dropping highlight due to empty word/question.")
                continue
            }
            guard summaryText.localizedCaseInsensitiveContains(word) else {
                logQuizSummaryDebug("Dropping highlight because word not found in summary: \"\(word)\"")
                continue
            }
            
            let normalizedWord = word.lowercased()
            guard seenWords.insert(normalizedWord).inserted else {
                logQuizSummaryDebug("Dropping duplicate highlight word: \"\(word)\"")
                continue
            }
            cleaned.append(QuizSummaryHighlight(word: word, question: question))
            if cleaned.count >= 5 { break }
        }
        
        logQuizSummaryDebug("sanitizeQuizHighlights result count: \(cleaned.count). Words: \(cleaned.map(\.word))")
        
        return cleaned
    }
        
    func generatePartyAlignmentSummary(
        partyName: String,
        matchingQuestions: [QuizQuestion]
    ) async -> String? {
        guard isAvailable else { return unavailableErrorMessage }
        
        guard !matchingQuestions.isEmpty else {
            return "Your views have some notable differences with the \(partyName) platform on the topics covered."
        }

        let instructions = """
        You are a helpful, neutral political analyst. The user's quiz answers match the \(partyName) party's position on several key issues.
        Your task is to write one short sentence summarizing the user's alignment with this party. Refer to the user as "you". Be concise.
        Base your summary only on the provided points of agreement. Mention concrete policy areas or topics (e.g. climate, welfare, education) where they agree.
        """
        
        var prompt = "The user agrees with the \(partyName) party on these statements:\n\n"
        
        for question in matchingQuestions {
            prompt += "- \"\(question.questionText)\"\n"
        }
        
        prompt += "\nWrite one concise sentence addressing the user as \"you\", summarizing these points of agreement and naming specific policy areas."
        
        do {
           let session = LanguageModelSession(instructions: instructions)
           let response = try await session.respond(to: prompt)
           return response.content.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines)
       } catch {
           if let genError = error as? LanguageModelSession.GenerationError, case .guardrailViolation = genError {
               print("Guardrail violation for \(partyName) summary.")
               return "This summary could not be generated due to content safety guidelines."
           }
           print("Error generating party alignment summary for \(partyName): \(error)")
           return "An error occurred while generating this summary."
       }
    }

    /// Generates up to 3 highlights from a party alignment summary. Picks out policies mentioned in the text and produces follow-up questions (e.g. "Explain more about [Party]'s [policy area]").
    func generatePartyAlignmentHighlights(
        for summaryText: String,
        partyName: String
    ) async -> [QuizSummaryHighlight] {
        guard isAvailable else { return [] }
        let trimmed = summaryText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        logQuizSummaryDebug("Generating party highlights for \(partyName). Summary: \"\(trimmed.prefix(80))...\"")
        let instructions = """
        You extract learning highlights from a political alignment summary for teenagers.
        Return structured output only. Keep all responses concise.
        The summary describes why the user's views align with the \(partyName) party and mentions specific policies or policy areas.
        Rules:
        - Pick out policies or policy areas mentioned in the summary text.
        - Return up to 3 highlights. Each 'word' MUST be a substring found exactly in the provided summary text.
        - Do not invent terms. If no suitable policy terms are found in the text, return an empty list.
        - Each highlight.question must be one short, concise follow-up question the user can ask (e.g. "Explain more about \(partyName)'s [policy area] policies"). Address the user as "you" where natural.
        """
        let prompt = """
        Summary text:
        \(trimmed)
        """
        do {
            let session = LanguageModelSession(instructions: instructions)
            let response = try await session.respond(to: prompt, generating: QuizHighlightsOnlyResponse.self)
            let sanitized = sanitizeQuizHighlights(response.content.highlights, summaryText: trimmed)
            logQuizSummaryDebug("Party highlights for \(partyName): \(sanitized.map(\.word))")
            return sanitized
        } catch {
            print("Error generating party alignment highlights for \(partyName): \(error)")
            logQuizSummaryDebug("Error generating party highlights: \(error.localizedDescription)")
            return []
        }
    }
        
    func generateSummary(forCategory categoryName: String, questions: [QuizQuestion], userAnswers: [Int: Int]) async -> String? {
        guard isAvailable else { return unavailableErrorMessage }
        
        let instructions = "You are a helpful, neutral political analyst. Summarize the user's political views for this category based on their answers. Address the user as \"you\". One concise sentence only."
        var prompt = "Here are the user's answers for the '\(categoryName)' category:\n\n"
        let answerMap: [Int: String] = [-2: "Strongly Disagree", -1: "Disagree", 0: "Neutral", 1: "Agree", 2: "Strongly Agree"]
        let categoryQuestions = questions.filter { $0.category == categoryName }
        
        for question in categoryQuestions {
            let userAnswerValue = userAnswers[question.id, default: 0]
            let userAnswerText = answerMap[userAnswerValue, default: "Neutral"]
            prompt += "Statement: \"\(question.questionText)\"\nUser's Answer: \(userAnswerValue) (\(userAnswerText))\n\n"
        }
        
        prompt += "Provide one concise sentence addressing the user as \"you\" about their beliefs in this category."

        do {
            let session = LanguageModelSession(instructions: instructions)
            let response = try await session.respond(to: prompt)
            return response.content.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines)
        } catch {
            print("Error generating summary for \(categoryName): \(error)")
            return nil
        }
    }
}
