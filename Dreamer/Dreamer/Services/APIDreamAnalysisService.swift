import Foundation

/// Analysis on the backend: creates the dream (idempotent by the draft's clientId), then follows
/// its progress through the event stream (polling as the fallback) until the interpretation is ready.
/// The main lens is streamed as it is written. Running it again for a dream that failed asks the
/// backend to retry it; leaving the screen only stops listening, the server keeps working.
/// With the research reading on (BE-17) the dream may stop at `awaiting_answers`: the questions
/// end the stream, `answer` posts them and follows the dream again.
struct APIDreamAnalysisService: DreamAnalysisService {
    let client: APIClient
    var tracker: DreamProgressTracker

    init(client: APIClient, tracker: DreamProgressTracker? = nil) {
        self.client = client
        self.tracker = tracker ?? DreamProgressTracker(client: client)
    }

    func analyze(_ draft: DreamDraft) -> AsyncThrowingStream<AnalysisProgress, any Error> {
        run { progress in
            let (dream, _) = try await client.createDream(Self.submission(for: draft))
            progress.yield(.accepted(dream.id))
            var step = dream.analysisStep
            switch dream.status {
            case .ready:
                progress.finish(with: dream)
                return
            case .failed:
                // The same clientId after a failure returns the failed dream: queue it again.
                step = try await client.retryDream(id: dream.id).analysisStep
            case .analyzing, .awaitingAnswers, .unknown:
                // A dream that waits for answers gets its questions as the stream's first event.
                break
            }
            progress.report(upTo: step)
            try await follow(dream.id, progress)
        }
    }

    func answer(dreamId: Dream.ID, round: Int, answers: [DreamAnswer]) -> AsyncThrowingStream<AnalysisProgress, any Error> {
        run { progress in
            // A repeat (a retry after a dropped connection) or a closed round returns the current
            // status, so whatever comes back is followed from where the dream is.
            let status = try await client.answerDream(id: dreamId, round: round, answers: answers)
            progress.report(upTo: status.analysisStep)
            switch status.status {
            case .ready:
                progress.finish(with: try await client.dream(id: dreamId))
            case .failed:
                throw APIError.server(.init(code: status.errorCode ?? .dreamFailed, message: "", status: 422))
            case .analyzing, .awaitingAnswers, .unknown:
                // The next round, when the answer already shows it; otherwise the stream has it.
                if let questions = status.questions {
                    progress.yield(.questions(questions))
                } else {
                    try await follow(dreamId, progress)
                }
            }
        }
    }

    func resume(dreamId: Dream.ID) -> AsyncThrowingStream<AnalysisProgress, any Error> {
        run { progress in
            progress.yield(.accepted(dreamId))
            // The stream's first event is a snapshot: the step, the questions or the ready dream.
            try await follow(dreamId, progress)
        }
    }

    /// The dream's events until it is ready, fails or asks.
    private func follow(_ dreamID: Dream.ID, _ progress: Progress) async throws {
        var written = ""
        for try await event in tracker.events(for: dreamID) {
            switch event {
            case .step(let step):
                progress.report(upTo: step)
            case .text(_, let delta, let reset):
                // reset: the backend switched to its fallback provider and starts over.
                if reset { written = "" }
                written += delta
                progress.yield(.writing(written))
            case .questions(let questions):
                progress.yield(.questions(questions))
            case .ready(let ready):
                progress.finish(with: ready)
            case .failed(let code, let message):
                throw APIError.server(.init(code: code, message: message, status: 422))
            }
        }
    }

    private func run(_ body: @escaping @Sendable (Progress) async throws -> Void)
    -> AsyncThrowingStream<AnalysisProgress, any Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    try await body(Progress(continuation))
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    static func submission(for draft: DreamDraft) -> DreamSubmission {
        let details: DreamSubmission.Details? = draft.recurrence.map {
            DreamSubmission.Details(emotions: Array(draft.emotions.prefix(5)),
                                    recurrence: $0,
                                    someoneSpecific: draft.someoneSpecific ?? false)
        }
        return DreamSubmission(clientId: draft.clientId, text: draft.transcript, details: details,
                               recordedAt: draft.recordedAt, recordingId: draft.recordingId)
    }
}

/// Reports the checklist once per step: `analysisStep` n means the first n steps are done, and a
/// stream reopened after the answers starts again from the server's snapshot.
private final class Progress: @unchecked Sendable {
    // Only touched from the one task that runs the stream.
    private let continuation: AsyncThrowingStream<AnalysisProgress, any Error>.Continuation
    private var reported = 0

    init(_ continuation: AsyncThrowingStream<AnalysisProgress, any Error>.Continuation) {
        self.continuation = continuation
    }

    func yield(_ progress: AnalysisProgress) {
        continuation.yield(progress)
    }

    func report(upTo step: Int) {
        while reported < min(step, AnalysisStep.allCases.count) {
            continuation.yield(.completed(AnalysisStep.allCases[reported]))
            reported += 1
        }
    }

    func finish(with dream: Dream) {
        report(upTo: AnalysisStep.allCases.count)
        continuation.yield(.finished(dream))
    }
}
