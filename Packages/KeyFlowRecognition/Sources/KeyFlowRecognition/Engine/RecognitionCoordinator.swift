import Foundation

/// Unified input coordinator — microphone or MIDI, single event stream.
@MainActor
public final class RecognitionCoordinator: ObservableObject {
    public enum InputMode: String, CaseIterable, Sendable {
        case microphone
        case midi
        case auto
    }

    @Published public var inputMode: InputMode = .auto
    @Published public private(set) var activeSource: InputSource?
    @Published public private(set) var isListening = false

    public var onNoteEvent: ((NoteEvent) -> Void)?

    private let audioEngine = AudioRecognitionEngine()
    private let midiManager = MIDIInputManager()

    public init() {
        audioEngine.onNoteEvent = { [weak self] event in
            self?.handleEvent(event)
        }
        midiManager.onNoteEvent = { [weak self] event in
            self?.handleEvent(event)
        }
    }

    public var audioEngineRef: AudioRecognitionEngine { audioEngine }
    public var midiManagerRef: MIDIInputManager { midiManager }

    public func start() async throws {
        switch inputMode {
        case .microphone:
            try await audioEngine.start()
            activeSource = .microphone
        case .midi:
            midiManager.start()
            activeSource = .midi
        case .auto:
            midiManager.start()
            if midiManager.state == .connected {
                activeSource = .midi
            } else {
                try await audioEngine.start()
                activeSource = .microphone
            }
        }
        isListening = true
    }

    public func stop() {
        audioEngine.stop()
        midiManager.stop()
        isListening = false
        activeSource = nil
    }

    private func handleEvent(_ event: NoteEvent) {
        // In auto mode, prefer MIDI once connected
        if inputMode == .auto && event.source == .microphone && midiManager.state == .connected {
            return
        }
        onNoteEvent?(event)
    }
}
