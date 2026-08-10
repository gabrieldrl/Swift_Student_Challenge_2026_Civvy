//
//  FPTPvsPRFlourishView.swift
//  sscc-2026
//

import SwiftUI

private let totalSeats = 650
private let majorityThreshold = 326

private struct FlourishParty: Identifiable {
    let id: String
    let name: String
    let color: Color
}

private let flourishParties: [FlourishParty] = [
    FlourishParty(id: "lab", name: "Labour", color: Color(red: 0.89, green: 0, blue: 0.23)),
    FlourishParty(id: "con", name: "Conservative", color: Color(red: 0, green: 0.53, blue: 0.86)),
    FlourishParty(id: "libdem", name: "Liberal Democrats", color: Color(red: 0.98, green: 0.65, blue: 0.10)),
    FlourishParty(id: "ind", name: "Independent", color: Color(red: 0.42, green: 0.45, blue: 0.50)),
    FlourishParty(id: "snp", name: "SNP", color: Color(red: 1, green: 1, blue: 0.36)),
    FlourishParty(id: "reform", name: "Reform UK", color: Color(red: 0, green: 0.71, blue: 0.67)),
    FlourishParty(id: "sf", name: "Sinn Féin", color: Color(red: 0, green: 0.40, blue: 0.25)),
    FlourishParty(id: "dup", name: "DUP", color: Color(red: 0.83, green: 0.42, blue: 0.30)),
    FlourishParty(id: "pc", name: "Plaid Cymru", color: Color(red: 0, green: 0.51, blue: 0.26)),
    FlourishParty(id: "green", name: "Green", color: Color(red: 0.42, green: 0.71, blue: 0.09)),
    FlourishParty(id: "others", name: "Others", color: Color(red: 0.39, green: 0.45, blue: 0.55)),
]

/// FPTP: current parliament (Labour 404, Con 116, LD 72, etc.). 646 filled; 4 vacant.
private let fptpSeats: [Int] = [404, 116, 72, 13, 9, 8, 7, 5, 4, 4, 6]

/// PR scenario: L 228, Con 139, LD 73, Green 71, SNP 16, Reform 100, NI 18 (SF 9 + DUP 9), PC 4. 649 filled; 1 vacant.
private let prSeats: [Int] = [228, 139, 73, 0, 16, 100, 9, 9, 4, 71, 0]

/// Left-to-right display order (political spectrum): Labour → Lib Dem → Green → SNP → PC → SF → Others → Ind → DUP → Reform → Conservative
private let displayOrder: [Int] = [0, 2, 9, 4, 8, 6, 10, 3, 7, 5, 1]

// MARK: - Precomputed flourish layout

/// 16 rows, proportional to arc-length, summing to exactly 650.
private let flourishRowCounts: [Int] = [17, 20, 23, 26, 30, 33, 36, 39, 42, 45, 49, 52, 55, 58, 61, 64]

private struct FlourishDot {
    let row: Int
    let rowCount: Int
    let indexInRow: Int
    let angle: CGFloat   // π = far left, 0 = far right
    let fraction: CGFloat // 0 = far left, 1 = far right
}

/// All 650 dot metadata, built once.
private let flourishDots: [FlourishDot] = {
    var dots: [FlourishDot] = []
    for (row, count) in flourishRowCounts.enumerated() {
        for j in 0..<count {
            let frac: CGFloat = count <= 1 ? 0.5 : CGFloat(j) / CGFloat(count - 1)
            let angle: CGFloat = .pi * (1.0 - frac)
            dots.append(FlourishDot(row: row, rowCount: count, indexInRow: j, angle: angle, fraction: frac))
        }
    }
    return dots
}()

/// Indices sorted by fraction ascending (left→right) then row ascending. This produces clean sector wedges.
private let sectorSortedIndices: [Int] = {
    (0..<flourishDots.count).sorted {
        let a = flourishDots[$0], b = flourishDots[$1]
        if a.fraction != b.fraction { return a.fraction < b.fraction }
        return a.row < b.row
    }
}()

/// Fraction (0…1) of the majority-boundary position.
private let majorityFraction: CGFloat = {
    let idx = sectorSortedIndices[majorityThreshold - 1]
    return flourishDots[idx].fraction
}()

// MARK: - View

struct FPTPvsPRFlourishView: View {
    @State private var isPR: Bool = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var seatCounts: [Int] { isPR ? prSeats : fptpSeats }
    private var totalAllocated: Int { seatCounts.reduce(0, +) }
    private var vacantCount: Int { max(0, totalSeats - totalAllocated) }

    /// VoiceOver summary of the current seat distribution for the diagram.
    private var diagramAccessibilitySummary: String {
        let systemName = isPR ? "Proportional Representation" : "First Past the Post"
        var parts: [String] = [
            "Seat distribution diagram. Currently showing \(systemName).",
            "\(totalAllocated) of \(totalSeats) seats allocated.",
            "Majority line at 326 seats."
        ]
        let partyList = displayOrder.compactMap { partyIdx -> String? in
            guard partyIdx < seatCounts.count else { return nil }
            let count = seatCounts[partyIdx]
            guard count > 0 else { return nil }
            return "\(flourishParties[partyIdx].name): \(count)"
        }
        if !partyList.isEmpty {
            parts.append("Seats by party: \(partyList.joined(separator: ", ")).")
        }
        parts.append("Use the Voting system control above to switch between First Past the Post and Proportional Representation.")
        return parts.joined(separator: " ")
    }

    /// Ordered colour list matching sectorSortedIndices — parties fill left-to-right as sectors.
    private var colorSequence: [Color] {
        var seq: [Color] = []
        for partyIdx in displayOrder {
            let count = partyIdx < seatCounts.count ? seatCounts[partyIdx] : 0
            seq.append(contentsOf: repeatElement(flourishParties[partyIdx].color, count: count))
        }
        let remaining = totalSeats - seq.count
        if remaining > 0 {
            seq.append(contentsOf: repeatElement(Color.primary.opacity(0.15), count: remaining))
        }
        return seq
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            toggleSection
            flourishDiagram
            diagramCaption
            legendSection
        }
    }

    /// Static caption under the diagram (same for FPTP and PR): same votes, different representation.
    private var diagramCaption: some View {
        Text(staticDiagramCaption)
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityLabel(staticDiagramCaption)
            .accessibilityAddTraits(.isStaticText)
    }

    private let staticDiagramCaption = "The same votes, but different representation. The diagram above uses the same vote shares from the 2024 general election and shows how many seats each party would have under the current system (First Past the Post) versus under Proportional Representation. Same electorate, same votes—different outcome in the Commons."

    // MARK: Toggle

    private var toggleSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Voting system")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Picker("Voting system", selection: $isPR) {
                Text("First Past the Post").tag(false)
                Text("Proportional Rep.").tag(true)
            }
            .pickerStyle(.segmented)
            .accessibilityHint("Switch between First Past the Post and Proportional Representation to compare seat distribution.")
        }
    }

    // MARK: Flourish diagram

    private var flourishDiagram: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let centerX = w / 2
            let centerY = h - 4 // small bottom padding
            let maxR = min(w / 2, centerY)
            let innerFrac: CGFloat = 0.25
            let outerFrac: CGFloat = 0.95
            let numRows = CGFloat(flourishRowCounts.count)
            let radialStep = (outerFrac - innerFrac) * maxR / (numRows - 1)
            let dotDiameter = radialStep * 0.80
            let colors = colorSequence
            let majAngle: CGFloat = .pi * (1.0 - majorityFraction)

            ZStack {
                // Majority dashed line from center to beyond outer radius
                Path { p in
                    p.move(to: CGPoint(x: centerX, y: centerY))
                    let rOuter = outerFrac * maxR * 1.06
                    p.addLine(to: CGPoint(
                        x: centerX + rOuter * cos(majAngle),
                        y: centerY - rOuter * sin(majAngle)
                    ))
                }
                .stroke(style: StrokeStyle(lineWidth: 1.5, dash: [5, 3]))
                .foregroundStyle(.pink.opacity(0.55))
                .accessibilityHidden(true)

                Text("Majority")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.pink.opacity(0.7))
                    .position(
                        x: centerX + (outerFrac * maxR * 1.10) * cos(majAngle),
                        y: centerY - (outerFrac * maxR * 1.10) * sin(majAngle)
                    )
                    .accessibilityHidden(true)

                // 650 seat dots
                ForEach(0..<totalSeats, id: \.self) { i in
                    let dotIdx = sectorSortedIndices[i]
                    let dot = flourishDots[dotIdx]
                    let radius = (innerFrac + CGFloat(dot.row) * (outerFrac - innerFrac) / (numRows - 1)) * maxR
                    let x = centerX + radius * cos(dot.angle)
                    let y = centerY - radius * sin(dot.angle)
                    let color = i < colors.count ? colors[i] : Color.gray

                    Circle()
                        .fill(color)
                        .animation(
                            reduceMotion ? nil : .easeInOut(duration: 0.18).delay(Double(i) * 0.0025),
                            value: isPR
                        )
                        .frame(width: dotDiameter, height: dotDiameter)
                        .position(x: x, y: y)
                        .accessibilityHidden(true)
                }
            }
            .frame(width: w, height: h)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(diagramAccessibilitySummary)
            .accessibilityAddTraits(.isImage)
        }
        .aspectRatio(1.85, contentMode: .fit)
        .frame(maxWidth: .infinity)
    }

    // MARK: Legend

    private var legendSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("\(totalAllocated) / \(totalSeats) seats")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.primary)
                .contentTransition(.numericText())
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.4), value: isPR)
                .accessibilityLabel("\(totalAllocated) of \(totalSeats) seats allocated")
            FlowLayout(spacing: 6) {
                ForEach(Array(displayOrder.enumerated()), id: \.offset) { _, partyIdx in
                    let party = flourishParties[partyIdx]
                    let count = partyIdx < seatCounts.count ? seatCounts[partyIdx] : 0
                    if count > 0 {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(party.color)
                                .frame(width: 8, height: 8)
                                .accessibilityHidden(true)
                            Text("\(party.name): \(count)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .contentTransition(.numericText())
                                .animation(reduceMotion ? nil : .easeInOut(duration: 0.4), value: isPR)
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel("\(party.name): \(count) seats")
                    }
                }
            }
            insightText
        }
        .padding(.vertical, 4)
    }

    /// Text that changes when the user switches between FPTP and PR.
    private var insightText: some View {
        Text(isPR ? prInsight : fptpInsight)
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .contentTransition(.opacity)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.35), value: isPR)
            .accessibilityLabel(isPR ? prInsight : fptpInsight)
            .accessibilityAddTraits(.isStaticText)
    }

    private let fptpInsight = """
    Under First Past the Post, the candidate with the most votes in each constituency wins the seat — even without a majority. \
    This tends to produce strong single-party governments (Labour holds 404 of 650 seats here) but can leave smaller parties \
    with far fewer seats than their national vote share would suggest. For example, Reform UK received millions of votes \
    nationwide yet won only 8 seats.
    """

    private let prInsight = """
    Under Proportional Representation, seats are allocated in proportion to each party's share of the national vote. \
    No single party reaches the 326-seat majority here — Labour drops from 404 to 228 seats, while parties like Reform (100), \
    Green (71) and the Liberal Democrats (73) gain significantly. This system is seen as fairer to smaller parties, \
    but almost always requires coalition governments to pass legislation.
    """
}

// MARK: - Flow Layout

private struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(subviews: subviews, maxWidth: proposal.width ?? .infinity).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let result = arrange(subviews: subviews, maxWidth: bounds.width)
        for (index, frame) in result.frames.enumerated() where index < subviews.count {
            subviews[index].place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                proposal: .unspecified
            )
        }
    }

    private func arrange(subviews: Subviews, maxWidth: CGFloat) -> (size: CGSize, frames: [CGRect]) {
        var frames: [CGRect] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x + size.width > maxWidth, x > 0 {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            rowHeight = max(rowHeight, size.height)
            x += size.width + spacing
        }
        return (CGSize(width: maxWidth, height: y + rowHeight), frames)
    }
}

#Preview("FPTP vs PR Flourish") {
    ScrollView {
        FPTPvsPRFlourishView()
            .padding()
    }
}
