import SwiftUI
import KeyFlowRecognition
import KeyFlowDesign

/// Microphone listening status card shown across Learn, Practice, and Profile.
public struct ListeningStatusCard: View {
    @ObservedObject public var recognition: RecognitionCoordinator
    public var allowToggle: Bool

    public init(recognition: RecognitionCoordinator, allowToggle: Bool = false) {
        self.recognition = recognition
        self.allowToggle = allowToggle
    }

    public var body: some View {
        Group {
            if allowToggle {
                Button(action: { Task { await recognition.toggleListening() } }) {
                    cardContent
                }
                .buttonStyle(.plain)
            } else {
                cardContent
            }
        }
        .accessibilityLabel(statusTitle)
    }

    private var cardContent: some View {
            HStack(spacing: 12) {
                Circle()
                    .fill(recognition.isListening ? KeyFlowColors.correct : Color.gray.opacity(0.5))
                    .frame(width: 10, height: 10)

                VStack(alignment: .leading, spacing: 2) {
                    Text(statusTitle)
                        .font(KeyFlowTypography.title3)
                        .foregroundStyle(.primary)
                    Text(statusSubtitle)
                        .font(KeyFlowTypography.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                if recognition.isListening {
                    LevelMeter(level: recognition.audioEngineRef.inputLevel)
                }

                Image(systemName: recognition.isListening ? "waveform.circle.fill" : "mic.circle")
                    .font(.title2)
                    .foregroundStyle(KeyFlowColors.primary)
            }
            .padding(14)
            .background(KeyFlowColors.surface)
            .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private var statusTitle: String {
        if recognition.isListening {
            return "Listening to your piano"
        }
        return "Microphone paused — enable in Profile"
    }

    private var statusSubtitle: String {
        if let error = recognition.lastError {
            return error.localizedDescription
        }
        if let pitch = recognition.lastDetectedPitch, recognition.isListening {
            return "Heard: \(NoteEvent.noteName(for: pitch))"
        }
        return "Piano (Microphone)"
    }
}
