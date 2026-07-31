import SwiftUI
import KeyFlowLessons
import KeyFlowDesign
import KeyFlowMusic
import KeyFlowRecognition

struct PracticeSessionView: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.dismiss) private var dismiss

    let score: Score
    let libraryItem: CatalogItem?

    @State private var config = PracticeConfig()
    @State private var showSettings = false
    @State private var showCelebration = false
    @State private var previousFeedback: [UUID: NoteFeedback] = [:]
    @State private var sessionID = UUID()
    @State private var showCountdown = false

    var body: some View {
        VStack(spacing: 0) {
            practiceHeader

            if showCountdown {
                countdownBanner
            }

            ScrollingSheetMusicView(
                score: score,
                playheadTime: Binding(
                    get: { appState.lessonEngine.playheadTime },
                    set: { _ in }
                ),
                feedback: Binding(
                    get: { appState.lessonEngine.noteFeedback },
                    set: { _ in }
                ),
                handFilter: config.handFilter
            )
            .frame(maxHeight: .infinity)

            PianoKeyboardView(
                highlightedNotes: Set(score.notes.map(\.pitch)),
                pressedNotes: appState.pressedNotes,
                onKeyPress: { pitch, isDown in
                    let event = NoteEvent(
                        pitch: pitch,
                        velocity: isDown ? 0.85 : 0,
                        timestamp: CFAbsoluteTimeGetCurrent(),
                        phase: isDown ? .attack : .release,
                        source: appState.recognition.activeSource ?? .microphone,
                        confidence: 1.0
                    )
                    appState.handleScreenPianoNote(event)
                }
            )
            .padding(.horizontal)

            practiceControls
        }
        .onAppear { beginSession() }
        .onDisappear { endSession() }
        .onChange(of: appState.lessonEngine.noteFeedback) { _, newFeedback in
            handleFeedbackChange(newFeedback)
        }
        .onChange(of: appState.lessonEngine.state) { _, newState in
            showCountdown = newState == .countdown
            if newState == .finished {
                showCelebration = true
            }
        }
        .overlay {
            if showCelebration {
                CelebrationOverlay(
                    accuracy: appState.lessonEngine.accuracy,
                    onDismiss: { dismiss() },
                    onPlayAgain: {
                        showCelebration = false
                        appState.lessonEngine.replay()
                    }
                )
            }
        }
        .sheet(isPresented: $showSettings) {
            PracticeSettingsView(config: $config) {
                appState.lessonEngine.applyConfig(config)
            }
        }
    }

    private var practiceHeader: some View {
        HStack {
            Button { dismiss() } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.title2)
                    .foregroundStyle(.secondary)
            }
            .accessibilityLabel("Close")

            VStack(spacing: 4) {
                Text(score.title)
                    .font(KeyFlowTypography.title)
                    .lineLimit(1)
                ListeningStatusCard(recognition: appState.recognition)
                if appState.recognition.inputMode == .microphone {
                    Button {
                        Task { _ = await appState.recognition.calibrateNoiseFloor() }
                    } label: {
                        Text(appState.recognition.isCalibratingNoise ? "Stay quiet…" : "Notes sound wrong? Measure room noise")
                            .font(KeyFlowTypography.caption)
                    }
                    .disabled(appState.recognition.isCalibratingNoise)

                    if let message = appState.recognition.noiseCalibrationMessage {
                        Text(message)
                            .font(KeyFlowTypography.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                }
            }
            .frame(maxWidth: .infinity)

            HStack(spacing: 12) {
                StreakBadge(streak: appState.lessonEngine.streak)
                AccuracyRing(accuracy: appState.lessonEngine.accuracy, size: 44)
            }

            Button { showSettings = true } label: {
                Image(systemName: "slider.horizontal.3")
            }
            .accessibilityLabel("Practice settings")
        }
        .padding()
    }

    private var countdownBanner: some View {
        Text("Get ready…")
            .font(KeyFlowTypography.title3)
            .foregroundStyle(KeyFlowColors.primary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(KeyFlowColors.primary.opacity(0.1))
    }

    private var practiceControls: some View {
        HStack(spacing: 32) {
            Button(action: { appState.lessonEngine.togglePlayback() }) {
                Image(systemName: playButtonIcon)
                    .font(.system(size: 56))
                    .foregroundStyle(KeyFlowColors.primary)
            }
            .disabled(appState.lessonEngine.state == .countdown)
            .accessibilityLabel(playButtonLabel)
        }
        .padding(.vertical, 16)
    }

    private var playButtonIcon: String {
        switch appState.lessonEngine.state {
        case .playing: return "pause.circle.fill"
        case .countdown: return "hourglass.circle"
        default: return "play.circle.fill"
        }
    }

    private var playButtonLabel: String {
        switch appState.lessonEngine.state {
        case .playing: return "Pause"
        case .finished, .idle: return "Play again"
        default: return "Play"
        }
    }

    private func handleFeedbackChange(_ newFeedback: [UUID: NoteFeedback]) {
        for (id, feedback) in newFeedback {
            guard previousFeedback[id] == .pending || previousFeedback[id] == nil else { continue }
            guard feedback != .pending else { continue }

            switch feedback {
            case .correct, .early:
                KeyFlowHaptics.play(.success)
            case .wrong, .missed:
                KeyFlowHaptics.play(.error)
            case .late:
                KeyFlowHaptics.play(.light)
            case .pending:
                break
            }
        }
        previousFeedback = newFeedback
    }

    private func beginSession() {
        let id = UUID()
        sessionID = id

        var cfg = config
        _ = cfg.apply(to: score)
        appState.lessonEngine.load(score: score, config: cfg)
        previousFeedback = appState.lessonEngine.noteFeedback

        appState.practiceNoteHandler = { event in
            appState.lessonEngine.processNote(event)
        }

        appState.lessonEngine.start()
    }

    private func endSession() {
        appState.practiceNoteHandler = nil
        appState.lessonEngine.stop()
        // Microphone keeps listening — do NOT stop recognition here.
    }
}

struct PracticeSettingsView: View {
    @Binding var config: PracticeConfig
    var onApply: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Tempo") {
                    HStack {
                        Text("Speed")
                        Slider(value: $config.tempoMultiplier, in: 0.5...1.25, step: 0.05)
                        Text("\(Int(config.tempoMultiplier * 100))%")
                            .monospacedDigit()
                    }
                }

                Section("Practice Mode") {
                    Toggle("Auto-pause on mistake", isOn: $config.autoPause)
                    Toggle("Wait for correct note", isOn: $config.waitMode)
                    Toggle("Metronome", isOn: $config.metronomeEnabled)
                }

                Section("Hand Isolation") {
                    Picker("Hand", selection: $config.handFilter) {
                        Text("Both").tag(Hand?.none)
                        Text("Right Hand").tag(Hand?.some(.right))
                        Text("Left Hand").tag(Hand?.some(.left))
                    }
                }
            }
            .navigationTitle("Practice Settings")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        onApply()
                        dismiss()
                    }
                }
            }
        }
    }
}
