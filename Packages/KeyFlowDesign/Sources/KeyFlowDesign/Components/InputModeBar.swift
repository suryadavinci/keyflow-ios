import SwiftUI
import KeyFlowRecognition
import KeyFlowDesign

/// Persistent input source picker — microphone (default) or MIDI keyboard.
public struct InputModeBar: View {
    @ObservedObject public var recognition: RecognitionCoordinator
    public var compact: Bool

    public init(recognition: RecognitionCoordinator, compact: Bool = false) {
        self.recognition = recognition
        self.compact = compact
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: compact ? 8 : 12) {
            if !compact {
                Text("Input Source")
                    .font(KeyFlowTypography.caption)
                    .foregroundStyle(.secondary)
            }

            Picker("Input Source", selection: $recognition.inputMode) {
                ForEach(RecognitionCoordinator.InputMode.allCases) { mode in
                    Label(mode.displayName, systemImage: mode.iconName)
                        .tag(mode)
                }
            }
            .pickerStyle(.segmented)

            ListeningStatusCard(recognition: recognition, allowToggle: false)
        }
    }
}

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
            .padding(compactPadding)
            .background(KeyFlowColors.surface)
            .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private var compactPadding: CGFloat { 14 }

    private var statusTitle: String {
        if recognition.isListening {
            switch recognition.activeSource {
            case .microphone: return "Listening to your piano"
            case .midi: return "MIDI keyboard connected"
            case .none: return "Listening"
            }
        }
        return "Microphone paused — enable in Profile"
    }

    private var statusSubtitle: String {
        if recognition.isCalibratingNoise {
            return "Stay quiet — measuring room noise"
        }
        if let message = recognition.noiseCalibrationMessage, !recognition.isListening || message.contains("Too much") || message.contains("saved") {
            // Surface fresh calibration outcome even while listening.
            if message.contains("saved") || message.contains("Too much") || message.contains("Couldn’t") || message.contains("Switch") {
                return message
            }
        }
        if let error = recognition.lastError {
            return error.localizedDescription
        }
        if recognition.inputMode == .midi && !recognition.hasMIDIDevice {
            return "No MIDI keyboard found — switch to microphone mode"
        }
        if let pitch = recognition.lastDetectedPitch, recognition.isListening {
            let heard = "Heard: \(NoteEvent.noteName(for: pitch))"
            if recognition.hasNoiseCalibration {
                return heard
            }
            return "\(heard) · Measure room noise if this seems wrong"
        }
        if recognition.inputMode == .microphone, recognition.isListening {
            return recognition.hasNoiseCalibration
                ? "Microphone ready"
                : "Hearing odd notes? Measure room noise"
        }
        return recognition.inputMode.displayName
    }
}
