import Foundation
import os
import Testing
@testable import Dreamer

/// IOS-15.1: questions before the research reading, the answers, the reading with its sources, and
/// a status this build does not know.
struct DreamDialogueMappingTests {
    private let id = UUID(uuidString: "0B6F3C55-1D3C-4B8E-9F1E-2C7A8E5D4F10")!

    private func dreamJSON(status: String = "ready", interpretation: String? = nil) -> String {
        var json = APIClientTests.dreamJSON.replacingFirst(#""status": "ready""#, with: #""status": "\#(status)""#)
        if let interpretation {
            // The fixture's interpretation object runs up to "image".
            let start = json.range(of: #""interpretation": {"#)!.lowerBound
            let end = json.range(of: #""image":"#)!.lowerBound
            json.replaceSubrange(start..<end, with: #""interpretation": \#(interpretation),"# + "\n  ")
        }
        return json
    }

    private func research(_ fields: String) -> String {
        """
        {"lenses": {"psychology": "P text", "spiritual": "S text", "dreamBook": "D text"}, "forYou": "For you",
         "symbols": [], "safetyFlag": false, "research": \(fields)}
        """
    }

    @Test func theContractExampleCarriesTheReading() async throws {
        let dream = try await ContractExamples.client("getDream", status: 200).dream(id: id)
        let reading = try #require(dream.interpretation?.research)

        #expect(reading.opening.hasPrefix("Returning to a family home"))
        #expect(reading.sections.first?.heading == "Grief and connection")
        #expect(reading.sections.first?.text.contains("[1]") == true)
        #expect(reading.unknown == nil)
        #expect(reading.sources.map(\.n) == [1, 2])
        #expect(reading.source(2)?.journal == "OMEGA - Journal of Death and Dying")
        #expect(reading.source(1)?.url?.absoluteString == "https://doi.org/10.1016/j.sleep.2026.108787")
        #expect(reading.source(3) == nil)
        // Older apps read the same text without numbers; this one keeps it for Listen and Copy.
        #expect(dream.interpretation?.text(for: .psychology).isEmpty == false)
    }

    @Test func noResearchKeepsThePlainLens() async throws {
        let (client, _) = StubURLProtocol.makeClient(tokens: StaticTokens()) { _ in
            .json(200, dreamJSON(interpretation: research("null")))
        }
        let dream = try await client.dream(id: id)
        #expect(dream.interpretation?.research == nil)
        #expect(dream.interpretation?.text(for: .psychology) == "P text")

        // A dream from before BE-17 has no field at all.
        let (old, _) = StubURLProtocol.makeClient(tokens: StaticTokens()) { _ in .json(200, APIClientTests.dreamJSON) }
        #expect(try await old.dream(id: id).interpretation?.research == nil)
    }

    @Test func blankUnknownAndNonWebLinksAreDropped() async throws {
        let fields = """
        {"opening": "O", "sections": [{"heading": "H", "text": "T [1]"}], "day": "D", "question": "Q", "unknown": "  ",
         "sources": [{"n": 1, "title": "A", "year": null, "journal": null, "url": "javascript:alert(1)", "finding": "F"},
                     {"n": 2, "title": "B", "year": 2001, "journal": "J", "url": null, "finding": "G"}]}
        """
        let (client, _) = StubURLProtocol.makeClient(tokens: StaticTokens()) { _ in
            .json(200, dreamJSON(interpretation: research(fields)))
        }
        let reading = try #require(try await client.dream(id: id).interpretation?.research)
        #expect(reading.unknown == nil)
        #expect(reading.source(1)?.url == nil)
        #expect(reading.source(1)?.year == nil)
        #expect(reading.source(2)?.url == nil)
    }

    @Test func aReadingWithoutSectionsFallsBackToThePlainLens() async throws {
        let fields = #"{"opening": "O", "sections": [], "day": "D", "question": "Q", "unknown": null, "sources": []}"#
        let (client, _) = StubURLProtocol.makeClient(tokens: StaticTokens()) { _ in
            .json(200, dreamJSON(interpretation: research(fields)))
        }
        #expect(try await client.dream(id: id).interpretation?.research == nil)
    }

    @Test func statusCarriesTheQuestions() async throws {
        let progress = try await ContractExamples.client("dreamStatus", status: 200).dreamProgress(id: id)
        #expect(progress.status == .awaitingAnswers)
        let questions = try #require(progress.questions)
        #expect(questions.round == 1)
        #expect(questions.questions.map(\.id) == ["r1q1"])
        #expect(questions.questions.first?.options.count == 2)

        let retried = try await ContractExamples.client("retryDream", status: 202).retryDream(id: id)
        #expect(retried.questions == nil)
    }

    @Test func anUnknownStatusDoesNotBreakTheDreamOrTheJournal() async throws {
        let (client, _) = StubURLProtocol.makeClient(tokens: StaticTokens()) { _ in .json(200, dreamJSON(status: "sleeping")) }
        #expect(try await client.dream(id: id).status == .unknown)

        let list = """
        {"items": [{"id": "0b6f3c55-1d3c-4b8e-9f1e-2c7a8e5d4f10", "createdAt": "2026-09-24T06:12:00.000Z", "weekOf": "2026-09-21",
                    "title": null, "status": "sleeping", "emotions": [], "thumbnailUrl": null, "symbols": [], "snippet": null}],
         "nextCursor": null}
        """
        let (journal, _) = StubURLProtocol.makeClient(tokens: StaticTokens()) { _ in .json(200, list) }
        #expect(try await journal.listDreams().items.map(\.status) == [.unknown])

        let status = #"{"id":"0b6f3c55-1d3c-4b8e-9f1e-2c7a8e5d4f10","status":"awaiting_answers","analysisStep":2,"title":null,"errorCode":null,"questions":null}"#
        let (polled, _) = StubURLProtocol.makeClient(tokens: StaticTokens()) { _ in .json(200, status) }
        let progress = try await polled.dreamProgress(id: id)
        #expect(progress.status == .awaitingAnswers)
        #expect(progress.questions == nil)
    }

    @Test func everyDreamIsSentWithDialogue() {
        let submission = APIDreamAnalysisService.submission(for: DreamDraft(transcript: "I was flying"))
        #expect(submission.dialogue)
        #expect(submission.contract.dialogue == true)
    }

    @Test func skipIsSentAsAnExplicitNull() async throws {
        let (client, host) = StubURLProtocol.makeClient(tokens: StaticTokens()) { _ in
            .json(202, #"{"id":"0b6f3c55-1d3c-4b8e-9f1e-2c7a8e5d4f10","status":"analyzing","analysisStep":2,"title":null,"errorCode":null,"questions":null}"#)
        }
        let progress = try await client.answerDream(id: id, round: 2, answers: [
            DreamAnswer(id: "r2q1", answer: "Yes, often"), DreamAnswer(id: "r2q2", answer: nil)
        ])
        #expect(progress.status == .analyzing)
        #expect(progress.analysisStep == 2)

        let request = try #require(StubURLProtocol.requests(for: host).first)
        #expect(request.httpMethod == "POST")
        #expect(request.url?.path() == "/v1/dreams/0b6f3c55-1d3c-4b8e-9f1e-2c7a8e5d4f10/answers")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer access-1")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
        let body = try #require(request.httpBody)
        let json = try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
        #expect(json["round"] as? Int == 2)
        let answers = try #require(json["answers"] as? [[String: Any]])
        #expect(answers.count == 2)
        #expect(answers[0]["answer"] as? String == "Yes, often")
        // Present and null: the server rejects an entry without the key.
        #expect(answers[1].keys.contains("answer"))
        #expect(answers[1]["answer"] is NSNull)
    }

    @Test func theContractAnswerExampleIsRead() async throws {
        let progress = try await ContractExamples.client("answerDream", status: 202)
            .answerDream(id: id, round: 1, answers: [DreamAnswer(id: "r1q1", answer: nil)])
        #expect(progress.status == .analyzing)
    }

    @Test func aRejectedAnswerIsAnAPIError() async throws {
        let (client, _) = StubURLProtocol.makeClient(tokens: StaticTokens()) { _ in
            .json(404, #"{"error":{"code":"NOT_FOUND","message":"No such dream"}}"#)
        }
        await #expect(throws: APIError.self) {
            _ = try await client.answerDream(id: id, round: 1, answers: [])
        }
    }
}

struct DreamDialogueEventTests {
    private static let questionsEvent = #"{"type":"questions","round":1,"questions":[{"id":"r1q1","text":"Has this dream come back before?","options":["Yes, often","No"]}]}"#

    private func collect<T>(_ stream: AsyncThrowingStream<T, any Error>) async throws -> [T] {
        var items: [T] = []
        for try await item in stream { items.append(item) }
        return items
    }

    @Test func decodesTheQuestionsEvent() throws {
        let event = try DreamEvent.decode(.init(event: "questions", data: Self.questionsEvent))
        guard case .questions(let questions) = event else { Issue.record("Expected questions"); return }
        #expect(questions.round == 1)
        #expect(questions.questions.first?.text == "Has this dream come back before?")
        #expect(questions.questions.first?.options == ["Yes, often", "No"])
        #expect(event?.endsStream == true)
        #expect(try DreamEvent.decode(.init(event: "questions", data: #"{"type":"questions","round":1,"questions":[]}"#)) == nil)
    }

    @Test func questionsEndTheStreamWithoutPolling() async throws {
        let (client, host) = StubURLProtocol.makeClient(tokens: StaticTokens()) { _ in
            .init(status: 200, headers: ["Content-Type": "text/event-stream"],
                  body: Data(DreamProgressTrackerTests.sse([("step", #"{"type":"step","analysisStep":2}"#),
                                                            ("questions", Self.questionsEvent)]).utf8))
        }
        let events = try await collect(DreamProgressTracker(client: client).events(for: DreamProgressTrackerTests.dreamID))
        #expect(events.count == 2)
        guard case .questions = events.last else { Issue.record("Expected questions last"); return }
        #expect(StubURLProtocol.requests(for: host).count == 1)
    }

    @Test func pollingFindsTheQuestionsInTheStatus() async throws {
        let polls = OSAllocatedUnfairLock(initialState: 0)
        let (client, _) = StubURLProtocol.makeClient(tokens: StaticTokens()) { request in
            if request.url?.path().hasSuffix("/events") == true {
                return .init(status: 503, body: Data())
            }
            let n = polls.withLock { $0 += 1; return $0 }
            // The first answer is still without questions (the job is writing them): keep polling.
            let questions = n == 1 ? "null" : #"{"round":1,"questions":[{"id":"r1q1","text":"Q?","options":["A","B"]}]}"#
            return .json(200, #"{"id":"0b6f3c55-1d3c-4b8e-9f1e-2c7a8e5d4f10","status":"awaiting_answers","analysisStep":2,"title":null,"errorCode":null,"questions":\#(questions)}"#)
        }
        let tracker = DreamProgressTracker(client: client, pollInterval: .milliseconds(5))
        let events = try await collect(tracker.events(for: DreamProgressTrackerTests.dreamID))
        #expect(events.first == .step(2))
        guard case .questions(let questions) = events.last else { Issue.record("Expected questions"); return }
        #expect(questions.questions.first?.id == "r1q1")
        #expect(polls.withLock { $0 } == 2)
    }

    @Test func analyzeStopsAtTheQuestionsAndAnswerCarriesOn() async throws {
        let answered = OSAllocatedUnfairLock(initialState: false)
        let created = APIClientTests.dreamJSON
            .replacingFirst(#""status": "ready""#, with: #""status": "awaiting_answers""#)
            .replacingOccurrences(of: #""analysisStep": 4"#, with: #""analysisStep": 2"#)
        let (client, host) = StubURLProtocol.makeClient(tokens: StaticTokens()) { request in
            let path = request.url?.path() ?? ""
            switch (request.httpMethod, path) {
            case ("POST", "/v1/dreams"):
                return .json(201, created)
            case ("POST", let path) where path.hasSuffix("/answers"):
                answered.withLock { $0 = true }
                return .json(202, #"{"id":"0b6f3c55-1d3c-4b8e-9f1e-2c7a8e5d4f10","status":"analyzing","analysisStep":2,"title":null,"errorCode":null,"questions":null}"#)
            default:
                let events: [(String, String)] = answered.withLock { $0 }
                    ? [("step", #"{"type":"step","analysisStep":3}"#), ("ready", #"{"type":"ready","dream":\#(APIClientTests.dreamJSON)}"#)]
                    : [("questions", Self.questionsEvent)]
                return .init(status: 200, headers: ["Content-Type": "text/event-stream"],
                             body: Data(DreamProgressTrackerTests.sse(events).utf8))
            }
        }
        let service = APIDreamAnalysisService(client: client)

        let first = try await collect(service.analyze(DreamDraft(transcript: "I was back in my grandmother's house.")))
        guard case .accepted(let dreamID) = first.first else { Issue.record("Expected accepted"); return }
        #expect(first.filter { if case .completed = $0 { true } else { false } }.count == 2)
        guard case .questions(let questions) = first.last else { Issue.record("Expected questions last"); return }

        let second = try await collect(service.answer(dreamId: dreamID, round: questions.round,
                                                      answers: [DreamAnswer(id: "r1q1", answer: nil)]))
        guard case .finished(let dream) = second.last else { Issue.record("Expected the dream"); return }
        #expect(dream.title == "The house with endless stairs")
        #expect(second.filter { if case .completed = $0 { true } else { false } }.count == 4)
        #expect(StubURLProtocol.requests(for: host).contains { $0.url?.path().hasSuffix("/answers") == true })
    }

    @Test func anAnswerThatFindsTheNextRoundShowsIt() async throws {
        let (client, host) = StubURLProtocol.makeClient(tokens: StaticTokens()) { _ in
            .json(202, #"{"id":"0b6f3c55-1d3c-4b8e-9f1e-2c7a8e5d4f10","status":"awaiting_answers","analysisStep":2,"title":null,"errorCode":null,"questions":{"round":2,"questions":[{"id":"r2q1","text":"Q?","options":["A","B"]}]}}"#)
        }
        let progress = try await collect(APIDreamAnalysisService(client: client)
            .answer(dreamId: DreamProgressTrackerTests.dreamID, round: 1, answers: [DreamAnswer(id: "r1q1", answer: "A")]))
        guard case .questions(let questions) = progress.last else { Issue.record("Expected round 2"); return }
        #expect(questions.round == 2)
        // The round was already there: no stream opened.
        #expect(StubURLProtocol.requests(for: host).count == 1)
    }

    @Test func resumeOpensTheStreamOfAWaitingDream() async throws {
        let (client, _) = StubURLProtocol.makeClient(tokens: StaticTokens()) { _ in
            .init(status: 200, headers: ["Content-Type": "text/event-stream"],
                  body: Data(DreamProgressTrackerTests.sse([("questions", Self.questionsEvent)]).utf8))
        }
        let progress = try await collect(APIDreamAnalysisService(client: client).resume(dreamId: DreamProgressTrackerTests.dreamID))
        #expect(progress.count == 2)
        guard case .accepted(let id) = progress.first, case .questions = progress.last else {
            Issue.record("Expected accepted, then questions"); return
        }
        #expect(id == DreamProgressTrackerTests.dreamID)
    }

    @Test func theMockAsksOnceAndReadsWithTwoSources() async throws {
        let mock = MockDreamAnalysisService(stepDuration: .zero, questions: MockData.questions)
        let first = try await collect(mock.analyze(DreamDraft(transcript: "A dream")))
        guard case .accepted(let id) = first.first, case .questions(let questions) = first.last else {
            Issue.record("Expected the question"); return
        }
        #expect(questions.round == 1)
        #expect(questions.questions.count == 1)

        let second = try await collect(mock.answer(dreamId: id, round: 1, answers: [DreamAnswer(id: "r1q1", answer: "Yes, often")]))
        guard case .finished(let dream) = second.last else { Issue.record("Expected the dream"); return }
        #expect(dream.id == id)
        #expect(dream.interpretation?.research?.sources.count == 2)

        let withoutQuestions = try await collect(MockDreamAnalysisService(stepDuration: .zero).analyze(DreamDraft(transcript: "A dream")))
        guard case .finished(let plain) = withoutQuestions.last else { Issue.record("Expected the dream"); return }
        #expect(plain.interpretation?.research == nil)
    }
}

private extension String {
    /// The dream's own status comes first in the fixture; its voice-overs have one too.
    func replacingFirst(_ target: String, with replacement: String) -> String {
        guard let range = range(of: target) else { return self }
        return replacingCharacters(in: range, with: replacement)
    }
}

/// IOS-15.2: the questions on Analysis, the answers, a second round, a retry and a waiting dream
/// opened from the journal.
@MainActor
struct DreamQuestionsFlowTests {
    /// Plays a script per call and records what the screen sent.
    final class ScriptedDialogue: DreamAnalysisService, @unchecked Sendable {
        private let lock = OSAllocatedUnfairLock(initialState: State())
        struct State {
            var analyzed = 0
            var resumed: [Dream.ID] = []
            var sent: [(round: Int, answers: [DreamAnswer])] = []
            var answerScripts: [Result<[AnalysisProgress], APIError>] = []
        }
        let dreamID = UUID()
        let first: [AnalysisProgress]

        init(first: [AnalysisProgress], answers: [Result<[AnalysisProgress], APIError>]) {
            self.first = first
            lock.withLock { $0.answerScripts = answers }
        }

        var state: State { lock.withLock { $0 } }

        func analyze(_ draft: DreamDraft) -> AsyncThrowingStream<AnalysisProgress, Error> {
            lock.withLock { $0.analyzed += 1 }
            return Self.play(.success([.accepted(dreamID)] + first))
        }

        func answer(dreamId: Dream.ID, round: Int, answers: [DreamAnswer]) -> AsyncThrowingStream<AnalysisProgress, Error> {
            let script = lock.withLock { state -> Result<[AnalysisProgress], APIError> in
                state.sent.append((round, answers))
                return state.answerScripts.isEmpty ? .success([]) : state.answerScripts.removeFirst()
            }
            return Self.play(script)
        }

        func resume(dreamId: Dream.ID) -> AsyncThrowingStream<AnalysisProgress, Error> {
            lock.withLock { $0.resumed.append(dreamId) }
            return Self.play(.success([.accepted(dreamId)] + first))
        }

        private static func play(_ script: Result<[AnalysisProgress], APIError>) -> AsyncThrowingStream<AnalysisProgress, Error> {
            AsyncThrowingStream { continuation in
                switch script {
                case .success(let items):
                    items.forEach { continuation.yield($0) }
                    continuation.finish()
                case .failure(let error):
                    continuation.finish(throwing: error)
                }
            }
        }
    }

    private static let twoQuestions = DreamQuestions(round: 1, questions: [
        DreamQuestion(id: "r1q1", text: "Has this dream come back before?", options: ["Yes, often", "No"]),
        DreamQuestion(id: "r1q2", text: "Is it about someone you lost?", options: ["Yes", "No"])
    ])

    private static var dream: Dream { MockData.analyzedDream(from: DreamDraft(), at: .now, research: true) }

    @Test func theMockAsksThenReadsWithSources() async throws {
        let viewModel = AnalysisViewModel(draft: DreamDraft(transcript: "A dream"),
                                          service: MockDreamAnalysisService(stepDuration: .zero, questions: MockData.questions),
                                          store: InMemoryDreamStore(seed: []))
        await viewModel.run()
        let question = try #require(viewModel.questions?.questions.first)
        #expect(!viewModel.isFinished)
        #expect(viewModel.completed.count == 2)
        #expect(!viewModel.canSendAnswers)

        viewModel.choose(.option("Yes, often"), for: question)
        #expect(viewModel.canSendAnswers)
        await viewModel.sendAnswers()

        #expect(viewModel.questions == nil)
        #expect(viewModel.isFinished)
        #expect(viewModel.completed.count == AnalysisStep.allCases.count)
        #expect(viewModel.result?.interpretation?.research?.sources.count == 2)
    }

    @Test func everyQuestionNeedsAnAnswerOrASkip() async throws {
        let service = ScriptedDialogue(first: [.questions(Self.twoQuestions)], answers: [.success([.finished(Self.dream)])])
        let viewModel = AnalysisViewModel(draft: DreamDraft(transcript: "A dream"), service: service, store: InMemoryDreamStore(seed: []))
        await viewModel.run()
        let questions = Self.twoQuestions.questions

        viewModel.choose(.option("Yes, often"), for: questions[0])
        #expect(!viewModel.canSendAnswers)
        // Sending before every question has an answer does nothing.
        await viewModel.sendAnswers()
        #expect(service.state.sent.isEmpty)

        viewModel.choose(.skip, for: questions[1])
        #expect(viewModel.canSendAnswers)
        // A second tap takes the answer back.
        viewModel.choose(.skip, for: questions[1])
        #expect(viewModel.choice(for: questions[1]) == nil)
        viewModel.choose(.skip, for: questions[1])

        await viewModel.sendAnswers()
        let sent = try #require(service.state.sent.first)
        #expect(sent.round == 1)
        #expect(sent.answers == [DreamAnswer(id: "r1q1", answer: "Yes, often"), DreamAnswer(id: "r1q2", answer: nil)])
        #expect(viewModel.isFinished)
    }

    @Test func skipAllSendsEveryAnswerAsNull() async throws {
        let service = ScriptedDialogue(first: [.questions(Self.twoQuestions)], answers: [.success([.finished(Self.dream)])])
        let viewModel = AnalysisViewModel(draft: DreamDraft(transcript: "A dream"), service: service, store: InMemoryDreamStore(seed: []))
        await viewModel.run()
        viewModel.choose(.option("No"), for: Self.twoQuestions.questions[0])

        await viewModel.skipAll()
        #expect(service.state.sent.first?.answers.allSatisfy { $0.answer == nil } == true)
        #expect(viewModel.isFinished)
    }

    @Test func aSecondRoundLooksTheSame() async throws {
        let second = DreamQuestions(round: 2, questions: [DreamQuestion(id: "r2q1", text: "Q2?", options: ["A", "B"])])
        let service = ScriptedDialogue(first: [.questions(Self.twoQuestions)],
                                       answers: [.success([.completed(.feelings), .questions(second)]),
                                                 .success([.finished(Self.dream)])])
        let viewModel = AnalysisViewModel(draft: DreamDraft(transcript: "A dream"), service: service, store: InMemoryDreamStore(seed: []))
        await viewModel.run()
        await viewModel.skipAll()

        #expect(viewModel.questions?.round == 2)
        // The choices of round 1 do not carry over.
        #expect(!viewModel.canSendAnswers)
        viewModel.choose(.option("B"), for: second.questions[0])
        await viewModel.sendAnswers()

        #expect(service.state.sent.map(\.round) == [1, 2])
        #expect(service.state.sent.last?.answers == [DreamAnswer(id: "r2q1", answer: "B")])
        #expect(viewModel.isFinished)
    }

    @Test func tryAgainSendsTheSameAnswersInsteadOfANewDream() async throws {
        let service = ScriptedDialogue(first: [.questions(Self.twoQuestions)],
                                       answers: [.failure(.server(.init(code: .internalError, message: "x", status: 500))),
                                                 .success([.finished(Self.dream)])])
        let drafts = try DraftQueue(container: LocalStore.makeContainer(inMemory: true), submitter: MockDreamSubmitter(),
                                    store: InMemoryDreamStore(seed: []))
        let viewModel = AnalysisViewModel(draft: DreamDraft(transcript: "A dream"), service: service,
                                          store: InMemoryDreamStore(seed: []), drafts: drafts)
        await viewModel.run()
        await viewModel.skipAll()
        #expect(viewModel.errorMessage != nil)
        #expect(viewModel.questions == nil)

        await viewModel.run()
        #expect(viewModel.isFinished)
        #expect(service.state.analyzed == 1)
        #expect(service.state.sent.count == 2)
        #expect(service.state.sent[0].answers == service.state.sent[1].answers)
    }

    @Test func aWaitingDreamFromTheJournalShowsItsQuestions() async throws {
        let id = UUID()
        let service = ScriptedDialogue(first: [.completed(.reading), .questions(Self.twoQuestions)],
                                       answers: [.success([.finished(Self.dream)])])
        let viewModel = AnalysisViewModel(dreamID: id, service: service, store: InMemoryDreamStore(seed: []))
        await viewModel.run()
        #expect(service.state.resumed == [id])
        #expect(service.state.analyzed == 0)
        #expect(viewModel.questions == Self.twoQuestions)

        await viewModel.skipAll()
        #expect(viewModel.isFinished)
    }

    @Test func theJournalTagsAWaitingDreamAndOpensItsQuestions() throws {
        var waiting = Self.dream
        waiting.status = .awaitingAnswers
        waiting.interpretation = nil
        let appState = AppState(store: InMemoryPreferencesStore())
        let journal = JournalViewModel(appState: appState, store: InMemoryDreamStore(seed: [waiting]))
        let row = try #require(journal.sections.first?.rows.first)
        #expect(row.awaitsAnswers)

        journal.open(row)
        #expect(appState.isRecordFlowPresented)
        #expect(appState.dreamToAnswer == waiting.id)
        #expect(appState.draftToRead == nil)
    }
}

/// IOS-15.3: the `[n]` markers, what VoiceOver reads, and where the reading shows.
struct ResearchReadingTests {
    @Test func markersSplitFromTheText() {
        #expect(ResearchReading.citationSegments(in: "Common [1]. Bonds [1, 2] and more [3,4].") == [
            .text("Common "), .citation([1]), .text(". Bonds "), .citation([1, 2]), .text(" and more "), .citation([3, 4]), .text(".")
        ])
        #expect(ResearchReading.citationSegments(in: "[2] first") == [.citation([2]), .text(" first")])
        // Brackets that are not source numbers stay text.
        #expect(ResearchReading.citationSegments(in: "A note [sic] and [a, 1].") == [.text("A note [sic] and [a, 1].")])
        #expect(ResearchReading.citationSegments(in: "") == [])
    }

    @Test func voiceOverReadsSourcesNotBrackets() {
        let spoken = ResearchReading.spokenText(of: "Common across cultures [1]. Bonds [1, 2].")
        #expect(spoken.contains("Source 1."))
        #expect(spoken.contains("Source 1, Source 2"))
        #expect(!spoken.contains("["))
    }

    @Test func citedSourcesAreTheKnownOnesOnceInOrder() {
        let reading = MockData.houseResearch
        #expect(reading.citedSources(in: "B [2]. A [1, 2]. Unknown [9].").map(\.n) == [2, 1])
    }

    @Test func aSourceReadsAsItsPublicationAndLink() {
        let sources = MockData.houseResearch.sources
        #expect(sources[0].publication == "Sleep Medicine, 2026")
        #expect(sources[1].publication == "1992")
        #expect(sources[0].displayURL == "doi.org/10.1016/j.sleep.2026.108787")
        let bare = ResearchSource(n: 3, title: "T", year: nil, journal: nil, url: nil, finding: "F")
        #expect(bare.publication.isEmpty)
        #expect(bare.displayURL == nil)
    }

    @MainActor
    @Test func onlyPsychologyShowsTheReadingAndListenKeepsThePlainText() throws {
        let dream = MockData.analyzedDream(from: DreamDraft(), at: .now, research: true)
        let store = InMemoryDreamStore(seed: [dream])
        let viewModel = InterpretationViewModel(dreamID: dream.id, store: store, appState: AppState(store: InMemoryPreferencesStore()),
                                                readAloud: MockReadAloudService(), imageSaver: MockImageSaver())
        #expect(viewModel.research(for: .psychology) == MockData.houseResearch)
        #expect(viewModel.research(for: .spiritual) == nil)
        #expect(viewModel.research(for: .dreamBook) == nil)
        // The voice reads the text without numbers.
        #expect(!viewModel.readAloudItem(for: .psychology).text.contains("["))

        let plain = MockData.analyzedDream(from: DreamDraft(), at: .now)
        let plainModel = InterpretationViewModel(dreamID: plain.id, store: InMemoryDreamStore(seed: [plain]),
                                                 appState: AppState(store: InMemoryPreferencesStore()),
                                                 readAloud: MockReadAloudService(), imageSaver: MockImageSaver())
        #expect(plainModel.research(for: .psychology) == nil)
        #expect(!plainModel.text(for: .psychology).isEmpty)
    }
}

/// IOS-15.4: the traditional lenses are marked as such; Psychology never is.
struct TraditionalLensTests {
    @Test func onlySpiritualAndDreamBookAreTraditional() {
        #expect(Lens.allCases.filter(\.isTraditional) == [.spiritual, .dreamBook])
        #expect(Lens.psychology.methodNote == nil)
    }

    /// Until Tony words the caption, nothing is shown instead of a guess (blocker in PROGRESS.md).
    @Test func noCaptionIsInventedMeanwhile() {
        #expect(Lens.spiritual.methodNote == nil)
        #expect(Lens.dreamBook.methodNote == nil)
    }
}
