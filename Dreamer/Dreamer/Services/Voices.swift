import Foundation
import os

/// The voices dreams are read in (Settings -> Voice). The pick is the profile's `voice`: new
/// voice-overs and their videos use it, a dream already voiced keeps its voice.
protocol VoiceService: Sendable {
    func voices() async throws(APIError) -> VoiceList
    /// `PATCH /v1/me { voice }`; an id gone from the catalog is 400 `VALIDATION_FAILED`.
    func setVoice(_ id: String) async throws(APIError) -> UserProfile
}

extension APIClient: VoiceService {
    func setVoice(_ id: String) async throws(APIError) -> UserProfile {
        try await updateProfile(ProfileUpdate(voice: id))
    }
}

/// Mock mode and previews: the contract's two examples and the neutral voice, kept in memory.
/// River has no preview yet, like a voice right after a deploy. Eve and George play recordings in
/// the bundle (the server's PREVIEW_TEXT read by system voices): the contract's example links lead
/// nowhere, so play in mock mode used to fail without a sound.
final class MockVoiceService: VoiceService, @unchecked Sendable {
    static let list = VoiceList(items: [
        Voice(id: "eve", name: "Eve", gender: .female, accent: "american", description: "Warm audiobook narrator",
              previewURL: bundledPreview("eve"), isDefault: true),
        Voice(id: "george", name: "George", gender: .male, accent: "british", description: "Warm storyteller",
              previewURL: bundledPreview("george"), isDefault: false),
        Voice(id: "river", name: "River", gender: .neutral, accent: "american", description: "Calm, even narrator",
              previewURL: nil, isDefault: false)
    ], defaultVoiceID: "eve")

    private static func bundledPreview(_ id: String) -> URL? {
        Bundle.main.url(forResource: "voice-preview-\(id)", withExtension: "m4a")
    }

    private let state: OSAllocatedUnfairLock<(list: VoiceList, voice: String, failure: APIError?)>

    init(list: VoiceList = MockVoiceService.list, failure: APIError? = nil) {
        state = OSAllocatedUnfairLock(initialState: (list, list.defaultVoiceID, failure))
    }

    var voice: String { state.withLock { $0.voice } }

    func voices() async throws(APIError) -> VoiceList { state.withLock { $0.list } }

    func setVoice(_ id: String) async throws(APIError) -> UserProfile {
        try state.withLock { state -> Result<UserProfile, APIError> in
            if let failure = state.failure { return .failure(failure) }
            guard state.list.items.contains(where: { $0.id == id }) else {
                return .failure(.server(.init(code: .validationFailed, message: "voice", status: 400)))
            }
            state.voice = id
            return .success(UserProfile(id: "mock-user", email: nil, name: "Anna", goal: nil, preferredLens: .psychology,
                                        reminder: .init(enabled: true, time: "07:30"), timezone: "UTC", nightMode: true,
                                        voice: id, createdAt: .now))
        }.get()
    }
}
