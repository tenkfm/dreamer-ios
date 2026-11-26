import Foundation

/// The `[1]` and `[1, 2]` markers of a research section, split out so the reading can make each
/// number a tappable source and VoiceOver can say "Source 1" instead of "left bracket one".
enum CitationSegment: Equatable, Sendable {
    case text(String)
    /// The source numbers of one marker, in the order written.
    case citation([Int])
}

extension ResearchReading {
    // Computed: a Regex is not Sendable, so a stored static fails strict concurrency.
    private static var marker: Regex<(Substring, Substring)> { /\[(\d+(?:\s*,\s*\d+)*)\]/ }

    /// The text with its markers as separate segments. Brackets holding anything but numbers
    /// ("[sic]") stay text.
    static func citationSegments(in text: String) -> [CitationSegment] {
        var segments: [CitationSegment] = []
        var rest = text[...]
        while let match = rest.firstMatch(of: marker) {
            if match.range.lowerBound > rest.startIndex {
                segments.append(.text(String(rest[rest.startIndex..<match.range.lowerBound])))
            }
            let numbers = match.output.1.split(separator: ",").compactMap {
                Int($0.trimmingCharacters(in: .whitespaces))
            }
            segments.append(.citation(numbers))
            rest = rest[match.range.upperBound...]
        }
        if !rest.isEmpty { segments.append(.text(String(rest))) }
        return segments
    }

    /// What VoiceOver reads for a section: each marker as "Source 1", "Source 1, Source 2".
    static func spokenText(of text: String) -> String {
        citationSegments(in: text).map { segment in
            switch segment {
            case .text(let text): text
            case .citation(let numbers): " " + numbers.map { String(localized: "Source \($0)") }.joined(separator: ", ")
            }
        }
        .joined()
    }

    /// The sources a section cites that the reading has, each once, in the order cited.
    func citedSources(in text: String) -> [ResearchSource] {
        var seen = Set<Int>()
        return Self.citationSegments(in: text).flatMap { segment -> [ResearchSource] in
            guard case .citation(let numbers) = segment else { return [] }
            return numbers.compactMap { number in
                guard seen.insert(number).inserted else { return nil }
                return source(number)
            }
        }
    }
}

extension ResearchSource {
    /// "Sleep Medicine, 2026", "1992", or nothing.
    var publication: String {
        [journal, year.map(String.init)].compactMap { $0 }.joined(separator: ", ")
    }

    /// The link without its scheme, as it reads on screen: "doi.org/10.1016/j.sleep.2026.108787".
    var displayURL: String? {
        guard let url, let host = url.host() else { return nil }
        return host + url.path(percentEncoded: false)
    }
}
