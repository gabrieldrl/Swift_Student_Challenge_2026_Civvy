       //
//  LearnView.swift
//  sscc-2026
//

import SwiftUI
import SwiftData

// MARK: - Model (decoded from JSON)

private struct LessonSectionDTO: Codable {
    let type: String
    let title: String
    let content: String?
    let componentId: String?
}

private struct LessonDTO: Codable {
    let id: String
    let title: String
    let description: String
    let minRead: Int
    let heroImageName: String
    let isInteractive: Bool?
    let isRecommended: Bool?
    let sections: [LessonSectionDTO]
}

enum LessonSectionContent {
    case text(String)
    case callout(String)
    case interactive(componentId: String)
}

struct LessonSection: Identifiable {
    let id: String
    let title: String
    let content: LessonSectionContent
}

struct Lesson: Identifiable, Hashable {
    let id: String
    let title: String
    let description: String
    let minRead: Int
    let heroImageName: String
    let isInteractive: Bool
    let isRecommended: Bool
    let sections: [LessonSection]

    func hash(into hasher: inout Hasher) { hasher.combine(id) }
    static func == (l: Lesson, r: Lesson) -> Bool { l.id == r.id }

    static let all: [Lesson] = {
        guard let url = Bundle.main.url(forResource: "lessons", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let dtos = try? JSONDecoder().decode([LessonDTO].self, from: data) else {
            return []
        }
        return dtos.map { dto in
            Lesson(
                id: dto.id,
                title: dto.title,
                description: dto.description,
                minRead: dto.minRead,
                heroImageName: dto.heroImageName,
                isInteractive: dto.isInteractive ?? false,
                isRecommended: dto.isRecommended ?? false,
                sections: dto.sections.enumerated().map { index, sec in
                    let content: LessonSectionContent
                    switch sec.type {
                    case "callout":
                        content = .callout(sec.content ?? "")
                    case "interactive":
                        content = .interactive(componentId: sec.componentId ?? "")
                    default:
                        content = .text(sec.content ?? "")
                    }
                    return LessonSection(id: "\(dto.id)-\(index)", title: sec.title, content: content)
                }
            )
        }
    }()
}

// MARK: - Learn (list) view

struct LearnView: View {
    @EnvironmentObject private var userDataStore: UserDataStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Short lessons on UK democracy, elections, and how to have your say.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)
                    .accessibilityLabel("Short lessons on UK democracy, elections, and how to have your say.")

                LazyVStack(spacing: 16) {
                    ForEach(Lesson.all) { lesson in
                        NavigationLink(value: lesson) {
                            LessonCardView(lesson: lesson, isRead: userDataStore.isLessonRead(id: lesson.id))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal)
            .padding(.top, 8)
            .padding(.bottom, 20)
        }
        .navigationDestination(for: Lesson.self) { lesson in
            LessonDetailView(lesson: lesson)
        }
    }
}

// MARK: - Card (neutral glass only, no coloured bar or gradient; 2-column with image on right)

private struct LessonCardView: View {
    let lesson: Lesson
    let isRead: Bool

    var body: some View {
        ZStack(alignment: .topTrailing) {
            HStack(alignment: .center, spacing: 0) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(lesson.title)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.leading)

                    Text(lesson.description)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)

                    HStack(spacing: 8) {
                        minReadPill
                        if lesson.isInteractive {
                            interactivePill
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 16)
                .padding(.trailing, 12)
                .padding(.vertical, 16)

                Image(lesson.heroImageName)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 88, height: 88)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .padding(.trailing, 12)
                    .accessibilityHidden(true)

                Image(systemName: "chevron.right")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
                    .accessibilityHidden(true)
            }
            .cardGlassBackground()

            if lesson.isRecommended {
                recommendedPill
                    .padding(.top, 12)
                    .padding(.trailing, 12)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(lessonCardAccessibilityLabel)
        .accessibilityHint("Double tap to open lesson.")
        .accessibilityAddTraits(.isButton)
    }

    private var lessonCardAccessibilityLabel: String {
        var parts: [String] = [lesson.title, lesson.description]
        parts.append(pillText)
        if lesson.isInteractive { parts.append("Interactive") }
        if lesson.isRecommended { parts.append("Recommended") }
        return parts.joined(separator: ". ")
    }

    private var pillText: String {
        isRead ? "Read" : "\(lesson.minRead) min read"
    }

    @ViewBuilder
    private var recommendedPill: some View {
        if #available(iOS 26, *) {
            Text("Recommended")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background {
                    Capsule()
                        .fill(.clear)
                        .glassEffect(.regular.tint(.blue), in: .capsule)
                }
        } else {
            Text("Recommended")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color.blue, in: Capsule())
        }
    }

    @ViewBuilder
    private var minReadPill: some View {
        pillLabel(pillText)
    }

    @ViewBuilder
    private var interactivePill: some View {
        pillLabel("Interactive")
    }

    @ViewBuilder
    private func pillLabel(_ text: String) -> some View {
        if #available(iOS 26, *) {
            Text(text)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background {
                    Capsule()
                        .fill(.clear)
                        .glassEffect(.regular, in: .capsule)
                }
        } else {
            Text(text)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(.ultraThinMaterial, in: Capsule())
        }
    }
}

private extension View {
    @ViewBuilder
    func cardGlassBackground() -> some View {
        if #available(iOS 26, *) {
            self
                .background {
                    RoundedRectangle(cornerRadius: 14)
                        .fill(.clear)
                        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 14))
                }
        } else {
            self
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
        }
    }
}

// MARK: - Detail view

struct LessonDetailView: View {
    @EnvironmentObject private var userDataStore: UserDataStore
    let lesson: Lesson

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Image(lesson.heroImageName)
                    .resizable()
                    .scaledToFill()
                    .frame(height: 200)
                    .frame(maxWidth: .infinity)
                    .clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .accessibilityLabel("Lesson illustration")
                    .accessibilityHidden(true)

                Text(lesson.title)
                    .font(.largeTitle.weight(.bold))
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)

                ForEach(lesson.sections) { section in
                    switch section.content {
                    case .text(let text):
                        LessonSectionCard(title: section.title, content: text)
                    case .callout(let text):
                        LessonCalloutView(content: text)
                    case .interactive(let componentId):
                        VStack(alignment: .leading, spacing: 10) {
                            Text(section.title)
                                .font(.headline.weight(.semibold))
                                .foregroundStyle(.primary)
                            InteractiveComponentView(componentId: componentId)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                        .sectionCardBackground()
                        .accessibilityElement(children: .contain)
                        .accessibilityLabel(section.title)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 20)
        }
        .navigationTitle(lesson.title)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            userDataStore.markLessonAsRead(id: lesson.id)
        }
    }
}

private struct LessonSectionCard: View {
    let title: String
    let content: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.headline.weight(.semibold))
                .foregroundStyle(.primary)
            Text(content)
                .font(.body)
                .foregroundStyle(.primary)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .sectionCardBackground()
        .padding(.bottom, 8)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title). \(content)")
        .accessibilityAddTraits(.isStaticText)
    }
}

private struct LessonCalloutView: View {
    let content: String

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Image(systemName: "quote.opening")
                    .font(.title2.weight(.medium))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
                Spacer()
            }

            Text(content)
                .font(.title3.weight(.medium))
                .italic()
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .padding(.horizontal, 8)

            HStack {
                Spacer()
                Image(systemName: "quote.closing")
                    .font(.title2.weight(.medium))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
        }
        .padding(20)
        .sectionCardBackground()
        .padding(.bottom, 8)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Quote. \(content)")
        .accessibilityAddTraits(.isStaticText)
    }
}

private extension View {
    @ViewBuilder
    func sectionCardBackground() -> some View {
        if #available(iOS 26, *) {
            self
                .background {
                    RoundedRectangle(cornerRadius: 14)
                        .fill(.clear)
                        .glassEffect(.regular, in: .rect(cornerRadius: 14))
                }
        } else {
            self
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
        }
    }
}

#Preview("Learn about democracy") {
    let container = try! ModelContainer(for: UserProfile.self, ElectionChoice.self)
    let userDataStore = UserDataStore(modelContext: container.mainContext)
    return NavigationStack {
        LearnView()
            .navigationTitle("Learn about democracy")
            .environmentObject(userDataStore)
    }
}

#Preview("Lesson detail") {
    let container = try! ModelContainer(for: UserProfile.self, ElectionChoice.self)
    let userDataStore = UserDataStore(modelContext: container.mainContext)
    return NavigationStack {
        if let first = Lesson.all.first {
            LessonDetailView(lesson: first)
                .environmentObject(userDataStore)
        }
    }
}
