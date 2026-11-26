import SwiftUI

/// 11 Interpretation: one scroll view with a fixed header of glass buttons.
struct InterpretationView: View {
    @State private var viewModel: InterpretationViewModel
    /// The paper behind a tapped `[n]` or a row of Sources.
    @State private var openedSource: ResearchSource?
    @Environment(\.dismiss) private var dismiss

    init(viewModel: InterpretationViewModel) {
        _viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .top) {
                DS.Palette.background.ignoresSafeArea()
                if let dream = viewModel.dream {
                    content(dream: dream, topInset: geo.safeAreaInsets.top)
                } else if viewModel.isLoadingDream {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    missingDream
                }
                header
            }
        }
        .toast($viewModel.toastMessage)
        .haptic(viewModel.haptic)
        .sheet(item: $viewModel.shareItem) { item in
            ActivityView(items: item.activityItems) { activity, completed in
                viewModel.shareSheetClosed(activity: activity, completed: completed)
            }
            .presentationDetents([.medium, .large])
            .ignoresSafeArea()
        }
        .task {
            viewModel.viewed()
            await viewModel.refreshDream()
        }
        .task(id: viewModel.imageRequest) { await viewModel.loadImage() }
        // Separate from the image: the film keeps being awaited after the picture is shown.
        .task(id: viewModel.imageRequest) { await viewModel.watchVideo() }
        .sheet(item: $openedSource) { source in
            ResearchSourceSheet(source: source)
        }
        .fullScreenCover(item: $viewModel.videoPlayback) { playback in
            DreamVideoPlayer(url: playback.url, viewModel: viewModel)
        }
        .task(id: viewModel.mainLens) { viewModel.prepareVoice() }
        .onDisappear {
            viewModel.stopPlayback()
            Task { await viewModel.flushNotes() }
        }
    }

    // MARK: Header

    private var header: some View {
        HeaderBar {
            GlassIconButton(systemImage: "chevron.left", accessibilityLabel: "Back") { dismiss() }
        } center: {
            EmptyView()
        } trailing: {
            if viewModel.dream != nil, viewModel.support == nil {
                HStack(spacing: 10) {
                    GlassIconButton(systemImage: "arrow.down.to.line", accessibilityLabel: "Save image") {
                        Task { await viewModel.saveImage() }
                    }
                    .disabled(viewModel.isSavingImage)
                    GlassIconButton(systemImage: "square.and.arrow.up", accessibilityLabel: "Share") {
                        Task { await viewModel.share() }
                    }
                    .disabled(viewModel.isPreparingShare)
                }
            }
        }
    }


    // MARK: Content

    /// The film on the hero: the image is its poster, a tap plays it.
    private var heroVideo: DreamHero.Video? {
        if viewModel.isVideoReady {
            return .ready(duration: viewModel.videoDurationText, isPreparing: viewModel.isPreparingVideo) {
                Task { await viewModel.playVideo() }
            }
        }
        return viewModel.isVideoPending ? .pending : nil
    }

    private func content(dream: Dream, topInset: CGFloat) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: DS.Space.section) {
                    DreamHero(dream: dream, dateText: viewModel.dateText, topInset: topInset,
                              showsImageBadge: viewModel.support == nil,
                              loadedImage: viewModel.loadedImage,
                              phase: viewModel.support == nil ? viewModel.imagePhase : .asset,
                              canRegenerate: viewModel.canRegenerateImage,
                              onRegenerate: { Task { await viewModel.regenerateImage() } },
                              video: viewModel.support == nil ? heroVideo : nil)
                    if let support = viewModel.support {
                        Group {
                            SupportCard(content: support)
                            thoughts
                            disclaimer
                        }
                        .padding(.horizontal, DS.Space.screen)
                    } else {
                        reading(dream)
                    }
                }
                .padding(.bottom, 40)
            }
            .scrollIndicators(.hidden)
            .ignoresSafeArea(edges: .top)
            .scrollDismissesKeyboard(.interactively)
            .task {
                guard viewModel.takeNotesFocus() else { return }
                // After the first layout: scrolling during it lands short of the notes.
                try? await Task.sleep(for: .milliseconds(450))
                withAnimation(.soft(0.6)) { proxy.scrollTo(Self.notesAnchor, anchor: .center) }
            }
        }
    }

    private static let notesAnchor = "notes"

    @ViewBuilder private func reading(_ dream: Dream) -> some View {
        if !dream.symbols.isEmpty {
            keySymbols(dream.symbols)
        }
        Group {
            mainInterpretation
            otherPerspectives
            if let forYou = viewModel.forYou {
                InsightCard(overline: "For you, right now", text: forYou)
            }
            thoughts
            VStack(spacing: 12) {
                PrimaryButton(title: "Share my dream image", systemImage: "square.and.arrow.up",
                              isLoading: viewModel.isPreparingShare) {
                    Task { await viewModel.share() }
                }
                if viewModel.canShareToStories {
                    PillButton(title: "Share to Instagram Stories") {
                        Task { await viewModel.shareToStories() }
                    }
                }
            }
            disclaimer
        }
        .padding(.horizontal, DS.Space.screen)
    }

    private var disclaimer: some View {
        Text("Mooncatch offers reflection, not medical advice.")
            .textStyle(.label, color: DS.Palette.textTertiary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
    }

    private func keySymbols(_ symbols: [DreamSymbol]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: "Key symbols").padding(.horizontal, DS.Space.screen)
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 10) {
                    ForEach(symbols) { symbol in
                        SymbolCard(title: symbol.title, meaning: symbol.meaning, glyph: symbol.glyph)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, DS.Space.screen)
                .padding(.vertical, 14)
            }
            .scrollIndicators(.hidden)
            .padding(.vertical, -14)
        }
    }

    // MARK: Main lens

    private var mainInterpretation: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Overline(text: "Your interpretation")
                Spacer(minLength: 8)
                HStack(spacing: 8) {
                    Circle().fill(DS.Palette.peach).frame(width: 6, height: 6)
                    Text(viewModel.mainLens.title)
                        .font(DreamerFont.fixed(13))
                        .foregroundStyle(DS.Palette.textPrimary)
                        .contentTransition(.opacity)
                }
                .padding(.horizontal, 12)
                .frame(height: 28)
                .background(Capsule().fill(DS.Palette.surface.opacity(0.9)))
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Lens: \(viewModel.mainLens.title)")
            }
            // Checked here, not inside: a frame on an empty note would still take the stack's spacing.
            if viewModel.mainLens.methodNote != nil {
                LensMethodNote(lens: viewModel.mainLens)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.top, -6)
            }
            VoicePlayer(state: playerState,
                        progress: viewModel.readAloud.progress,
                        durationText: viewModel.durationText,
                        onToggle: viewModel.togglePlayback)
            Group {
                if let reading = viewModel.research(for: viewModel.mainLens) {
                    ResearchReadingView(reading: reading) { openedSource = $0 }
                } else {
                    Text(viewModel.text(for: viewModel.mainLens))
                        .textStyle(.bodyLong)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .id(viewModel.mainLens)
            .transition(.opacity)
            PillButton(title: "Copy text", systemImage: "doc.on.doc") { viewModel.copyInterpretation() }
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.bottom, -8)
        }
        .padding(DS.Space.cardPaddingLarge)
        .glassCard(radius: DS.Radius.cardLarge)
        .animation(.soft(0.5), value: viewModel.mainLens)
    }

    private var playerState: VoicePlayer.State {
        switch viewModel.readAloud.state {
        case .idle: .idle
        case .loading: .loading
        case .playing: .playing
        case .paused: .paused
        }
    }

    // MARK: Alternatives

    private var otherPerspectives: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Other perspectives", trailing: "\(viewModel.alternativeLenses.count) more lenses")
            ForEach(viewModel.alternativeLenses) { lens in
                AlternativeLensCard(
                    lens: lens,
                    text: viewModel.text(for: lens),
                    research: viewModel.research(for: lens),
                    isExpanded: viewModel.isExpanded(lens),
                    onToggle: { viewModel.toggleExpanded(lens) },
                    onPromote: { viewModel.promote(lens) },
                    onSource: { openedSource = $0 }
                )
            }
        }
        .animation(.spring(response: 0.55, dampingFraction: 0.85), value: viewModel.mainLens)
    }

    // MARK: Notes

    private var thoughts: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Your thoughts").textStyle(.bodyStrong)
            GlassTextEditor(placeholder: "Only you can see this", text: $viewModel.notes)
        }
        .id(Self.notesAnchor)
    }

    private var missingDream: some View {
        VStack(spacing: 12) {
            Text("This dream is no longer here").textStyle(.heading)
            Text("It may have been deleted.").textStyle(.secondary, color: DS.Palette.textTertiary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Hero

/// 380 pt dream image revealed from blur, fading into the background, with date, title and emotions.
private struct DreamHero: View {
    var dream: Dream
    var dateText: String
    var topInset: CGFloat
    var showsImageBadge = true
    var loadedImage: UIImage?
    var phase: InterpretationViewModel.ImagePhase = .asset
    var canRegenerate = false
    var onRegenerate: () -> Void = {}
    var video: Video?

    enum Video {
        /// The server is cutting the film.
        case pending
        case ready(duration: String?, isPreparing: Bool, play: () -> Void)
    }

    /// The film is ready: a play button on the poster, with its length.
    @ViewBuilder private var playButton: some View {
        if case .ready(let duration, let isPreparing, let play) = video {
            Button(action: play) {
                HStack(spacing: 10) {
                    if isPreparing {
                        ProgressView().tint(DS.Palette.ink)
                    } else {
                        Image(systemName: "play.fill").font(.system(size: 15, weight: .semibold))
                    }
                    Text(duration.map { String(localized: "Watch your dream · \($0)") } ?? String(localized: "Watch your dream"))
                        .textStyle(.bodyStrong, color: DS.Palette.ink)
                }
                .foregroundStyle(DS.Palette.ink)
                .padding(.horizontal, 20)
                .frame(height: 48)
                .background(Capsule().fill(DS.Palette.white.opacity(0.92)))
                .shadow(color: DS.Palette.shadow.opacity(0.25), radius: 14, x: 0, y: 8)
                .contentShape(Capsule())
            }
            .buttonStyle(PressableButtonStyle())
            .disabled(isPreparing)
            .accessibilityHint("Plays the film of your dream with its voice-over")
        }
    }

    /// "AI dream image" on a shown image; while painting, what is happening; after a failure, a retry.
    @ViewBuilder private var imageBadge: some View {
        Group {
            switch phase {
            case .asset, .ready:
                if case .pending = video {
                    badgeCapsule {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.mini).tint(DS.Palette.textPrimary)
                            Text("Making your dream video…")
                        }
                    }
                    .accessibilityElement(children: .combine)
                } else {
                    badgeCapsule { Text(video == nil ? "AI dream image" : "AI dream video") }
                }
            case .generating, .loading:
                badgeCapsule {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.mini).tint(DS.Palette.textPrimary)
                        Text(phase == .generating ? "Painting your dream…" : "Loading image…")
                    }
                }
                .accessibilityElement(children: .combine)
            case .failed:
                if canRegenerate {
                    PillButton(title: "Try a new image", action: onRegenerate)
                }
            }
        }
        .padding(.top, topInset + DS.Space.headerTop + DS.Size.iconButton + 14)
        .padding(.trailing, DS.Space.screen)
        .animation(.soft(0.4), value: phase)
    }

    private func badgeCapsule(@ViewBuilder _ label: () -> some View) -> some View {
        label()
            .font(DreamerFont.fixed(11))
            .foregroundStyle(DS.Palette.textPrimary)
            .padding(.horizontal, 12)
            .frame(height: 26)
            .glassCapsule()
    }

    private var heroImage: Image {
        loadedImage.map(Image.init(uiImage:)) ?? DreamImage.image(named: dream.imageName)
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var revealed = false

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            GeometryReader { geo in
                heroImage
                    .resizable()
                    .scaledToFill()
                    .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
                    .clipped()
                    .blur(radius: revealed || reduceMotion ? 0 : 14, opaque: true)
                    .scaleEffect(revealed || reduceMotion ? 1 : 1.05)
                    .clipped()
            }
            .accessibilityHidden(true)
            .contextMenu {
                if canRegenerate {
                    Button("Create a new image", systemImage: "sparkles", action: onRegenerate)
                }
            }

            LinearGradient(colors: [DS.Palette.background.opacity(0), DS.Palette.background],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: DS.Size.heroFade)

            VStack(alignment: .leading, spacing: 10) {
                Text(dateText).textStyle(.secondary, color: DS.Palette.textTertiary)
                Text(dream.title)
                    .textStyle(.display)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                if !dream.emotions.isEmpty {
                    HStack(spacing: 8) {
                        ForEach(dream.emotions) { emotion in
                            EmotionTag(title: emotion.title, color: emotion.color, size: .medium)
                        }
                    }
                }
                // In the title block, not over the picture: the hero's top already holds the header
                // buttons and the badge, and a button centred there covered the badge.
                playButton
                    .padding(.top, 6)
                    .transition(.opacity.combined(with: .scale(scale: 0.9, anchor: .leading)))
            }
            .padding(.horizontal, DS.Space.screen)
        }
        .frame(height: DS.Size.heroHeight)
        .overlay(alignment: .topTrailing) {
            if showsImageBadge { imageBadge }
        }
        .animation(.soft(0.5), value: video.map { if case .ready = $0 { true } else { false } } ?? false)
        .onAppear {
            withAnimation(.easeOut(duration: 1.6)) { revealed = true }
        }
        .onChange(of: loadedImage) { _, image in
            // A painted image arrives after the screen opened: the same reveal from blur.
            guard image != nil else { return }
            revealed = false
            withAnimation(.easeOut(duration: 1.6)) { revealed = true }
        }
    }
}

// MARK: - Alternative lens card

private struct AlternativeLensCard: View {
    var lens: Lens
    var text: String
    /// Psychology's research reading: shown in full when expanded; collapsed, the plain text's
    /// first lines stand for it.
    var research: ResearchReading?
    var isExpanded: Bool
    var onToggle: () -> Void
    var onPromote: () -> Void
    var onSource: (ResearchSource) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button(action: onToggle) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(lens.title).textStyle(.bodyStrong)
                            LensMethodNote(lens: lens)
                        }
                        Spacer()
                        Image(systemName: "chevron.down")
                            .font(.system(size: 14, weight: .regular))
                            .foregroundStyle(DS.Palette.icon)
                            .rotationEffect(.degrees(isExpanded ? 180 : 0))
                    }
                    if research == nil || !isExpanded {
                        Text(text)
                            .font(DreamerFont.ui(14, relativeTo: .callout))
                            .lineSpacing(4)
                            .foregroundStyle(DS.Palette.textSecondary)
                            .lineLimit(isExpanded ? nil : 2)
                            .fixedSize(horizontal: false, vertical: true)
                            .multilineTextAlignment(.leading)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(isExpanded ? "Collapses the text" : "Shows the full text")

            // Outside the toggle button: its source links and rows take their own taps.
            if isExpanded, let research {
                ResearchReadingView(reading: research, onSource: onSource)
                    .transition(.opacity.animation(.soft(0.4)))
            }

            if isExpanded {
                HStack {
                    Spacer()
                    PillButton(title: "Make this my main lens", action: onPromote)
                }
                .transition(.opacity.animation(.soft(0.4)))
            }
        }
        .padding(.horizontal, DS.Space.cardPaddingLarge)
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(radius: DS.Radius.card)
        .animation(.soft(0.35), value: isExpanded)
        .sensoryFeedback(.selection, trigger: isExpanded)
    }
}

#Preview {
    let store = InMemoryDreamStore()
    NavigationStack {
        InterpretationView(viewModel: InterpretationViewModel(
            dreamID: store.dreams[0].id, store: store, appState: .preview(),
            readAloud: MockReadAloudService(), imageSaver: MockImageSaver()))
    }
}
