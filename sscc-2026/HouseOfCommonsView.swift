//
//  HouseOfCommonsView.swift
//  sscc-2026
//

import SwiftUI

private let totalSeats = 650
private let majorityThreshold = 326

private struct PartyInfo: Identifiable {
    let id: String
    let name: String
    let color: Color
}

/// UK parties with standard colours. Order: Labour, Conservative, Lib Dem, Independent, SNP, Reform, Sinn Féin, DUP, Plaid Cymru, Green, Others.
private let parties: [PartyInfo] = [
    PartyInfo(id: "lab", name: "Labour", color: Color(red: 0.89, green: 0, blue: 0.23)),
    PartyInfo(id: "con", name: "Conservative", color: Color(red: 0, green: 0.53, blue: 0.86)),
    PartyInfo(id: "libdem", name: "Liberal Democrats", color: Color(red: 0.98, green: 0.65, blue: 0.10)),
    PartyInfo(id: "ind", name: "Independent", color: Color(red: 0.42, green: 0.45, blue: 0.50)),
    PartyInfo(id: "snp", name: "SNP", color: Color(red: 1, green: 1, blue: 0.36)),
    PartyInfo(id: "reform", name: "Reform UK", color: Color(red: 0, green: 0.71, blue: 0.67)),
    PartyInfo(id: "sf", name: "Sinn Féin", color: Color(red: 0, green: 0.40, blue: 0.25)),
    PartyInfo(id: "dup", name: "DUP", color: Color(red: 0.83, green: 0.42, blue: 0.30)),
    PartyInfo(id: "pc", name: "Plaid Cymru", color: Color(red: 0, green: 0.51, blue: 0.26)),
    PartyInfo(id: "green", name: "Green", color: Color(red: 0.42, green: 0.71, blue: 0.09)),
    PartyInfo(id: "others", name: "Others", color: Color(red: 0.39, green: 0.45, blue: 0.55)),
]

/// Current parliament default seat counts (Labour 404, Con 116, LD 72, Ind 13, SNP 9, Reform 8, SF 7, DUP 5, PC 4, Green 4, Others 6). Total 646; 4 vacant.
private let defaultSeatCounts: [Double] = [404, 116, 72, 13, 9, 8, 7, 5, 4, 4, 6]

/// Number of benches per side (each bench = one vertical column). Change this to add/remove benches.
private let numberOfBenchesPerSide = 14
private let seatsPerColumn = 30

/// Width of each bench in points. Change this to make benches wider or narrower.
private let benchWidth: CGFloat = 9

/// Size of each seat dot in points. Change this to make dots larger or smaller.
private let dotSize: CGFloat = 4

/// Fixed vertical spacing between dots (points). Not derived from layout.
private let spacingBetweenDots: CGFloat = 6

/// Vertical gap between the top and bottom bench sections (quadrants).
private let quadrantGap: CGFloat = 8

struct HouseOfCommonsView: View {
    @State private var seatCounts: [Double] = defaultSeatCounts
    /// Index of the party the user has selected as "in power" (government). Default Labour.
    @State private var partyInPowerIndex: Int = 0
    /// Index of the official opposition (sits at front of opposition benches). Default Conservative.
    @State private var officialOppositionIndex: Int = 1

    private var seats: [Int] {
        seatCounts.map { Int($0) }
    }

    private var totalAllocated: Int {
        seats.reduce(0, +)
    }

    private var vacantCount: Int {
        max(0, totalSeats - totalAllocated)
    }

    private var majorityPartyIndex: Int? {
        seats.firstIndex { $0 >= majorityThreshold }
    }

    /// Opposition party indices: official opposition first (front benches), then others by seat count descending.
    private var oppositionPartyIndices: [Int] {
        let opposition = (0..<parties.count).filter { $0 != partyInPowerIndex }
        let others = opposition.filter { $0 != officialOppositionIndex }.sorted { seats[$0] > seats[$1] }
        if officialOppositionIndex != partyInPowerIndex, opposition.contains(officialOppositionIndex) {
            return [officialOppositionIndex] + others
        }
        return opposition.sorted { seats[$0] > seats[$1] }
    }

    private var governmentSeatCount: Int {
        seats[partyInPowerIndex]
    }

    private var oppositionSeatCount: Int {
        totalAllocated - governmentSeatCount
    }

    private var chamberAccessibilitySummary: String {
        let govName = parties[partyInPowerIndex].name
        let oppName = parties[officialOppositionIndex].name
        return "House of Commons seating. Government \(governmentSeatCount) seats, Opposition \(oppositionSeatCount) seats. \(govName) in power, \(oppName) opposition. Use the Party in power and Official opposition pickers above to change. Use the sliders below to adjust seat counts."
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("This shows the current seat distribution in the House of Commons. Use the sliders to change each party’s seats and the “Party in power” picker to see who would form the government.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel("This shows the current seat distribution in the House of Commons. Use the sliders to change each party's seats and the Party in power picker to see who would form the government.")

            partyInPowerPicker
            officialOppositionPicker
            summaryBar
            commonsChamberView
            slidersSection
        }
    }

    private var partyInPowerPicker: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Party in power")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Picker("Party in power", selection: $partyInPowerIndex) {
                ForEach(Array(parties.enumerated()), id: \.offset) { index, party in
                    HStack(spacing: 6) {
                        Circle()
                            .fill(party.color)
                            .frame(width: 8, height: 8)
                            .accessibilityHidden(true)
                        Text(party.name)
                    }
                    .tag(index)
                }
            }
            .pickerStyle(.menu)
            .accessibilityHint("Swipe to change which party forms the government.")
        }
    }

    private var officialOppositionPicker: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Official opposition")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Picker("Official opposition", selection: $officialOppositionIndex) {
                ForEach(Array(parties.enumerated()), id: \.offset) { index, party in
                    if index != partyInPowerIndex {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(party.color)
                                .frame(width: 8, height: 8)
                                .accessibilityHidden(true)
                            Text(party.name)
                        }
                        .tag(index)
                    }
                }
            }
            .pickerStyle(.menu)
            .onChange(of: partyInPowerIndex) { _, newGovernment in
                if officialOppositionIndex == newGovernment {
                    officialOppositionIndex = (0..<parties.count).first { $0 != newGovernment } ?? 0
                }
            }
            .accessibilityHint("Swipe to change the official opposition party.")
        }
    }

    private var summaryBar: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text("\(totalAllocated) / \(totalSeats) seats")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.primary)
                    .accessibilityLabel("\(totalAllocated) of \(totalSeats) seats allocated")
                Text("Majority: \(majorityThreshold)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Majority threshold \(majorityThreshold)")
            }
            if let idx = majorityPartyIndex {
                Text("\(parties[idx].name) has majority")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(parties[idx].color)
                    .accessibilityLabel("\(parties[idx].name) has majority")
            } else if totalAllocated > 0 {
                Text("No majority")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 8)
    }

    /// Chamber: 4 quadrants (Opposition top/bottom, Government top/bottom). Bench columns and dots drawn per quadrant.
    private var commonsChamberView: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let marginH = w * 0.03
            let marginV = h * 0.06
            let aisleWidth = w * 0.05
            let benchAreaWidth = (w - marginH * 2 - aisleWidth) / 2
            let benchAreaHeight = h - marginV * 2
            let topQuadrantHeight = (benchAreaHeight - quadrantGap) / 2
            let bottomQuadrantTopY = marginV + topQuadrantHeight + quadrantGap
            let gap: CGFloat = 2
            let totalBenchesWidth = benchWidth * CGFloat(numberOfBenchesPerSide) + gap * CGFloat(numberOfBenchesPerSide - 1)
            let benchAreaStartX = marginH + max(0, (benchAreaWidth - totalBenchesWidth) / 2)
            let govLeft = w - marginH - benchAreaWidth + max(0, (benchAreaWidth - totalBenchesWidth) / 2)
            let stepY = spacingBetweenDots
            let seatsPerQuadrantTop = seatsPerColumn / 2
            let seatsPerQuadrantBottom = seatsPerColumn - seatsPerQuadrantTop
            let oppositionTopCount = oppositionSeatCount / 2
            let oppositionBottomCount = oppositionSeatCount - oppositionTopCount
            let governmentTopCount = governmentSeatCount / 2
            let governmentBottomCount = governmentSeatCount - governmentTopCount
            let oppositionColors = oppositionSeatColors()
            // Inset so first row of dots sits on the bench (not half off the top edge)
            let dotTopInset = dotSize / 0.8

            ZStack {
                // Quadrant 1: Opposition top-left
                oppositionBenchColumns(left: benchAreaStartX, top: marginV, benchWidth: benchWidth, benchHeight: topQuadrantHeight, gap: gap)
                // Quadrant 2: Opposition bottom-left
                oppositionBenchColumns(left: benchAreaStartX, top: bottomQuadrantTopY, benchWidth: benchWidth, benchHeight: topQuadrantHeight, gap: gap)
                // Quadrant 3: Government top-right
                governmentBenchColumns(left: govLeft, top: marginV, benchWidth: benchWidth, benchHeight: topQuadrantHeight, gap: gap)
                // Quadrant 4: Government bottom-right
                governmentBenchColumns(left: govLeft, top: bottomQuadrantTopY, benchWidth: benchWidth, benchHeight: topQuadrantHeight, gap: gap)

                // Dots per quadrant (topY + dotTopInset so first row starts on the bench)
                quadrantDots(left: benchAreaStartX, topY: marginV + dotTopInset, benchWidth: benchWidth, gap: gap, dotSize: dotSize, stepY: stepY, colors: Array(oppositionColors.prefix(oppositionTopCount)), rowsPerColumn: seatsPerQuadrantTop)
                quadrantDots(left: benchAreaStartX, topY: bottomQuadrantTopY + dotTopInset, benchWidth: benchWidth, gap: gap, dotSize: dotSize, stepY: stepY, colors: Array(oppositionColors.dropFirst(oppositionTopCount).prefix(oppositionBottomCount)), rowsPerColumn: seatsPerQuadrantBottom)
                quadrantDots(left: govLeft, topY: marginV + dotTopInset, benchWidth: benchWidth, gap: gap, dotSize: dotSize, stepY: stepY, color: parties[partyInPowerIndex].color, count: governmentTopCount, rowsPerColumn: seatsPerQuadrantTop)
                quadrantDots(left: govLeft, topY: bottomQuadrantTopY + dotTopInset, benchWidth: benchWidth, gap: gap, dotSize: dotSize, stepY: stepY, color: parties[partyInPowerIndex].color, count: governmentBottomCount, rowsPerColumn: seatsPerQuadrantBottom)

                // Labels
                Text("Speaker")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.tertiary)
                    .position(x: w / 2, y: marginV * 0.5)
                Text("Opposition")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.tertiary)
                    .position(x: marginH + benchAreaWidth / 2, y: h - marginV * 0.5)
                Text("Government")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.tertiary)
                    .position(x: w - marginH - benchAreaWidth / 2, y: h - marginV * 0.5)
            }
            .frame(width: w, height: h)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(chamberAccessibilitySummary)
            .accessibilityAddTraits(.isImage)
        }
        .aspectRatio(1.55, contentMode: .fit)
        .frame(maxWidth: .infinity)
    }

    /// Literal bench = vertical column with lighter fill.
    private func oppositionBenchColumns(left: CGFloat, top: CGFloat, benchWidth: CGFloat, benchHeight: CGFloat, gap: CGFloat) -> some View {
        let stepX = benchWidth + gap
        return ZStack(alignment: .topLeading) {
            ForEach(0..<numberOfBenchesPerSide, id: \.self) { col in
                RoundedRectangle(cornerRadius: 3)
                    .fill(Color.primary.opacity(0.07))
                    .frame(width: benchWidth, height: benchHeight)
                    .position(x: left + benchWidth / 2 + stepX * CGFloat(col), y: top + benchHeight / 2)
            }
        }
    }

    private func governmentBenchColumns(left: CGFloat, top: CGFloat, benchWidth: CGFloat, benchHeight: CGFloat, gap: CGFloat) -> some View {
        let stepX = benchWidth + gap
        return ZStack(alignment: .topLeading) {
            ForEach(0..<numberOfBenchesPerSide, id: \.self) { col in
                RoundedRectangle(cornerRadius: 3)
                    .fill(Color.primary.opacity(0.07))
                    .frame(width: benchWidth, height: benchHeight)
                    .position(x: left + benchWidth / 2 + stepX * CGFloat(col), y: top + benchHeight / 2)
            }
        }
    }

    /// Dots in one quadrant: multiple colours (opposition). Fills from front (aisle side = rightmost column).
    private func quadrantDots(left: CGFloat, topY: CGFloat, benchWidth: CGFloat, gap: CGFloat, dotSize: CGFloat, stepY: CGFloat, colors: [Color], rowsPerColumn: Int) -> some View {
        let stepX = benchWidth + gap
        let centerXInBench = benchWidth / 2
        return ZStack {
            ForEach(Array(colors.enumerated()), id: \.offset) { index, color in
                let logicalColumn = index / rowsPerColumn
                let columnIndex = numberOfBenchesPerSide - 1 - logicalColumn // fill from front (aisle)
                let rowInColumn = index % rowsPerColumn
                let x = left + stepX * CGFloat(columnIndex) + centerXInBench
                let y = topY + stepY * CGFloat(rowInColumn)
                Circle()
                    .fill(color)
                    .frame(width: dotSize, height: dotSize)
                    .position(x: x, y: y)
            }
        }
    }

    /// Dots in one quadrant: single colour (government).
    private func quadrantDots(left: CGFloat, topY: CGFloat, benchWidth: CGFloat, gap: CGFloat, dotSize: CGFloat, stepY: CGFloat, color: Color, count: Int, rowsPerColumn: Int) -> some View {
        let stepX = benchWidth + gap
        let centerXInBench = benchWidth / 2
        return ZStack {
            ForEach(0..<count, id: \.self) { index in
                let columnIndex = index / rowsPerColumn
                let rowInColumn = index % rowsPerColumn
                let x = left + stepX * CGFloat(columnIndex) + centerXInBench
                let y = topY + stepY * CGFloat(rowInColumn)
                Circle()
                    .fill(color)
                    .frame(width: dotSize, height: dotSize)
                    .position(x: x, y: y)
            }
        }
    }

    /// Ordered list of colors for each opposition seat (by party, largest first). No vacant seats shown.
    private func oppositionSeatColors() -> [Color] {
        var colors: [Color] = []
        for index in oppositionPartyIndices {
            let count = seats[index]
            colors.append(contentsOf: (0..<count).map { _ in parties[index].color })
        }
        return colors
    }

    private var slidersSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(parties.enumerated()), id: \.element.id) { index, party in
                partySlider(party: party, index: index)
            }
        }
    }

    private func partySlider(party: PartyInfo, index: Int) -> some View {
        let binding = Binding(
            get: { seatCounts[index] },
            set: { newValue in
                var updated = seatCounts
                updated[index] = newValue
                seatCounts = updated
            }
        )
        let maxVal = totalSeats - (totalAllocated - seats[index])
        return HStack(spacing: 12) {
            HStack(spacing: 4) {
                if index == partyInPowerIndex {
                    Image(systemName: "building.columns.fill")
                        .font(.caption2)
                        .foregroundStyle(party.color)
                        .accessibilityHidden(true)
                }
                Text(party.name)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.primary)
            }
            .frame(width: 110, alignment: .leading)
            Slider(value: binding, in: 0...Double(max(0, maxVal)), step: 1)
                .tint(party.color)
                .accessibilityLabel("\(party.name) seats")
                .accessibilityValue("\(seats[index])")
                .accessibilityHint("Adjust slider to change seat count.")
            Text("\(seats[index])")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 28, alignment: .trailing)
                .accessibilityHidden(true)
        }
    }
}

#Preview("House of Commons") {
    HouseOfCommonsView()
        .padding()
}
