import Foundation

/// Interpretation style chosen in onboarding and in Settings -> Default lens.
enum Lens: String, CaseIterable, Codable, Sendable, Identifiable {
    case psychology, spiritual, dreamBook

    var id: Self { self }

    var title: String {
        switch self {
        case .psychology: String(localized: "Psychology")
        case .spiritual: String(localized: "Spiritual")
        case .dreamBook: String(localized: "Dream book")
        }
    }

    var summary: String {
        switch self {
        case .psychology: String(localized: "What your mind is working through")
        case .spiritual: String(localized: "Signs, symbols and inner guidance")
        case .dreamBook: String(localized: "Classic meanings of dream symbols")
        }
    }

    /// Spiritual and Dream book come from tradition and symbolism; only Psychology reads research
    /// (IOS-15.4). A traditional lens must never look like science.
    var isTraditional: Bool { self != .psychology }

    /// Said next to a traditional lens's name, wherever it is shown (Interpretation, Library).
    /// The wording is Tony's ("Traditional method" or "Symbolism", blocker in PROGRESS.md): until
    /// he gives it nothing is shown, rather than a guess.
    var methodNote: String? {
        guard isTraditional else { return nil }
        return Self.traditionalNotes[self]
    }

    /// Filled with Tony's wording, one line per lens.
    private static let traditionalNotes: [Lens: String] = [:]
}

enum Emotion: String, CaseIterable, Codable, Sendable, Identifiable {
    case fear, joy, anxiety, calm, confusion

    var id: Self { self }
    var title: String { rawValue.capitalized }
}

enum Recurrence: Int, CaseIterable, Codable, Sendable {
    case never, sometimes, often

    var title: String {
        switch self {
        case .never: String(localized: "Never")
        case .sometimes: String(localized: "Sometimes")
        case .often: String(localized: "Often")
        }
    }
}

enum Goal: String, CaseIterable, Codable, Sendable, Identifiable {
    case understand, recurring, someone, remember

    var id: Self { self }

    var title: String {
        switch self {
        case .understand: String(localized: "Understand my dreams")
        case .recurring: String(localized: "A dream keeps coming back")
        case .someone: String(localized: "Someone keeps appearing")
        case .remember: String(localized: "Remember my dreams better")
        }
    }

    var glyph: Glyph {
        switch self {
        case .understand: .sparkle
        case .recurring: .stairs
        case .someone: .heart
        case .remember: .moon
        }
    }
}

/// Icon identifiers stored with content; rendered by `GlyphView` in the design system.
enum Glyph: String, CaseIterable, Codable, Sendable {
    case sparkle, stairs, heart, moon, house, person, water, bird, leaf, eye
}

struct DreamSymbol: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    var title: String
    var meaning: String
    /// Short word used for pattern detection ("stairs").
    var keyword: String
    var glyph: Glyph

    init(id: UUID = UUID(), title: String, meaning: String, keyword: String, glyph: Glyph) {
        self.id = id
        self.title = title
        self.meaning = meaning
        self.keyword = keyword
        self.glyph = glyph
    }
}

struct Interpretation: Codable, Hashable, Sendable {
    /// All three lenses come back at once.
    var texts: [Lens: String]
    var forYou: String
    var readDurations: [Lens: TimeInterval]
    /// A crisis-flagged dream shows the support screen instead of a mystical reading.
    var safetyFlag: Bool = false
    /// The Psychology lens as a reading of research papers, with numbered sources. Nil when the
    /// server has it off, for a crisis or when the reading failed: `texts[.psychology]` is shown.
    var research: ResearchReading? = nil

    func text(for lens: Lens) -> String { texts[lens] ?? "" }
}

/// What research found that fits this dream and this person (BE-17). `sections[].text` carries
/// markers like `[1]` and `[1, 2]` that match `sources[].n`.
struct ResearchReading: Codable, Hashable, Sendable {
    struct Section: Codable, Hashable, Sendable {
        var heading: String
        var text: String
    }

    var opening: String
    var sections: [Section]
    /// How the dream may show in the day ahead.
    var day: String
    /// A question to reflect on.
    var question: String
    /// What would have made the reading surer (an important question was skipped).
    var unknown: String?
    var sources: [ResearchSource]

    func source(_ number: Int) -> ResearchSource? { sources.first { $0.n == number } }
}

/// A paper the reading cites.
struct ResearchSource: Codable, Hashable, Sendable, Identifiable {
    var n: Int
    var title: String
    var year: Int?
    var journal: String?
    /// The DOI link; nil when the paper has none.
    var url: URL?
    /// What the paper found, in our own words.
    var finding: String

    var id: Int { n }
}

struct Dream: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    /// Id the device generated for the idempotent `POST /v1/dreams`.
    var clientId: String?
    var createdAt: Date
    var title: String
    var transcript: String
    var emotions: [Emotion]
    var recurrence: Recurrence
    var someoneSpecific: Bool
    var symbols: [DreamSymbol]
    var interpretation: Interpretation?
    /// Generated dream image. Asset name in phase 1, URL later.
    var imageName: String?
    /// Small image for lists; falls back to `imageName`.
    var thumbnailName: String?
    var notes: String
    /// Backend processing state; local mock dreams are always ready.
    var status: DreamStatus = .ready
    /// 0...4, the Analysis checklist.
    var analysisStep: Int = 4
    var errorCode: APIErrorCode?
    /// The lens the backend wrote first (the user's preferred lens when the dream was read).
    var mainLens: Lens?
    /// Generated image from the backend (URLs); `imageName` stays the asset used by mocks.
    var image: DreamImageInfo?
    var audio: [Lens: DreamAudio] = [:]
    /// The dream film; nil without an interpretation, for crisis dreams, in mock mode.
    var video: DreamVideo?
    var updatedAt: Date?

    /// Shown until the generated image is available. Light only: a dream image does not follow night mode.
    static let placeholderImageName = "DreamPlaceholder"

    init(id: UUID = UUID(), createdAt: Date, title: String, transcript: String, emotions: [Emotion],
         recurrence: Recurrence = .never, someoneSpecific: Bool = false, symbols: [DreamSymbol] = [],
         interpretation: Interpretation? = nil, imageName: String? = nil, thumbnailName: String? = nil,
         notes: String = "") {
        self.id = id
        self.createdAt = createdAt
        self.title = title
        self.transcript = transcript
        self.emotions = emotions
        self.recurrence = recurrence
        self.someoneSpecific = someoneSpecific
        self.symbols = symbols
        self.interpretation = interpretation
        self.imageName = imageName
        self.thumbnailName = thumbnailName
        self.notes = notes
    }
}

/// What the user told us before analysis.
struct DreamDraft: Hashable, Sendable {
    /// Generated once per dream on the device; sending the same draft again (retry, relaunch)
    /// returns the same dream from the backend instead of creating a second one.
    var clientId: String = UUID().uuidString.lowercased()
    var transcript: String = ""
    var emotions: [Emotion] = []
    var recurrence: Recurrence? = nil
    var someoneSpecific: Bool? = nil
    var recordedAt: Date? = nil
    /// Server transcription upload (IOS-04.5), when on-device recognition gave no text.
    var recordingId: String? = nil
}

enum AnalysisStep: Int, CaseIterable, Sendable {
    case reading, symbols, feelings, writing

    var title: String {
        switch self {
        case .reading: String(localized: "Reading your dream")
        case .symbols: String(localized: "Finding the key symbols")
        case .feelings: String(localized: "Connecting with how you felt")
        case .writing: String(localized: "Writing your interpretation")
        }
    }
}

enum AnalysisProgress: Sendable {
    /// The backend has the dream (its draft can be forgotten on the device).
    case accepted(UUID)
    /// The given step has completed.
    case completed(AnalysisStep)
    /// The main lens as written so far (streamed; replaces the previous value).
    case writing(String)
    /// The backend asks before it reads; the stream ends here. The answers go to
    /// `DreamAnalysisService.answer`, which carries on with the same progress.
    case questions(DreamQuestions)
    case finished(Dream)
}
