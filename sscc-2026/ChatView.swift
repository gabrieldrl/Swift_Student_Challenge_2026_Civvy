import SwiftUI

// MARK: - Demo chat responses (simulated AFM output for demo mode)

private struct DemoChatResponsesPayload: Codable {
    var responses: [DemoChatResponseEntry]
}

private struct DemoChatResponseEntry: Codable {
    var question: String
    var searchSteps: [String]
    /// Number of sources to show in "run N subqueries across X sources" (injected for demo; real flow uses chunk count).
    var sourceCount: Int = 1
    var step6Response: String
    var step6Sources: [DemoSourceLink]

    enum CodingKeys: String, CodingKey {
        case question, searchSteps, step6Response, step6Sources
        case sourceCount
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        question = try c.decode(String.self, forKey: .question)
        searchSteps = try c.decode([String].self, forKey: .searchSteps)
        sourceCount = try c.decodeIfPresent(Int.self, forKey: .sourceCount) ?? 1
        step6Response = try c.decode(String.self, forKey: .step6Response)
        step6Sources = try c.decode([DemoSourceLink].self, forKey: .step6Sources)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(question, forKey: .question)
        try c.encode(searchSteps, forKey: .searchSteps)
        try c.encode(sourceCount, forKey: .sourceCount)
        try c.encode(step6Response, forKey: .step6Response)
        try c.encode(step6Sources, forKey: .step6Sources)
    }
}

private struct DemoSourceLink: Codable {
    var sourceId: String
    var title: String
    var url: String
}

private enum DemoChatLoader {
    static func load() -> [DemoChatResponseEntry]? {
        guard let url = Bundle.main.url(forResource: "demo_chat_responses", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        let payload = try? JSONDecoder().decode(DemoChatResponsesPayload.self, from: data)
        return payload?.responses
    }

    /// Normalize for matching: trim, lowercase, collapse runs of whitespace to a single space.
    private static func normalizedForMatch(_ s: String) -> String {
        let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
        let components = trimmed.lowercased().components(separatedBy: .whitespacesAndNewlines)
        return components.filter { !$0.isEmpty }.joined(separator: " ")
    }

    static func lookup(for message: String, in entries: [DemoChatResponseEntry]) -> DemoChatResponseEntry? {
        let messageNorm = normalizedForMatch(message)
        return entries.first { normalizedForMatch($0.question) == messageNorm }
    }

    /// Builds a PlannerRetrievalPreview from demo entry so the existing thinking UX and response flow work unchanged.
    static func buildPreview(from entry: DemoChatResponseEntry) -> PlannerRetrievalPreview {
        var runs: [PlannerRetrievalPreviewRun] = []
        for (index, step) in entry.searchSteps.enumerated() {
            let party: String?
            let query: String
            if let colonRange = step.range(of: ": ") {
                let partyStr = String(step[..<colonRange.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
                query = String(step[colonRange.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
                party = partyStr.lowercased() == "all parties" ? nil : partyStr
            } else {
                party = nil
                query = step
            }
            let run = PlannerRetrievalPreviewRun(
                id: "demo-\(index)-\(step.prefix(40))",
                party: party,
                query: query,
                topicIds: [],
                chunks: []
            )
            runs.append(run)
        }
        let sources = entry.step6Sources.map {
            PlannerSourceLink(sourceId: $0.sourceId, title: $0.title, url: $0.url)
        }
        return PlannerRetrievalPreview(
            plannerJSON: "{\"demo\": true, \"subqueries\": \(entry.searchSteps.count)}",
            runs: runs,
            dedupedChunks: [],
            step5SelectionJSON: "{}",
            step6Response: entry.step6Response,
            step6Sources: sources
        )
    }
}

struct ChatView: View {
    @EnvironmentObject private var userDataStore: UserDataStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var ai = GenerativeAIService()
    @State private var input: String = ""
    @State private var plannerHistory: [PlannerTurn] = []
    @State private var searchRevealTasks: [UUID: Task<Void, Never>] = [:]
    @State private var candidateQuestionSuggestions: [String] = []
    @State private var isLoadingCandidateSuggestions = false
    @State private var loadedCandidateSuggestionKey: String?
    @State private var policyQuestionSuggestions: [String] = []
    @State private var isLoadingPolicySuggestions = false
    @State private var policySuggestionGenerationID = UUID()
    @State private var followUpQuestions: [String] = []
    @State private var isLoadingFollowUpQuestions = false
    @State private var followUpGenerationID = UUID()
    // Keep full step-debug UI available for future debugging without deleting it.
    #if DEBUG
    private let showDebugWorkflowUI = false
    #endif
    private let onOpenMyElections: (() -> Void)?

    init(onOpenMyElections: (() -> Void)? = nil) {
        self.onOpenMyElections = onOpenMyElections
    }

    var body: some View {
        Group {
            if ai.isAvailable || userDataStore.shouldSimulateOnDeviceAIFeatures {
                VStack(spacing: 0) {
                    conversationBody
                }
                .safeAreaInset(edge: .bottom) {
                    composerBar
                }
            } else {
                unavailableView
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if (ai.isAvailable || userDataStore.shouldSimulateOnDeviceAIFeatures) && !plannerHistory.isEmpty {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        clearState()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "xmark.circle")
                            Text("Clear")
                        }
                    }
                    .accessibilityLabel("Clear chat state")
                    .accessibilityHint("Clears conversation and starts over.")
                }
            }
        }
        .onAppear {
            guard ai.isAvailable || userDataStore.shouldSimulateOnDeviceAIFeatures else { return }
            userDataStore.fetchChoiceForChatContext()
            Task {
                await refreshPolicyQuestionSuggestions()
            }
            consumePendingQuestionIfAvailable()
        }
        .onChange(of: userDataStore.pendingChatQuestion) { _, _ in
            consumePendingQuestionIfAvailable()
        }
        .onDisappear {
            guard ai.isAvailable || userDataStore.shouldSimulateOnDeviceAIFeatures else { return }
            cancelSearchRevealTasks()
            Task {
                await ai.endGenericChatSession()
            }
        }
    }
    
    private var unavailableView: some View {
        VStack {
            Spacer()
            Text("Apple Intelligence not available on this device.")
                .font(.headline)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 24)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    
    private var composerBar: some View {
        VStack(spacing: 8) {
            if isLoadingFollowUpQuestions {
                HStack(spacing: 6) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Generating follow-up questions...")
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            } else if !followUpQuestions.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(followUpQuestions, id: \.self) { question in
                            Button {
                                send(message: question)
                            } label: {
                                HStack(alignment: .top, spacing: 6) {
                                    Image(systemName: "sparkles")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary.opacity(0.72))
                                        .padding(.top, 2)
                                        .accessibilityHidden(true)
                                    Text(question)
                                        .font(.caption2)
                                        .italic()
                                        .foregroundStyle(.secondary.opacity(0.72))
                                        .lineLimit(2)
                                        .multilineTextAlignment(.leading)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .frame(width: 190, alignment: .leading)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 8)
                                .background(.thinMaterial)
                                .clipShape(.rect(cornerRadius: 10))
                            }
                            .buttonStyle(.plain)
                            .accessibilityHint("Sends this question.")
                        }
                    }
                }
                .scrollIndicators(.hidden)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            
            AIInputBoxView(
                text: $input,
                isDisabled: input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || plannerHistory.last?.isLoading == true,
                isAIServiceAvailable: ai.isAvailable || userDataStore.shouldSimulateOnDeviceAIFeatures,
                action: send,
                useLiquidGlass: true
            )
            
            HStack(spacing: 6) {
                Image(systemName: "info.circle")
                Text("AI may not reflect party policy, check official election sources.")
            }
                .font(.caption2)
                .italic()
                .foregroundStyle(.secondary.opacity(0.8))
                .lineLimit(1)
                .minimumScaleFactor(0.86)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(.thinMaterial)
                .clipShape(.rect(cornerRadius: 10))
        }
        .padding(.horizontal)
        .padding(.vertical, 10)
    }
    
    @ViewBuilder
    private var conversationBody: some View {
        #if DEBUG
        if showDebugWorkflowUI {
            debugConversationBody
        } else {
            simpleConversationBody
        }
        #else
        simpleConversationBody
        #endif
    }
    
    private var simpleConversationBody: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 14) {
                    if plannerHistory.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Policy questions")
                                .font(.title)
                                .fontWeight(.bold)
                            Text("Ask questions about UK party policies and get answers based on policy sources, with a breakdown by party where relevant.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.bottom, 4)

                        EmptyChatState(
                            suggestions: visiblePolicySuggestions,
                            isLoadingPolicySuggestions: isLoadingPolicySuggestions,
                            candidateContext: candidatePromptContext,
                            candidateSuggestions: candidateQuestionSuggestions,
                            isLoadingCandidateSuggestions: isLoadingCandidateSuggestions,
                            onTapSuggestion: { suggestion in
                                send(message: suggestion)
                            },
                            onTapCandidateSuggestion: { suggestion, context in
                                send(
                                    message: suggestion,
                                    hiddenExtraInfo: hiddenContextTagPayload(for: context)
                                )
                            },
                            onTapEditCandidateChoice: {
                                onOpenMyElections?()
                            }
                        )
                        .task(id: candidatePromptContext?.suggestionKey ?? "none") {
                            await refreshCandidateSuggestions(for: candidatePromptContext)
                        }
                    } else {
                        ForEach(plannerHistory) { turn in
                            ChatConversationTurnRow(
                                turn: turn,
                                onToggleSearchDetails: {
                                    toggleSearchDetails(for: turn.id)
                                }
                            )
                                .id(turn.id)
                                .transition(reduceMotion ? .identity : .move(edge: .bottom).combined(with: .opacity))
                        }
                    }
                }
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: plannerHistory.count)
                .padding(.horizontal)
                .padding(.top, 10)
                .padding(.bottom, 12)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: plannerHistory.last?.id) { _, updatedId in
                guard let updatedId else { return }
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                    proxy.scrollTo(updatedId, anchor: .bottom)
                }
            }
            .onChange(of: plannerHistory.last?.step6Response) { _, _ in
                guard let updatedId = plannerHistory.last?.id else { return }
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                    proxy.scrollTo(updatedId, anchor: .bottom)
                }
            }
        }
    }
    
    #if DEBUG
    @ViewBuilder
    private var debugConversationBody: some View {
        if plannerHistory.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "list.bullet.rectangle.portrait")
                    .font(.largeTitle)
                    .foregroundStyle(.secondary)
                Text("Step 2: Planner + retrieval. Enter a question to run party-scoped subqueries and view top results.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, minHeight: 200)
            .background(.regularMaterial)
            .clipShape(RoundedRectangle(cornerRadius: 15))
            .padding(.horizontal)
        } else {
            ScrollView {
                LazyVStack(spacing: 12) {
                    ForEach(plannerHistory) { turn in
                        PlannerTurnCard(turn: turn)
                    }
                }
                .padding(.horizontal)
            }
        }
    }
    #endif

    private func send() {
        send(message: input)
    }
    
    private func send(
        message: String,
        hiddenExtraInfo: String? = nil
    ) {
        let text = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }

        input = ""
        userDataStore.recordAskedPolicyQuestion(text)
        let turn = PlannerTurn(userQuestion: text, isLoading: true)
        let turnId = turn.id
        plannerHistory.append(turn)
        
        Task {
            await refreshFollowUpQuestions(for: text)
        }
        
        Task {
            await refreshPolicyQuestionSuggestions()
        }
        
        let modelMessage: String = {
            let extra = hiddenExtraInfo?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !extra.isEmpty else { return text }
            return "\(text)\n\n<extra_info>\(extra)</extra_info>"
        }()

        if userDataStore.shouldSimulateOnDeviceAIFeatures {
            handleDemoModeSend(turnId: turnId, message: text)
            return
        }

        Task {
            let result = await ai.generatePlannerRetrievalPreview(message: modelMessage, topK: 3)
            let response = result.preview
            if let turnIndex = plannerHistory.firstIndex(where: { $0.id == turnId }) {
                plannerHistory[turnIndex].runs = response?.runs ?? []
                plannerHistory[turnIndex].dedupedChunks = response?.dedupedChunks ?? []
                plannerHistory[turnIndex].plannerJSON = response?.plannerJSON
                plannerHistory[turnIndex].step5SelectionJSON = response?.step5SelectionJSON
                plannerHistory[turnIndex].step6Response = response?.step6Response
                plannerHistory[turnIndex].step6Sources = response?.step6Sources ?? []
                if let response {
                    let presentation = buildSearchPresentation(from: response.runs)
                    plannerHistory[turnIndex].searchSubqueryCount = presentation.subqueryCount
                    plannerHistory[turnIndex].searchSourceCount = presentation.totalSourceCount
                    plannerHistory[turnIndex].searchSteps = presentation.steps
                    plannerHistory[turnIndex].visibleSearchStepCount = 0
                    plannerHistory[turnIndex].isAnimatingSearch = !presentation.steps.isEmpty
                    plannerHistory[turnIndex].isSearchDetailsCollapsed = false
                    plannerHistory[turnIndex].showFinalResponse = presentation.steps.isEmpty
                    if !presentation.steps.isEmpty {
                        startSearchReveal(for: turnId)
                    }
                } else {
                    let rawError = result.rawError ?? "Unknown error."
                    plannerHistory[turnIndex].error = "An error occurred."
                    plannerHistory[turnIndex].errorHint = userFacingErrorHint(from: rawError)
                    plannerHistory[turnIndex].errorDetail = rawError
                    plannerHistory[turnIndex].showFinalResponse = false
                }
                plannerHistory[turnIndex].isLoading = false
            }
        }
    }

    /// In demo mode: look up question in demo_chat_responses.json, simulate 1.5s loading, then apply thinking + response so the existing UX runs unchanged.
    private func handleDemoModeSend(turnId: UUID, message: String) {
        guard let entries = DemoChatLoader.load() else {
            applyDemoError(turnId: turnId, hint: "Demo responses could not be loaded.")
            return
        }
        guard let entry = DemoChatLoader.lookup(for: message, in: entries) else {
            applyDemoError(turnId: turnId, hint: "No demo response for this question. Try one of the suggested questions above.")
            return
        }
        Task {
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            let preview = DemoChatLoader.buildPreview(from: entry)
            await MainActor.run {
                applyDemoPreview(turnId: turnId, preview: preview, entry: entry)
            }
        }
    }

    private func applyDemoError(turnId: UUID, hint: String) {
        guard let index = plannerHistory.firstIndex(where: { $0.id == turnId }) else { return }
        plannerHistory[index].error = "Demo mode"
        plannerHistory[index].errorHint = hint
        plannerHistory[index].errorDetail = nil
        plannerHistory[index].showFinalResponse = false
        plannerHistory[index].isLoading = false
    }

    private func applyDemoPreview(turnId: UUID, preview: PlannerRetrievalPreview, entry: DemoChatResponseEntry) {
        guard let turnIndex = plannerHistory.firstIndex(where: { $0.id == turnId }) else { return }
        plannerHistory[turnIndex].runs = preview.runs
        plannerHistory[turnIndex].dedupedChunks = preview.dedupedChunks
        plannerHistory[turnIndex].plannerJSON = preview.plannerJSON
        plannerHistory[turnIndex].step5SelectionJSON = preview.step5SelectionJSON
        plannerHistory[turnIndex].step6Response = preview.step6Response
        plannerHistory[turnIndex].step6Sources = preview.step6Sources
        let presentation = buildSearchPresentation(from: preview.runs)
        plannerHistory[turnIndex].searchSubqueryCount = presentation.subqueryCount
        plannerHistory[turnIndex].searchSourceCount = entry.sourceCount
        plannerHistory[turnIndex].searchSteps = presentation.steps
        plannerHistory[turnIndex].visibleSearchStepCount = 0
        plannerHistory[turnIndex].isAnimatingSearch = !presentation.steps.isEmpty
        plannerHistory[turnIndex].isSearchDetailsCollapsed = false
        plannerHistory[turnIndex].showFinalResponse = presentation.steps.isEmpty
        if !presentation.steps.isEmpty {
            startSearchReveal(for: turnId)
        }
        plannerHistory[turnIndex].isLoading = false
    }
    
    private func consumePendingQuestionIfAvailable() {
        guard ai.isAvailable || userDataStore.shouldSimulateOnDeviceAIFeatures else { return }
        guard plannerHistory.last?.isLoading != true else { return }
        guard let question = userDataStore.consumePendingChatQuestion() else { return }
        send(message: question)
    }
    
    private func userFacingErrorHint(from rawError: String) -> String? {
        let lowered = rawError.lowercased()
        if lowered.contains("sensitive content") || lowered.contains("guardrail") || lowered.contains("refusal") {
            return "This may contain sensitive content. Please rephrase your question."
        }
        return nil
    }
    
    private func hiddenContextTagPayload(for context: CandidatePromptContext) -> String {
        """
        Candidate context for this question:
        - Candidate party: \(context.candidateParty)
        - Candidate name: \(context.candidateName)
        - Election: \(context.electionTitle)
        - Election date: \(context.electionDateText)
        - Election location: \(context.electionLocationText)
        """
    }
    
    private func clearState() {
        cancelSearchRevealTasks()
        input = ""
        plannerHistory = []
        policyQuestionSuggestions = []
        isLoadingPolicySuggestions = false
        policySuggestionGenerationID = UUID()
        followUpQuestions = []
        isLoadingFollowUpQuestions = false
        followUpGenerationID = UUID()
        Task {
            await refreshPolicyQuestionSuggestions()
            await ai.endGenericChatSession()
        }
    }
    
    private func refreshFollowUpQuestions(for previousQuestion: String) async {
        let question = previousQuestion.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty else {
            followUpQuestions = []
            isLoadingFollowUpQuestions = false
            return
        }
        if userDataStore.shouldSimulateOnDeviceAIFeatures {
            followUpQuestions = ["What about the NHS?", "Which party is best for young people?", "How do I register to vote?"]
            isLoadingFollowUpQuestions = false
            return
        }
        let generationID = UUID()
        followUpGenerationID = generationID
        isLoadingFollowUpQuestions = true
        
        let suggestions = await ai.generateFollowUpQuestions(
            previousUserQuestion: question,
            maxCount: 3
        )
        
        guard followUpGenerationID == generationID else { return }
        
        followUpQuestions = suggestions
        isLoadingFollowUpQuestions = false
    }
    
    private func refreshPolicyQuestionSuggestions() async {
        if userDataStore.shouldSimulateOnDeviceAIFeatures {
            policyQuestionSuggestions = AskPolicyQuestionCard.defaultSuggestions
            isLoadingPolicySuggestions = false
            return
        }
        let rawInput = askPolicyRecommendationRawInput(from: userDataStore.askedPolicyQuestions)
        guard !rawInput.isEmpty else {
            policyQuestionSuggestions = []
            isLoadingPolicySuggestions = false
            return
        }
        
        let questionHistoryHash = userDataStore.askedPolicyQuestionsHash()
        if let cached = userDataStore.cachedPolicyQuestionSuggestions(forHash: questionHistoryHash) {
            policyQuestionSuggestions = cached
            isLoadingPolicySuggestions = false
            return
        }
        
        let generationID = UUID()
        policySuggestionGenerationID = generationID
        isLoadingPolicySuggestions = true
        
        let suggestions = await ai.generateRecommendedQuestions(
            from: rawInput,
            maxCount: 3
        )
        
        guard policySuggestionGenerationID == generationID else { return }
        
        policyQuestionSuggestions = suggestions
        isLoadingPolicySuggestions = false
        
        if !suggestions.isEmpty {
            userDataStore.saveCachedPolicyQuestionSuggestions(
                suggestions,
                forHash: questionHistoryHash
            )
        }
    }
    
    private func askPolicyRecommendationRawInput(from history: [String]) -> String {
        let selected = sampledQuestionHistory(from: history)
        guard !selected.isEmpty else { return "" }
        
        let lines = selected.enumerated().map { index, question in
            "\(index + 1). \(question)"
        }.joined(separator: "\n")
        
        return """
        Mode: Ask-a-policy-question recommendations for a UK politics chat.
        Use this sampled prior question history (last 3 + spaced older context):
        \(lines)
        
        Generate 3 fresh recommended policy questions for what the user should ask next.
        Ensure fair and balanced representation across parties where relevant.
        """
    }
    
    private func sampledQuestionHistory(
        from history: [String],
        targetCount: Int = 5,
        recentCount: Int = 3,
        spacing: Int = 4
    ) -> [String] {
        let cleaned = history
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !cleaned.isEmpty else { return [] }
        
        let safeTarget = max(1, targetCount)
        let safeRecentCount = max(1, recentCount)
        let safeSpacing = max(1, spacing)
        
        let total = cleaned.count
        let recentSpan = min(safeRecentCount, total)
        let recentStart = total - recentSpan
        
        var selectedIndexes: [Int] = Array(recentStart..<total)
        var availableOlderIndexes = Set(0..<recentStart)
        var anchor = recentStart - safeSpacing
        
        while selectedIndexes.count < safeTarget && !availableOlderIndexes.isEmpty {
            if let nearest = nearestAvailableIndex(
                to: anchor,
                candidates: availableOlderIndexes
            ) {
                selectedIndexes.append(nearest)
                availableOlderIndexes.remove(nearest)
            }
            anchor -= safeSpacing
        }
        
        let ordered = selectedIndexes.sorted().map { cleaned[$0] }
        guard let oldest = ordered.first else { return [] }
        
        if ordered.count >= safeTarget {
            return Array(ordered.suffix(safeTarget))
        }
        
        var padded = ordered
        while padded.count < safeTarget {
            padded.insert(oldest, at: 0)
        }
        return padded
    }
    
    private func nearestAvailableIndex(
        to target: Int,
        candidates: Set<Int>
    ) -> Int? {
        candidates.min { lhs, rhs in
            let lhsDistance = abs(lhs - target)
            let rhsDistance = abs(rhs - target)
            if lhsDistance == rhsDistance {
                return lhs < rhs
            }
            return lhsDistance < rhsDistance
        }
    }
    
    private var candidatePromptContext: CandidatePromptContext? {
        guard let choice = userDataStore.currentElectionChoice else { return nil }
        
        let candidateName = choice.pickedCandidateName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let candidateParty = choice.pickedCandidateParty?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !candidateName.isEmpty, !candidateParty.isEmpty else { return nil }
        
        guard let election = resolveElectionContext(for: choice.ballotPaperId) else { return nil }
        
        return CandidatePromptContext(
            ballotPaperId: choice.ballotPaperId,
            electionTitle: election.title,
            electionDateText: election.dateText,
            electionLocationText: election.locationText,
            candidateName: candidateName,
            candidateParty: candidateParty
        )
    }
    
    private func resolveElectionContext(for ballotPaperId: String) -> (title: String, dateText: String, locationText: String)? {
        let trimmedBallotId = ballotPaperId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedBallotId.isEmpty else { return nil }
        
        for record in DemoDataStore.shared.records {
            for election in record.electionResponse.dates {
                if let ballot = election.ballots.first(where: { $0.ballotPaperId == trimmedBallotId }) {
                    let title = ballot.ballotTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !title.isEmpty else { continue }
                    let locationText = resolvedElectionLocationText(election: election, record: record)
                    return (
                        title: title,
                        dateText: ElectionDateFormatting.displayString(from: election.date),
                        locationText: locationText
                    )
                }
            }
        }
        
        if let extractedDate = extractedDate(from: trimmedBallotId) {
            return (
                title: prettifiedElectionTitle(from: trimmedBallotId),
                dateText: ElectionDateFormatting.displayString(from: extractedDate),
                locationText: "Your selected area"
            )
        }
        
        return nil
    }
    
    private func resolvedElectionLocationText(
        election: ElectionDate,
        record: DemoElectionRecord
    ) -> String {
        let stationAddress = election.pollingStation.station?.properties.address
            .replacingOccurrences(of: "\n", with: ", ")
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !stationAddress.isEmpty {
            return stationAddress
        }
        
        if let services = record.electionResponse.electoralServices {
            let serviceName = services.name.trimmingCharacters(in: .whitespacesAndNewlines)
            let postcode = services.postcode?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !serviceName.isEmpty, !postcode.isEmpty {
                return "\(serviceName), \(postcode)"
            }
            if !serviceName.isEmpty {
                return serviceName
            }
        }
        
        let displayAddress = record.resolvedHomeAddress.displayAddress
            .replacingOccurrences(of: "\n", with: ", ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !displayAddress.isEmpty {
            return displayAddress
        }
        
        let postcode = record.resolvedHomeAddress.postcode
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !postcode.isEmpty {
            return postcode
        }
        
        return "Your selected area"
    }
    
    private func extractedDate(from ballotPaperId: String) -> String? {
        for component in ballotPaperId.split(separator: ".") {
            let value = String(component)
            if value.count == 10, value.filter({ $0 == "-" }).count == 2 {
                return value
            }
        }
        return nil
    }
    
    private func prettifiedElectionTitle(from ballotPaperId: String) -> String {
        let withoutDate = extractedDate(from: ballotPaperId).map {
            ballotPaperId.replacingOccurrences(of: ".\($0)", with: "")
        } ?? ballotPaperId
        
        return withoutDate
            .replacingOccurrences(of: ".", with: " ")
            .replacingOccurrences(of: "-", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .capitalized
    }
    
    /// Same 3 question templates used for demo placeholder suggestions and demo_chat_responses.json keys (normalized exact match).
    private static func demoCandidateSuggestionQuestions(candidateName: String, candidateParty: String) -> [String] {
        let name = candidateName.trimmingCharacters(in: .whitespacesAndNewlines)
        let party = candidateParty.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !party.isEmpty else { return [] }
        return [
            "What are \(name)'s top three policy priorities as a \(party) candidate?",
            "How would \(name) deliver \(party) promises in this area?",
            "What does \(name) plan to change first if elected?"
        ]
    }

    private func refreshCandidateSuggestions(for context: CandidatePromptContext?) async {
        guard let context else {
            candidateQuestionSuggestions = []
            isLoadingCandidateSuggestions = false
            loadedCandidateSuggestionKey = nil
            return
        }

        if loadedCandidateSuggestionKey == context.suggestionKey, !candidateQuestionSuggestions.isEmpty {
            return
        }

        if userDataStore.shouldSimulateOnDeviceAIFeatures {
            candidateQuestionSuggestions = Self.demoCandidateSuggestionQuestions(
                candidateName: context.candidateName,
                candidateParty: context.candidateParty
            )
            loadedCandidateSuggestionKey = context.suggestionKey
            isLoadingCandidateSuggestions = false
            return
        }

        isLoadingCandidateSuggestions = true
        candidateQuestionSuggestions = []

        let suggestions = await ai.generateCandidateQuestionSuggestions(
            candidateName: context.candidateName,
            candidateParty: context.candidateParty,
            electionName: context.electionTitle,
            electionDate: context.electionDateText,
            maxCount: 3
        )

        guard !Task.isCancelled else { return }

        candidateQuestionSuggestions = suggestions
        loadedCandidateSuggestionKey = context.suggestionKey
        isLoadingCandidateSuggestions = false
    }
    
    private func buildSearchPresentation(from runs: [PlannerRetrievalPreviewRun]) -> (subqueryCount: Int, totalSourceCount: Int, steps: [String]) {
        let subqueryCount = runs.count
        let totalNonDedupedChunkCount = runs.reduce(0) { $0 + $1.chunks.count }
        
        let runPairs = uniquePreservingOrder(
            runs.map { run in
                let party = run.party.flatMap { $0.isEmpty ? nil : $0 } ?? "All parties"
                return "\(party)|\(run.query)"
            }
        )
        
        let steps = runPairs.map { pair in
            let components = pair.split(separator: "|", maxSplits: 1).map(String.init)
            if components.count == 2 {
                return "\(components[0]): \(components[1])"
            }
            return pair
        }
        
        return (subqueryCount, totalNonDedupedChunkCount, steps)
    }
    
    private func startSearchReveal(for turnId: UUID) {
        searchRevealTasks[turnId]?.cancel()
        
        let task = Task {
            let totalSteps = await MainActor.run { () -> Int in
                guard let index = plannerHistory.firstIndex(where: { $0.id == turnId }) else { return 0 }
                return plannerHistory[index].searchSteps.count
            }
            
            guard totalSteps > 0 else {
                await MainActor.run {
                    guard let index = plannerHistory.firstIndex(where: { $0.id == turnId }) else { return }
                    plannerHistory[index].isAnimatingSearch = false
                    plannerHistory[index].showFinalResponse = true
                    searchRevealTasks[turnId] = nil
                }
                return
            }
            
            let intervalSeconds = min(0.22, max(0.08, 1.6 / Double(totalSteps)))
            let intervalNanos = UInt64(intervalSeconds * 1_000_000_000)
            
            for step in 1...totalSteps {
                try? await Task.sleep(nanoseconds: intervalNanos)
                if Task.isCancelled { return }
                
                await MainActor.run {
                    guard let index = plannerHistory.firstIndex(where: { $0.id == turnId }) else { return }
                    plannerHistory[index].visibleSearchStepCount = min(step, plannerHistory[index].searchSteps.count)
                }
            }
            
            try? await Task.sleep(nanoseconds: 180_000_000)
            if Task.isCancelled { return }
            
            await MainActor.run {
                guard let index = plannerHistory.firstIndex(where: { $0.id == turnId }) else { return }
                plannerHistory[index].isAnimatingSearch = false
                plannerHistory[index].showFinalResponse = true
            }
            
            try? await Task.sleep(nanoseconds: 800_000_000)
            if Task.isCancelled { return }
            
            await MainActor.run {
                guard let index = plannerHistory.firstIndex(where: { $0.id == turnId }) else { return }
                if !plannerHistory[index].searchSteps.isEmpty {
                    plannerHistory[index].isSearchDetailsCollapsed = true
                }
                searchRevealTasks[turnId] = nil
            }
        }
        
        searchRevealTasks[turnId] = task
    }
    
    private func cancelSearchRevealTasks() {
        for task in searchRevealTasks.values {
            task.cancel()
        }
        searchRevealTasks = [:]
    }
    
    private func uniquePreservingOrder(_ values: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for value in values {
            if seen.insert(value).inserted {
                result.append(value)
            }
        }
        return result
    }
    
    private var visiblePolicySuggestions: [String] {
        if isLoadingPolicySuggestions, policyQuestionSuggestions.isEmpty {
            return AskPolicyQuestionCard.defaultSuggestions
        }
        return policyQuestionSuggestions.isEmpty ? AskPolicyQuestionCard.defaultSuggestions : policyQuestionSuggestions
    }
    
    private func toggleSearchDetails(for turnId: UUID) {
        guard let index = plannerHistory.firstIndex(where: { $0.id == turnId }) else { return }
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
            plannerHistory[index].isSearchDetailsCollapsed.toggle()
        }
    }
}

private struct CandidatePromptContext: Equatable {
    let ballotPaperId: String
    let electionTitle: String
    let electionDateText: String
    let electionLocationText: String
    let candidateName: String
    let candidateParty: String
    
    var cardTitle: String {
        "The \(electionTitle) on \(electionDateText)"
    }
    
    var summaryText: String {
        "You have chosen to vote for \(candidateName) who represents the \(candidateParty)."
    }
    
    var suggestionKey: String {
        "\(ballotPaperId)|\(candidateName)|\(candidateParty)|\(electionTitle)|\(electionDateText)|\(electionLocationText)"
    }
}

private struct PlannerTurn: Identifiable {
    let id = UUID()
    var userQuestion: String
    var plannerJSON: String?
    var runs: [PlannerRetrievalPreviewRun] = []
    var dedupedChunks: [PlannerRetrievalPreviewChunk] = []
    var step5SelectionJSON: String?
    var step6Response: String?
    var step6Sources: [PlannerSourceLink] = []
    var searchSubqueryCount: Int = 0
    var searchSourceCount: Int = 0
    var searchSteps: [String] = []
    var visibleSearchStepCount: Int = 0
    var isAnimatingSearch: Bool = false
    var isSearchDetailsCollapsed: Bool = false
    var showFinalResponse: Bool = false
    var error: String?
    var errorHint: String?
    var errorDetail: String?
    var isLoading: Bool
}

private struct ChatConversationTurnRow: View {
    let turn: PlannerTurn
    let onToggleSearchDetails: () -> Void
    
    var body: some View {
        let hasSearchPresentation = turn.searchSubqueryCount > 0 || !turn.searchSteps.isEmpty
        
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Spacer(minLength: 44)
                Text(turn.userQuestion)
                    .font(.body)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(Color.accentColor)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
            }
            
            if turn.isLoading {
                HStack {
                    ThinkingBubble()
                    Spacer(minLength: 44)
                }
            } else if let error = turn.error {
                HStack {
                    ChatErrorBubble(
                        title: error,
                        hint: turn.errorHint,
                        rawDetail: turn.errorDetail
                    )
                    Spacer(minLength: 44)
                }
            } else {
                HStack {
                    VStack(alignment: .leading, spacing: 8) {
                        if hasSearchPresentation {
                            SearchProgressBubble(
                                subqueryCount: turn.searchSubqueryCount,
                                sourceCount: turn.searchSourceCount,
                                steps: turn.searchSteps,
                                visibleCount: turn.visibleSearchStepCount,
                                isAnimating: turn.isAnimatingSearch,
                                isCollapsed: turn.isSearchDetailsCollapsed,
                                onToggleCollapsed: onToggleSearchDetails
                            )
                        }
                        
                        if turn.showFinalResponse, let answer = turn.step6Response, !answer.isEmpty {
                            TypewriterAssistantBubble(
                                text: answer,
                                isEnabled: true
                            )
                            if !turn.step6Sources.isEmpty {
                                SourcesDisclosure(sources: turn.step6Sources)
                            }
                        } else if !turn.isAnimatingSearch {
                            Text("I couldn’t generate a response for that. Please try rephrasing.")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 10)
                                .background(.thinMaterial)
                                .clipShape(RoundedRectangle(cornerRadius: 14))
                        }
                    }
                    Spacer(minLength: 44)
                }
            }
        }
    }
}

private struct EmptyChatState: View {
    let suggestions: [String]
    let isLoadingPolicySuggestions: Bool
    let candidateContext: CandidatePromptContext?
    let candidateSuggestions: [String]
    let isLoadingCandidateSuggestions: Bool
    let onTapSuggestion: (String) -> Void
    let onTapCandidateSuggestion: (String, CandidatePromptContext) -> Void
    let onTapEditCandidateChoice: () -> Void
    
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            AskPolicyQuestionCard(
                suggestions: suggestions,
                isLoading: isLoadingPolicySuggestions,
                onTapSuggestion: onTapSuggestion
            )

            if let candidateContext {
                CandidateQuestionSuggestionsCard(
                    context: candidateContext,
                    suggestions: candidateSuggestions,
                    isLoadingSuggestions: isLoadingCandidateSuggestions,
                    onTapEditCandidateChoice: onTapEditCandidateChoice,
                    onTapSuggestion: { suggestion in
                        onTapCandidateSuggestion(suggestion, candidateContext)
                    }
                )
            }
        }
    }
}

private struct CandidateQuestionSuggestionsCard: View {
    let context: CandidatePromptContext
    let suggestions: [String]
    let isLoadingSuggestions: Bool
    let onTapEditCandidateChoice: () -> Void
    let onTapSuggestion: (String) -> Void

    private static let explanationText = "Ask questions about your chosen candidate or their party; your selection is used to tailor answers and compare policies with other parties."

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "person.text.rectangle")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                Text("Your candidate")
                    .font(.headline)
                    .foregroundStyle(.primary)
            }

            Text(Self.explanationText)
                .font(.subheadline)
                .foregroundStyle(.secondary)

            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(context.summaryText)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)

                Button {
                    onTapEditCandidateChoice()
                } label: {
                    Image(systemName: "pencil")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .padding(.top, 1)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Edit candidate choice in My Elections")
                .accessibilityHint("Opens My Elections to change your candidate.")
            }

            if isLoadingSuggestions {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("Generating suggested questions...")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            } else if suggestions.isEmpty {
                Text("Question suggestions are unavailable on this device right now.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(suggestions, id: \.self) { suggestion in
                        Button {
                            onTapSuggestion(suggestion)
                        } label: {
                            Text(suggestion)
                                .font(.footnote)
                                .multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 10)
                                .modifier(CandidateSuggestionBackgroundModifier())
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Sends this question.")
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .padding(14)
        .modifier(CandidateCardBackgroundModifier())
    }
}

// MARK: - Liquid Glass modifiers for candidate card (iOS 26+ with fallbacks)

private struct CandidateCardBackgroundModifier: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content
                .clipShape(.rect(cornerRadius: 15))
                .glassEffect(.regular, in: .rect(cornerRadius: 15))
        } else {
            content
                .background(.regularMaterial)
                .clipShape(.rect(cornerRadius: 15))
        }
    }
}

private struct CandidateSuggestionBackgroundModifier: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content
                .clipShape(.rect(cornerRadius: 10))
                .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 10))
        } else {
            content
                .background(.thinMaterial)
                .clipShape(.rect(cornerRadius: 10))
        }
    }
}

private struct SourcesDisclosure: View {
    let sources: [PlannerSourceLink]
    @State private var isExpanded = false
    
    var body: some View {
        DisclosureGroup("Sources", isExpanded: $isExpanded) {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(sources) { source in
                    if let url = URL(string: source.url) {
                        Link(source.title, destination: url)
                            .font(.caption)
                            .foregroundStyle(.blue)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        Text(source.title)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .padding(.top, 6)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.thinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}

private struct SearchProgressBubble: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let subqueryCount: Int
    let sourceCount: Int
    let steps: [String]
    let visibleCount: Int
    let isAnimating: Bool
    let isCollapsed: Bool
    let onToggleCollapsed: () -> Void
    
    private var summaryText: String {
        let verb = isAnimating ? "Running" : "Ran"
        let subqueryLabel = subqueryCount == 1 ? "subquery" : "subqueries"
        let sourceLabel = sourceCount == 1 ? "source" : "sources"
        return "\(verb) \(subqueryCount) \(subqueryLabel) across \(sourceCount) \(sourceLabel)."
    }
    
    private var displayedSteps: [String] {
        let count = isAnimating ? min(visibleCount, steps.count) : steps.count
        return Array(steps.prefix(count))
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !steps.isEmpty {
                Button {
                    onToggleCollapsed()
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(summaryText)
                            .font(.caption)
                            .italic()
                            .foregroundStyle(.secondary)
                        
                        Spacer(minLength: 4)
                        
                        Image(systemName: isCollapsed ? "chevron.down" : "chevron.up")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isCollapsed ? "Show subqueries" : "Hide subqueries")
                .accessibilityHint("Double tap to expand or collapse search steps.")
            } else {
                Text(summaryText)
                    .font(.caption)
                    .italic()
                    .foregroundStyle(.secondary)
            }
            
            if !isCollapsed, !displayedSteps.isEmpty {
                ForEach(Array(displayedSteps.enumerated()), id: \.offset) { _, line in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Image(systemName: "magnifyingglass")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text(line)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .transition(reduceMotion ? .identity : .opacity.combined(with: .move(edge: .top)))
                }
            } else if !isCollapsed {
                Text("Preparing search details...")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: visibleCount)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: isCollapsed)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(.thinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }
}

private struct TypewriterAssistantBubble: View {
    let text: String
    let isEnabled: Bool
    
    @State private var displayedText: String = ""
    @State private var hasAnimatedText: String?
    
    private static let markdownOptions = AttributedString.MarkdownParsingOptions(
        interpretedSyntax: .inlineOnlyPreservingWhitespace
    )
    
    var body: some View {
        let isTyping = isEnabled && hasAnimatedText != text
        let renderedText = isTyping ? displayedText : (displayedText.isEmpty ? text : displayedText)
        
        Group {
            if isTyping {
                Text(renderedText + "▍")
            } else if let attributed = try? AttributedString(markdown: renderedText, options: Self.markdownOptions) {
                Text(attributed)
            } else {
                Text(renderedText)
            }
        }
        .font(.callout)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(.thinMaterial)
        .clipShape(.rect(cornerRadius: 14))
        .task(id: "\(isEnabled)-\(text)") {
                guard isEnabled else {
                    displayedText = text
                    hasAnimatedText = text
                    return
                }
                
                if hasAnimatedText == text {
                    displayedText = text
                    return
                }
                
                let characters = Array(text)
                guard !characters.isEmpty else {
                    displayedText = ""
                    hasAnimatedText = text
                    return
                }
                
                displayedText = ""
                let duration = max(0.28, min(0.85, Double(characters.count) * 0.010))
                let stepNanos = UInt64((duration / Double(characters.count)) * 1_000_000_000)
                
                for character in characters {
                    displayedText.append(character)
                    try? await Task.sleep(nanoseconds: stepNanos)
                }
                
                hasAnimatedText = text
            }
    }
}

private struct ThinkingBubble: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            TimelineView(.periodic(from: .now, by: 0.35)) { context in
                let frame = Int(context.date.timeIntervalSinceReferenceDate / 0.35) % 4
                Text("Thinking" + String(repeating: ".", count: frame))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            
            ShimmeringPlaceholder()
                .frame(width: 220, alignment: .leading)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(.thinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }
}

private struct ChatErrorBubble: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let title: String
    let hint: String?
    let rawDetail: String?
    
    @State private var showsDetails = false
    
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(title)
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.red)
                
                Spacer(minLength: 6)
                
                if rawDetail != nil {
                    Button {
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                            showsDetails.toggle()
                        }
                    } label: {
                        Image(systemName: "info.circle")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Show technical error details")
                    .accessibilityHint("Double tap to expand or collapse error message.")
                }
            }
            
            if let hint, !hint.isEmpty {
                Text(hint)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            
            if showsDetails, let rawDetail, !rawDetail.isEmpty {
                Text(rawDetail)
                    .font(.system(.caption2, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .padding(.top, 2)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(.thinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }
}

#if DEBUG
private struct PlannerTurnCard: View {
    let turn: PlannerTurn

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Spacer()
                Text(turn.userQuestion)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .italic()
            }
            
            Text("Subquery Retrieval Runs")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            
            if turn.isLoading {
                ShimmeringPlaceholder()
            } else if let error = turn.error {
                Text(turn.errorDetail ?? error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Step 1: Planner Output")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    if let plannerJSON = turn.plannerJSON, !plannerJSON.isEmpty {
                        Text(plannerJSON)
                            .font(.system(.caption2, design: .monospaced))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(8)
                            .background(.thinMaterial)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                    } else {
                        Text("No planner output captured.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                
                VStack(alignment: .leading, spacing: 6) {
                    Text("Step 2: Subquery Mapping")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    ForEach(Array(turn.runs.enumerated()), id: \.element.id) { runIndex, run in
                        Text("\(runIndex + 1). Party=\(run.party ?? "All"), Query=\"\(run.query)\", Topics=\(run.topicIds.joined(separator: ", "))")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                
                Text("Step 3: Top-K Retrieval Results")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text("Total runs: \(turn.runs.count)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                
                ForEach(Array(turn.runs.enumerated()), id: \.element.id) { runIndex, run in
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Run \(runIndex + 1)/\(turn.runs.count)")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.secondary)
                        Text("Party: \((run.party ?? "All").isEmpty ? "All" : (run.party ?? "All"))")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text("Subquery: \(run.query)")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.primary)
                        if !run.topicIds.isEmpty {
                            Text("Topics: \(run.topicIds.joined(separator: ", "))")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        if run.chunks.isEmpty {
                            Text("No results")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(Array(run.chunks.enumerated()), id: \.offset) { chunkIndex, chunk in
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Top \(chunkIndex + 1)")
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(.secondary)
                                    Text(chunk.source)
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(.secondary)
                                    Text(chunk.text)
                                        .font(.caption)
                                        .lineLimit(4)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .padding(8)
                                .background(.thinMaterial)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                            }
                        }
                    }
                    .padding(10)
                    .background(.thinMaterial)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                }
                
                Text("Step 4: Deduped Chunk List")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text("Unique chunks: \(turn.dedupedChunks.count)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                
                if turn.dedupedChunks.isEmpty {
                    Text("No deduped chunks")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(Array(turn.dedupedChunks.enumerated()), id: \.offset) { chunkIndex, chunk in
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Deduped \(chunkIndex + 1)")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(.secondary)
                            Text(chunk.source)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Text(chunk.text)
                                .font(.caption)
                                .lineLimit(4)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(8)
                        .background(.thinMaterial)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                }
                
                Text("Step 5: Relevant Chunk Selection")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                if let step5SelectionJSON = turn.step5SelectionJSON, !step5SelectionJSON.isEmpty {
                    Text(step5SelectionJSON)
                        .font(.system(.caption2, design: .monospaced))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8)
                        .background(.thinMaterial)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                } else {
                    Text("{\n  \"selectedChunkIndexes\": []\n}")
                        .font(.system(.caption2, design: .monospaced))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8)
                        .background(.thinMaterial)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }

                Text("Step 6: Final Explainer")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                if let step6Response = turn.step6Response, !step6Response.isEmpty {
                    let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
                    let attributed: AttributedString = {
                        (try? AttributedString(markdown: step6Response, options: options)) ?? AttributedString(step6Response)
                    }()
                    Text(attributed)
                        .font(.callout)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .background(.thinMaterial)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                } else {
                    Text("No final explainer produced.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding()
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 15))
        .shadow(radius: 3)
    }
}
#endif

#Preview {
    NavigationStack { ChatView() }
}
