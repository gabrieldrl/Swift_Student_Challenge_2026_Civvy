//
//  HomeView.swift
//  sscc-2026
//
//  Created by Gabriel Lam on 11/10/2025.
//

import SwiftUI
import SwiftData
#if canImport(UIKit)
import UIKit
#endif

struct HomeView: View {
    @EnvironmentObject private var userDataStore: UserDataStore
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var locationManager: LocationManager
    var onSwitchTab: (AppTab) -> Void
    var onOpenProfile: () -> Void

    @AppStorage("home.quickStart.registerToVote") private var registerToVoteChecked = false
    @AppStorage("home.quickStart.learnDemocracy") private var learnDemocracyChecked = false
    @AppStorage("home.quickStart.checkElection") private var checkElectionChecked = false
    @AppStorage("home.quickStart.learnParties") private var learnPartiesChecked = false
    @AppStorage("home.quickStart.completeQuiz") private var completeQuizChecked = false
    @AppStorage("home.quickStart.sectionCollapsed") private var quickStartSectionCollapsed = false

    private let registrationURL = URL(string: "https://www.gov.uk/register-to-vote")!

    private var allQuickStartChecked: Bool {
        registerToVoteChecked && learnDemocracyChecked && checkElectionChecked && learnPartiesChecked && completeQuizChecked
    }

    private var firstName: String {
        let rawName = userDataStore.userProfile?.name
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let parsed = rawName.split(separator: " ").first.map(String.init) ?? ""
        return parsed.isEmpty ? "there" : parsed
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    headerRow
                    if !allQuickStartChecked {
                        quickStartSection
                    }
                    if let election = locationManager.upcomingElection {
                        electionSummarySection(election: election)
                    }
                    askPolicyQuestionCard
                }
                .padding(.top)
                .padding(.bottom, 20)
            }
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: registerToVoteChecked)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: learnDemocracyChecked)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: checkElectionChecked)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: learnPartiesChecked)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: completeQuizChecked)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: allQuickStartChecked)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: quickStartSectionCollapsed)
            .onChange(of: allQuickStartChecked) { _, allChecked in
                if allChecked { quickStartSectionCollapsed = true }
            }
            .onAppear {
                locationManager.configureHomeAddress(from: userDataStore.userProfile)
                locationManager.setElectionLookupActive(true)
                locationManager.requestLocationIfAuthorized()
                if let election = locationManager.upcomingElection {
                    userDataStore.fetchChoice(for: electionChoiceIdentifier(for: election))
                }
            }
            .onChange(of: locationManager.upcomingElection?.id) { _, _ in
                if let election = locationManager.upcomingElection {
                    userDataStore.fetchChoice(for: electionChoiceIdentifier(for: election))
                }
            }
        }
    }

    private var headerRow: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Hi \(firstName)!")
                    .font(.largeTitle)
                    .fontWeight(.bold)
                    .dynamicTypeSize(...DynamicTypeSize.accessibility3)
                Text("This is your guide to understanding democracy in the UK.")
                    .font(.subheadline)
                    .foregroundStyle(Color(uiColor: .secondaryLabel))
                    .dynamicTypeSize(...DynamicTypeSize.accessibility3)
            }
            Spacer(minLength: 0)
            profileButton
        }
        .padding(.horizontal)
    }

    private var profileButton: some View {
        Button {
            onOpenProfile()
        } label: {
            Label("Edit profile", systemImage: "person.crop.circle.fill")
                .font(.subheadline.weight(.medium))
                .dynamicTypeSize(...DynamicTypeSize.accessibility3)
        }
        .buttonStyle(.bordered)
        .frame(minHeight: 44)
        .accessibilityLabel("Edit profile")
    }

    private var quickStartSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) { quickStartSectionCollapsed.toggle() }
            } label: {
                HStack(alignment: .center, spacing: 8) {
                    Text("Quick start")
                        .font(.title)
                        .fontWeight(.bold)
                        .foregroundStyle(.primary)
                        .dynamicTypeSize(...DynamicTypeSize.accessibility3)
                    Image(systemName: quickStartSectionCollapsed ? "chevron.down" : "chevron.up")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color(uiColor: .secondaryLabel))
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.horizontal)
            .accessibilityLabel(quickStartSectionCollapsed ? "Quick start, collapsed" : "Quick start, expanded")
            .accessibilityHint("Double tap to expand or collapse.")

            if !quickStartSectionCollapsed {
                VStack(alignment: .leading, spacing: 0) {
                QuickStartRow(
                    title: "Register to vote",
                    isChecked: $registerToVoteChecked,
                    isCollapsed: registerToVoteChecked,
                    ctaLabel: "Register on gov.uk",
                    ctaIcon: "safari.fill",
                    bodyText: "You can register from age 16. It only takes a few minutes."
                ) {
                    openRegistrationURL()
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) { registerToVoteChecked = true }
                }

                QuickStartRow(
                    title: "Learn about UK democracy",
                    isChecked: $learnDemocracyChecked,
                    isCollapsed: learnDemocracyChecked,
                    ctaLabel: "Open Learn",
                    ctaIcon: "book.fill",
                    bodyText: "Understand how Parliament works, what MPs do, and how elections fit in."
                ) {
                    onSwitchTab(.learn)
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) { learnDemocracyChecked = true }
                }

                QuickStartRow(
                    title: "Check if there is an election in your area",
                    isChecked: $checkElectionChecked,
                    isCollapsed: checkElectionChecked,
                    ctaLabel: "Open My Elections",
                    ctaIcon: "doc.text.fill",
                    bodyText: "See upcoming elections where you live and your polling station."
                ) {
                    onSwitchTab(.elections)
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) { checkElectionChecked = true }
                }

                QuickStartRow(
                    title: "Learn what parties stand for",
                    isChecked: $learnPartiesChecked,
                    isCollapsed: learnPartiesChecked,
                    ctaLabel: "Open Chat",
                    ctaIcon: "bubble.left.and.bubble.right.fill",
                    bodyText: "See how your views align with the main parties and ask the AI assistant questions."
                ) {
                    onSwitchTab(.chat)
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) { learnPartiesChecked = true }
                }

                QuickStartRow(
                    title: "Complete the quiz",
                    isChecked: $completeQuizChecked,
                    isCollapsed: completeQuizChecked,
                    ctaLabel: "Open Quiz",
                    ctaIcon: "checklist",
                    bodyText: "Answer a few questions to see how your views align with the main parties and get personalised recommendations."
                ) {
                    onSwitchTab(.quiz)
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) { completeQuizChecked = true }
                }
                }
                .padding(.horizontal)
            }
        }
    }

    private var askPolicyQuestionCard: some View {
        AskPolicyQuestionCard(
            suggestions: AskPolicyQuestionCard.defaultSuggestions,
            isLoading: false,
            onTapSuggestion: { question in
                userDataStore.queuePendingChatQuestion(question)
                onSwitchTab(.chat)
            }
        )
        .padding(.horizontal)
    }

    private func electionSummarySection(election: ElectionDate) -> some View {
        let hasDetails = electionSummaryText(for: election) != nil
        let choice = userDataStore.currentElectionChoice
        let matchesBallot = choice?.ballotPaperId == election.ballots.first?.ballotPaperId
        let hasPickedCandidate = matchesBallot
            && (choice?.pickedCandidateName?.trimmingCharacters(in: .whitespacesAndNewlines)).map { !$0.isEmpty } ?? false
        let candidateName = hasPickedCandidate ? (choice?.pickedCandidateName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "") : nil
        let candidateParty = hasPickedCandidate ? (choice?.pickedCandidateParty?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "") : nil
        let electionName = election.ballots.first?.ballotTitle ?? "Election"

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(electionName)
                    .font(.title2)
                    .fontWeight(.bold)
                Spacer(minLength: 0)
                Button {
                    onSwitchTab(.elections)
                } label: {
                    Image(systemName: "pencil")
                        .font(.subheadline.weight(.medium))
                }
                .buttonStyle(.plain)
                .padding(8)
                .background(electionPencilButtonBackground)
                .accessibilityLabel("Edit in My Elections")
                .accessibilityHint("Double tap to edit in My Elections.")
            }
            Text(ElectionDateFormatting.displayString(from: election.date))
                .font(.subheadline)
                .foregroundStyle(Color(uiColor: .secondaryLabel))
                .dynamicTypeSize(...DynamicTypeSize.accessibility3)

            if hasDetails {
                if let method = choice?.votingMethod, matchesBallot {
                    Button {
                        onSwitchTab(.elections)
                    } label: {
                        HomeElectionVotingMethodPill(method: method, electionDateString: election.date)
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(HomeElectionVotingMethodPill.accessibilityLabel(method: method, electionDateString: election.date))
                    .accessibilityHint("Double tap to edit in My Elections.")
                }
                if let name = candidateName, let party = candidateParty, !name.isEmpty {
                    Button {
                        onSwitchTab(.elections)
                    } label: {
                        HomeElectionCandidatePill(candidateName: name, partyName: party)
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(name), \(party). Double tap to edit in My Elections.")
                }
            } else {
                Text("You have an upcoming election!")
                    .font(.headline)
                    .fontWeight(.semibold)
                Text("You can set information and learn more about it — for example, find where your nearest polling station is and see the candidates.")
                    .font(.subheadline)
                    .foregroundStyle(Color(uiColor: .secondaryLabel))
                    .dynamicTypeSize(...DynamicTypeSize.accessibility3)
                Button {
                    onSwitchTab(.elections)
                } label: {
                    Label("View election", systemImage: "arrow.right.circle.fill")
                        .font(.subheadline.weight(.medium))
                }
                .buttonStyle(.borderedProminent)
                .padding(.top, 4)
                .accessibilityHint("Opens My Elections to view details.")
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(electionSummaryBackground)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .padding(.horizontal)
    }

    @ViewBuilder
    private var electionPencilButtonBackground: some View {
        if #available(iOS 26, *) {
            Circle()
                .fill(.clear)
                .glassEffect(.regular.interactive(), in: .circle)
        } else {
            Circle()
                .fill(.ultraThinMaterial)
        }
    }

    @ViewBuilder
    private var electionSummaryBackground: some View {
        if #available(iOS 26, *) {
            Color.clear
                .glassEffect(.regular, in: .rect(cornerRadius: 16))
        } else {
            Color(uiColor: .secondarySystemGroupedBackground)
        }
    }

    private func electionSummaryText(for election: ElectionDate) -> String? {
        let choice = userDataStore.currentElectionChoice
        guard choice?.ballotPaperId == election.ballots.first?.ballotPaperId else { return nil }
        var parts: [String] = []
        if let method = choice?.votingMethod {
            switch method {
            case .inPerson: parts.append("in person")
            case .byPost: parts.append("by post")
            }
        }
        if let name = choice?.pickedCandidateName?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
            parts.append("for \(name)")
        }
        if parts.isEmpty { return nil }
        return "I'm voting \(parts.joined(separator: " "))."
    }

    private func electionChoiceIdentifier(for election: ElectionDate) -> String {
        if let id = election.ballots.first?.ballotPaperId, !id.isEmpty { return id }
        return "election-date-\(election.date)"
    }

    private func openRegistrationURL() {
        openURL(registrationURL) { accepted in
            guard !accepted else { return }
            #if canImport(UIKit)
            UIApplication.shared.open(registrationURL, options: [:], completionHandler: nil)
            #endif
        }
    }
}

// MARK: - Your election pills (voting method + candidate, liquid glass style)

private let homeElectionPillCornerRadius: CGFloat = 12

private struct HomeElectionVotingMethodPill: View {
    let method: VotingMethod
    let electionDateString: String

    var body: some View {
        let (baseLabel, icon) = methodContent(method)
        let daysSuffix = Self.daysSuffix(for: method, electionDateString: electionDateString)
        let label = baseLabel + daysSuffix
        let tint = Color.gray
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.primary)
                .accessibilityHidden(true)
            Text(label)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
                .foregroundStyle(.primary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(pillBackground(tint: tint))
    }

    static func accessibilityLabel(method: VotingMethod, electionDateString: String) -> String {
        let (base, _) = method == .byPost ? ("Voting by post", "envelope.fill") : ("Voting in person", "person.fill")
        return base + daysSuffix(for: method, electionDateString: electionDateString)
    }

    private func methodContent(_ method: VotingMethod) -> (String, String) {
        switch method {
        case .byPost: return ("Voting by post", "envelope.fill")
        case .inPerson: return ("Voting in person", "person.fill")
        }
    }

    private static func daysSuffix(for method: VotingMethod, electionDateString: String) -> String {
        guard let days = daysUntilRelevantDate(method: method, electionDateString: electionDateString) else { return "" }
        if days == 0 { return " today" }
        if days == 1 { return " in 1 day" }
        if days > 0 { return " in \(days) days" }
        return ""
    }

    private static func daysUntilRelevantDate(method: VotingMethod, electionDateString: String) -> Int? {
        guard let electionDate = ElectionDateFormatting.parse(electionDateString) else { return nil }
        let targetDate: Date?
        switch method {
        case .byPost:
            targetDate = Calendar.current.date(byAdding: .day, value: -15, to: electionDate)
        case .inPerson:
            targetDate = electionDate
        }
        guard let target = targetDate else { return nil }
        let startOfToday = Calendar.current.startOfDay(for: .now)
        let startOfTarget = Calendar.current.startOfDay(for: target)
        return Calendar.current.dateComponents([.day], from: startOfToday, to: startOfTarget).day
    }

    @ViewBuilder
    private func pillBackground(tint: Color) -> some View {
        if #available(iOS 26, *) {
            RoundedRectangle(cornerRadius: homeElectionPillCornerRadius, style: .continuous)
                .fill(.clear)
                .glassEffect(.regular.tint(tint), in: .rect(cornerRadius: homeElectionPillCornerRadius))
        } else {
            RoundedRectangle(cornerRadius: homeElectionPillCornerRadius, style: .continuous)
                .fill(.thinMaterial)
                .overlay {
                    RoundedRectangle(cornerRadius: homeElectionPillCornerRadius, style: .continuous)
                        .fill(tint.opacity(0.16))
                }
                .overlay {
                    RoundedRectangle(cornerRadius: homeElectionPillCornerRadius, style: .continuous)
                        .stroke(tint.opacity(0.45), lineWidth: 1)
                }
        }
    }
}

private struct HomeElectionCandidatePill: View {
    let candidateName: String
    let partyName: String

    var body: some View {
        let logoName = PartyAppearance.logoAssetName(for: partyName)
        let tint = PartyAppearance.color(for: partyName)
        HStack(spacing: 6) {
            if logoName.isEmpty {
                Circle()
                    .fill(Color.primary.opacity(0.12))
                    .frame(width: 18, height: 18)
                    .accessibilityHidden(true)
            } else {
                Image(logoName)
                    .resizable()
                    .renderingMode(.original)
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 18, height: 18)
                    .accessibilityHidden(true)
            }
            Text(candidateName)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
                .foregroundStyle(.primary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(pillBackground(tint: tint))
    }

    @ViewBuilder
    private func pillBackground(tint: Color) -> some View {
        if #available(iOS 26, *) {
            RoundedRectangle(cornerRadius: homeElectionPillCornerRadius, style: .continuous)
                .fill(.clear)
                .glassEffect(.regular.tint(tint), in: .rect(cornerRadius: homeElectionPillCornerRadius))
        } else {
            RoundedRectangle(cornerRadius: homeElectionPillCornerRadius, style: .continuous)
                .fill(.thinMaterial)
                .overlay {
                    RoundedRectangle(cornerRadius: homeElectionPillCornerRadius, style: .continuous)
                        .fill(tint.opacity(0.16))
                }
                .overlay {
                    RoundedRectangle(cornerRadius: homeElectionPillCornerRadius, style: .continuous)
                        .stroke(tint.opacity(0.45), lineWidth: 1)
                }
        }
    }

}

private struct QuickStartRow: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let title: String
    @Binding var isChecked: Bool
    let isCollapsed: Bool
    let ctaLabel: String
    let ctaIcon: String
    let bodyText: String
    let onCTATap: () -> Void

    /// Use stacked layout (title full width, CTA on own row) when Dynamic Type is large to avoid squashing the title.
    private var useStackedLayout: Bool {
        dynamicTypeSize >= .accessibility3
    }

    var body: some View {
        VStack(alignment: .leading, spacing: isChecked ? 0 : 12) {
            if useStackedLayout {
                stackedTitleRow
                if !isChecked {
                    ctaButton
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                HStack(alignment: .center, spacing: 12) {
                    titleRowButton
                    if !isChecked {
                        ctaButton
                            .fixedSize(horizontal: true, vertical: false)
                            .lineLimit(1)
                    }
                }
            }

            if !isCollapsed, !isChecked, !bodyText.isEmpty {
                Text(bodyText)
                    .font(.subheadline)
                    .foregroundStyle(Color(uiColor: .secondaryLabel))
                    .dynamicTypeSize(...DynamicTypeSize.accessibility3)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(isChecked ? 10 : 14)
        .background(rowBackground)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .padding(.horizontal, 4)
        .padding(.vertical, 4)
    }

    private var stackedTitleRow: some View {
        Button {
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) { isChecked.toggle() }
        } label: {
            HStack(alignment: .center, spacing: 12) {
                checkboxView
                Text(title)
                    .font(isChecked ? .subheadline : .headline)
                    .foregroundStyle(.primary)
                    .dynamicTypeSize(...DynamicTypeSize.accessibility3)
                    .strikethrough(isChecked)
                    .multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityHint(isChecked ? "Double tap to uncheck" : "Double tap to check off")
        .accessibilityAddTraits(isChecked ? [.isSelected] : [])
    }

    private var titleRowButton: some View {
        Button {
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) { isChecked.toggle() }
        } label: {
            HStack(alignment: .center, spacing: 12) {
                checkboxView
                Text(title)
                    .font(isChecked ? .subheadline : .headline)
                    .foregroundStyle(.primary)
                    .dynamicTypeSize(...DynamicTypeSize.accessibility3)
                    .strikethrough(isChecked)
                    .multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityHint(isChecked ? "Double tap to uncheck" : "Double tap to check off")
        .accessibilityAddTraits(isChecked ? [.isSelected] : [])
    }

    private var checkboxView: some View {
        let size: CGFloat = 22
        let image = Image(systemName: isChecked ? "checkmark.square.fill" : "square")
            .font(.system(size: size))
            .foregroundStyle(isChecked ? .green : .secondary)
            .frame(width: size, height: size)
            .contentShape(Rectangle())
        return image.modifier(QuickStartCheckboxGlassModifier(isChecked: isChecked))
    }

    private var ctaButton: some View {
        QuickStartCTAButton(label: ctaLabel, icon: ctaIcon, action: onCTATap)
    }

    private var rowBackground: some View {
        Color.clear
            .modifier(QuickStartRowBackgroundModifier())
    }
}

// MARK: - Quick Start helpers (single concrete types to avoid "any View" / availability issues)

private struct QuickStartCheckboxGlassModifier: ViewModifier {
    let isChecked: Bool
    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content.glassEffect(isChecked ? .regular.tint(.green) : .regular, in: .rect(cornerRadius: 6))
        } else {
            content
        }
    }
}

private struct QuickStartRowBackgroundModifier: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content.background(
                Color.clear.glassEffect(.regular, in: .rect(cornerRadius: 12))
            )
        } else {
            content.background(Color(uiColor: .tertiarySystemGroupedBackground))
        }
    }
}

private struct QuickStartCTAButton: View {
    let label: String
    let icon: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(label, systemImage: icon)
                .font(.subheadline.weight(.medium))
                .dynamicTypeSize(...DynamicTypeSize.accessibility3)
        }
        .modifier(QuickStartCTAButtonStyleModifier())
    }
}

private struct QuickStartCTAButtonStyleModifier: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content.buttonStyle(.glassProminent)
        } else {
            content.buttonStyle(.borderedProminent)
        }
    }
}

#Preview {
    let container = try! ModelContainer(for: UserProfile.self, ElectionChoice.self, QuizResult.self)
    let userDataStore = UserDataStore(modelContext: container.mainContext)
    return HomeView(
        locationManager: LocationManager(),
        onSwitchTab: { _ in },
        onOpenProfile: {}
    )
    .environmentObject(userDataStore)
}
