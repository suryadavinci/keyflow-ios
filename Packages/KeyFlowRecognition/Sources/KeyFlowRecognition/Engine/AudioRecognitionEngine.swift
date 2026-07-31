import Foundation
#if canImport(AVFoundation)
import AVFoundation
#endif

/// Low-latency microphone capture for piano recognition.
@MainActor
public final class AudioRecognitionEngine: ObservableObject {
    public enum State: String, Sendable {
        case idle
        case running
        case permissionDenied
        case failed
    }

    @Published public private(set) var state: State = .idle
    @Published public private(set) var lastLatencyMs: Double = 0
    @Published public private(set) var inputLevel: Float = 0

    public var onNoteEvent: ((NoteEvent) -> Void)?

    #if canImport(AVFoundation)
    private var audioEngine: AVAudioEngine?
    #endif
    private let recognizer: PolyphonicRecognizer
    private var sampleRate: Double = 44100
    private let bufferSize: Int = 512
    private let processingQueue = DispatchQueue(label: "com.keyflow.audio.recognition", qos: .userInteractive)
    private var pendingWork = false

    public init() {
        recognizer = PolyphonicRecognizer(sampleRate: sampleRate, bufferSize: bufferSize)
        recognizer.onNoteEvent = { [weak self] event in
            Task { @MainActor in
                self?.onNoteEvent?(event)
            }
        }
    }

    public func start() async throws {
        #if canImport(AVFoundation)
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker, .allowBluetoothA2DP])
        try session.setPreferredSampleRate(sampleRate)
        try session.setPreferredIOBufferDuration(Double(bufferSize) / sampleRate)
        try session.setActive(true)

        switch session.recordPermission {
        case .granted:
            break
        case .denied:
            state = .permissionDenied
            throw AudioEngineError.permissionDenied
        case .undetermined:
            let granted = await withCheckedContinuation { continuation in
                session.requestRecordPermission { continuation.resume(returning: $0) }
            }
            guard granted else {
                state = .permissionDenied
                throw AudioEngineError.permissionDenied
            }
        @unknown default:
            state = .permissionDenied
            throw AudioEngineError.permissionDenied
        }
        #endif

        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        sampleRate = format.sampleRate
        recognizer.reconfigure(sampleRate: sampleRate)
        recognizer.reset()

        input.installTap(onBus: 0, bufferSize: AVAudioFrameCount(bufferSize), format: format) { [weak self] buffer, _ in
            guard let self else { return }
            guard let channelData = buffer.floatChannelData?[0] else { return }
            let frameCount = Int(buffer.frameLength)
            let samples = Array(UnsafeBufferPointer(start: channelData, count: frameCount))
            let rms = sqrt(samples.reduce(0) { $0 + $1 * $1 } / Float(frameCount))

            Task { @MainActor in
                self.inputLevel = min(1, rms * 12)
            }

            // Drop frame if previous work still running — always process freshest audio.
            guard !self.pendingWork else { return }
            self.pendingWork = true

            self.processingQueue.async { [weak self] in
                guard let self else { return }
                let start = CFAbsoluteTimeGetCurrent()
                self.recognizer.process(samples: samples)
                let latency = (CFAbsoluteTimeGetCurrent() - start) * 1000
                Task { @MainActor in
                    self.lastLatencyMs = latency
                    self.pendingWork = false
                }
            }
        }

        engine.prepare()
        try engine.start()
        audioEngine = engine
        state = .running
        #else
        state = .failed
        throw AudioEngineError.platformUnsupported
        #endif
    }

    public func stop() {
        #if canImport(AVFoundation)
        audioEngine?.inputNode.removeTap(onBus: 0)
        audioEngine?.stop()
        audioEngine = nil
        #endif
        recognizer.reset()
        state = .idle
        inputLevel = 0
        pendingWork = false
    }
}

public enum AudioEngineError: Error, LocalizedError {
    case platformUnsupported
    case permissionDenied

    public var errorDescription: String? {
        switch self {
        case .platformUnsupported: return "Audio engine requires iOS/macOS."
        case .permissionDenied: return "Microphone permission denied."
        }
    }
}
