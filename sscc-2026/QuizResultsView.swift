//
//  QuizResultsView.swift
//  sscc-2026
//
//  Created by Gabriel Lam on 12/10/2025.
//

import SwiftUI
import Charts

enum QuizResultsDisplayMode {
    case standalone
    case embedded
}

/// Deterministic category alignment (0–10) derived from user answers and party positions per category.
struct PartyCategoryScore {
    var categoryName: String
    var scoreOutOf10: Int
}

struct PartyResult: Identifiable {
    let id = UUID()
    let name: String
    let alignment: Double
    let color: Color
    let rawScore: Int
    var summary: String? = nil
    var highlights: [QuizSummaryHighlight] = []
    var categoryScores: [PartyCategoryScore] = []
}

struct CategoryResult: Identifiable {
    let id: String
    let name: String
    let partyResults: [PartyResult]
}

/// Demo-mode payload: all quiz results content that would otherwise come from the AFM.
struct DemoQuizResultsPayload: Codable {
    var userBeliefsSummary: String
    var userBeliefsHighlights: [StoredQuizHighlight]
    var partySummaries: [String: PartySummaryEntry]

    struct PartySummaryEntry: Codable {
        var summary: String
        var highlights: [StoredQuizHighlight]
    }

    static func loadFromBundle() -> DemoQuizResultsPayload? {
        guard let url = Bundle.main.url(forResource: "demo_quiz_results", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(DemoQuizResultsPayload.self, from: data)
    }
}

struct QuizResultsView: View {
    @EnvironmentObject var userDataStore: UserDataStore
    
    let questions: [QuizQuestion]
    let userAnswers: [Int: Int]
    let savedResult: QuizResult?
    let displayMode: QuizResultsDisplayMode
    let onOpenChatQuestion: ((String) -> Void)?
    
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dismiss) private var dismiss
    @StateObject private var generativeService = GenerativeAIService()
    @State private var userBeliefsSummary: String? = nil
    @State private var userBeliefsHighlights: [QuizSummaryHighlight] = []
    @State private var isLoadingSummaries = false
    
    @State private var overallPartyResults: [PartyResult] = []
    @State private var categoryResults: [CategoryResult] = []
    @State private var userTotalScore: Int = 0
    
    private var isNewResult: Bool {
        savedResult == nil
    }
    
    init(
        questions: [QuizQuestion],
        userAnswers: [Int: Int],
        savedResult: QuizResult?,
        displayMode: QuizResultsDisplayMode = .standalone,
        onOpenChatQuestion: ((String) -> Void)? = nil
    ) {
        self.questions = questions
        self.userAnswers = userAnswers
        self.savedResult = savedResult
        self.displayMode = displayMode
        self.onOpenChatQuestion = onOpenChatQuestion
    }
    
    private func logSummaryHighlightDebug(_ message: String) {
        #if DEBUG
        print("[QuizResultsHighlights] \(message)")
        #endif
    }

    var body: some View {
        Group {
            if displayMode == .standalone {
                NavigationStack {
                    resultsContent
                        .navigationTitle("Quiz Results")
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button("Done") {
                                    if isNewResult {
                                        let summaryToSave = constructOverallSummary()
                                        let storedHighlights = userBeliefsHighlights.map { StoredQuizHighlight(word: $0.word, question: $0.question) }
                                        let partyHighlights = Dictionary(uniqueKeysWithValues: overallPartyResults.map { result in
                                            (result.name, result.highlights.map { StoredQuizHighlight(word: $0.word, question: $0.question) })
                                        })
                                        userDataStore.saveQuizResult(
                                            userAnswers: userAnswers,
                                            overallSummary: summaryToSave,
                                            categorySummaries: [:],
                                            userBeliefsHighlights: storedHighlights,
                                            partyHighlights: partyHighlights,
                                            clearSavedProgress: userDataStore.savedQuizProgress == nil
                                        )
                                    }
                                    
                                    dismiss()
                                }
                            }
                        }
                }
                .navigationBarBackButtonHidden()
            } else {
                resultsBodyContent
                    .padding(.horizontal, 16)
                    .padding(.vertical, 16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .environment(\.openURL, OpenURLAction { url in
                        handleSummaryHighlightURL(url)
                        return .handled
                    })
            }
        }
        .onAppear {
            loadResults()
        }
        .onChange(of: userAnswers) {
            // Re-run when answers change (e.g. returning from "See early results" after continuing quiz)
            // so we recheck hash match and regenerate AI summary if needed.
            loadResults()
        }
    }

    private var resultsBodyContent: some View {
        VStack(alignment: .leading, spacing: 30) {
            if displayMode == .standalone {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Your Results").font(.largeTitle).fontWeight(.bold)
                        .accessibilityAddTraits(.isHeader)
                    Text("Based on your answers, here's how your views align with the major parties.").font(.subheadline).foregroundStyle(.secondary)
                }
            }
            
            if generativeService.isAvailable || userDataStore.shouldSimulateOnDeviceAIFeatures {
                overallBeliefsSummaryView()
            }
            
            Section {
                VStack(alignment: .leading) {
                    Text("Overall Alignment").font(.title2).fontWeight(.bold).padding(.bottom, 5)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(overallPartyResults.sorted(by: { $0.alignment > $1.alignment })) { result in
                        PartyResultRow(
                            result: result,
                            summaryAttributed: result.summary.map { text in
                                result.highlights.isEmpty
                                    ? AttributedString(text)
                                    : partySummaryAttributedText(summary: text, highlights: result.highlights, partyName: result.name)
                            },
                            isLoading: isLoadingSummaries,
                            onTapLink: handleSummaryHighlightURL
                        )
                    }
                }
            }
            
            Divider()
            
            VStack(alignment: .leading, spacing: 20) {
                Text("Category Breakdown").font(.title2).fontWeight(.bold).padding(.bottom, 4)
                    .accessibilityAddTraits(.isHeader)
                LazyVStack(alignment: .leading, spacing: 12) {
                    ForEach(Array(categoryResults.enumerated()), id: \.element.id) { categoryIndex, categoryResult in
                        CategoryBarChartView(
                            categoryResult: categoryResult,
                            partyColor: PartyAppearance.color,
                            partyLogoName: PartyAppearance.logoAssetName,
                            suggestedQuestion: suggestedQuestion(for: categoryResult),
                            suggestedQuestionIndex: suggestedQuestionIndex(for: categoryResult)
                        )
                    }
                }
            }
        }
    }

    /// Deterministic suggested question for one category; nil if fewer than two parties.
    private func suggestedQuestion(for categoryResult: CategoryResult) -> String? {
        let sorted = categoryResult.partyResults.sorted { $0.alignment > $1.alignment }
        guard let top = sorted.first, let other = sorted.dropFirst().first else { return nil }
        return "Explain about the \(categoryResult.name) policies differences between \(top.name) and \(other.name)?"
    }

    /// Index of this category's suggested question in the flat list (for quiz-chat deeplink).
    private func suggestedQuestionIndex(for categoryResult: CategoryResult) -> Int? {
        suggestedQuestionAndIndexByCategoryId[categoryResult.id]?.index
    }

    /// Ordered list of suggested question strings (for URL handler).
    private var suggestedQuestions: [String] {
        categoryResults.compactMap { suggestedQuestion(for: $0) }
    }

    /// Category id -> (question, index in suggestedQuestions).
    private var suggestedQuestionAndIndexByCategoryId: [String: (question: String, index: Int)] {
        var result: [String: (String, Int)] = [:]
        var index = 0
        for categoryResult in categoryResults {
            if let q = suggestedQuestion(for: categoryResult) {
                result[categoryResult.id] = (q, index)
                index += 1
            }
        }
        return result
    }

    private var resultsContent: some View {
        ScrollView {
            resultsBodyContent
                .padding(.horizontal, 16)
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .environment(\.openURL, OpenURLAction { url in
            handleSummaryHighlightURL(url)
            return .handled
        })
    }

    private func loadResults() {
        calculateResults()
        
        if userDataStore.shouldSimulateOnDeviceAIFeatures {
            loadDemoResults()
            return
        }
        
        let currentHash = userDataStore.computeUserAnswersHash(userAnswers)
        logSummaryHighlightDebug("loadResults: Current Hash = \(currentHash)")
        
        if let savedResult = savedResult {
            logSummaryHighlightDebug("loadResults: Found savedResult. Hash = \(savedResult.userAnswersHash)")
            if savedResult.overallSummary != nil && savedResult.userAnswersHash == currentHash {
                logSummaryHighlightDebug("loadResults: Hash match! Using saved summaries.")
                updateViewWithSavedSummaries(from: savedResult)
            } else {
                logSummaryHighlightDebug("loadResults: Hash mismatch or missing summary. Regenerating.")
                Task {
                    await generateAllSummaries()
                    saveGeneratedSummaryIfNeeded()
                }
            }
        } else {
            logSummaryHighlightDebug("loadResults: No savedResult (New Result). Generating.")
            Task {
                await generateAllSummaries()
                saveGeneratedSummaryIfNeeded()
            }
        }
    }

    /// Loads demo quiz results from JSON and applies them (no AFM calls).
    private func loadDemoResults() {
        isLoadingSummaries = true
        Task {
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard let payload = DemoQuizResultsPayload.loadFromBundle() else {
                isLoadingSummaries = false
                return
            }
            self.userBeliefsSummary = payload.userBeliefsSummary
            self.userBeliefsHighlights = payload.userBeliefsHighlights.map {
                QuizSummaryHighlight(word: $0.word, question: $0.question)
            }
            for (partyName, entry) in payload.partySummaries {
                guard let index = overallPartyResults.firstIndex(where: { $0.name == partyName }) else { continue }
                var updated = overallPartyResults[index]
                updated.summary = entry.summary
                updated.highlights = entry.highlights.map {
                    QuizSummaryHighlight(word: $0.word, question: $0.question)
                }
                overallPartyResults[index] = updated
            }
            isLoadingSummaries = false
        }
    }
    
    private func constructOverallSummary() -> OverallSummary {
        func getSummary(for party: String) -> String {
            overallPartyResults.first { $0.name == party }?.summary ?? ""
        }
        return OverallSummary(
            userBeliefsSummary: self.userBeliefsSummary ?? "",
            labourAlignment: getSummary(for: "Labour"),
            liberalDemocratsAlignment: getSummary(for: "Liberal Democrats"),
            greenPartyAlignment: getSummary(for: "Green"),
            reformUkAlignment: getSummary(for: "Reform UK"),
            conservativeAlignment: getSummary(for: "Conservatives")
        )
    }

    private func generateAllSummaries() async {
        guard generativeService.isAvailable else { return }
        
        isLoadingSummaries = true
        logSummaryHighlightDebug("Starting summary generation flow.")
        
        if let structured = await generativeService.generateUserBeliefsSummaryStructured(
            questions: questions,
            userAnswers: userAnswers
        ) {
            self.userBeliefsSummary = structured.summaryText
            self.userBeliefsHighlights = structured.highlights
            logSummaryHighlightDebug(
                "Structured summary applied. Summary length: \(structured.summaryText.count), Highlight count: \(structured.highlights.count), Words: \(structured.highlights.map(\.word))"
            )
        } else {
            logSummaryHighlightDebug("Structured summary returned nil.")
        }
        
        let capturedQuestions = self.questions
        let capturedAnswers = self.userAnswers
        await withTaskGroup(of: (String, String?, [QuizSummaryHighlight]).self) { group in
            for i in overallPartyResults.indices {
                let party = overallPartyResults[i]
                group.addTask {
                    let matchingQuestions = capturedQuestions.filter { question in
                        let userAnswer = capturedAnswers[question.id, default: 0]
                        return userAnswer == self.getPartyScore(for: party.name, in: question)
                    }
                    let summary = await self.generativeService.generatePartyAlignmentSummary(
                        partyName: party.name,
                        matchingQuestions: matchingQuestions
                    )
                    let summaryText = summary ?? ""
                    let highlights = summaryText.isEmpty ? [] : await self.generativeService.generatePartyAlignmentHighlights(
                        for: summaryText,
                        partyName: party.name
                    )
                    return (party.name, summary, highlights)
                }
            }
            
            for await (partyName, summary, highlights) in group {
                if let index = self.overallPartyResults.firstIndex(where: { $0.name == partyName }) {
                    self.overallPartyResults[index].summary = summary
                    self.overallPartyResults[index].highlights = highlights
                }
            }
        }
        
        isLoadingSummaries = false
        logSummaryHighlightDebug("Summary generation flow completed.")
    }
    
    private func saveGeneratedSummaryIfNeeded() {
        guard let savedResult = savedResult else { return }
        // If we are here, we have regenerated summaries for an existing result (e.g. hash mismatch).
        // Save the updated summaries and highlights.
        let summaryToSave = constructOverallSummary()
        let storedHighlights = userBeliefsHighlights.map { StoredQuizHighlight(word: $0.word, question: $0.question) }
        let partyHighlights = Dictionary(uniqueKeysWithValues: overallPartyResults.map { result in
            (result.name, result.highlights.map { StoredQuizHighlight(word: $0.word, question: $0.question) })
        })
        userDataStore.saveQuizResult(
            userAnswers: userAnswers,
            overallSummary: summaryToSave,
            categorySummaries: savedResult.categorySummaries,
            userBeliefsHighlights: storedHighlights,
            partyHighlights: partyHighlights,
            clearSavedProgress: userDataStore.savedQuizProgress == nil
        )
    }
    
    private func updateViewWithSavedSummaries(from savedResult: QuizResult) {
        guard let savedOverallSummary = savedResult.overallSummary else { return }
        
        self.userBeliefsSummary = savedOverallSummary.userBeliefsSummary
        self.userBeliefsHighlights = savedResult.userBeliefsHighlights.map {
            QuizSummaryHighlight(word: $0.word, question: $0.question)
        }
        logSummaryHighlightDebug(
            "Loaded saved summary and highlights. Summary length: \(savedOverallSummary.userBeliefsSummary.count), Highlights: \(userBeliefsHighlights.count)"
        )
        
        func updateSummary(for party: String, with summary: String) {
            if let index = self.overallPartyResults.firstIndex(where: { $0.name == party }) {
                self.overallPartyResults[index].summary = summary
            }
        }
        
        updateSummary(for: "Labour", with: savedOverallSummary.labourAlignment)
        updateSummary(for: "Liberal Democrats", with: savedOverallSummary.liberalDemocratsAlignment)
        updateSummary(for: "Green", with: savedOverallSummary.greenPartyAlignment)
        updateSummary(for: "Reform UK", with: savedOverallSummary.reformUkAlignment)
        updateSummary(for: "Conservatives", with: savedOverallSummary.conservativeAlignment)

        for (partyName, storedHighlights) in savedResult.partyHighlights {
            let highlights = storedHighlights.map { QuizSummaryHighlight(word: $0.word, question: $0.question) }
            if let index = overallPartyResults.firstIndex(where: { $0.name == partyName }) {
                overallPartyResults[index].highlights = highlights
            }
        }
        // categoryScores are computed deterministically in calculateResults(); no need to load
    }

    private nonisolated func getPartyScore(for partyName: String, in question: QuizQuestion) -> Int {
        switch partyName {
        case "Labour": return question.labourScore
        case "Liberal Democrats": return question.libDemScore
        case "Green": return question.greenScore
        case "Reform UK": return question.reformScore
        case "Conservatives": return question.conservativeScore
        default: return 0
        }
    }

    @ViewBuilder
    private func overallBeliefsSummaryView() -> some View {
        let content = Group {
            if isLoadingSummaries {
                ShimmeringPlaceholder()
            } else if let summary = userBeliefsSummary, !summary.isEmpty {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "sparkles").font(.callout).foregroundStyle(.purple)
                        .accessibilityHidden(true)
                    highlightedSummaryWithIcons(summary: summary)
                        .font(.callout).italic()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding()

        if #available(iOS 26, *) {
            content
                .glassEffect(.regular, in: .rect(cornerRadius: 12))
        } else {
            content
                .background(.ultraThinMaterial, in: .rect(cornerRadius: 12))
        }
    }
    
    /// Summary text with a small question mark icon inline after each highlighted phrase.
    private func highlightedSummaryWithIcons(summary: String) -> Text {
        let segments = highlightedSummarySegments(summary: summary)
        return segments.reduce(Text(verbatim: "")) { acc, segment in
            switch segment {
            case .plain(let str):
                return Text("\(acc)\(Text(verbatim: str))")
            case .highlight(let str, let index):
                var attr = AttributedString(str)
                attr.underlineStyle = Text.LineStyle(pattern: .dash, color: .blue)
                attr.foregroundColor = .blue
                attr.link = URL(string: "quiz-highlight://\(index)")
                let icon = Text(Image(systemName: "questionmark.circle")).font(.caption2).foregroundStyle(.blue)
                return Text("\(acc)\(Text(attr))\(icon)")
            }
        }
    }

    private enum SummarySegment: Equatable {
        case plain(String)
        case highlight(String, index: Int)
    }

    private func highlightedSummarySegments(summary: String) -> [SummarySegment] {
        guard !userBeliefsHighlights.isEmpty else { return [.plain(summary)] }
        var ranges: [(Range<String.Index>, Int)] = []
        for (index, highlight) in userBeliefsHighlights.enumerated() {
            guard let range = summary.range(of: highlight.word, options: [.caseInsensitive, .diacriticInsensitive]) else { continue }
            ranges.append((range, index))
        }
        ranges.sort(by: { $0.0.lowerBound < $1.0.lowerBound })
        var segments: [SummarySegment] = []
        var current = summary.startIndex
        for (range, index) in ranges {
            if range.lowerBound > current {
                segments.append(.plain(String(summary[current..<range.lowerBound])))
            }
            segments.append(.highlight(String(summary[range]), index: index))
            current = range.upperBound
        }
        if current < summary.endIndex {
            segments.append(.plain(String(summary[current..<summary.endIndex])))
        }
        return segments.isEmpty ? [.plain(summary)] : segments
    }

    private func partySummaryAttributedText(summary: String, highlights: [QuizSummaryHighlight], partyName: String) -> AttributedString {
        var attributed = AttributedString(summary)
        let encodedParty = partyName.addingPercentEncoding(withAllowedCharacters: .urlHostAllowed) ?? partyName
        for (index, highlight) in highlights.enumerated() {
            guard let range = attributed.range(of: highlight.word, options: [.caseInsensitive, .diacriticInsensitive]) else {
                #if DEBUG
                print("[QuizHighlight] partySummaryAttributedText: word \"\(highlight.word)\" not found in summary for \(partyName), skipping link")
                #endif
                continue
            }
            attributed[range].underlineStyle = Text.LineStyle(pattern: .dash, color: .blue)
            attributed[range].foregroundColor = .blue
            let linkURL = "quiz-highlight://\(encodedParty)/\(index)"
            attributed[range].link = URL(string: linkURL)
            #if DEBUG
            if index == 0 { print("[QuizHighlight] partySummaryAttributedText: set first link for \(partyName): \(linkURL)") }
            #endif
        }
        return attributed
    }
    
    private func handleSummaryHighlightURL(_ url: URL) {
        if url.scheme == "quiz-chat", url.host == "suggested",
           let indexStr = url.pathComponents.first(where: { $0 != "/" }),
           let index = Int(indexStr),
           suggestedQuestions.indices.contains(index) {
            onOpenChatQuestion?(suggestedQuestions[index])
            return
        }
        let host = url.host ?? ""
        let decodedHost = host.removingPercentEncoding ?? host
        let pathComponents = url.pathComponents.filter { !$0.isEmpty && $0 != "/" }
        #if DEBUG
        print("[QuizHighlight] handleSummaryHighlightURL called: absoluteString=\(url.absoluteString), scheme=\(url.scheme ?? ""), host=\(host), decodedHost=\(decodedHost), pathComponents=\(pathComponents)")
        #endif
        guard url.scheme == "quiz-highlight" else {
            #if DEBUG
            print("[QuizHighlight] handleSummaryHighlightURL: scheme guard failed, returning")
            #endif
            return
        }
        if pathComponents.isEmpty, let index = Int(host), userBeliefsHighlights.indices.contains(index) {
            let question = userBeliefsHighlights[index].question.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !question.isEmpty else { return }
            logSummaryHighlightDebug("Highlight tapped (overall). Question: \"\(question)\"")
            onOpenChatQuestion?(question)
            return
        }
        let indexStr = pathComponents.first(where: { Int($0) != nil }) ?? pathComponents.last
        #if DEBUG
        let index = indexStr.flatMap { Int($0) }
        let party = overallPartyResults.first(where: { $0.name == decodedHost })
        print("[QuizHighlight] party branch: indexStr=\(indexStr ?? "nil"), index=\(index ?? -1), decodedHost=\(decodedHost), partyFound=\(party != nil), partyHighlightsCount=\(party?.highlights.count ?? 0), indicesContains=\(index.map { party?.highlights.indices.contains($0) ?? false } ?? false)")
        #endif
        if let indexStr = indexStr, let index = Int(indexStr),
           let party = overallPartyResults.first(where: { $0.name == decodedHost }),
           party.highlights.indices.contains(index) {
            let question = party.highlights[index].question.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !question.isEmpty else { return }
            logSummaryHighlightDebug("Highlight tapped (party \(decodedHost)). Question: \"\(question)\"")
            onOpenChatQuestion?(question)
        }
    }
    
    func calculateResults() {
        let parties = ["Labour", "Liberal Democrats", "Green", "Reform UK", "Conservatives"]
        let overallUserScore = userAnswers.values.reduce(0, +)
        self.userTotalScore = overallUserScore
        
        let answeredQuestions = questions.filter { userAnswers[$0.id] != nil }
        let answeredCount = answeredQuestions.count
        var overallResults: [PartyResult] = []
        if answeredCount > 0 {
            for partyName in parties {
                let agreementCount = answeredQuestions.filter { userAnswers[$0.id] == getPartyScore(for: partyName, in: $0) }.count
                let alignment = 100.0 * Double(agreementCount) / Double(answeredCount)
                overallResults.append(PartyResult(name: partyName, alignment: alignment, color: PartyAppearance.color(for: partyName), rawScore: agreementCount))
            }
        } else {
            overallResults = parties.map { PartyResult(name: $0, alignment: 0, color: PartyAppearance.color(for: $0), rawScore: 0) }
        }
        self.overallPartyResults = overallResults
        
        guard let url = Bundle.main.url(forResource: "questionCategories", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let categories = try? JSONDecoder().decode([String].self, from: data) else {
            return
        }
        
        var calculatedCategoryResults: [CategoryResult] = []
        for categoryName in categories {
            let categoryQuestions = questions.filter { $0.category == categoryName }
            if categoryQuestions.isEmpty { continue }
            let answeredInCategory = categoryQuestions.filter { userAnswers[$0.id] != nil }
            let answeredCount = answeredInCategory.count
            guard answeredCount > 0 else {
                let zeroResults = parties.map { PartyResult(name: $0, alignment: 0, color: PartyAppearance.color(for: $0), rawScore: 0) }
                calculatedCategoryResults.append(CategoryResult(id: categoryName, name: categoryName, partyResults: zeroResults))
                continue
            }
            var categoryPartyResults: [PartyResult] = []
            for partyName in parties {
                let agreementCount = answeredInCategory.filter { userAnswers[$0.id] == getPartyScore(for: partyName, in: $0) }.count
                let alignment = 100.0 * Double(agreementCount) / Double(answeredCount)
                categoryPartyResults.append(PartyResult(name: partyName, alignment: alignment, color: PartyAppearance.color(for: partyName), rawScore: agreementCount))
            }
            calculatedCategoryResults.append(CategoryResult(id: categoryName, name: categoryName, partyResults: categoryPartyResults))
        }
        self.categoryResults = calculatedCategoryResults
        
        // Populate deterministic category scores (N/10) for each overall party from categoryResults
        for i in overallPartyResults.indices {
            let partyName = overallPartyResults[i].name
            var scores: [PartyCategoryScore] = []
            for catResult in calculatedCategoryResults {
                guard let partyInCategory = catResult.partyResults.first(where: { $0.name == partyName }) else { continue }
                let outOf10 = min(10, max(0, Int(round(partyInCategory.alignment / 10))))
                scores.append(PartyCategoryScore(categoryName: catResult.name, scoreOutOf10: outOf10))
            }
            var updated = overallPartyResults[i]
            updated.categoryScores = scores
            overallPartyResults[i] = updated
        }
    }
    
}

private struct CategoryBarChartView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let categoryResult: CategoryResult
    let partyColor: (String) -> Color
    let partyLogoName: (String) -> String
    var suggestedQuestion: String? = nil
    var suggestedQuestionIndex: Int? = nil

    private static let barHeight: CGFloat = 32

    private var sortedParties: [PartyResult] {
        categoryResult.partyResults.sorted { $0.name < $1.name }
    }

    private var categoryChartAccessibilitySummary: String {
        let parts = sortedParties.map { "\($0.name) \(Int(round($0.alignment)))%" }
        return "\(categoryResult.name): \(parts.joined(separator: ", "))."
    }

    @State private var isVisible = false

    private var categoryBarChart: some View {
        Chart(sortedParties) { party in
            BarMark(
                x: .value("Alignment", isVisible ? party.alignment : 0),
                y: .value("Party", party.name),
                width: .fixed(44)
            )
            .foregroundStyle(party.color)
        }
        .chartXScale(domain: 0 ... 100)
        .chartXAxis {
            AxisMarks(values: .stride(by: 25)) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let n = value.as(Double.self) {
                        Text("\(Int(n))%")
                    }
                }
            }
        }
        .chartXAxisLabel("% alignment")
        .frame(height: max(160, CGFloat(sortedParties.count) * 52))
        .animation(reduceMotion ? nil : .easeOut(duration: 0.45), value: isVisible ? sortedParties.map { $0.alignment } : [])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Group {
                Text(categoryResult.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                categoryBarChart
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(categoryChartAccessibilitySummary)
            .accessibilityHint("Ask about this category below for more detail.")

            if let question = suggestedQuestion, let index = suggestedQuestionIndex {
                Link(destination: URL(string: "quiz-chat://suggested/\(index)") ?? URL(string: "about:blank")!) {
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: "sparkles")
                            .font(.callout)
                            .foregroundStyle(.purple)
                            .accessibilityHidden(true)
                        Text(question)
                            .font(.subheadline)
                            .italic()
                            .foregroundStyle(.primary.opacity(0.7))
                            .multilineTextAlignment(.leading)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Ask about this category")
                .accessibilityHint("Sends this question to chat.")
            }
        }
        .padding(12)
        .background(Color(uiColor: .secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .onAppear {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.5)) {
                isVisible = true
            }
        }
    }
}

struct PartyResultRow: View {
    let result: PartyResult
    var summaryAttributed: AttributedString? = nil
    let isLoading: Bool
    var onTapLink: ((URL) -> Void)? = nil
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(PartyAppearance.logoAssetName(for: result.name)).resizable().aspectRatio(contentMode: .fit).frame(width: 30, height: 30)
                    .accessibilityHidden(true)
                Text(result.name).font(.headline)
                Spacer()
                Text("\(String(format: "%.0f", result.alignment))%").font(.headline).fontWeight(.bold)
            }
            ProgressView(value: result.alignment, total: 100).tint(result.color)
            if isLoading {
                Divider()
                ShimmeringPlaceholder()
            } else if let attributed = summaryAttributed, attributed.characters.isEmpty == false {
                Divider()
                HStack(alignment: .top, spacing: 10) {
                    partySummaryText(attributed)
                }
            } else if let summary = result.summary, !summary.isEmpty {
                Divider()
                HStack(alignment: .top, spacing: 10) {
                    Text(summary).font(.caption).italic().foregroundStyle(.secondary)
                }
            }
            if !result.categoryScores.isEmpty {
                Divider()
                categoryScoresView
            }
        }
        .padding()
        .background(Color(uiColor: .secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
    
    private var categoryScoresView: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Alignment by category")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.tertiary)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 6), GridItem(.adaptive(minimum: 100), spacing: 6)], spacing: 6) {
                ForEach(result.categoryScores, id: \.categoryName) { item in
                    HStack(spacing: 4) {
                        Text(item.categoryName)
                            .font(.caption2.weight(.medium))
                        Text("\(item.scoreOutOf10)/10")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(result.color)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(result.color.opacity(0.15), in: RoundedRectangle(cornerRadius: 6))
                }
            }
        }
    }
    
    @ViewBuilder
    private func partySummaryText(_ attributed: AttributedString) -> some View {
        let base = Text(attributed).font(.caption).italic()
        if let onTap = onTapLink {
            base.environment(\.openURL, OpenURLAction { url in
                #if DEBUG
                print("[QuizHighlight] PartyResultRow OpenURLAction fired: \(url.absoluteString) (tap reached our handler)")
                #endif
                onTap(url)
                return .handled
            })
        } else {
            base.foregroundStyle(.secondary)
        }
    }
    
    private func logoName(for partyName: String) -> String {
        PartyAppearance.logoAssetName(for: partyName)
    }
}

