import SwiftUI

/// The questions the backend asks before the research reading (IOS-15), shown on Analysis in place
/// of the checklist. Built from the design system until the design arrives (blocker in PROGRESS.md).
/// Options are option cards, not chips: an answer can be up to 200 characters, and a chip does not
/// wrap.
struct DreamQuestionsList: View {
    var viewModel: AnalysisViewModel
    var questions: DreamQuestions

    var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            ForEach(questions.questions) { question in
                QuestionBlock(question: question, choice: viewModel.choice(for: question)) { choice in
                    viewModel.choose(choice, for: question)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// "Continue" and "Skip all" under the questions.
struct DreamQuestionsActions: View {
    var viewModel: AnalysisViewModel

    var body: some View {
        VStack(spacing: 4) {
            PrimaryButton(title: "Continue") { Task { await viewModel.sendAnswers() } }
                .disabled(!viewModel.canSendAnswers)
                .opacity(viewModel.canSendAnswers ? 1 : 0.6)
                .animation(.easeOut(duration: 0.3), value: viewModel.canSendAnswers)
            TextLinkButton(title: "Skip all") { Task { await viewModel.skipAll() } }
        }
    }
}

private struct QuestionBlock: View {
    var question: DreamQuestion
    var choice: AnalysisViewModel.Choice?
    var onChoose: (AnalysisViewModel.Choice) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(question.text)
                    .textStyle(.heading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)
                Chip(title: String(localized: "Skip"), isOn: choice == .skip, size: .small) { onChoose(.skip) }
                    // Three questions, three Skips: VoiceOver says which one.
                    .accessibilityHint(question.text)
            }
            VStack(spacing: DS.Space.stack) {
                ForEach(question.options, id: \.self) { option in
                    RadioOptionCard(title: option, isSelected: choice == .option(option)) { onChoose(.option(option)) }
                }
            }
        }
    }
}

#Preview {
    let viewModel = AnalysisViewModel(draft: DreamDraft(transcript: MockData.transcript),
                                      service: MockDreamAnalysisService(stepDuration: .zero, questions: MockData.questions),
                                      store: InMemoryDreamStore())
    ZStack {
        SkyBackground(kind: .full)
        ScrollView {
            DreamQuestionsList(viewModel: viewModel, questions: MockData.questions).padding(DS.Space.screen)
            DreamQuestionsActions(viewModel: viewModel).padding(DS.Space.cta)
        }
    }
}
