import Foundation
import Observation

/// 10 Analysis: shows the service's progress and saves the resulting dream. With the research
/// reading on, the backend may stop to ask 1-3 questions (two rounds at most) before it reads:
/// the screen shows them in place of the checklist and sends the answers.
@MainActor
@Observable
final class AnalysisViewModel {
    enum StepStatus { case done, active, pending }

    /// What a question was answered with.
    enum Choice: Hashable {
        case option(String)
        case skip

        var answer: String? {
            if case .option(let text) = self { text } else { nil }
        }
    }

    /// Where the analysis starts: a told dream, or one already on the server (from the journal).
    enum Source {
        case draft(DreamDraft)
        case dream(Dream.ID)
    }

    let steps = AnalysisStep.allCases
    private(set) var completed: Set<AnalysisStep> = []
    private(set) var result: Dream?
    /// The main lens as the backend writes it (first words well before the dream is ready).
    private(set) var writtenText = ""
    private(set) var errorMessage: String?
    /// Set when the failure came from the backend (paywall, limit, sign-in...).
    private(set) var errorState: ErrorState?

    /// The dream could not be sent (no connection): it waits in the draft queue.
    private(set) var isSavedOffline = false
    /// The round the backend waits on; nil while it reads.
    private(set) var questions: DreamQuestions?
    /// The answers picked so far in this round, by question id.
    private(set) var choices: [DreamQuestion.ID: Choice] = [:]

    let source: Source
    private let service: any DreamAnalysisService
    private let store: any DreamStore
    private let drafts: DraftQueue?
    /// Known once the backend has the dream; the answers go to it.
    private var dreamID: Dream.ID?
    /// Sent and not yet followed to the end: "Try again" sends them again (the server ignores a
    /// repeat), instead of creating the dream anew.
    private var sentAnswers: (round: Int, answers: [DreamAnswer])?

    init(draft: DreamDraft, service: any DreamAnalysisService, store: any DreamStore, drafts: DraftQueue? = nil) {
        source = .draft(draft)
        self.service = service
        self.store = store
        self.drafts = drafts
    }

    /// A dream the server already has, still being read or waiting for answers.
    init(dreamID: Dream.ID, service: any DreamAnalysisService, store: any DreamStore) {
        source = .dream(dreamID)
        self.dreamID = dreamID
        self.service = service
        self.store = store
        drafts = nil
    }

    /// The told dream; nil for one opened from the journal.
    var draft: DreamDraft? {
        if case .draft(let draft) = source { draft } else { nil }
    }

    var isFinished: Bool { result != nil }

    /// "Try again" makes sense unless the answer is "wait until later" or "sign in".
    var canRetry: Bool {
        guard let errorState else { return true }
        return errorState.action == .retry && errorState.retryAfter == nil
    }

    func status(of step: AnalysisStep) -> StepStatus {
        if completed.contains(step) { return .done }
        let firstPending = steps.first { !completed.contains($0) }
        return step == firstPending && errorMessage == nil ? .active : .pending
    }

    // MARK: Questions

    func choice(for question: DreamQuestion) -> Choice? { choices[question.id] }

    /// A second tap on the same answer takes it back.
    func choose(_ choice: Choice, for question: DreamQuestion) {
        choices[question.id] = choices[question.id] == choice ? nil : choice
    }

    /// Every question has an answer or a Skip.
    var canSendAnswers: Bool {
        guard let questions else { return false }
        return questions.questions.allSatisfy { choices[$0.id] != nil }
    }

    func sendAnswers() async {
        guard let questions, canSendAnswers else { return }
        await send(round: questions.round,
                   answers: questions.questions.map { DreamAnswer(id: $0.id, answer: choices[$0.id]?.answer) })
    }

    /// "Skip all": every answer nil, the reading goes on with what the dream says.
    func skipAll() async {
        guard let questions else { return }
        await send(round: questions.round, answers: questions.questions.map { DreamAnswer(id: $0.id, answer: nil) })
    }

    private func send(round: Int, answers: [DreamAnswer]) async {
        sentAnswers = (round, answers)
        questions = nil
        choices = [:]
        await run()
    }

    // MARK: Progress

    func run() async {
        guard result == nil, questions == nil else { return }
        errorMessage = nil
        errorState = nil
        isSavedOffline = false
        let progress: AsyncThrowingStream<AnalysisProgress, Error>
        if let sentAnswers, let dreamID {
            progress = service.answer(dreamId: dreamID, round: sentAnswers.round, answers: sentAnswers.answers)
        } else {
            switch source {
            case .draft(let draft):
                completed = []
                writtenText = ""
                // Saved before sending: a crash or a relaunch mid-request still has the dream.
                drafts?.save(draft)
                progress = service.analyze(draft)
            case .dream(let id):
                progress = service.resume(dreamId: id)
            }
        }
        do {
            for try await update in progress {
                switch update {
                case .accepted(let id):
                    dreamID = id
                    if case .draft(let draft) = source { drafts?.markSent(clientId: draft.clientId) }
                case .completed(let step):
                    completed.insert(step)
                case .writing(let text):
                    writtenText = text
                case .questions(let asked):
                    sentAnswers = nil
                    choices = [:]
                    questions = asked
                case .finished(let dream):
                    sentAnswers = nil
                    // A crisis-flagged dream gets the support screen: no reading stays in view.
                    if dream.interpretation?.safetyFlag == true { writtenText = "" }
                    store.save(dream)
                    result = dream
                }
            }
        } catch is CancellationError {
            return
        } catch let error as APIError where (error == .offline || error == .timeout) && drafts != nil && dreamID == nil {
            // Not lost: the draft queue sends it when the connection is back.
            isSavedOffline = true
        } catch let error as APIError {
            errorState = ErrorState(error)
            errorMessage = errorState?.message
        } catch {
            errorMessage = String(localized: "We couldn’t read this dream right now. Please try again.")
        }
    }
}
