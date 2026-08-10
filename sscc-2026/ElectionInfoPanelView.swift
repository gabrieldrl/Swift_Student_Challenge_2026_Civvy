//
//  ElectionInfoPanelView.swift
//  sscc-2026
//
//  Created by Gabriel Lam on 12/10/2025.
//

import SwiftUI

struct ElectionInfoPanelView: View {
    @EnvironmentObject var userDataStore: UserDataStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let locationManager: LocationManager

    /// When true, show deadline pills first then "Next Election" below to avoid squashing with large Dynamic Type.
    private var useStackedElectionHeader: Bool {
        dynamicTypeSize >= .accessibility3
    }
    
    let onShowCandidatePicker: (ElectionDate) -> Void
    let onShowDetails: (ElectionDate) -> Void
    /// When true, renders as sheet content with fixed layout (no custom drag); sheet detents control height.
    var useSheetPresentation: Bool = false
    
    @State private var isExpanded: Bool = true
    /// Inline mode only: three detents so panel sits above tab bar with no dimming.
    private enum InlineDetent: CaseIterable {
        case collapsed  // header only
        case medium    // ~half sheet
        case full
    }
    @State private var inlineDetent: InlineDetent = .medium
    @State private var showingPermissionAlert = false
    @State private var showingCalendarSetupPrompt = false
    @State private var pendingCalendarPromptElection: ElectionDate?
    @State private var isVotingMethodSelectorExpanded: Bool = false
    @State private var isCandidateSelectorExpanded: Bool = false
    @State private var initializedVotingMethodForBallotId: String?
    @State private var votingMethodCollapseTask: Task<Void, Never>?
    @State private var candidateStaggerTask: Task<Void, Never>?
    @State private var animatingVotingMethodTap: VotingMethod?
    @State private var candidateDetailsById: [Int: PersonDetails] = [:]
    @State private var visibleCandidateIDs: Set<Int> = []
    @GestureState private var dragTranslationY: CGFloat = 0
    @GestureState private var isDraggingPanel: Bool = false
    
    private var panelCornerRadius: CGFloat { 24 }
    private let baseExpandedContentMaxHeight: CGFloat = 140
    private let maxExpandedContentMaxHeight: CGFloat = 360
    private static let inlineCollapsedHeight: CGFloat = 140
    private static let inlineMediumHeight: CGFloat = 400
    private static let inlineHeaderHeight: CGFloat = 120

    private func inlineHeight(for detent: InlineDetent) -> CGFloat {
        switch detent {
        case .collapsed: return Self.inlineCollapsedHeight
        case .medium: return Self.inlineMediumHeight
        case .full: return Self.inlineHeaderHeight + activeExpandedContentMaxHeight
        }
    }

    private var panelDragGesture: some Gesture {
        DragGesture(minimumDistance: 8)
            .updating($dragTranslationY) { value, state, _ in
                state = value.translation.height
            }
            .updating($isDraggingPanel) { _, state, _ in
                state = true
            }
            .onEnded { value in
                let currentH = inlineHeight(for: inlineDetent)
                let projectedH = currentH - value.predictedEndTranslation.height
                let detents = Array(InlineDetent.allCases)
                let heights = detents.map { inlineHeight(for: $0) }
                guard let nearestEntry = heights.enumerated().min(by: { abs($0.element - projectedH) < abs($1.element - projectedH) }) else { return }
                let nearest = nearestEntry.offset
                let newDetent = detents[nearest]
                withAnimation(reduceMotion ? nil : .snappy(duration: 0.3, extraBounce: 0.05)) {
                    inlineDetent = newDetent
                    isExpanded = (newDetent != .collapsed)
                }
            }
    }
    
    private var baseExpansionProgress: CGFloat {
        switch inlineDetent {
        case .collapsed: return 0
        case .medium:
            let fullContent = inlineHeight(for: .full) - Self.inlineHeaderHeight
            let mediumContent = Self.inlineMediumHeight - Self.inlineHeaderHeight
            return fullContent > 0 ? min(1, mediumContent / fullContent) : 0.5
        case .full: return 1
        }
    }
    
    private var panelExpansionProgress: CGFloat {
        let base = baseExpansionProgress
        let fullContent = inlineHeight(for: .full) - Self.inlineHeaderHeight
        guard fullContent > 0 else { return base }
        let progressDelta = -dragTranslationY / fullContent
        return clampedProgress(base + progressDelta)
    }

    private var activeExpandedContentMaxHeight: CGFloat {
        guard isCandidateSelectorExpanded,
              let election = locationManager.upcomingElection else {
            return baseExpandedContentMaxHeight
        }

        let rowCount = max(candidatesForPrimaryBallot(in: election).count, 1)
        let estimatedRowsHeight = CGFloat(rowCount) * 34 + CGFloat(max(rowCount - 1, 0)) * 4
        let estimatedTotal = 92 + estimatedRowsHeight
        return min(max(estimatedTotal, baseExpandedContentMaxHeight), maxExpandedContentMaxHeight)
    }
    
    private var selectedVotingMethod: VotingMethod? {
        userDataStore.currentElectionChoice?.votingMethod
    }

    private var hasAddedElectionEventsToCalendar: Bool {
        userDataStore.currentElectionChoice?.calendarEventsAdded == true
    }
    
    private func progressDelta(from dragHeight: CGFloat) -> CGFloat {
        guard activeExpandedContentMaxHeight > 0 else { return 0 }
        return -dragHeight / activeExpandedContentMaxHeight
    }
    
    private func clampedProgress(_ value: CGFloat) -> CGFloat {
        min(max(value, 0), 1)
    }

    private var sheetBody: some View {
        VStack(alignment: .leading, spacing: 14) {
            sheetHeader
            if locationManager.isFetchingElectionInfo {
                HStack { ProgressView(); Text("Checking for elections...").font(.subheadline).foregroundStyle(.secondary) }
            } else if let election = locationManager.upcomingElection {
                Divider().opacity(0.45)
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 14) {
                        expandedContent(for: election)
                        if selectedVotingMethod != nil, !hasAddedElectionEventsToCalendar {
                            Divider().opacity(0.35)
                            bottomCalendarAction(for: election)
                        }
                        if let services = locationManager.electoralServices {
                            Divider().opacity(0.35)
                            collapsedElectoralContact(services: services)
                        }
                        if let infoMessage = electionInfoMessage(for: election) {
                            Divider().opacity(0.35)
                            infoPill(text: infoMessage)
                        }
                    }
                }
                .scrollIndicators(.visible)
            } else {
                Text("No upcoming elections found for your area.").font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }

    private var sheetHeader: some View {
        VStack(spacing: 10) {
            Capsule(style: .continuous)
                .fill(.secondary.opacity(0.35))
                .frame(width: 36, height: 5)
                .accessibilityHidden(true)
            HStack {
                if let services = locationManager.electoralServices {
                    Text(services.name)
                        .font(.headline.weight(.semibold))
                }
                Spacer()
            }
            if let election = locationManager.upcomingElection {
                if useStackedElectionHeader {
                    VStack(alignment: .leading, spacing: 10) {
                        VStack(alignment: .leading, spacing: 6) {
                            if let postalDeadline = postalVoteDeadline(from: election.date),
                               let postalDays = daysUntil(postalDeadline) {
                                countdownPill(
                                    icon: "envelope.badge",
                                    text: postalDeadlineCountdownText(days: postalDays),
                                    daysRemaining: postalDays,
                                    isHighlighted: selectedVotingMethod == .byPost
                                )
                            }
                            if let ballotDays = ballotVoteDaysUntil(from: election.date) {
                                countdownPill(
                                    icon: "checkmark.seal",
                                    text: ballotCountdownText(days: ballotDays),
                                    daysRemaining: ballotDays,
                                    isHighlighted: selectedVotingMethod == .inPerson
                                )
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        VStack(alignment: .leading, spacing: 5) {
                            Text("Next Election").font(.caption).foregroundStyle(.secondary)
                            Text(format(dateString: election.date))
                                .fontWeight(.semibold)
                                .lineLimit(1)
                                .minimumScaleFactor(0.72)
                                .allowsTightening(true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                } else {
                    HStack(alignment: .top, spacing: 12) {
                        VStack(alignment: .leading, spacing: 5) {
                            Text("Next Election").font(.caption).foregroundStyle(.secondary)
                            Text(format(dateString: election.date))
                                .fontWeight(.semibold)
                                .lineLimit(1)
                                .minimumScaleFactor(0.72)
                                .allowsTightening(true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Spacer(minLength: 8)
                        VStack(alignment: .leading, spacing: 6) {
                            if let postalDeadline = postalVoteDeadline(from: election.date),
                               let postalDays = daysUntil(postalDeadline) {
                                countdownPill(
                                    icon: "envelope.badge",
                                    text: postalDeadlineCountdownText(days: postalDays),
                                    daysRemaining: postalDays,
                                    isHighlighted: selectedVotingMethod == .byPost
                                )
                            }
                            if let ballotDays = ballotVoteDaysUntil(from: election.date) {
                                countdownPill(
                                    icon: "checkmark.seal",
                                    text: ballotCountdownText(days: ballotDays),
                                    daysRemaining: ballotDays,
                                    isHighlighted: selectedVotingMethod == .inPerson
                                )
                            }
                        }
                        .fixedSize(horizontal: true, vertical: false)
                    }
                }
            }
        }
    }

    private var inlineBody: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(spacing: 10) {
                Capsule(style: .continuous)
                    .fill(.secondary.opacity(0.35))
                    .frame(width: 36, height: 5)
                    .accessibilityHidden(true)
                HStack {
                    if let services = locationManager.electoralServices {
                        Text(services.name)
                            .font(.headline.weight(.semibold))
                    }
                    Spacer()
                }
            }
            .contentShape(Rectangle())
            .highPriorityGesture(panelDragGesture, including: .gesture)
            
            if locationManager.isFetchingElectionInfo {
                HStack { ProgressView(); Text("Checking for elections...").font(.subheadline).foregroundStyle(.secondary) }
            } else if let election = locationManager.upcomingElection {
                if useStackedElectionHeader {
                    VStack(alignment: .leading, spacing: 10) {
                        VStack(alignment: .leading, spacing: 6) {
                            if let postalDeadline = postalVoteDeadline(from: election.date),
                               let postalDays = daysUntil(postalDeadline) {
                                countdownPill(
                                    icon: "envelope.badge",
                                    text: postalDeadlineCountdownText(days: postalDays),
                                    daysRemaining: postalDays,
                                    isHighlighted: selectedVotingMethod == .byPost
                                )
                            }
                            if let ballotDays = ballotVoteDaysUntil(from: election.date) {
                                countdownPill(
                                    icon: "checkmark.seal",
                                    text: ballotCountdownText(days: ballotDays),
                                    daysRemaining: ballotDays,
                                    isHighlighted: selectedVotingMethod == .inPerson
                                )
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        VStack(alignment: .leading, spacing: 5) {
                            Text("Next Election").font(.caption).foregroundStyle(.secondary)
                            Text(format(dateString: election.date))
                                .fontWeight(.semibold)
                                .lineLimit(1)
                                .minimumScaleFactor(0.72)
                                .allowsTightening(true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                } else {
                    HStack(alignment: .top, spacing: 12) {
                        VStack(alignment: .leading, spacing: 5) {
                            Text("Next Election").font(.caption).foregroundStyle(.secondary)
                            Text(format(dateString: election.date))
                                .fontWeight(.semibold)
                                .lineLimit(1)
                                .minimumScaleFactor(0.72)
                                .allowsTightening(true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .layoutPriority(0)
                        Spacer(minLength: 8)
                        VStack(alignment: .leading, spacing: 6) {
                            if let postalDeadline = postalVoteDeadline(from: election.date),
                               let postalDays = daysUntil(postalDeadline) {
                                countdownPill(
                                    icon: "envelope.badge",
                                    text: postalDeadlineCountdownText(days: postalDays),
                                    daysRemaining: postalDays,
                                    isHighlighted: selectedVotingMethod == .byPost
                                )
                            }
                            if let ballotDays = ballotVoteDaysUntil(from: election.date) {
                                countdownPill(
                                    icon: "checkmark.seal",
                                    text: ballotCountdownText(days: ballotDays),
                                    daysRemaining: ballotDays,
                                    isHighlighted: selectedVotingMethod == .inPerson
                                )
                            }
                        }
                        .fixedSize(horizontal: true, vertical: false)
                        .layoutPriority(2)
                    }
                }
                ScrollView(.vertical) {
                    expandedContent(for: election)
                }
                .scrollIndicators(.hidden)
                .scrollDisabled(isDraggingPanel || panelExpansionProgress < 0.98)
                .frame(height: activeExpandedContentMaxHeight * panelExpansionProgress, alignment: .top)
                .opacity(panelExpansionProgress)
                .clipped()
                .allowsHitTesting(panelExpansionProgress > 0.01)
            } else {
                Text("No upcoming elections found for your area.").font(.subheadline).foregroundStyle(.secondary)
            }
            if isExpanded,
               let election = locationManager.upcomingElection,
               selectedVotingMethod != nil,
               !hasAddedElectionEventsToCalendar {
                Divider().opacity(0.35)
                bottomCalendarAction(for: election)
            }
            if isExpanded, let services = locationManager.electoralServices {
                Divider().opacity(0.35)
                collapsedElectoralContact(services: services)
            }
            if isExpanded,
               let election = locationManager.upcomingElection,
               let infoMessage = electionInfoMessage(for: election) {
                Divider().opacity(0.35)
                infoPill(text: infoMessage)
            }
        }
    }
    
    var body: some View {
        Group {
            if useSheetPresentation {
                sheetBody
            } else {
                inlineBody
            }
        }
        .padding()
        .background(useSheetPresentation ? nil : Color.black.opacity(0.001))
        .background(panelBackground)
        .clipShape(.rect(cornerRadius: panelCornerRadius))
        .contentShape(.rect(cornerRadius: panelCornerRadius))
        .padding(.horizontal, useSheetPresentation ? 0 : 16)
        .onAppear {
            if let election = locationManager.upcomingElection {
                userDataStore.fetchChoice(for: electionChoiceIdentifier(for: election))
            }
            isCandidateSelectorExpanded = false
            syncVotingMethodSectionState()
        }
        .onChange(of: locationManager.upcomingElection) { _, newElection in
            if let newElection {
                userDataStore.fetchChoice(for: electionChoiceIdentifier(for: newElection))
            }
            initializedVotingMethodForBallotId = nil
            isCandidateSelectorExpanded = false
            visibleCandidateIDs.removeAll()
            syncVotingMethodSectionState()
        }
        .onChange(of: isCandidateSelectorExpanded) { _, isExpanded in
            if isExpanded {
                startCandidateStaggerAnimation()
            } else {
                candidateStaggerTask?.cancel()
                candidateStaggerTask = nil
                visibleCandidateIDs.removeAll()
            }
        }
        .onChange(of: userDataStore.currentElectionChoice?.votingMethod) { _, _ in
            syncVotingMethodSectionState()
        }
        .onChange(of: userDataStore.currentElectionChoice?.ballotPaperId) { _, _ in
            syncVotingMethodSectionState()
        }
        .alert("Permission Denied", isPresented: $showingPermissionAlert) {
            Button("OK") {}
        } message: {
            Text("To add events, you must grant calendar access in the Settings app.")
        }
        .confirmationDialog("Add election reminders?", isPresented: $showingCalendarSetupPrompt, titleVisibility: .visible) {
            Button("Not Now", role: .cancel) {}
            Button("Add to Calendar") {
                guard let election = pendingCalendarPromptElection else { return }
                addEventsToCalendar(election: election)
            }
        } message: {
            Text("We'll add both reminders: the postal vote application deadline and election day.")
        }
        .onDisappear {
            votingMethodCollapseTask?.cancel()
            votingMethodCollapseTask = nil
            candidateStaggerTask?.cancel()
            candidateStaggerTask = nil
        }
    }
    
    @ViewBuilder
    private func countdownPill(icon: String, text: String, daysRemaining: Int, isHighlighted: Bool) -> some View {
        let tintColor: Color = if daysRemaining < 0 {
            .orange
        } else if isHighlighted {
            .blue
        } else {
            .primary
        }
        
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.caption2.weight(.semibold))
            Text(text)
                .font(.caption2.weight(.semibold))
                .lineLimit(1)
        }
        .foregroundStyle(daysRemaining < 0 ? .orange : .primary)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            Capsule(style: .continuous)
                .fill(.thinMaterial)
        )
        .overlay {
            Capsule(style: .continuous)
                .fill(tintColor.opacity(isHighlighted ? 0.22 : 0.08))
        }
        .overlay {
            Capsule(style: .continuous)
                .stroke(tintColor.opacity(isHighlighted ? 0.55 : 0.16), lineWidth: 1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(text)
    }
    
    private func postalDeadlineCountdownText(days: Int) -> String {
        switch days {
        case ..<0:
            let overdueDays = abs(days)
            return "Postal deadline passed \(overdueDays) day\(overdueDays == 1 ? "" : "s") ago"
        case 0:
            return "Postal deadline today"
        default:
            return "Postal deadline in \(days) day\(days == 1 ? "" : "s")"
        }
    }
    
    private func ballotCountdownText(days: Int) -> String {
        switch days {
        case ..<0:
            let overdueDays = abs(days)
            return "Ballot voting was \(overdueDays) day\(overdueDays == 1 ? "" : "s") ago"
        case 0:
            return "Ballot voting today"
        default:
            return "Ballot voting in \(days) day\(days == 1 ? "" : "s")"
        }
    }
    
    @ViewBuilder
    private func collapsedElectoralContact(services: ElectoralServices) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Electoral Services")
                .font(.caption)
                .foregroundStyle(.secondary)
            
            VStack(alignment: .leading, spacing: 5) {
                if let website = services.website?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !website.isEmpty,
                   let url = websiteURL(from: website) {
                    Link(destination: url) {
                        Label(website, systemImage: "safari.fill")
                            .font(.caption2.weight(.semibold))
                            .lineLimit(1)
                    }
                }
                
                if let phone = services.phone?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !phone.isEmpty,
                   let url = phoneURL(from: phone) {
                    Link(destination: url) {
                        Label(phone, systemImage: "phone.fill")
                            .font(.caption2.weight(.semibold))
                            .lineLimit(1)
                    }
                }
                
                if let email = services.email?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !email.isEmpty,
                   let url = emailURL(from: email) {
                    Link(destination: url) {
                        Label(email, systemImage: "envelope.fill")
                            .font(.caption2.weight(.semibold))
                            .lineLimit(1)
                    }
                }
            }
            .foregroundStyle(.primary)
        }
    }
    
    private func websiteURL(from rawWebsite: String) -> URL? {
        if rawWebsite.contains("://") {
            return URL(string: rawWebsite)
        }
        return URL(string: "https://\(rawWebsite)")
    }
    
    private func phoneURL(from rawPhone: String) -> URL? {
        let digits = rawPhone.filter(\.isNumber)
        guard !digits.isEmpty else { return nil }
        return URL(string: "tel:\(digits)")
    }
    
    private func emailURL(from rawEmail: String) -> URL? {
        URL(string: "mailto:\(rawEmail)")
    }

    @ViewBuilder
    private func infoPill(text: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "info.circle")
                .font(.caption2.weight(.semibold))
            Text(text)
                .font(.caption2)
                .italic()
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
        }
        .foregroundStyle(.secondary)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            Capsule(style: .continuous)
                .fill(.thinMaterial)
        )
        .overlay {
            Capsule(style: .continuous)
                .stroke(Color.primary.opacity(0.14), lineWidth: 1)
        }
    }

    private func electionInfoMessage(for election: ElectionDate) -> String? {
        let represented = representedCoreParties(in: election)
        guard !represented.isEmpty else { return nil }
        if represented.count < corePartyNames.count {
            return "Not all parties are represented in this election."
        }
        return nil
    }

    private var corePartyNames: Set<String> {
        ["Labour", "Reform UK", "Conservative", "Liberal Democrats", "Green"]
    }

    private func representedCoreParties(in election: ElectionDate) -> Set<String> {
        let candidates = election.ballots.compactMap(\.candidates).flatMap { $0 }
        return Set(candidates.compactMap { canonicalCorePartyName(from: $0.party.partyName) })
    }

    private func canonicalCorePartyName(from raw: String) -> String? {
        let name = raw.lowercased()
        if name.contains("labour") { return "Labour" }
        if name.contains("reform") { return "Reform UK" }
        if name.contains("conservative") || name.contains("tory") { return "Conservative" }
        if name.contains("liberal democrat") || name.contains("lib dem") { return "Liberal Democrats" }
        if name.contains("green") { return "Green" }
        return nil
    }
    
    @ViewBuilder
    private func bottomCalendarAction(for election: ElectionDate) -> some View {
        HStack {
            Button(action: { addEventsToCalendar(election: election) }) {
                Label("Add to Calendar", systemImage: "calendar.badge.plus")
            }
            .modifier(CalendarButtonStyleModifier())
            .font(.caption)
            .transition(reduceMotion ? .identity : .opacity)
            .accessibilityHint("Adds election date to Calendar.")
            Spacer()
        }
        .padding(.top, 2)
    }
    
    @ViewBuilder
    private func expandedContent(for election: ElectionDate) -> some View {
        Divider()
            .opacity(0.45)
        
        let selectedVotingMethod = userDataStore.currentElectionChoice?.votingMethod
        let summaryFont = Font.title2.weight(.semibold)
        VStack(alignment: .leading, spacing: 6) {
            WrappingInlineLayout(horizontalSpacing: 6, verticalSpacing: 8) {
                Text("I'm voting")
                    .font(summaryFont)
                
                if isVotingMethodSelectorExpanded {
                    inlineVotingMethodEditor(selectedMethod: selectedVotingMethod, election: election)
                        .transition(reduceMotion ? .identity : .opacity.combined(with: .scale(scale: 0.96)))
                } else if let selectedVotingMethod {
                    summaryVotingMethodValueBoxToken(method: selectedVotingMethod, font: summaryFont) {
                        withAnimation(reduceMotion ? nil : .snappy(duration: 0.25, extraBounce: 0.05)) {
                            isVotingMethodSelectorExpanded = true
                            isCandidateSelectorExpanded = false
                        }
                    }
                } else {
                    summaryEditableToken(text: "how are you voting?", font: summaryFont, isPlaceholder: true) {
                        withAnimation(reduceMotion ? nil : .snappy(duration: 0.25, extraBounce: 0.05)) {
                            isVotingMethodSelectorExpanded = true
                            isCandidateSelectorExpanded = false
                        }
                    }
                    
                    summaryEditPill {
                        withAnimation(reduceMotion ? nil : .snappy(duration: 0.25, extraBounce: 0.05)) {
                            isVotingMethodSelectorExpanded = true
                            isCandidateSelectorExpanded = false
                        }
                    }
                }
                
                Text("for")
                    .font(summaryFont)
                
                if let selectedCandidate = selectedCandidateSummaryText() {
                    summaryCandidateValueBoxToken(
                        text: selectedCandidate,
                        partyName: selectedCandidatePartyName(),
                        font: summaryFont
                    ) {
                        withAnimation(reduceMotion ? nil : .snappy(duration: 0.25, extraBounce: 0.05)) {
                            isCandidateSelectorExpanded.toggle()
                            isVotingMethodSelectorExpanded = false
                        }
                        Task {
                            await preloadCandidateDetails(for: candidatesForPrimaryBallot(in: election))
                        }
                    }
                } else {
                    summaryEditableToken(text: "who are you voting for?", font: summaryFont, isPlaceholder: true) {
                        withAnimation(reduceMotion ? nil : .snappy(duration: 0.25, extraBounce: 0.05)) {
                            isCandidateSelectorExpanded.toggle()
                            isVotingMethodSelectorExpanded = false
                        }
                        Task {
                            await preloadCandidateDetails(for: candidatesForPrimaryBallot(in: election))
                        }
                    }
                    
                    summaryEditPill {
                        withAnimation(reduceMotion ? nil : .snappy(duration: 0.25, extraBounce: 0.05)) {
                            isCandidateSelectorExpanded.toggle()
                            isVotingMethodSelectorExpanded = false
                        }
                        Task {
                            await preloadCandidateDetails(for: candidatesForPrimaryBallot(in: election))
                        }
                    }
                }
                
                if let selectedVotingMethod,
                   let deadlineDaysText = selectedDeadlineDaysText(
                    for: selectedVotingMethod,
                    electionDateString: election.date
                   ) {
                    Text("in")
                        .font(summaryFont)
                    
                    Text(deadlineDaysText)
                        .font(summaryFont)
                }
            }
            
            inlineCandidateEditor(election: election)
                .frame(
                    maxHeight: isCandidateSelectorExpanded ? candidateEditorExpandedHeight(for: election) : 0,
                    alignment: .top
                )
                .opacity(isCandidateSelectorExpanded ? 1 : 0)
                .clipped()
                .allowsHitTesting(isCandidateSelectorExpanded)
        }
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(reduceMotion ? nil : .snappy(duration: 0.28, extraBounce: 0.05), value: isVotingMethodSelectorExpanded)
        .animation(reduceMotion ? nil : .snappy(duration: 0.26, extraBounce: 0.02), value: isCandidateSelectorExpanded)
        .transition(reduceMotion ? .identity : .opacity)
        
    }
    
    @ViewBuilder
    private func inlineVotingMethodEditor(
        selectedMethod: VotingMethod?,
        election: ElectionDate
    ) -> some View {
        HStack(spacing: 4) {
            ForEach(VotingMethod.allCases) { method in
                let isSelected = selectedMethod == method
                let isAnimatingTap = animatingVotingMethodTap == method
                
                Button {
                    handleVotingMethodSelection(method, election: election)
                } label: {
                    Label(method.rawValue, systemImage: method.iconName)
                        .font(.caption2.weight(.semibold))
                        .lineLimit(1)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.primary)
                .contentShape(Capsule(style: .continuous))
                .background(
                    Capsule(style: .continuous)
                        .fill(.thinMaterial)
                )
                .overlay {
                    Capsule(style: .continuous)
                        .fill((isSelected ? Color.blue : .primary).opacity(isSelected ? 0.24 : 0.08))
                        .allowsHitTesting(false)
                }
                .overlay {
                    Capsule(style: .continuous)
                        .stroke((isSelected ? Color.blue : .primary).opacity(isSelected ? 0.58 : 0.14), lineWidth: 1)
                        .allowsHitTesting(false)
                }
                .scaleEffect(isAnimatingTap ? 0.96 : 1.0)
                .accessibilityValue(isSelected ? "Selected" : "Not selected")
                .accessibilityHint("Double tap to set voting method.")
            }
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 3)
        .background(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(.thinMaterial)
        )
    }
    
    @ViewBuilder
    private func inlineCandidateEditor(election: ElectionDate) -> some View {
        let candidates = candidatesForPrimaryBallot(in: election)
        let selectedCandidateId = userDataStore.currentElectionChoice?.pickedCandidateId
        
        VStack(alignment: .leading, spacing: 4) {
            if candidates.isEmpty {
                Text("Candidate list unavailable")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(Array(candidates.enumerated()), id: \.element.id) { index, candidate in
                    inlineCandidateOptionRow(
                        candidate: candidate,
                        selectedCandidateId: selectedCandidateId,
                        election: election
                    )
                    .opacity(visibleCandidateIDs.contains(candidate.id) ? 1 : 0)
                    .offset(y: visibleCandidateIDs.contains(candidate.id) ? 0 : 8)
                    .scaleEffect(visibleCandidateIDs.contains(candidate.id) ? 1 : 0.985)
                    .animation(reduceMotion ? nil : .snappy(duration: 0.24, extraBounce: 0.03).delay(Double(index) * 0.01), value: visibleCandidateIDs)
                }
            }
        }
        .task(id: candidates.map(\.id)) {
            await preloadCandidateDetails(for: candidates)
        }
    }
    
    @ViewBuilder
    private func inlineCandidateOptionRow(
        candidate: Candidate,
        selectedCandidateId: Int?,
        election: ElectionDate
    ) -> some View {
        let isSelected = selectedCandidateId == candidate.id
        let logoName = PartyAppearance.logoAssetName(for: candidate.party.partyName)
        let tint = PartyAppearance.color(for: candidate.party.partyName)
        
        let label = HStack(spacing: 7) {
            if logoName.isEmpty {
                Circle()
                    .fill(.primary.opacity(0.12))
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
            
            Text(candidate.person.name)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
            
            Text(genderBadgeText(for: candidate))
                .font(.caption2.weight(.bold))
                .foregroundStyle(.primary.opacity(0.9))
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        
        Button {
            handleCandidateSelection(candidate, election: election)
        } label: {
            label
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(.thinMaterial)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(tint.opacity(isSelected ? 0.22 : 0.10))
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(isSelected ? tint.opacity(0.65) : Color.primary.opacity(0.12), lineWidth: 1)
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(candidate.person.name), \(candidate.party.partyName)")
        .accessibilityValue(isSelected ? "Selected" : "Not selected")
        .accessibilityHint("Double tap to select this candidate.")
    }
    
    @ViewBuilder
    private func summaryEditPill(action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "pencil")
                .font(.callout.weight(.bold))
                .frame(width: 24, height: 24)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.primary)
        .background(
            Capsule(style: .continuous)
                .fill(.thinMaterial)
        )
    }
    
    @ViewBuilder
    private func summaryPlaceholderToken(_ text: String, font: Font) -> some View {
        summaryTokenText(text, font: font, isPlaceholder: true)
    }
    
    @ViewBuilder
    private func summaryEditableToken(
        text: String,
        font: Font,
        isPlaceholder: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            summaryTokenText(text, font: font, isPlaceholder: isPlaceholder)
        }
        .buttonStyle(.plain)
        .contentShape(Rectangle())
    }
    
    @ViewBuilder
    private func summaryValueBoxToken(
        text: String,
        font: Font,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(text)
                    .font(font)
                    .italic()
                    .lineLimit(1)
                    .minimumScaleFactor(0.9)
                
                Image(systemName: "pencil")
                    .font(.footnote.weight(.bold))
            }
            .foregroundStyle(.primary)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(.thinMaterial)
            )
            .offset(y: -1)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func summaryVotingMethodValueBoxToken(
        method: VotingMethod,
        font: Font,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: method.iconName)
                    .font(.footnote.weight(.semibold))
                
                Text(votingMethodSummaryText(for: method))
                    .font(font)
                    .italic()
                    .lineLimit(1)
                    .minimumScaleFactor(0.9)
                
                Image(systemName: "pencil")
                    .font(.footnote.weight(.bold))
            }
            .foregroundStyle(.primary)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(.thinMaterial)
            )
            .offset(y: -1)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func summaryCandidateValueBoxToken(
        text: String,
        partyName: String?,
        font: Font,
        action: @escaping () -> Void
    ) -> some View {
        let party = partyName ?? ""
        let logoName = PartyAppearance.logoAssetName(for: party)
        let tint = PartyAppearance.color(for: party)
        
        Button(action: action) {
            HStack(spacing: 6) {
                if !logoName.isEmpty {
                    Image(logoName)
                        .resizable()
                        .renderingMode(.original)
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 17, height: 17)
                }
                
                Text(text)
                    .font(font)
                    .italic()
                    .lineLimit(1)
                    .minimumScaleFactor(0.9)
                
                Image(systemName: "pencil")
                    .font(.footnote.weight(.bold))
            }
            .foregroundStyle(.primary)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(.thinMaterial)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(tint.opacity(0.16))
            }
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(tint.opacity(0.45), lineWidth: 1)
            }
            .offset(y: -1)
        }
        .buttonStyle(.plain)
    }
    
    @ViewBuilder
    private func summaryTokenText(_ text: String, font: Font, isPlaceholder: Bool) -> some View {
        Text(text)
            .font(font)
            .italic()
            .foregroundStyle(.primary.opacity(isPlaceholder ? 0.5 : 1.0))
            .padding(.horizontal, 4)
            .multilineTextAlignment(.center)
            .overlay(alignment: .bottom) {
                Rectangle()
                    .stroke(style: StrokeStyle(lineWidth: 1, dash: [2, 3]))
                    .foregroundStyle(.primary.opacity(isPlaceholder ? 0.45 : 0.75))
                    .frame(height: 1)
                    .offset(y: 2)
            }
    }
    
    private func selectedCandidateSummaryText() -> String? {
        let name = userDataStore.currentElectionChoice?.pickedCandidateName?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let name, !name.isEmpty {
            return name
        }
        return nil
    }

    private func selectedCandidatePartyName() -> String? {
        let party = userDataStore.currentElectionChoice?.pickedCandidateParty?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let party, !party.isEmpty {
            return party
        }
        return nil
    }
    
    private func candidatesForPrimaryBallot(in election: ElectionDate) -> [Candidate] {
        election.ballots.first?.candidates ?? []
    }

    private func candidateEditorExpandedHeight(for election: ElectionDate) -> CGFloat {
        let rowCount = max(candidatesForPrimaryBallot(in: election).count, 1)
        let estimatedRowsHeight = CGFloat(rowCount) * 34 + CGFloat(max(rowCount - 1, 0)) * 4
        return min(estimatedRowsHeight + 8, maxExpandedContentMaxHeight - 80)
    }
    
    private func handleCandidateSelection(_ candidate: Candidate, election: ElectionDate) {
        guard let ballotId = election.ballots.first?.ballotPaperId else { return }
        userDataStore.updatePickedCandidate(for: ballotId, candidate: candidate)
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.25, extraBounce: 0.05)) {
            isCandidateSelectorExpanded = false
        }
    }

    private func startCandidateStaggerAnimation() {
        candidateStaggerTask?.cancel()
        candidateStaggerTask = nil
        visibleCandidateIDs.removeAll()
        
        guard let election = locationManager.upcomingElection else { return }
        let candidates = candidatesForPrimaryBallot(in: election)
        
        candidateStaggerTask = Task {
            for candidate in candidates {
                if Task.isCancelled { return }
                _ = await MainActor.run {
                    withAnimation(reduceMotion ? nil : .snappy(duration: 0.22, extraBounce: 0.02)) {
                        visibleCandidateIDs.insert(candidate.id)
                    }
                }
                try? await Task.sleep(for: .milliseconds(36))
            }
        }
    }
    
    private func preloadCandidateDetails(for candidates: [Candidate]) async {
        for candidate in candidates where candidateDetailsById[candidate.id] == nil {
            await loadCandidateDetails(for: candidate)
        }
    }
    
    private func loadCandidateDetails(for candidate: Candidate) async {
        if candidateDetailsById[candidate.id] != nil { return }
        
        if UserDefaults.standard.bool(forKey: UserDataStore.demoModeDefaultsKey) {
            let details = DemoCandidateDetailsProvider.details(
                for: candidate.person.ynrId,
                fallbackName: candidate.person.name
            )
            await MainActor.run {
                candidateDetailsById[candidate.id] = details
            }
            return
        }
        
        let urlString = "https://candidates.democracyclub.org.uk/api/v0.9/persons/\(candidate.person.ynrId)/"
        guard let url = URL(string: urlString) else { return }
        
        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            let decoder = JSONDecoder()
            decoder.keyDecodingStrategy = .convertFromSnakeCase
            let details = try decoder.decode(PersonDetails.self, from: data)
            await MainActor.run {
                candidateDetailsById[candidate.id] = details
            }
        } catch {
            await MainActor.run {
                if candidateDetailsById[candidate.id] == nil {
                    candidateDetailsById[candidate.id] = PersonDetails(
                        id: candidate.id,
                        name: candidate.person.name,
                        email: nil,
                        gender: nil,
                        birthDate: nil,
                        thumbnail: nil
                    )
                }
            }
        }
    }
    
    private func genderBadgeText(for candidate: Candidate) -> String {
        let normalized = candidateDetailsById[candidate.id]?
            .gender?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased() ?? ""
        
        if normalized.isEmpty { return "?" }
        if normalized.contains("non-binary") || normalized.contains("nonbinary") || normalized.contains("non binary") {
            return "NB"
        }
        if normalized == "female" || normalized.contains("female") || normalized.contains("woman") {
            return "F"
        }
        if normalized == "male" || normalized.contains("male") || normalized.contains("man") {
            return "M"
        }
        
        let compact = normalized.replacingOccurrences(of: " ", with: "")
        if compact.count <= 2 {
            return compact.uppercased()
        }
        return String(compact.prefix(1)).uppercased()
    }
    
    
    private func votingMethodSummaryText(for method: VotingMethod) -> String {
        switch method {
        case .byPost:
            return "by post"
        case .inPerson:
            return "in person"
        }
    }
    
    private func selectedDeadlineDaysText(for method: VotingMethod, electionDateString: String) -> String? {
        let targetDate: Date?
        switch method {
        case .byPost:
            targetDate = postalVoteDeadline(from: electionDateString)
        case .inPerson:
            targetDate = electionDate(from: electionDateString)
        }
        
        guard let targetDate, let days = daysUntil(targetDate) else {
            return nil
        }
        let remaining = max(0, days)
        return "\(remaining) day\(remaining == 1 ? "" : "s")"
    }
    
    private func handleVotingMethodSelection(_ method: VotingMethod, election: ElectionDate) {
        let electionChoiceId = electionChoiceIdentifier(for: election)
        let previousMethod = userDataStore.currentElectionChoice?.votingMethod
        userDataStore.updateVotingMethod(for: electionChoiceId, method: method)
        
        votingMethodCollapseTask?.cancel()
        votingMethodCollapseTask = nil
        isCandidateSelectorExpanded = false
        
        withAnimation(reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 0.65, blendDuration: 0.1)) {
            animatingVotingMethodTap = method
        }
        Task {
            try? await Task.sleep(for: .milliseconds(220))
            await MainActor.run {
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) {
                    if animatingVotingMethodTap == method {
                        animatingVotingMethodTap = nil
                    }
                }
            }
        }
        
        if previousMethod == nil {
            pendingCalendarPromptElection = election
            showingCalendarSetupPrompt = true
        }
        
        scheduleVotingMethodAutoCollapse()
    }
    
    private func scheduleVotingMethodAutoCollapse() {
        votingMethodCollapseTask?.cancel()
        votingMethodCollapseTask = Task {
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard userDataStore.currentElectionChoice?.votingMethod != nil else { return }
                    withAnimation(reduceMotion ? nil : .snappy(duration: 0.24, extraBounce: 0.02)) {
                        isVotingMethodSelectorExpanded = false
                    }
            }
        }
    }
    
    private func syncVotingMethodSectionState() {
        let ballotId = locationManager.upcomingElection.map { electionChoiceIdentifier(for: $0) }
        
        guard let ballotId else {
            isVotingMethodSelectorExpanded = false
            initializedVotingMethodForBallotId = nil
            votingMethodCollapseTask?.cancel()
            votingMethodCollapseTask = nil
            return
        }
        
        if initializedVotingMethodForBallotId != ballotId {
            initializedVotingMethodForBallotId = ballotId
            withAnimation(reduceMotion ? nil : .snappy(duration: 0.2)) {
                isVotingMethodSelectorExpanded = false
            }
        }
    }
    
    private func addEventsToCalendar(election: ElectionDate) {
        var notes = "== Candidates ==\n"
        for ballot in election.ballots {
            notes += "\(ballot.ballotTitle)\n"
            if let candidates = ballot.candidates, !candidates.isEmpty {
                for candidate in candidates {
                    notes += "- \(candidate.person.name) (\(candidate.party.partyName))\n"
                }
            } else {
                notes += "- Candidate list not available.\n"
            }
            notes += "\n"
        }
        if let services = locationManager.electoralServices {
            notes += "== Your Local Council ==\n"
            notes += "\(services.name)\n"
            if let phone = services.phone { notes += "Phone: \(phone)\n" }
            if let email = services.email { notes += "Email: \(email)\n" }
            if let website = services.website { notes += "Website: \(website)\n" }
        }
        
        if election.pollingStation.pollingStationKnown,
           let station = election.pollingStation.station {
            notes += "\n== Polling Station ==\n"
            notes += "\(station.properties.address)\n"
        }
        
        guard let electionDate = ElectionDateFormatting.parse(election.date) else { return }

        if let deadlineDate = postalVoteDeadline(from: election.date) {
            let startOfToday = Calendar.current.startOfDay(for: Date())
            let startOfDeadlineDay = Calendar.current.startOfDay(for: deadlineDate)
            
            if startOfDeadlineDay >= startOfToday {
                let deadlineNotes = "The deadline to apply for a postal vote is today!\n\nApply online here:\nhttps://www.gov.uk/apply-postal-vote\n\n" + notes
                CalendarManager.shared.addCalendarEvent(title: "Postal Vote Application Deadline", date: deadlineDate, notes: deadlineNotes, completion: { _ in })
            }
        }
        
        let electionDayTitle = election.ballots.first?.ballotTitle ?? "Election Day"
        let electionDayNotes = "Don't forget to vote today! Check whether you are voting in person or by post.\n\n" + notes
        let electionChoiceId = electionChoiceIdentifier(for: election)
        
        CalendarManager.shared.addCalendarEvent(title: electionDayTitle, date: electionDate, notes: electionDayNotes) { success in
            if success {
                userDataStore.markCalendarEventsAdded(for: electionChoiceId)
            } else {
                showingPermissionAlert = true
            }
        }
    }

    private func electionChoiceIdentifier(for election: ElectionDate) -> String {
        if let ballotPaperId = election.ballots.first?.ballotPaperId,
           !ballotPaperId.isEmpty {
            return ballotPaperId
        }
        return "election-date-\(election.date)"
    }
    
    private func postalVoteDeadline(from electionDateString: String) -> Date? {
        guard let electionDate = electionDate(from: electionDateString) else { return nil }
        return Calendar.current.date(byAdding: .day, value: -15, to: electionDate)
    }
    
    private func ballotVoteDaysUntil(from electionDateString: String) -> Int? {
        guard let electionDate = electionDate(from: electionDateString) else { return nil }
        return daysUntil(electionDate)
    }

    private func electionDate(from electionDateString: String) -> Date? {
        ElectionDateFormatting.parse(electionDateString)
    }

    private func daysUntil(_ date: Date) -> Int? {
        let startOfToday = Calendar.current.startOfDay(for: .now)
        let startOfFutureDate = Calendar.current.startOfDay(for: date)
        return Calendar.current.dateComponents([.day], from: startOfToday, to: startOfFutureDate).day
    }
    
    private func format(dateString: String) -> String {
        ElectionDateFormatting.displayString(from: dateString)
    }
    
    @ViewBuilder
    private var panelBackground: some View {
        if #available(iOS 26.0, *) {
            Color.clear
                .glassEffect(.regular, in: .rect(cornerRadius: panelCornerRadius))
        } else {
            Color.clear
                .background(.thinMaterial, in: RoundedRectangle(cornerRadius: panelCornerRadius))
        }
    }
    
}

private struct CalendarButtonStyleModifier: ViewModifier {
    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.buttonStyle(.glass)
        } else {
            content.buttonStyle(.bordered)
        }
    }
}

private struct WrappingInlineLayout: Layout {
    let horizontalSpacing: CGFloat
    let verticalSpacing: CGFloat
    
    init(horizontalSpacing: CGFloat = 6, verticalSpacing: CGFloat = 8) {
        self.horizontalSpacing = horizontalSpacing
        self.verticalSpacing = verticalSpacing
    }
    
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .greatestFiniteMagnitude
        var cursorX: CGFloat = 0
        var cursorY: CGFloat = 0
        var lineHeight: CGFloat = 0
        var usedWidth: CGFloat = 0
        
        for subview in subviews {
            let measured = measuredSize(for: subview, maxWidth: maxWidth)
            
            if cursorX > 0 && cursorX + measured.width > maxWidth {
                cursorY += lineHeight + verticalSpacing
                cursorX = 0
                lineHeight = 0
            }
            
            usedWidth = max(usedWidth, cursorX + measured.width)
            cursorX += measured.width + horizontalSpacing
            lineHeight = max(lineHeight, measured.height)
        }
        
        return CGSize(
            width: proposal.width ?? usedWidth,
            height: cursorY + lineHeight
        )
    }
    
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let maxWidth = bounds.width
        var cursorX = bounds.minX
        var cursorY = bounds.minY
        var lineHeight: CGFloat = 0
        
        for subview in subviews {
            let measured = measuredSize(for: subview, maxWidth: maxWidth)
            
            if cursorX > bounds.minX && cursorX + measured.width > bounds.maxX {
                cursorY += lineHeight + verticalSpacing
                cursorX = bounds.minX
                lineHeight = 0
            }
            
            subview.place(
                at: CGPoint(x: cursorX, y: cursorY),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: measured.width, height: measured.height)
            )
            
            cursorX += measured.width + horizontalSpacing
            lineHeight = max(lineHeight, measured.height)
        }
    }
    
    private func measuredSize(for subview: LayoutSubview, maxWidth: CGFloat) -> CGSize {
        let proposal = ProposedViewSize(
            width: maxWidth.isFinite ? maxWidth : nil,
            height: nil
        )
        let measured = subview.sizeThatFits(proposal)
        return CGSize(
            width: min(measured.width, maxWidth),
            height: measured.height
        )
    }
}
