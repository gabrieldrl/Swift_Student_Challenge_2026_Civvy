//
//  UserDataStore.swift
//  sscc-2026
//
//  Created by Gabriel Lam on 12/10/2025.
//

import Foundation
import SwiftData
import Combine
import FoundationModels // Import for @Generable
import CryptoKit

// MARK: - Helper Data Structures

/// Stored form of a quiz summary highlight for persistence (mirrors GenerativeAIService.QuizSummaryHighlight).
struct StoredQuizHighlight: Codable, Equatable {
    var word: String
    var question: String
}

@Generable(description: "A summary of a person's political alignment based on quiz answers.")
struct OverallSummary: Codable, Equatable {
    @Guide(description: "A one-sentence summary of the user's overall political beliefs and what issues matter most to them, written in the second person ('Your answers suggest...').")
    var userBeliefsSummary: String
    
    @Guide(description: "A one-sentence analysis of how the user's views align with the Labour party.")
    var labourAlignment: String
    
    @Guide(description: "A one-sentence analysis of how the user's views align with the Liberal Democrats party.")
    var liberalDemocratsAlignment: String
    
    @Guide(description: "A one-sentence analysis of how the user's views align with the Green party.")
    var greenPartyAlignment: String
    
    @Guide(description: "A one-sentence analysis of how the user's views align with the Reform UK party.")
    var reformUkAlignment: String
    
    @Guide(description: "A one-sentence analysis of how the user's views align with the Conservative party.")
    var conservativeAlignment: String
}

struct SavedQuizProgress: Codable, Equatable {
    var currentQuestionIndex: Int
    var userAnswers: [Int: Int]
    var totalQuestions: Int
    var orderedQuestionIDs: [Int]
    var updatedAt: Date
    
    init(
        currentQuestionIndex: Int,
        userAnswers: [Int: Int],
        totalQuestions: Int,
        orderedQuestionIDs: [Int] = [],
        updatedAt: Date
    ) {
        self.currentQuestionIndex = currentQuestionIndex
        self.userAnswers = userAnswers
        self.totalQuestions = totalQuestions
        self.orderedQuestionIDs = orderedQuestionIDs
        self.updatedAt = updatedAt
    }
    
    enum CodingKeys: String, CodingKey {
        case currentQuestionIndex
        case userAnswers
        case totalQuestions
        case orderedQuestionIDs
        case updatedAt
    }
    
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        currentQuestionIndex = try container.decode(Int.self, forKey: .currentQuestionIndex)
        userAnswers = try container.decode([Int: Int].self, forKey: .userAnswers)
        totalQuestions = try container.decode(Int.self, forKey: .totalQuestions)
        orderedQuestionIDs = try container.decodeIfPresent([Int].self, forKey: .orderedQuestionIDs) ?? []
        updatedAt = try container.decode(Date.self, forKey: .updatedAt)
    }
}


// MARK: - SwiftData Models

@Model
final class UserProfile {
    var name: String
    var age: Int
    var homeAddressDisplay: String?
    var homeAddressPostcode: String?
    var homeAddressSlug: String?
    var homeLatitude: Double?
    var homeLongitude: Double?
    
    init(
        name: String,
        age: Int,
        homeAddressDisplay: String? = nil,
        homeAddressPostcode: String? = nil,
        homeAddressSlug: String? = nil,
        homeLatitude: Double? = nil,
        homeLongitude: Double? = nil
    ) {
        self.name = name
        self.age = age
        self.homeAddressDisplay = homeAddressDisplay
        self.homeAddressPostcode = homeAddressPostcode
        self.homeAddressSlug = homeAddressSlug
        self.homeLatitude = homeLatitude
        self.homeLongitude = homeLongitude
    }
}

@Model
final class ElectionChoice {
    @Attribute(.unique) var ballotPaperId: String
    var votingMethod: VotingMethod?
    var pickedCandidateId: Int?
    var pickedCandidateName: String?
    var pickedCandidateParty: String?
    var calendarEventsAdded: Bool?
    
    init(ballotPaperId: String, votingMethod: VotingMethod? = nil, calendarEventsAdded: Bool = false) {
        self.ballotPaperId = ballotPaperId
        self.votingMethod = votingMethod
        self.calendarEventsAdded = calendarEventsAdded
    }
}

@Model
final class QuizResult {
    var dateCompleted: Date
    var userAnswersData: Data
    var userAnswersHash: String = ""
    var overallSummaryData: Data
    var categorySummariesData: Data
    var userBeliefsHighlightsData: Data?
    var partyHighlightsData: Data?
    
    init(dateCompleted: Date, userAnswers: [Int: Int], userAnswersHash: String, overallSummary: OverallSummary?, categorySummaries: [String: String], userBeliefsHighlights: [StoredQuizHighlight] = [], partyHighlights: [String: [StoredQuizHighlight]] = [:]) {
        self.dateCompleted = dateCompleted
        self.userAnswersData = (try? JSONEncoder().encode(userAnswers)) ?? Data()
        self.userAnswersHash = userAnswersHash
        self.overallSummaryData = (try? JSONEncoder().encode(overallSummary)) ?? Data()
        self.categorySummariesData = (try? JSONEncoder().encode(categorySummaries)) ?? Data()
        self.userBeliefsHighlightsData = try? JSONEncoder().encode(userBeliefsHighlights)
        self.partyHighlightsData = try? JSONEncoder().encode(partyHighlights)
    }
    
    var userAnswers: [Int: Int] {
        (try? JSONDecoder().decode([Int: Int].self, from: userAnswersData)) ?? [:]
    }
    
    var overallSummary: OverallSummary? {
        try? JSONDecoder().decode(OverallSummary.self, from: overallSummaryData)
    }
    
    var categorySummaries: [String: String] {
        (try? JSONDecoder().decode([String: String].self, from: categorySummariesData)) ?? [:]
    }
    
    var userBeliefsHighlights: [StoredQuizHighlight] {
        guard let data = userBeliefsHighlightsData, !data.isEmpty else { return [] }
        return (try? JSONDecoder().decode([StoredQuizHighlight].self, from: data)) ?? []
    }
    
    var partyHighlights: [String: [StoredQuizHighlight]] {
        guard let data = partyHighlightsData, !data.isEmpty else { return [:] }
        return (try? JSONDecoder().decode([String: [StoredQuizHighlight]].self, from: data)) ?? [:]
    }
}

// MARK: - The Central Store Class

@MainActor
class UserDataStore: ObservableObject {
    private var modelContext: ModelContext
    static let demoModeDefaultsKey = "isDemoModeEnabled"
    static let useMockLocationAndElectoralDataDefaultsKey = "useMockLocationAndElectoralData"
    static let simulateOnDeviceAIFeaturesDefaultsKey = "simulateOnDeviceAIFeatures"
    static let askedPolicyQuestionsDefaultsKey = "askedPolicyQuestions"
    static let policyQuestionSuggestionCacheDefaultsKey = "policyQuestionSuggestionCache"
    static let policyQuestionSuggestionCacheHashDefaultsKey = "policyQuestionSuggestionCacheHash"
    static let savedQuizProgressDefaultsKey = "savedQuizProgress"
    static let lessonsReadDefaultsKey = "learn.lessonsRead"

    /// UserDefaults keys cleared on "Reset All Data" (AppStorage / app-level prefs).
    private static let appStorageKeysToClearOnReset: [String] = [
        "hasCompletedOnboarding",
        "home.quickStart.sectionCollapsed",
        "home.quickStart.registerToVote",
        "home.quickStart.learnDemocracy",
        "home.quickStart.checkElection",
        "home.quickStart.learnParties",
        "home.quickStart.completeQuiz",
        savedQuizProgressDefaultsKey,
        lessonsReadDefaultsKey,
    ]
    private let maxStoredAskedQuestions = 200
    
    @Published var userProfile: UserProfile? = nil
    @Published var currentElectionChoice: ElectionChoice? = nil
    @Published var savedQuizResult: QuizResult? = nil
    @Published var savedQuizProgress: SavedQuizProgress? = nil
    @Published private(set) var readLessonIDs: Set<String> = []
    @Published var pendingChatQuestion: String? = nil
    @Published var isDemoModeEnabled: Bool = false
    @Published var useMockLocationAndElectoralData: Bool = true
    @Published var simulateOnDeviceAIFeatures: Bool = true
    @Published private(set) var askedPolicyQuestions: [String] = []
    @Published private(set) var cachedPolicyQuestionSuggestions: [String] = []
    @Published private(set) var cachedPolicyQuestionSuggestionsHash: String?
    
    init(modelContext: ModelContext) {
        self.modelContext = modelContext
        if UserDefaults.standard.object(forKey: Self.demoModeDefaultsKey) == nil {
            UserDefaults.standard.set(false, forKey: Self.demoModeDefaultsKey)
            self.isDemoModeEnabled = false
        } else {
            self.isDemoModeEnabled = UserDefaults.standard.bool(forKey: Self.demoModeDefaultsKey)
        }
        if UserDefaults.standard.object(forKey: Self.useMockLocationAndElectoralDataDefaultsKey) == nil {
            UserDefaults.standard.set(true, forKey: Self.useMockLocationAndElectoralDataDefaultsKey)
            self.useMockLocationAndElectoralData = true
        } else {
            self.useMockLocationAndElectoralData = UserDefaults.standard.bool(forKey: Self.useMockLocationAndElectoralDataDefaultsKey)
        }
        if UserDefaults.standard.object(forKey: Self.simulateOnDeviceAIFeaturesDefaultsKey) == nil {
            UserDefaults.standard.set(true, forKey: Self.simulateOnDeviceAIFeaturesDefaultsKey)
            self.simulateOnDeviceAIFeatures = true
        } else {
            self.simulateOnDeviceAIFeatures = UserDefaults.standard.bool(forKey: Self.simulateOnDeviceAIFeaturesDefaultsKey)
        }
        self.askedPolicyQuestions = Self.loadAskedPolicyQuestionsFromDefaults()
        self.cachedPolicyQuestionSuggestions = Self.loadCachedPolicyQuestionSuggestionsFromDefaults()
        self.cachedPolicyQuestionSuggestionsHash = Self.loadCachedPolicyQuestionSuggestionsHashFromDefaults()
        self.savedQuizProgress = Self.loadSavedQuizProgressFromDefaults()
        self.readLessonIDs = Self.loadReadLessonIDsFromDefaults()
        fetchUserProfile()
        fetchSavedQuizResult()
    }

    private static func loadAskedPolicyQuestionsFromDefaults() -> [String] {
        let raw = UserDefaults.standard.array(forKey: askedPolicyQuestionsDefaultsKey) as? [String] ?? []
        return raw
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private func persistAskedPolicyQuestions() {
        UserDefaults.standard.set(askedPolicyQuestions, forKey: Self.askedPolicyQuestionsDefaultsKey)
    }

    private static func loadCachedPolicyQuestionSuggestionsFromDefaults() -> [String] {
        let raw = UserDefaults.standard.array(forKey: policyQuestionSuggestionCacheDefaultsKey) as? [String] ?? []
        return raw
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private static func loadCachedPolicyQuestionSuggestionsHashFromDefaults() -> String? {
        let value = UserDefaults.standard.string(forKey: policyQuestionSuggestionCacheHashDefaultsKey)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let value, !value.isEmpty else { return nil }
        return value
    }

    private func persistPolicyQuestionSuggestionCache() {
        UserDefaults.standard.set(
            cachedPolicyQuestionSuggestions,
            forKey: Self.policyQuestionSuggestionCacheDefaultsKey
        )
        UserDefaults.standard.set(
            cachedPolicyQuestionSuggestionsHash,
            forKey: Self.policyQuestionSuggestionCacheHashDefaultsKey
        )
    }
    
    private static func loadSavedQuizProgressFromDefaults() -> SavedQuizProgress? {
        guard let data = UserDefaults.standard.data(forKey: savedQuizProgressDefaultsKey) else { return nil }
        return try? JSONDecoder().decode(SavedQuizProgress.self, from: data)
    }
    
    private func persistSavedQuizProgress() {
        guard let savedQuizProgress, let data = try? JSONEncoder().encode(savedQuizProgress) else {
            UserDefaults.standard.removeObject(forKey: Self.savedQuizProgressDefaultsKey)
            return
        }
        UserDefaults.standard.set(data, forKey: Self.savedQuizProgressDefaultsKey)
    }

    private static func loadReadLessonIDsFromDefaults() -> Set<String> {
        guard let raw = UserDefaults.standard.array(forKey: lessonsReadDefaultsKey) as? [String] else {
            return []
        }
        return Set(raw.filter { !$0.isEmpty })
    }

    private func persistReadLessonIDs() {
        UserDefaults.standard.set(Array(readLessonIDs), forKey: Self.lessonsReadDefaultsKey)
    }

    func markLessonAsRead(id: String) {
        guard !id.isEmpty else { return }
        guard !readLessonIDs.contains(id) else { return }
        readLessonIDs.insert(id)
        persistReadLessonIDs()
    }

    func isLessonRead(id: String) -> Bool {
        readLessonIDs.contains(id)
    }

    func askedPolicyQuestionsHash() -> String {
        let joined = askedPolicyQuestions.joined(separator: "\u{001F}")
        let digest = SHA256.hash(data: Data(joined.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    func cachedPolicyQuestionSuggestions(forHash hash: String) -> [String]? {
        guard
            !hash.isEmpty,
            hash == cachedPolicyQuestionSuggestionsHash,
            !cachedPolicyQuestionSuggestions.isEmpty
        else {
            return nil
        }
        return cachedPolicyQuestionSuggestions
    }

    func saveCachedPolicyQuestionSuggestions(_ suggestions: [String], forHash hash: String) {
        let cleaned = suggestions
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !hash.isEmpty, !cleaned.isEmpty else { return }
        cachedPolicyQuestionSuggestions = Array(cleaned.prefix(3))
        cachedPolicyQuestionSuggestionsHash = hash
        persistPolicyQuestionSuggestionCache()
    }

    func clearCachedPolicyQuestionSuggestions() {
        cachedPolicyQuestionSuggestions = []
        cachedPolicyQuestionSuggestionsHash = nil
        persistPolicyQuestionSuggestionCache()
    }

    func recordAskedPolicyQuestion(_ question: String) {
        let cleaned = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        askedPolicyQuestions.append(cleaned)
        if askedPolicyQuestions.count > maxStoredAskedQuestions {
            askedPolicyQuestions = Array(askedPolicyQuestions.suffix(maxStoredAskedQuestions))
        }
        persistAskedPolicyQuestions()
        clearCachedPolicyQuestionSuggestions()
    }

    func clearAskedPolicyQuestions() {
        askedPolicyQuestions = []
        persistAskedPolicyQuestions()
        clearCachedPolicyQuestionSuggestions()
    }
    
    func queuePendingChatQuestion(_ question: String) {
        let cleaned = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        pendingChatQuestion = cleaned
    }
    
    func consumePendingChatQuestion() -> String? {
        let question = pendingChatQuestion?.trimmingCharacters(in: .whitespacesAndNewlines)
        pendingChatQuestion = nil
        guard let question, !question.isEmpty else { return nil }
        return question
    }
    
    func fetchUserProfile() {
        do {
            let descriptor = FetchDescriptor<UserProfile>()
            self.userProfile = try modelContext.fetch(descriptor).first
        } catch {
            print("Failed to fetch user profile: \(error)")
        }
    }
    
    func saveUserProfile(name: String, age: Int) {
        if let existingProfile = userProfile {
            existingProfile.name = name
            existingProfile.age = age
        } else {
            let newProfile = UserProfile(name: name, age: age)
            modelContext.insert(newProfile)
            self.userProfile = newProfile
        }
        try? modelContext.save()
    }
    
    func saveHomeAddress(_ address: ResolvedHomeAddress) {
        let profile: UserProfile
        if let existing = userProfile {
            profile = existing
        } else {
            let created = UserProfile(name: "", age: 16)
            modelContext.insert(created)
            profile = created
            userProfile = created
        }
        
        profile.homeAddressDisplay = address.displayAddress
        profile.homeAddressPostcode = address.postcode
        profile.homeAddressSlug = address.slug
        profile.homeLatitude = address.latitude
        profile.homeLongitude = address.longitude
        
        do {
            try modelContext.save()
            fetchUserProfile()
            print("✅ Successfully saved home address.")
        } catch {
            print("❌ Failed to save home address: \(error)")
        }
    }
    
    func clearHomeAddress() {
        guard let profile = userProfile else { return }
        profile.homeAddressDisplay = nil
        profile.homeAddressPostcode = nil
        profile.homeAddressSlug = nil
        profile.homeLatitude = nil
        profile.homeLongitude = nil
        do {
            try modelContext.save()
            fetchUserProfile()
            print("✅ Cleared home address.")
        } catch {
            print("❌ Failed to clear home address: \(error)")
        }
    }
        
    func fetchSavedQuizResult() {
        do {
            var descriptor = FetchDescriptor<QuizResult>()
            descriptor.sortBy = [SortDescriptor(\.dateCompleted, order: .reverse)]
            descriptor.fetchLimit = 1
            self.savedQuizResult = try modelContext.fetch(descriptor).first
        } catch {
            print("Failed to fetch saved quiz result: \(error)")
        }
    }
        
    func computeUserAnswersHash(_ answers: [Int: Int]) -> String {
        let sortedKeys = answers.keys.sorted()
        let joined = sortedKeys.map { "\($0):\(answers[$0]!)" }.joined(separator: ",")
        let digest = SHA256.hash(data: Data(joined.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    func saveQuizResult(
        userAnswers: [Int: Int],
        overallSummary: OverallSummary?,
        categorySummaries: [String: String],
        userBeliefsHighlights: [StoredQuizHighlight] = [],
        partyHighlights: [String: [StoredQuizHighlight]] = [:],
        clearSavedProgress: Bool = true
    ) {
        if clearSavedProgress {
            clearSavedQuizProgress()
        }
        deleteQuizResult(andSave: false, clearSavedProgress: clearSavedProgress)
        let newResult = QuizResult(
            dateCompleted: .now,
            userAnswers: userAnswers,
            userAnswersHash: computeUserAnswersHash(userAnswers),
            overallSummary: overallSummary,
            categorySummaries: categorySummaries,
            userBeliefsHighlights: userBeliefsHighlights,
            partyHighlights: partyHighlights
        )
        modelContext.insert(newResult)
        
        do {
            try modelContext.save()
            self.savedQuizResult = newResult
            print("✅ Successfully saved quiz result with summaries to database.")
        } catch {
            print("❌ Failed to save quiz result: \(error)")
        }
    }
    
    func saveQuizProgress(
        currentQuestionIndex: Int,
        userAnswers: [Int: Int],
        totalQuestions: Int,
        orderedQuestionIDs: [Int]
    ) {
        let safeTotal = max(totalQuestions, 1)
        let safeIndex = min(max(currentQuestionIndex, 0), safeTotal - 1)
        if let existing = savedQuizProgress,
           existing.currentQuestionIndex == safeIndex,
           existing.userAnswers == userAnswers,
           existing.totalQuestions == safeTotal,
           existing.orderedQuestionIDs == orderedQuestionIDs {
            return
        }

        savedQuizProgress = SavedQuizProgress(
            currentQuestionIndex: safeIndex,
            userAnswers: userAnswers,
            totalQuestions: safeTotal,
            orderedQuestionIDs: orderedQuestionIDs,
            updatedAt: .now
        )
        persistSavedQuizProgress()
    }
    
    func clearSavedQuizProgress() {
        savedQuizProgress = nil
        persistSavedQuizProgress()
    }
        
    func deleteQuizResult(andSave: Bool = true, clearSavedProgress: Bool = true) {
        let descriptor = FetchDescriptor<QuizResult>()
        if let existingResults = try? modelContext.fetch(descriptor) {
            for result in existingResults {
                modelContext.delete(result)
            }
        }
        
        if clearSavedProgress {
            clearSavedQuizProgress()
        }
        
        if andSave {
            do {
                try modelContext.save()
                self.savedQuizResult = nil
                print("✅ Successfully deleted old quiz result.")
            } catch {
                print("❌ Failed to delete old quiz result: \(error)")
            }
        }
    }
    
    func fetchChoice(for ballotPaperId: String) {
        do {
            let predicate = #Predicate<ElectionChoice> { $0.ballotPaperId == ballotPaperId }
            var descriptor = FetchDescriptor<ElectionChoice>(predicate: predicate)
            descriptor.fetchLimit = 1
            self.currentElectionChoice = try modelContext.fetch(descriptor).first
        } catch {
            print("Failed to fetch choice for ballot \(ballotPaperId): \(error)")
            self.currentElectionChoice = nil
        }
    }
    
    func fetchChoiceForChatContext() {
        do {
            var descriptor = FetchDescriptor<ElectionChoice>()
            descriptor.sortBy = [SortDescriptor(\.ballotPaperId, order: .reverse)]
            let choices = try modelContext.fetch(descriptor)
            
            if let withCandidate = choices.first(where: hasPickedCandidate) {
                currentElectionChoice = withCandidate
            } else {
                currentElectionChoice = choices.first
            }
        } catch {
            print("Failed to fetch election choice for chat context: \(error)")
            currentElectionChoice = nil
        }
    }
    
    func updateVotingMethod(for ballotPaperId: String, method: VotingMethod) {
        let choice: ElectionChoice
        if let existingChoice = currentElectionChoice, existingChoice.ballotPaperId == ballotPaperId {
            choice = existingChoice
        } else {
            let newChoice = ElectionChoice(ballotPaperId: ballotPaperId)
            modelContext.insert(newChoice)
            choice = newChoice
        }
        choice.votingMethod = method
        saveContextAndRefresh(ballotPaperId: ballotPaperId)
    }
    
    func updatePickedCandidate(for ballotPaperId: String, candidate: Candidate?) {
        let choice: ElectionChoice
        if let existingChoice = currentElectionChoice, existingChoice.ballotPaperId == ballotPaperId {
            choice = existingChoice
        } else {
            let newChoice = ElectionChoice(ballotPaperId: ballotPaperId)
            modelContext.insert(newChoice)
            choice = newChoice
        }

        if let candidate = candidate {
            if choice.pickedCandidateId == candidate.id {
                choice.pickedCandidateId = nil
                choice.pickedCandidateName = nil
                choice.pickedCandidateParty = nil
            } else {
                choice.pickedCandidateId = candidate.id
                choice.pickedCandidateName = candidate.person.name
                choice.pickedCandidateParty = candidate.party.partyName
            }
        }
        
        saveContextAndRefresh(ballotPaperId: ballotPaperId)
    }

    func markCalendarEventsAdded(for ballotPaperId: String) {
        let choice: ElectionChoice
        if let existingChoice = currentElectionChoice, existingChoice.ballotPaperId == ballotPaperId {
            choice = existingChoice
        } else {
            let newChoice = ElectionChoice(ballotPaperId: ballotPaperId)
            modelContext.insert(newChoice)
            choice = newChoice
        }
        choice.calendarEventsAdded = true
        saveContextAndRefresh(ballotPaperId: ballotPaperId)
    }
    
    private func saveContextAndRefresh(ballotPaperId: String) {
        do {
            try modelContext.save()
            print("✅ Successfully saved election choice to database.")
            fetchChoice(for: ballotPaperId)
        } catch {
            print("❌ Failed to save election choice: \(error)")
        }
    }
    
    private func hasPickedCandidate(_ choice: ElectionChoice) -> Bool {
        let name = choice.pickedCandidateName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let party = choice.pickedCandidateParty?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return !name.isEmpty && !party.isEmpty
    }
    
    func setDemoModeEnabled(_ enabled: Bool) {
        isDemoModeEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: Self.demoModeDefaultsKey)
    }

    func setUseMockLocationAndElectoralData(_ enabled: Bool) {
        useMockLocationAndElectoralData = enabled
        UserDefaults.standard.set(enabled, forKey: Self.useMockLocationAndElectoralDataDefaultsKey)
    }

    func setSimulateOnDeviceAIFeatures(_ enabled: Bool) {
        simulateOnDeviceAIFeatures = enabled
        UserDefaults.standard.set(enabled, forKey: Self.simulateOnDeviceAIFeaturesDefaultsKey)
    }

    /// Use mock location and bundled electoral data (London demo). When false and demo mode is on, use real location and APIs.
    var shouldUseMockLocationAndElectoralData: Bool {
        isDemoModeEnabled && useMockLocationAndElectoralData
    }

    /// Use simulated AI responses (quiz, quiz results, chat) instead of Apple Foundation Models.
    var shouldSimulateOnDeviceAIFeatures: Bool {
        isDemoModeEnabled && simulateOnDeviceAIFeatures
    }

    /// Prefills app data for Swift Student Challenge demo mode (simulator judging).
    /// Call after enabling demo mode and when the user confirms "App set up for demo mode".
    /// Sets: profile (name, age), London demo address, and quiz progress at 48/50 questions answered.
    func applyDemoModePrefills(demoName: String = "Gabriel", demoAge: Int = 16) {
        saveUserProfile(name: demoName, age: demoAge)
        let londonAddress = DemoDataStore.shared.defaultHomeAddress
        saveHomeAddress(londonAddress)

        let orderedQuestionIDs = Self.loadOrderedQuestionIDsFromBundle()
        let totalQuestions = min(50, orderedQuestionIDs.count)
        let answeredCount = min(48, totalQuestions)
        let userAnswers = Dictionary(uniqueKeysWithValues: orderedQuestionIDs.prefix(answeredCount).map { ($0, 0) })
        let currentIndex = answeredCount

        savedQuizProgress = SavedQuizProgress(
            currentQuestionIndex: currentIndex,
            userAnswers: userAnswers,
            totalQuestions: totalQuestions,
            orderedQuestionIDs: Array(orderedQuestionIDs.prefix(totalQuestions)),
            updatedAt: .now
        )
        persistSavedQuizProgress()
    }

    private static func loadOrderedQuestionIDsFromBundle() -> [Int] {
        guard let url = Bundle.main.url(forResource: "questions", withExtension: "json") else { return Array(1...50) }
        guard let data = try? Data(contentsOf: url) else { return Array(1...50) }
        struct QuestionIDOnly: Decodable { let id: Int; enum CodingKeys: String, CodingKey { case id = "Question_Number" } }
        let decoded = (try? JSONDecoder().decode([QuestionIDOnly].self, from: data)) ?? []
        return decoded.map(\.id)
    }
    
    func clearAllData() {
        // Wipe quiz state first so the quiz view never shows stale results or progress, even if DB save fails.
        savedQuizResult = nil
        clearSavedQuizProgress()
        for key in Self.appStorageKeysToClearOnReset {
            UserDefaults.standard.removeObject(forKey: key)
        }
        readLessonIDs = []
        setDemoModeEnabled(false)
        setUseMockLocationAndElectoralData(true)
        setSimulateOnDeviceAIFeatures(true)
        clearAskedPolicyQuestions()

        do {
            let profiles = try modelContext.fetch(FetchDescriptor<UserProfile>())
            profiles.forEach { modelContext.delete($0) }

            let choices = try modelContext.fetch(FetchDescriptor<ElectionChoice>())
            choices.forEach { modelContext.delete($0) }

            let quizResults = try modelContext.fetch(FetchDescriptor<QuizResult>())
            quizResults.forEach { modelContext.delete($0) }

            try modelContext.save()
            userProfile = nil
            currentElectionChoice = nil
            fetchSavedQuizResult()
            print("✅ Successfully cleared all app data.")
        } catch {
            print("❌ Failed to clear all app data: \(error)")
        }
    }
}
