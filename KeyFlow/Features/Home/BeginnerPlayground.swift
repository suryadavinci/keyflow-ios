import SwiftUI
import KeyFlowDesign
import KeyFlowRecognition

/// Instant fun for beginners — play Middle C and get immediate feedback.
struct BeginnerPlayground: View {
    @EnvironmentObject var appState: AppState
    @State private var targetPitch = 60 // Middle C
    @State private var hitCount = 0
    @State private var showSuccess = false

    private let targetName = "Middle C"

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Image(systemName: "sparkles")
                    .foregroundStyle(KeyFlowColors.accent)
                Text("Try it now!")
                    .font(KeyFlowTypography.title)
                Spacer()
            }

            Text("Play Middle C on your piano")
                .font(KeyFlowTypography.body)

            ZStack {
                Circle()
                    .fill(showSuccess ? KeyFlowColors.correct.opacity(0.2) : KeyFlowColors.surface)
                    .frame(width: 100, height: 100)
                Text(currentNoteDisplay)
                    .font(.system(size: 36, weight: .bold, design: .rounded))
                    .foregroundStyle(showSuccess ? KeyFlowColors.correct : KeyFlowColors.primary)
                    .animation(.spring(duration: 0.3), value: appState.stableDisplayPitch)
            }

            PianoKeyboardView(
                highlightedNotes: [targetPitch],
                pressedNotes: appState.pressedNotes,
                range: 48...72
            )
            .frame(height: 100)

            if showSuccess {
                Label("Nice! You played Middle C", systemImage: "checkmark.circle.fill")
                    .font(KeyFlowTypography.caption)
                    .foregroundStyle(KeyFlowColors.correct)
                    .transition(.scale.combined(with: .opacity))
            } else if appState.recognition.isListening {
                Text("Listening… play any key to start")
                    .font(KeyFlowTypography.caption)
                    .foregroundStyle(.secondary)
            }

            KeyFlowButton("Start First Lesson", icon: "play.fill") {
                appState.requestFirstLesson = true
            }
        }
        .padding()
        .background(KeyFlowColors.surface)
        .clipShape(RoundedRectangle(cornerRadius: 20))
        .onChange(of: appState.stableDisplayPitch) { _, pitch in
            guard let pitch else { return }
            if pitch == targetPitch {
                withAnimation { showSuccess = true }
                hitCount += 1
                KeyFlowHaptics.play(.success)
            }
        }
    }

    private var currentNoteDisplay: String {
        if let pitch = appState.stableDisplayPitch {
            return NoteEvent.noteName(for: pitch)
        }
        return "—"
    }
}
