//
//  QuizView.swift
//  sscc-2026
//
//  Created by Gabriel Lam on 12/10/2025.
//

import SwiftUI
import SwiftData

private struct QuizScreenProgressGlassBar: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let current: Int
    let total: Int
    
    private var clampedTotal: Int { max(total, 1) }
    private var clampedCurrent: Int { min(max(current, 0), clampedTotal) }
    private var progress: CGFloat { CGFloat(clampedCurrent) / CGFloat(clampedTotal) }
    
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
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Quiz progress")
        .accessibilityValue("\(clampedCurrent) of \(clampedTotal) questions")
    }
}

private struct QuizGlassActionButton: View {
    let title: String
    let systemImage: String
    var isDisabled: Bool = false
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.headline.weight(.semibold))
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.glassProminent)
        .controlSize(.large)
        .disabled(isDisabled)
    }
}

/// Small progress bar with "Continue for better results" on top; liquid glass, tappable to continue quiz.
private struct ContinueQuizProgressBar: View {
    let current: Int
    let total: Int
    let action: () -> Void

    private var clampedTotal: Int { max(total, 1) }
    private var clampedCurrent: Int { min(max(current, 0), clampedTotal) }
    private var progress: CGFloat { CGFloat(clampedCurrent) / CGFloat(clampedTotal) }

    var body: some View {
        let content = HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Continue for better results")
                    .font(.subheadline.weight(.semibold))
                ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.white.opacity(0.2))
                GeometryReader { geometry in
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [.blue.opacity(0.6), .cyan.opacity(0.6)],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: max(geometry.size.width * progress, 0))
                }
                .clipShape(Capsule())
            }
            .frame(height: 8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "chevron.right")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)

        Button(action: action) {
            content
        }
        .buttonStyle(.glass)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Continue for better results. \(clampedCurrent) of \(clampedTotal) questions.")
        .accessibilityValue("\(clampedCurrent) of \(clampedTotal) questions")
        .accessibilityHint("Double tap to continue quiz.")
    }
}

struct QuizView: View {
    @EnvironmentObject var userDataStore: UserDataStore
    
    @StateObject private var quizManager = QuizDataManager()
    @State private var isShowingQuiz = false
    
    @State private var showingRetakeAlert = false
    let onOpenChatQuestion: ((String) -> Void)?
    
    init(onOpenChatQuestion: ((String) -> Void)? = nil) {
        self.onOpenChatQuestion = onOpenChatQuestion
    }
    
    private var hasIncompleteSavedProgress: Bool {
        guard let savedProgress = userDataStore.savedQuizProgress else { return false }
        return savedProgress.userAnswers.count < savedProgress.totalQuestions
    }
    
    var body: some View {
        NavigationStack {
            Group {
                if let savedResult = userDataStore.savedQuizResult {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            VStack(alignment: .leading, spacing: 12) {
                                Text(savedResult.dateCompleted, style: .date)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                HStack(alignment: .top, spacing: 10) {
                                    if hasIncompleteSavedProgress, let progress = userDataStore.savedQuizProgress {
                                        ContinueQuizProgressBar(
                                            current: progress.userAnswers.count,
                                            total: progress.totalQuestions,
                                            action: { isShowingQuiz = true }
                                        )
                                    }
                                    Spacer()
                                    Button {
                                        showingRetakeAlert = true
                                    } label: {
                                        Label("Retake Quiz", systemImage: "arrow.counterclockwise")
                                    }
                                    .buttonStyle(.glass)
                                    .controlSize(.small)
                                    .accessibilityLabel("Retake quiz")
                                    .accessibilityHint("Deletes current results and starts quiz again.")
                                }
                            }
                            .padding(.horizontal)
                            .padding(.top, 8)

                            Text("These are estimates and do not represent how you should vote. Always seek up to date information. Here you can see a breakdown of your scores and by category against all parties represented.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.leading)
                                .padding(.horizontal)
                                .padding(.bottom, 4)

                            QuizResultsView(
                                questions: quizManager.questions,
                                userAnswers: savedResult.userAnswers,
                                savedResult: savedResult,
                                displayMode: .embedded,
                                onOpenChatQuestion: onOpenChatQuestion
                            )
                        }
                    }
                } else if let progress = userDataStore.savedQuizProgress {
                    ContinueQuizProgressBar(
                        current: progress.userAnswers.count,
                        total: progress.totalQuestions,
                        action: { isShowingQuiz = true }
                    )
                    .padding(.horizontal)
                } else {
                    VStack(spacing: 20) {
                        Text("Your Views vs the Parties")
                            .font(.largeTitle)
                            .fontWeight(.bold)
                        
                        Text("Answer questions to see how your views compare to the main political parties. Everyone's views are unique.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal)
                        
                        QuizGlassActionButton(
                            title: "Start Quiz",
                            systemImage: "pencil.and.list.clipboard"
                        ) {
                            isShowingQuiz = true
                        }
                        .accessibilityHint("Starts the quiz.")
                    }
                    .padding()
                }
            }
            .navigationTitle(userDataStore.savedQuizResult != nil ? "Your results" : "Quiz")
            .sheet(isPresented: $isShowingQuiz) {
                TakeQuizView(questions: quizManager.questions)
            }
            .alert("Retake Quiz?", isPresented: $showingRetakeAlert) {
                Button("Delete Results & Retake", role: .destructive) {
                    userDataStore.deleteQuizResult()
                    isShowingQuiz = true
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This will permanently remove your currently saved quiz results. Are you sure you want to continue?")
            }
        }
    }
    
}

#Preview {
    let container = try! ModelContainer(for: UserProfile.self, ElectionChoice.self, QuizResult.self)
    let userDataStore = UserDataStore(modelContext: container.mainContext)
    
    // You can uncomment this to see the inline saved results state in the preview.
    // userDataStore.savedQuizResult = QuizResult(dateCompleted: .now, userAnswers: [1:1], overallSummary: nil, categorySummaries: [:])
    
    return QuizView()
        .environmentObject(userDataStore)
}
