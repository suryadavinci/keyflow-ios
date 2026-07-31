import Foundation

/// Microphone recognition coordinator — single NoteEvent stream from audio input.
@MainActor
public final class RecognitionCoordinator: ObservableObject {
    public enum ListeningError: Error, LocalizedError {
        case microphonePermissionDenied
        case microphoneUnavailable

        public var errorDescription: String? {
            switch self {
            case .microphonePermissionDenied:
                return "Microphone access is required to hear your piano. Enable it in Settings."
            case .microphoneUnavailable:
                return "Microphone is unavailable on this device."
            }
        }
    }

    @Published public private(set) var isListening = false
    @Published public private(set) var lastError: ListeningError?
    @Published public private(set) var lastDetectedPitch: Int?

    public var onNoteEvent: ((NoteEvent) -> Void)?

    private let audioEngine = AudioRecognitionEngine()
    private static let inputModeKey = "keyflow.inputMode"

    public init() {
        // Clear any legacy MIDI input-mode preference from earlier app versions.
        UserDefaults.standard.removeObject(forKey: Self.inputModeKey)

        audioEngine.onNoteEvent = { [weak self] event in
            self?.dispatch(event)
        }
    }

    public var audioEngineRef: AudioRecognitionEngine { audioEngine }

    /// Start listening via the microphone. Safe to call repeatedly.
    @discardableResult
    public func startListening() async -> Bool {
        lastError = nil
        audioEngine.stop()

        do {
            try await audioEngine.start()
            guard audioEngine.state == .running else {
                if audioEngine.state == .permissionDenied {
                    lastError = .microphonePermissionDenied
                } else {
                    lastError = .microphoneUnavailable
                }
                isListening = false
                return false
            }
            isListening = true
            return true
        } catch {
            lastError = .microphoneUnavailable
            isListening = false
            return false
        }
    }

    public func stopListening() {
        audioEngine.stop()
        isListening = false
    }

    public func restartListening() async {
        _ = await startListening()
    }

    public func toggleListening() async {
        if isListening {
            stopListening()
        } else {
            _ = await startListening()
        }
    }

    private func dispatch(_ event: NoteEvent) {
        guard event.source == .microphone, event.confidence >= 0.4 else { return }
        if event.phase == .attack {
            lastDetectedPitch = event.pitch
        }
        onNoteEvent?(event)
    }
}
