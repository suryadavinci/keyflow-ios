import Foundation

/// Unified input coordinator — microphone or MIDI, single event stream.
@MainActor
public final class RecognitionCoordinator: ObservableObject {
    public enum InputMode: String, CaseIterable, Sendable, Identifiable {
        case microphone
        case midi

        public var id: String { rawValue }

        public var displayName: String {
            switch self {
            case .microphone: return "Piano (Microphone)"
            case .midi: return "MIDI Keyboard"
            }
        }

        public var iconName: String {
            switch self {
            case .microphone: return "mic.fill"
            case .midi: return "cable.connector"
            }
        }
    }

    public enum ListeningError: Error, LocalizedError {
        case microphonePermissionDenied
        case microphoneUnavailable
        case midiUnavailable

        public var errorDescription: String? {
            switch self {
            case .microphonePermissionDenied:
                return "Microphone access is required to hear your piano. Enable it in Settings."
            case .microphoneUnavailable:
                return "Microphone is unavailable on this device."
            case .midiUnavailable:
                return "No MIDI keyboard detected. Connect a USB keyboard or switch to microphone mode."
            }
        }
    }

    @Published public var inputMode: InputMode {
        didSet {
            UserDefaults.standard.set(inputMode.rawValue, forKey: Self.inputModeKey)
            if oldValue != inputMode {
                Task { await restartListening() }
            }
        }
    }

    @Published public private(set) var activeSource: InputSource?
    @Published public private(set) var isListening = false
    @Published public private(set) var lastError: ListeningError?
    @Published public private(set) var lastDetectedPitch: Int?
    @Published public private(set) var noiseCalibrationMessage: String?

    public var onNoteEvent: ((NoteEvent) -> Void)?

    private let audioEngine = AudioRecognitionEngine()
    private let midiManager = MIDIInputManager()
    private static let inputModeKey = "keyflow.inputMode"
    private var calibrationMessageToken: UUID?

    public init() {
        if let raw = UserDefaults.standard.string(forKey: Self.inputModeKey),
           let mode = InputMode(rawValue: raw) {
            inputMode = mode
        } else {
            inputMode = .microphone
        }

        audioEngine.onNoteEvent = { [weak self] event in
            self?.dispatch(event)
        }
        midiManager.onNoteEvent = { [weak self] event in
            self?.dispatch(event)
        }
    }

    public var audioEngineRef: AudioRecognitionEngine { audioEngine }
    public var midiManagerRef: MIDIInputManager { midiManager }

    public var hasMIDIDevice: Bool {
        midiManager.hasConnectedSource
    }

    /// Start listening using the selected input mode. Safe to call repeatedly.
    @discardableResult
    public func startListening() async -> Bool {
        lastError = nil
        stopEngines()

        switch inputMode {
        case .microphone:
            do {
                try await audioEngine.start()
                guard audioEngine.state == .running else {
                    if audioEngine.state == .permissionDenied {
                        lastError = .microphonePermissionDenied
                    } else {
                        lastError = .microphoneUnavailable
                    }
                    isListening = false
                    activeSource = nil
                    return false
                }
                activeSource = .microphone
                isListening = true
                return true
            } catch {
                lastError = .microphoneUnavailable
                isListening = false
                activeSource = nil
                return false
            }

        case .midi:
            midiManager.start()
            guard midiManager.state == .connected else {
                lastError = .midiUnavailable
                isListening = false
                activeSource = nil
                return false
            }
            activeSource = .midi
            isListening = true
            return true
        }
    }

    public func stopListening() {
        stopEngines()
        isListening = false
        activeSource = nil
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

    public var isCalibratingNoise: Bool {
        audioEngine.isCalibrating
    }

    public var hasNoiseCalibration: Bool {
        audioEngine.lastCalibratedNoiseFloor != nil
    }

    /// Quiet-room measurement for the mic gate. No notes required.
    @discardableResult
    public func calibrateNoiseFloor(duration: TimeInterval = 2.0) async -> Bool {
        guard inputMode == .microphone else {
            noiseCalibrationMessage = "Switch to microphone mode first."
            return false
        }
        if !isListening {
            let started = await startListening()
            guard started else {
                noiseCalibrationMessage = lastError?.localizedDescription ?? "Microphone unavailable."
                return false
            }
        }
        noiseCalibrationMessage = "Stay quiet for 2 seconds…"
        let outcome = await audioEngine.calibrateNoiseFloor(duration: duration)
        switch outcome {
        case .saved:
            noiseCalibrationMessage = "Room noise saved — ready to listen."
            scheduleCalibrationMessageClear(after: 3)
            return true
        case .rejectedTooNoisy:
            noiseCalibrationMessage = "Too much sound during measurement — try again in a quieter moment."
            scheduleCalibrationMessageClear(after: 5)
            return false
        case .unavailable:
            noiseCalibrationMessage = "Couldn’t measure room noise. Check the microphone."
            scheduleCalibrationMessageClear(after: 5)
            return false
        }
    }

    public func clearNoiseCalibration() {
        audioEngine.clearNoiseCalibration()
        noiseCalibrationMessage = "Using automatic noise tracking."
        scheduleCalibrationMessageClear(after: 3)
    }

    private func scheduleCalibrationMessageClear(after seconds: TimeInterval) {
        let token = UUID()
        calibrationMessageToken = token
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard calibrationMessageToken == token else { return }
            noiseCalibrationMessage = nil
        }
    }

    private func stopEngines() {
        audioEngine.stop()
        midiManager.stop()
    }

    private func dispatch(_ event: NoteEvent) {
        guard shouldAccept(event), event.confidence >= 0.42 || event.source == .midi else { return }
        if event.phase == .attack {
            lastDetectedPitch = event.pitch
        }
        onNoteEvent?(event)
    }

    private func shouldAccept(_ event: NoteEvent) -> Bool {
        switch inputMode {
        case .microphone:
            return event.source == .microphone
        case .midi:
            return event.source == .midi
        }
    }
}
