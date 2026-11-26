import SwiftUI

/// The Psychology lens as a reading of research (IOS-15.3): the opening, sections whose `[n]`
/// markers open their source, the day ahead, a question, what would have made it surer, and the
/// list of sources. Built from the design system until the design arrives (blocker in PROGRESS.md).
struct ResearchReadingView: View {
    var reading: ResearchReading
    var onSource: (ResearchSource) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            paragraph(reading.opening)
            ForEach(Array(reading.sections.enumerated()), id: \.offset) { _, section in
                VStack(alignment: .leading, spacing: 6) {
                    Text(section.heading)
                        .textStyle(.bodyStrong)
                        .accessibilityAddTraits(.isHeader)
                    CitedText(text: section.text, reading: reading, onSource: onSource)
                }
            }
            paragraph(reading.day)
            Text(reading.question)
                .textStyle(.bodyStrong)
                .fixedSize(horizontal: false, vertical: true)
            if let unknown = reading.unknown {
                Text(unknown)
                    .textStyle(.secondary, color: DS.Palette.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !reading.sources.isEmpty {
                SourcesList(sources: reading.sources, onSource: onSource)
                    .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func paragraph(_ text: String) -> some View {
        Text(text)
            .textStyle(.bodyLong)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// A section's text with every source number as a link. The links use a private scheme that the
/// view answers itself, so a tap never leaves the app. For VoiceOver the paragraph reads its
/// markers as "Source 1" and offers each source as an action.
private struct CitedText: View {
    static let scheme = "mooncatch-source"

    var text: String
    var reading: ResearchReading
    var onSource: (ResearchSource) -> Void

    var body: some View {
        Text(attributed)
            .textStyle(.bodyLong)
            .tint(DS.Palette.accent)
            .fixedSize(horizontal: false, vertical: true)
            .environment(\.openURL, OpenURLAction { url in
                guard url.scheme == Self.scheme, let number = Int(url.host() ?? ""), let source = reading.source(number) else {
                    return .discarded
                }
                onSource(source)
                return .handled
            })
            .accessibilityLabel(ResearchReading.spokenText(of: text))
            .accessibilityActions {
                ForEach(reading.citedSources(in: text)) { source in
                    Button("Source \(source.n)") { onSource(source) }
                }
            }
    }

    private var attributed: AttributedString {
        var result = AttributedString()
        for segment in ResearchReading.citationSegments(in: text) {
            switch segment {
            case .text(let part):
                result += AttributedString(part)
            case .citation(let numbers):
                var marker = AttributedString("[")
                for (index, number) in numbers.enumerated() {
                    if index > 0 { marker += AttributedString(", ") }
                    var run = AttributedString(String(number))
                    // A number the reading has no source for stays plain: there is nothing to open.
                    if reading.source(number) != nil {
                        run.link = URL(string: "\(Self.scheme)://\(number)")
                    }
                    marker += run
                }
                marker += AttributedString("]")
                marker.foregroundColor = DS.Palette.accent
                result += marker
            }
        }
        return result
    }
}

/// Every source of the reading, in the order of their numbers.
private struct SourcesList: View {
    var sources: [ResearchSource]
    var onSource: (ResearchSource) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Rectangle()
                .fill(DS.Palette.line.opacity(0.2))
                .frame(height: 1)
                .accessibilityHidden(true)
            Text("Sources")
                .textStyle(.bodyStrong)
                .accessibilityAddTraits(.isHeader)
            ForEach(sources.sorted { $0.n < $1.n }) { source in
                Button { onSource(source) } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(String(source.n))
                            .textStyle(.secondary, color: DS.Palette.accent)
                            .frame(minWidth: 16, alignment: .leading)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(source.title)
                                .textStyle(.secondary, color: DS.Palette.textPrimary)
                                .multilineTextAlignment(.leading)
                            if !source.publication.isEmpty {
                                Text(source.publication).textStyle(.label, color: DS.Palette.textTertiary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Source \(source.n): \(source.title)")
            }
        }
    }
}

/// A source opened from its number: the paper, where and when it was published, what it found,
/// and its link in Safari View Controller.
struct ResearchSourceSheet: View {
    var source: ResearchSource
    @State private var isReading = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Overline(text: String(localized: "Source \(source.n)"))
                Text(source.title)
                    .textStyle(.heading)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                if !source.publication.isEmpty {
                    Text(source.publication).textStyle(.secondary, color: DS.Palette.textTertiary)
                }
                Text(source.finding)
                    .textStyle(.bodyLong)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 4)
                if source.url != nil, let link = source.displayURL {
                    Button { isReading = true } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(link)
                                .textStyle(.link, color: DS.Palette.accent)
                                .multilineTextAlignment(.leading)
                            Image(systemName: "arrow.up.right")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(DS.Palette.accent)
                                .accessibilityHidden(true)
                        }
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    // A DOI read out character by character means nothing: VoiceOver names the paper.
                    .accessibilityLabel(source.title)
                    .accessibilityAddTraits(.isLink)
                    .accessibilityIdentifier("sourceLink")
                }
            }
            .padding(DS.Space.screen)
            .padding(.top, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(DS.Palette.background.ignoresSafeArea())
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .sheet(isPresented: $isReading) {
            if let url = source.url {
                SafariView(url: url).ignoresSafeArea()
            }
        }
    }
}

#Preview {
    ScrollView {
        ResearchReadingView(reading: MockData.houseResearch) { _ in }
            .padding(DS.Space.cardPaddingLarge)
            .glassCard(radius: DS.Radius.cardLarge)
            .padding(DS.Space.screen)
    }
    .background(DS.Palette.background)
}
