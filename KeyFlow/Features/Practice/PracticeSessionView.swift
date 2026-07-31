import SwiftUI
import KeyFlowLessons
import KeyFlowDesign
import KeyFlowMusic
import KeyFlowRecognition

struct PracticeSessionView: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.dismiss) private var dismiss

    let score: Score
    let libraryItem: LibraryItem?

    @State private var config = PracticeConfig()
    @State private var pressedNotes: Set<Int> = []
    @State private var showSettings = false
    @State private var showCelebration = false
    @State private var previousFeedback: [UUID: NoteFeedback] = [:]

    var body: some View {
        VStack(spacing: 0) {
            practiceHeader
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
                pressedNotes: pressedNotes
            )
            .padding(.horizontal)

            practiceControls
        }
        .onAppear { setup() }
        .onDisappear { teardown() }
        .onChange(of: appState.lessonEngine.noteFeedback) { _, newFeedback in
            handleFeedbackChange(newFeedback)
        }
        .onChange(of: appState.lessonEngine.state) { _, newState in
            if newState == .finished {
                showCelebration = true
            }
        }
        .overlay {
            if showCelebration {
                CelebrationOverlay(
                    accuracy: appState.lessonEngine.accuracy,
                    onDismiss: { dismiss() }
                )
            }
        }
        .sheet(isPresented: $showSettings) {
            PracticeSettingsView(config: $config)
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

            VStack {
                Text(score.title)
                    .font(KeyFlowTypography.title)
                ListeningIndicator(
                    isListening: appState.recognition.isListening,
                    inputLevel: appState.recognition.audioEngineRef.inputLevel,
                    source: appState.recognition.activeSource?.rawValue
                )
            }
            .frame(maxWidth: .infinity)

            HStack(spacing: 16) {
                StreakBadge(streak: appState.lessonEngine.streak)
                AccuracyRing(accuracy: appState.lessonEngine.accuracy, size: 50)
            }

            Button { showSettings = true } label: {
                Image(systemName: "slider.horizontal.3")
            }
            .accessibilityLabel("Practice settings")
        }
        .padding()
    }

    private var practiceControls: some View {
        HStack(spacing: 24) {
            Button {
                if appState.lessonEngine.state == .playing {
                    appState.lessonEngine.pause()
                } else {
                    appState.lessonEngine.resume()
                }
            } label: {
                Image(systemName: appState.lessonEngine.state == .playing ? "pause.circle.fill" : "play.circle.fill")
                    .font(.system(size: 56))
            }
            .accessibilityLabel(appState.lessonEngine.state == .playing ? "Pause" : "Play")
        }
        .padding(.vertical, 16)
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

    private func setup() {
        var cfg = config
        _ = cfg.apply(to: score)
        appState.lessonEngine.load(score: score, config: cfg)
        previousFeedback = appState.lessonEngine.noteFeedback

        appState.recognition.onNoteEvent = { [weak appState] event in
            guard let appState else { return }
            if event.phase == .attack {
                pressedNotes.insert(event.pitch)
            } else if event.phase == .release {
                pressedNotes.remove(event.pitch)
            }
            appState.lessonEngine.processNote(event)
        }

        Task {
            try? await appState.recognition.start()
            appState.lessonEngine.start()
        }
    }

    private func teardown() {
        appState.recognition.stop()
        appState.lessonEngine.stop()
        appState.recognition.onNoteEvent = nil
    }
}

struct PracticeSettingsView: View {
    @Binding var config: PracticeConfig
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
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
