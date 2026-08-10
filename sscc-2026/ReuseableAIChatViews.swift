//
//  ReusableAIChatViews.swift
//  sscc-2026
//
//  Created by Gabriel Lam on 13/10/2025.
//

import SwiftUI

// A struct to model a single turn in the conversation.
struct ChatTurn: Identifiable, Equatable {
    let id = UUID()
    var userQuestion: String
    var aiResponse: String?
    var isLoading: Bool
}

// A reusable view for the entire chat history pop-up.
struct AIChatView: View {
    let chatHistory: [ChatTurn]
    
    @State private var gradientAngle: Double = 0.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                VStack(spacing: 20) {
                    ForEach(chatHistory) { turn in
                        ChatTurnRow(turn: turn)
                            .id(turn.id)
                    }
                }
                .padding()
            }
            .scrollIndicators(.hidden)
            .frame(maxHeight: 300)
            .background(.regularMaterial)
            .overlay(
                RoundedRectangle(cornerRadius: 15)
                    .stroke(
                        AngularGradient(gradient: Gradient(colors: [.purple, .blue, .cyan, .blue, .purple]), center: .center, angle: .degrees(gradientAngle)),
                        lineWidth: chatHistory.last?.isLoading == true ? 3 : 1
                    )
            )
            .clipShape(RoundedRectangle(cornerRadius: 15))
            .shadow(radius: 5)
            .onChange(of: chatHistory) { _, newHistory in
                if let lastTurn = newHistory.last {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) {
                        proxy.scrollTo(lastTurn.id, anchor: .bottom)
                    }
                }
            }
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.linear(duration: 2).repeatForever(autoreverses: false)) {
                    gradientAngle = 360
                }
            }
        }
    }
}

// A reusable view for the text input box.
struct AIInputBoxView: View {
    @Binding var text: String
    let isDisabled: Bool
    let isAIServiceAvailable: Bool
    let action: () -> Void
    var useLiquidGlass: Bool = false
    /// When true and AI is unavailable, show "The app is in demo mode" instead of "Apple Intelligence Not Available".
    var isDemoMode: Bool = false
    
    private var unavailableTitle: String {
        isDemoMode ? "The app is in demo mode" : "Apple Intelligence Not Available"
    }
    
    private var unavailableSubtitle: String {
        isDemoMode ? "AI responses are simulated." : "AI features cannot run on this device."
    }
    
    var body: some View {
        HStack(spacing: 15) {
            if isAIServiceAvailable {
                TextField("Ask a question...", text: $text)
                    .onSubmit(action)
                
                Button(action: action) {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.title2)
                }
                .disabled(isDisabled)
                .accessibilityLabel("Send")
                .accessibilityHint("Sends your message.")
            } else {
                // --- THIS IS THE NEW UX ---
                // A VStack to hold two lines of text, centered within the capsule.
                VStack(spacing: 4) {
                    Text(unavailableTitle)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text(unavailableSubtitle)
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                .frame(maxWidth: .infinity) // Ensure the VStack takes all available horizontal space
            }
        }
        .padding(EdgeInsets(top: 12, leading: 12, bottom: 12, trailing: 12))
        .modifier(InputBoxChrome(useLiquidGlass: useLiquidGlass))
    }
}

private struct InputBoxChrome: ViewModifier {
    let useLiquidGlass: Bool
    
    @ViewBuilder
    func body(content: Content) -> some View {
        if useLiquidGlass {
            if #available(iOS 26.0, *) {
                content
                    .glassEffect(.regular.interactive(), in: .capsule)
            } else {
                content
                    .background(.ultraThinMaterial)
                    .clipShape(Capsule())
            }
        } else {
            content
                .background(.thinMaterial)
                .clipShape(Capsule())
        }
    }
}


// MARK: - Reusable Subcomponents & Modifiers

struct ChatTurnRow: View {
    let turn: ChatTurn
    
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Spacer()
                Text(turn.userQuestion)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .italic()
            }
            if turn.isLoading {
                ShimmeringPlaceholder()
            } else if let response = turn.aiResponse {
                let normalizedResponse = response.replacingOccurrences(of: "\\n", with: "\n")
                let markdownOptions = AttributedString.MarkdownParsingOptions(
                    interpretedSyntax: .inlineOnlyPreservingWhitespace
                )
                Text((try? AttributedString(markdown: normalizedResponse, options: markdownOptions)) ?? AttributedString(normalizedResponse))
                    .font(.body)
            }
        }
    }
}

struct ShimmeringPlaceholder: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            RoundedRectangle(cornerRadius: 4).frame(height: 16).modifier(ShimmerEffect())
            RoundedRectangle(cornerRadius: 4).frame(height: 16).modifier(ShimmerEffect())
            RoundedRectangle(cornerRadius: 4).frame(width: 200, height: 16).modifier(ShimmerEffect())
        }
    }
}

struct ShimmerEffect: ViewModifier {
    @State private var phase: CGFloat = -500
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    
    func body(content: Content) -> some View {
        content
            .foregroundStyle(.secondary.opacity(0.3))
            .overlay(
                Group {
                    if reduceMotion {
                        EmptyView()
                    } else {
                        Rectangle()
                            .fill(
                                LinearGradient(gradient: Gradient(stops: [ .init(color: .clear, location: 0.3), .init(color: .black.opacity(0.1), location: 0.5), .init(color: .clear, location: 0.7) ]), startPoint: .leading, endPoint: .trailing)
                            )
                            .offset(x: phase)
                    }
                }
            )
            .clipped()
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.linear(duration: 1.5).repeatForever(autoreverses: false)) {
                    phase = 500
                }
            }
    }
}

// --- Animated Gradient Border Modifier ---
struct AnimatedGradientBorder: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var gradientAngle: Double = 0.0
    var lineWidth: CGFloat
    
    func body(content: Content) -> some View {
        content
            .overlay(
                Capsule()
                    .stroke(
                        AngularGradient(
                            gradient: Gradient(colors: [.purple, .blue, .cyan, .blue, .purple]),
                            center: .center,
                            angle: .degrees(gradientAngle)
                        ),
                        lineWidth: lineWidth
                    )
            )
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.linear(duration: 2).repeatForever(autoreverses: false)) {
                    gradientAngle = 360
                }
            }
    }
}

extension View {
    func animatedGradientBorder(cornerRadius: CGFloat = 0, lineWidth: CGFloat) -> some View {
        self.modifier(AnimatedGradientBorder(lineWidth: lineWidth))
    }
}

// MARK: - Ask a policy question card (reusable on Home and Chat)

/// Reusable card showing "Ask a policy question" with suggested questions. Tapping a question invokes the callback.
struct AskPolicyQuestionCard: View {
    let suggestions: [String]
    let isLoading: Bool
    let onTapSuggestion: (String) -> Void

    /// Default starter suggestions when no AI suggestions are loaded yet (e.g. on Home or empty Chat).
    static let defaultSuggestions: [String] = [
        "How do Labour and Reform UK differ on welfare policy?",
        "How could these policies affect me as a 16 year old?",
        "Compare housing affordability policies across parties."
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "bubble.left.and.bubble.right")
                    .font(.title2)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Text("Ask a policy question")
                    .font(.headline)
                    .foregroundStyle(.primary)
                    .accessibilityAddTraits(.isHeader)
            }

            Text("Your question is answered using party policy sources, and the sources used are shown.")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            if isLoading {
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
                                .modifier(AskPolicyQuestionSuggestionBackgroundModifier())
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Sends this question.")
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .padding(14)
        .modifier(AskPolicyQuestionCardBackgroundModifier())
    }
}

// MARK: - Liquid Glass modifiers (iOS 26+ with fallbacks)

private struct AskPolicyQuestionCardBackgroundModifier: ViewModifier {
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

private struct AskPolicyQuestionSuggestionBackgroundModifier: ViewModifier {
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
