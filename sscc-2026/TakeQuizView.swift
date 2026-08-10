//
//  TakeQuizView.swift
//  sscc-2026
//
//  Created by Gabriel Lam on 12/10/2025.
//

import SwiftUI

private struct QuizScaleSlider: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding var value: Int
    @State private var dragOffset: CGFloat? = nil
    @State private var isDragging = false
    @State private var showsDescriptor = false
    @State private var descriptorTask: Task<Void, Never>? = nil
    
    private let values = Array(-2...2)
    private let numericHandleSize: CGFloat = 78
    private let trackHeight: CGFloat = 12
    private let centerTrackInset: CGFloat = 58
    
    private var descriptorVisible: Bool {
        showsDescriptor && !isDragging
    }
    
    private var currentHandleMetrics: SliderHandleMetrics {
        handleMetrics(for: value, descriptorVisible: descriptorVisible)
    }
    
    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { geometry in
                let metrics = currentHandleMetrics
                let horizontalInset = centerTrackInset
                let centerTravelWidth = max(geometry.size.width - (horizontalInset * 2), 1)
                let restingOffset = handleOffset(
                    for: value,
                    centerTravelWidth: centerTravelWidth,
                    horizontalInset: horizontalInset,
                    handleWidth: metrics.width
                )
                let effectiveOffset = dragOffset ?? restingOffset
                let effectiveCenterX = effectiveOffset + (metrics.width / 2)
                let liveValue = snappedValue(
                    forCenterX: effectiveCenterX,
                    centerTravelWidth: centerTravelWidth,
                    horizontalInset: horizontalInset
                )
                
                ZStack(alignment: .leading) {
                    trackBackground
                    activeTrack(width: effectiveCenterX)
                    tickMarks(selectedValue: liveValue, horizontalInset: horizontalInset)
                    handle(displayValue: liveValue, metrics: metrics, descriptorVisible: descriptorVisible)
                        .offset(x: effectiveOffset)
                        .scaleEffect(isDragging ? 1.08 : 1.0)
                }
                .frame(height: max(metrics.height, numericHandleSize))
                .contentShape(Rectangle())
                .animation(
                    reduceMotion ? nil : (isDragging
                        ? .linear(duration: 0.01)
                        : .spring(response: 0.28, dampingFraction: 0.82)),
                    value: effectiveOffset
                )
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { gesture in
                            beginInteraction()
                            
                            if !isDragging {
                                isDragging = true
                            }
                            
                            let updatedOffset = clampedOffset(
                                for: gesture.location.x,
                                centerTravelWidth: centerTravelWidth,
                                horizontalInset: horizontalInset,
                                handleWidth: metrics.width
                            )
                            dragOffset = updatedOffset
                            
                            let snapped = snappedValue(
                                forCenterX: updatedOffset + (metrics.width / 2),
                                centerTravelWidth: centerTravelWidth,
                                horizontalInset: horizontalInset
                            )
                            if snapped != value {
                                withAnimation(reduceMotion ? nil : .snappy(duration: 0.15)) {
                                    value = snapped
                                }
                            }
                        }
                        .onEnded { _ in
                            let finalOffset = dragOffset ?? restingOffset
                            let finalValue = snappedValue(
                                forCenterX: finalOffset + (metrics.width / 2),
                                centerTravelWidth: centerTravelWidth,
                                horizontalInset: horizontalInset
                            )
                            
                            withAnimation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.82)) {
                                value = finalValue
                                dragOffset = nil
                                isDragging = false
                            }
                            
                            scheduleDescriptorTransition()
                        }
                )
            }
            .frame(height: numericHandleSize)
        }
        .padding(.horizontal, 6)
        .onAppear {
            scheduleDescriptorTransition()
        }
        .onDisappear {
            descriptorTask?.cancel()
            descriptorTask = nil
        }
    }
    
    private var trackBackground: some View {
        Capsule()
            .fill(Color.secondary.opacity(0.22))
            .frame(height: trackHeight)
            .padding(.vertical, (numericHandleSize - trackHeight) / 2)
    }
    
    private func activeTrack(width: CGFloat) -> some View {
        Capsule()
            .fill(
                LinearGradient(
                    colors: [.blue.opacity(0.45), .cyan.opacity(0.45)],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )
            .frame(width: max(width, trackHeight), height: trackHeight)
            .padding(.vertical, (numericHandleSize - trackHeight) / 2)
    }
    
    private func tickMarks(selectedValue: Int, horizontalInset: CGFloat) -> some View {
        HStack {
            ForEach(values, id: \.self) { option in
                Circle()
                    .fill(option <= selectedValue ? .white.opacity(0.9) : .white.opacity(0.45))
                    .frame(width: 6, height: 6)
                
                if option != values.last {
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(.horizontal, horizontalInset)
        .frame(height: numericHandleSize)
    }
    
    private func handle(
        displayValue: Int,
        metrics: SliderHandleMetrics,
        descriptorVisible: Bool
    ) -> some View {
        let shape = RoundedRectangle(cornerRadius: metrics.cornerRadius, style: .continuous)
        let baseHandle = shape
            .fill(Color.white.opacity(0.18))
            .overlay(
                shape
                    .stroke(Color.white.opacity(0.35), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.2), radius: 8, y: 4)
            .frame(width: metrics.width, height: metrics.height)
                        .overlay(
                        Group {
                            if descriptorVisible {
                                HStack(spacing: 4) {
                                    if displayValue > -2 {
                                        Image(systemName: "arrow.left")
                                    }
                                    Text(descriptorText(for: displayValue))
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.85)
                                    if displayValue < 2 {
                                        Image(systemName: "arrow.right")
                                    }
                                }
                                .padding(.horizontal, 10)
                                .font(.caption.weight(.semibold))
                                .dynamicTypeSize(...DynamicTypeSize.large)
                                .transition(reduceMotion ? .identity : .opacity.combined(with: .scale(scale: 0.92)))
                            } else {
                                Text("\(displayValue)")
                                    .font(.title3.weight(.bold))
                                    .contentTransition(.numericText())
                                    .dynamicTypeSize(...DynamicTypeSize.large)
                                    .transition(reduceMotion ? .identity : .opacity.combined(with: .scale(scale: 1.06)))
                            }
                        }
                        .foregroundStyle(.primary)
                .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.85), value: descriptorVisible)
            )
        
        return Group {
            if #available(iOS 26, *) {
                baseHandle
                    .glassEffect(.regular.interactive(), in: .rect(cornerRadius: metrics.cornerRadius))
            } else {
                baseHandle
                    .background(
                        .ultraThinMaterial,
                        in: RoundedRectangle(cornerRadius: metrics.cornerRadius, style: .continuous)
                    )
            }
        }
        .animation(reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.83), value: metrics.width)
        .animation(reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.83), value: metrics.height)
    }
    
    private func handleOffset(
        for value: Int,
        centerTravelWidth: CGFloat,
        horizontalInset: CGFloat,
        handleWidth: CGFloat
    ) -> CGFloat {
        guard let first = values.first, let last = values.last, last > first else { return 0 }
        let normalized = CGFloat(value - first) / CGFloat(last - first)
        let centerX = horizontalInset + (normalized * centerTravelWidth)
        return centerX - (handleWidth / 2)
    }
    
    private func clampedOffset(
        for locationX: CGFloat,
        centerTravelWidth: CGFloat,
        horizontalInset: CGFloat,
        handleWidth: CGFloat
    ) -> CGFloat {
        let minCenterX = horizontalInset
        let maxCenterX = horizontalInset + centerTravelWidth
        let clampedCenterX = min(max(locationX, minCenterX), maxCenterX)
        return clampedCenterX - (handleWidth / 2)
    }
    
    private func snappedValue(
        forCenterX centerX: CGFloat,
        centerTravelWidth: CGFloat,
        horizontalInset: CGFloat
    ) -> Int {
        guard let first = values.first, let last = values.last else { return value }
        let normalized = min(max((centerX - horizontalInset) / centerTravelWidth, 0), 1)
        let rawValue = CGFloat(first) + (normalized * CGFloat(last - first))
        let snapped = Int(rawValue.rounded())
        return min(max(snapped, first), last)
    }
    
    private func descriptorText(for value: Int) -> String {
        switch value {
        case -2: return "Strongly Disagree"
        case -1: return "Disagree"
        case 0: return "Neutral"
        case 1: return "Agree"
        case 2: return "Strongly Agree"
        default: return "Neutral"
        }
    }

    static func accessibilityDescriptor(for value: Int) -> String {
        switch value {
        case -2: return "Strongly disagree"
        case -1: return "Disagree"
        case 0: return "Neutral"
        case 1: return "Agree"
        case 2: return "Strongly agree"
        default: return "Neutral"
        }
    }
    
    private func handleMetrics(for value: Int, descriptorVisible: Bool) -> SliderHandleMetrics {
        guard descriptorVisible else {
            return SliderHandleMetrics(width: numericHandleSize, height: numericHandleSize, cornerRadius: numericHandleSize / 2)
        }
        
        switch value {
        case -2, 2:
            return SliderHandleMetrics(width: 160, height: 50, cornerRadius: 25)
        case -1, 1:
            return SliderHandleMetrics(width: 122, height: 48, cornerRadius: 24)
        default:
            return SliderHandleMetrics(width: 112, height: 46, cornerRadius: 23)
        }
    }
    
    private func beginInteraction() {
        descriptorTask?.cancel()
        descriptorTask = nil
        
        guard showsDescriptor else { return }
        withAnimation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.88)) {
            showsDescriptor = false
        }
    }
    
    private func scheduleDescriptorTransition() {
        descriptorTask?.cancel()
        descriptorTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(800))
            guard !Task.isCancelled, !isDragging else { return }
            withAnimation(reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.82)) {
                showsDescriptor = true
            }
        }
    }
}

private struct SliderHandleMetrics {
    let width: CGFloat
    let height: CGFloat
    let cornerRadius: CGFloat
}

private struct QuizProgressGlassBar: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let current: Int
    let total: Int
    
    private var clampedTotal: Int {
        max(total, 1)
    }
    
    private var clampedCurrent: Int {
        min(max(current, 0), clampedTotal)
    }
    
    private var progress: CGFloat {
        CGFloat(clampedCurrent) / CGFloat(clampedTotal)
    }
    
    var body: some View {
        let baseBar = ZStack(alignment: .leading) {
            Capsule()
                .fill(Color.white.opacity(0.18))
                .overlay(
                    Capsule()
                        .stroke(Color.white.opacity(0.32), lineWidth: 1)
                )
            
            GeometryReader { geometry in
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [.blue.opacity(0.5), .cyan.opacity(0.5)],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: max(geometry.size.width * progress, 0))
            }
            .clipShape(Capsule())
            
            HStack {
                Spacer()
                Text("\(clampedCurrent)/\(clampedTotal)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.primary)
                    .contentTransition(.numericText())
            }
            .padding(.horizontal, 12)
        }
        .frame(height: 32)
        
        Group {
            if #available(iOS 26, *) {
                baseBar
                    .glassEffect(.regular, in: .capsule)
            } else {
                baseBar
                    .background(.ultraThinMaterial, in: Capsule())
            }
        }
        .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.82), value: clampedCurrent)
    }
}

private struct LeftAlignedDisclosureBody: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let configuration: DisclosureGroupStyleConfiguration

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button(action: {
                withAnimation(reduceMotion ? nil : .spring()) {
                    configuration.isExpanded.toggle()
                }
            }) {
                HStack(spacing: 8) {
                    configuration.label
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.bold))
                        .rotationEffect(.degrees(configuration.isExpanded ? 90 : 0))
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            
            if configuration.isExpanded {
                configuration.content
                    .padding(.leading, 10)
                    .transition(reduceMotion ? .identity : .opacity)
            }
        }
    }
}

struct LeftAlignedDisclosureGroupStyle: DisclosureGroupStyle {
    func makeBody(configuration: Configuration) -> some View {
        LeftAlignedDisclosureBody(configuration: configuration)
    }
}

struct TakeQuizView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @StateObject private var generativeService = GenerativeAIService()
    @State private var userQuestion: String = ""
    @State private var chatHistory: [ChatTurn] = []
    @State private var hasRestoredSavedProgress = false
    @State private var orderedQuestions: [QuizQuestion] = []
    @State private var showingSourcesSheet = false
    
    let questions: [QuizQuestion]
    
    @State private var currentQuestionIndex = 0
    @State private var userAnswers: [Int: Int] = [:]
    
    @EnvironmentObject var userDataStore: UserDataStore
    @Environment(\.dismiss) var dismiss
    
    private let earlyResultMinimumPerCategory = 4
    
    private var displayedQuestions: [QuizQuestion] {
        orderedQuestions.isEmpty ? questions : orderedQuestions
    }
    
    private var currentQuestionSources: [String] {
        guard let currentQuestion else { return [] }
        return currentQuestion.sources
            .components(separatedBy: "|")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }
    
    private var currentQuestion: QuizQuestion? {
        guard displayedQuestions.indices.contains(currentQuestionIndex) else { return nil }
        return displayedQuestions[currentQuestionIndex]
    }
    
    private var currentAnswer: Binding<Int> {
        Binding(
            get: { userAnswers[displayedQuestions[currentQuestionIndex].id, default: 0] },
            set: { userAnswers[displayedQuestions[currentQuestionIndex].id] = $0 }
        )
    }
    
    private var canExplainMore: Bool {
        guard let currentQuestion else { return false }
        return !currentQuestion.detailedContext.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
    
    private let explainMorePrompt = "Explain in simple terms"
    
    private var ageImpactPrompt: String {
        let age = userDataStore.userProfile?.age ?? 16
        return "How will this affect me as a \(age) year old?"
    }
    
    private var progressQuestionNumber: Int {
        guard !displayedQuestions.isEmpty else { return 0 }
        return min(currentQuestionIndex + 1, displayedQuestions.count)
    }
    
    private var canUnlockEarlyResults: Bool {
        guard !displayedQuestions.isEmpty else { return false }
        let answeredQuestionIDs = Set(userAnswers.keys)
        let categoryGroups = Dictionary(grouping: displayedQuestions, by: \.category)
        return categoryGroups.allSatisfy { _, categoryQuestions in
            let requiredCount = min(earlyResultMinimumPerCategory, categoryQuestions.count)
            let answeredCount = categoryQuestions.reduce(into: 0) { count, question in
                if answeredQuestionIDs.contains(question.id) {
                    count += 1
                }
            }
            return answeredCount >= requiredCount
        }
    }
    
    private var canShowEarlyResultsAction: Bool {
        canUnlockEarlyResults && currentQuestionIndex < (displayedQuestions.count - 1)
    }

    /// Current question number (1-based). Used for countdown.
    private var currentQuestionNumber: Int {
        currentQuestionIndex + 1
    }

    /// Questions left to get results: 20 (4 per category) minus current question number. Not shown on question 20.
    private var questionsRemainingForResults: Int {
        let target = 20
        let remaining = target - currentQuestionNumber
        return max(0, remaining)
    }

    private var questionsRemainingCountdownText: String? {
        let n = questionsRemainingForResults
        guard n > 0 else { return nil }
        return n == 1
            ? "Answer 1 more question to get results"
            : "Answer \(n) more questions to get results"
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                ScrollView {
                    VStack(spacing: 20) {
                        QuizProgressGlassBar(current: progressQuestionNumber, total: max(displayedQuestions.count, 1))
                        
                        if !displayedQuestions.isEmpty {
                            let currentQuestion = displayedQuestions[currentQuestionIndex]
                            VStack(spacing: 15) {
                                HStack(alignment: .top, spacing: 8) {
                                    Image(systemName: "quote.opening")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.secondary)
                                        .padding(.top, 3)
                                    
                                    Text("“\(currentQuestion.questionText)”")
                                        .font(.title2.weight(.semibold))
                                        .italic()
                                        .multilineTextAlignment(.leading)
                                    
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 6)
                                Text(currentQuestion.simpleExplanation).font(.subheadline).foregroundStyle(.secondary)
                            }
                            .multilineTextAlignment(.center)
                            .padding()
                        }
                        
                        Spacer()
                            .frame(minHeight: 32)
                        
                        VStack(spacing: 12) {
                            Text("Rate how you feel about this statement")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.secondary)
                            
                            if !displayedQuestions.isEmpty {
                                QuizScaleSlider(value: currentAnswer)
                                    .accessibilityElement(children: .ignore)
                                    .accessibilityLabel("Agreement scale")
                                    .accessibilityValue(QuizScaleSlider.accessibilityDescriptor(for: currentAnswer.wrappedValue))
                                    .accessibilityHint("Swipe up or down to change value. Use Switch Control or Voice Control to adjust without touching the screen.")
                                    .accessibilityAdjustableAction { direction in
                                        switch direction {
                                        case .increment:
                                            if currentAnswer.wrappedValue < 2 { currentAnswer.wrappedValue += 1 }
                                        case .decrement:
                                            if currentAnswer.wrappedValue > -2 { currentAnswer.wrappedValue -= 1 }
                                        default:
                                            break
                                        }
                                    }
                            }
                        }
                    }
                    .padding()
                    .padding(.bottom, dynamicTypeSize >= .accessibility3 ? 280 : 200)
                }
                .scrollIndicators(.visible)
                .contentShape(Rectangle())
                .onTapGesture {
                    if !chatHistory.isEmpty {
                        chatHistory = []
                    }
                }
                
                VStack(spacing: 10) {
                    if !chatHistory.isEmpty {
                        AIChatView(chatHistory: chatHistory)
                            .transition(reduceMotion ? .identity : .move(edge: .bottom).combined(with: .opacity))
                    }
                    
                    if !currentQuestionSources.isEmpty {
                        HStack {
                            Spacer()
                            sourcesButton
                        }
                    }
                    
                    if canExplainMore && chatHistory.isEmpty {
                        quizPromptSuggestionButtons
                    }
                    
                    AIInputBoxView(
                        text: $userQuestion,
                        isDisabled: userQuestion.isEmpty || chatHistory.last?.isLoading == true,
                        isAIServiceAvailable: generativeService.isAvailable,
                        action: submitUserQuestion,
                        isDemoMode: userDataStore.isDemoModeEnabled
                    )
                    
                    navigationButtons()
                }
                .padding(.horizontal)
                .animation(reduceMotion ? nil : .spring(response: 0.4, dampingFraction: 0.8), value: chatHistory)
            }
            .navigationTitle("Quiz")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    closeButton
                }
                ToolbarItem(placement: .topBarTrailing) {
                    HStack(spacing: 12) {
                        if let countdown = questionsRemainingCountdownText {
                            Text(countdown)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.trailing)
                        }
                        if canShowEarlyResultsAction {
                            seeEarlyResultsButton
                        }
                    }
                }
            }
            .sheet(isPresented: $showingSourcesSheet) {
                sourcesSheet
            }
            .onAppear {
                restoreSavedProgressIfNeeded()
                ensureCurrentQuestionHasAnswer()
            }
            .onDisappear {
                saveProgressSnapshot()
            }
            .onChange(of: currentQuestionIndex) { _, _ in
                ensureCurrentQuestionHasAnswer()
                if !chatHistory.isEmpty {
                    generativeService.endQuizChatSession()
                    chatHistory = []
                }
            }
        }
    }
    
    @ViewBuilder
    private var quizPromptSuggestionButtons: some View {
        VStack(spacing: 8) {
            quizPromptButton(
                title: "Explain in simple terms",
                systemImage: "sparkles",
                prompt: explainMorePrompt
            )
            
            quizPromptButton(
                title: ageImpactPrompt,
                systemImage: "person.crop.circle.badge.questionmark",
                prompt: ageImpactPrompt,
                includesHowItAffectsYouContext: true
            )
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    
    @ViewBuilder
    private func quizPromptButton(
        title: String,
        systemImage: String,
        prompt: String,
        includesHowItAffectsYouContext: Bool = false
    ) -> some View {
        Button {
            sendPresetQuestion(
                prompt,
                includesHowItAffectsYouContext: includesHowItAffectsYouContext
            )
        } label: {
            Label(title, systemImage: systemImage)
                .font(.caption.weight(.semibold))
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.glass)
        .controlSize(.small)
        .frame(maxWidth: .infinity, alignment: .leading)
        .disabled(chatHistory.last?.isLoading == true)
    }
    
    @ViewBuilder
    private var sourcesButton: some View {
        Button {
            showingSourcesSheet = true
        } label: {
            Text("Sources")
                .font(.caption.weight(.medium))
        }
        .buttonStyle(.glass)
        .controlSize(.small)
        .accessibilityLabel("View sources")
        .accessibilityHint("Shows sources for this question.")
    }
    
    @ViewBuilder
    private var sourcesSheet: some View {
        NavigationStack {
            List(currentQuestionSources, id: \.self) { sourceString in
                if let url = URL(string: sourceString) {
                    Link(destination: url) {
                        Label(url.host ?? "Source", systemImage: "link")
                    }
                } else {
                    Label(sourceString, systemImage: "doc.text")
                }
            }
            .navigationTitle("Sources")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") {
                        showingSourcesSheet = false
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
    
    @ViewBuilder
    private func navigationButtons() -> some View {
        if !displayedQuestions.isEmpty {
            HStack {
                Button {
                    guard currentQuestionIndex > 0 else { return }
                    currentQuestionIndex -= 1
                }
                label: {
                    Label("Previous", systemImage: "chevron.left")
                        .font(.subheadline.weight(.semibold))
                        .frame(minWidth: 110)
                }
                .buttonStyle(.glass)
                .controlSize(.large)
                .disabled(currentQuestionIndex == 0)
                
                Spacer()
                
                if currentQuestionIndex < displayedQuestions.count - 1 {
                    Button {
                        currentQuestionIndex += 1
                    }
                    label: {
                        Label("Next", systemImage: "chevron.right")
                            .font(.subheadline.weight(.semibold))
                            .frame(minWidth: 110)
                    }
                    .buttonStyle(.glassProminent)
                    .controlSize(.large)
                } else {
                    Button {
                        completeQuiz(clearSavedProgress: true)
                    }
                    label: {
                        Label("Finish Quiz", systemImage: "checkmark")
                            .font(.subheadline.weight(.semibold))
                            .frame(minWidth: 120)
                    }
                    .buttonStyle(.glassProminent)
                    .controlSize(.large)
                }
            }
            .padding(.bottom, 5)
        }
    }
    
    @ViewBuilder
    private var closeButton: some View {
        Button {
            dismiss()
        } label: {
            Label("Close", systemImage: "xmark")
        }
        .buttonStyle(.glass)
        .controlSize(.small)
    }
    
    @ViewBuilder
    private var seeEarlyResultsButton: some View {
        Button {
            completeQuiz(clearSavedProgress: false)
        } label: {
            Label("See early results", systemImage: "chart.bar")
                .labelStyle(.titleAndIcon)
        }
        .buttonStyle(.glass)
        .controlSize(.small)
    }
    
    private func submitUserQuestion() {
        let messageToAsk = userQuestion
        guard !messageToAsk.isEmpty else { return }
        userQuestion = ""
        askAI(message: messageToAsk)
    }
    
    private func sendPresetQuestion(_ message: String, includesHowItAffectsYouContext: Bool = false) {
        guard chatHistory.last?.isLoading != true else { return }
        
        let supplementalContext: String?
        if includesHowItAffectsYouContext, let currentQuestion {
            supplementalContext = "How this affects you: \(currentQuestion.howItAffectsYou)"
        } else {
            supplementalContext = nil
        }
        
        userQuestion = ""
        askAI(message: message, supplementalContext: supplementalContext)
    }
    
    private func askAI(message: String, supplementalContext: String? = nil) {
        guard let currentQuestion else { return }
        
        let newTurn = ChatTurn(userQuestion: message, isLoading: true)
        chatHistory.append(newTurn)
        
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        
        let modelMessage: String
        if let supplementalContext, !supplementalContext.isEmpty {
            modelMessage = """
            \(message)
            
            Extra context for this user:
            \(supplementalContext)
            """
        } else {
            modelMessage = message
        }
        
        Task {
            let response: String?
            if userDataStore.shouldSimulateOnDeviceAIFeatures && isOnLastTwoQuestions {
                let questionId = currentQuestion.id
                let messageIndex = Self.demoMessageIndex(for: message, supplementalContext: supplementalContext)
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                response = Self.demoSimulatedQuizResponse(questionId: questionId, messageIndex: messageIndex)
            } else {
                response = await generativeService.sendQuizChatMessage(
                    message: modelMessage,
                    statement: currentQuestion
                )
            }
            if let lastIndex = chatHistory.indices.last {
                chatHistory[lastIndex].aiResponse = response ?? "Sorry, I couldn't find an answer."
                chatHistory[lastIndex].isLoading = false
            }
        }
    }

    /// True when the current question is one of the last two (so demo uses canned responses).
    private var isOnLastTwoQuestions: Bool {
        guard displayedQuestions.count >= 2 else { return false }
        return currentQuestionIndex >= displayedQuestions.count - 2
    }

    /// Picks which of the two demo responses to use based on what the user asked (0 = "explain simple", 1 = "affect me").
    private static func demoMessageIndex(for message: String, supplementalContext: String?) -> Int {
        let lower = message.lowercased()
        let hasAffectPrompt = lower.contains("affect") && (lower.contains("year old") || lower.contains("year-old"))
        let hasSupplementalAffect = (supplementalContext ?? "").lowercased().contains("how this affects you")
        if hasAffectPrompt || hasSupplementalAffect { return 1 }
        if lower.contains("explain") || lower.contains("simple terms") { return 0 }
        return 0
    }

    /// Simulated AFM responses for the last two quiz questions (49 and 50) in demo mode. Keyed by question ID so "Explain in simple terms" and "How would this affect me" always match the question on screen.
    private static func demoSimulatedQuizResponse(questionId: Int, messageIndex: Int) -> String {
        switch (questionId, messageIndex) {
        // Question 49: "Recent restrictions on protest rights should be repealed."
        case (49, 0):
            return "In simple terms: this is about protest laws. Recent laws gave police more power to restrict or stop protests—for example based on noise or 'serious disruption.' Some want those laws repealed so it's easier to protest about things like climate or education; others think protest has to be balanced with other people's right to get on with their lives. Your answer shows whether you lean toward stronger protest rights or tighter limits."
        case (49, 1):
            return "As a young person, this affects your right to protest about issues you care about—climate, education, housing, and more. More restrictions mean less freedom to demonstrate; repealing them means more scope for protest but also more potential for disruption. Your view shows how much you value protest as a way to be heard."
        // Question 50: "The government is handling the cost of living crisis effectively."
        case (50, 0):
            return "In simple terms: this is about the cost of living—rising prices for food, energy, and housing while wages haven't kept up. The government has used things like the energy price cap and cost of living payments. Parties disagree on whether that's enough: some say more support is needed; others blame government policy for making things worse. Your answer shows whether you think the crisis is being handled well or not."
        case (50, 1):
            return "As a young person, this directly affects your family's finances and what you can afford. High costs mean less money for things you need or want, and they shape your future—getting a job, wages, and eventually affording a place to live. Your answer shows whether you feel the government is doing enough to help people with the cost of living."
        default:
            return "In demo mode, responses are simulated. On a device with Apple Intelligence, you’d get a full on-device answer here."
        }
    }
    
    private func completeQuiz(clearSavedProgress: Bool) {
        if !clearSavedProgress {
            saveProgressSnapshot(force: true)
        }
        
        userDataStore.saveQuizResult(
            userAnswers: userAnswers,
            overallSummary: nil,
            categorySummaries: [:],
            clearSavedProgress: clearSavedProgress
        )
        dismiss()
    }
    
    private func restoreSavedProgressIfNeeded() {
        guard !hasRestoredSavedProgress else { return }
        hasRestoredSavedProgress = true
        
        guard !questions.isEmpty else { return }
        
        if let savedProgress = userDataStore.savedQuizProgress {
            orderedQuestions = restoredQuestionOrder(
                using: savedProgress.orderedQuestionIDs,
                from: questions
            )
            
            let maxIndex = max(displayedQuestions.count - 1, 0)
            currentQuestionIndex = min(max(savedProgress.currentQuestionIndex, 0), maxIndex)
            userAnswers = savedProgress.userAnswers
            return
        }
        
        orderedQuestions = buildShuffledQuestionOrder(from: questions)
    }
    
    private func saveProgressSnapshot(force: Bool = false) {
        guard !displayedQuestions.isEmpty else { return }
        guard force || userDataStore.savedQuizResult == nil else { return }
        
        userDataStore.saveQuizProgress(
            currentQuestionIndex: currentQuestionIndex,
            userAnswers: userAnswers,
            totalQuestions: displayedQuestions.count,
            orderedQuestionIDs: displayedQuestions.map(\.id)
        )
    }
    
    private func restoredQuestionOrder(using orderedQuestionIDs: [Int], from allQuestions: [QuizQuestion]) -> [QuizQuestion] {
        guard !orderedQuestionIDs.isEmpty else {
            return allQuestions
        }
        
        let byID = Dictionary(uniqueKeysWithValues: allQuestions.map { ($0.id, $0) })
        var ordered = orderedQuestionIDs.compactMap { byID[$0] }
        let existingIDs = Set(ordered.map(\.id))
        let missing = allQuestions.filter { !existingIDs.contains($0.id) }
        ordered.append(contentsOf: missing)
        return ordered
    }
    
    private func buildShuffledQuestionOrder(from allQuestions: [QuizQuestion]) -> [QuizQuestion] {
        guard !allQuestions.isEmpty else { return [] }
        
        let groupedByCategory = Dictionary(grouping: allQuestions, by: \.category)
        var firstHalf: [QuizQuestion] = []
        var secondHalf: [QuizQuestion] = []
        
        for category in groupedByCategory.keys.sorted() {
            guard let categoryQuestions = groupedByCategory[category] else { continue }
            let shuffled = categoryQuestions.shuffled()
            let firstHalfCount = min(earlyResultMinimumPerCategory, shuffled.count)
            firstHalf.append(contentsOf: shuffled.prefix(firstHalfCount))
            secondHalf.append(contentsOf: shuffled.dropFirst(firstHalfCount))
        }
        
        return firstHalf.shuffled() + secondHalf.shuffled()
    }
    
    private func ensureCurrentQuestionHasAnswer() {
        guard let question = currentQuestion else { return }
        if userAnswers[question.id] == nil {
            userAnswers[question.id] = 0
        }
    }
}
