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
    @Published public private(set) var isCalibrating = false
    @Published public private(set) var lastCalibratedNoiseFloor: Float?

    public var onNoteEvent: ((NoteEvent) -> Void)?

    #if canImport(AVFoundation)
    private var audioEngine: AVAudioEngine?
    #endif
    private let recognizer: PolyphonicRecognizer
    private var sampleRate: Double = 44100
    private let bufferSize: Int = 512
    private let processingQueue = DispatchQueue(label: "com.keyflow.audio.recognition", qos: .userInteractive)
    private var pendingWork = false
    private var calibrationSamples: [Float] = []
    private var calibrationContinuation: CheckedContinuation<Float, Never>?
    private var calibrationDeadline: Date?
    private var suppressNoteEvents = false
    private static let noiseFloorKey = "keyflow.noiseFloor"

    public init() {
        recognizer = PolyphonicRecognizer(sampleRate: sampleRate, bufferSize: bufferSize)
        if UserDefaults.standard.object(forKey: Self.noiseFloorKey) != nil {
            let stored = UserDefaults.standard.float(forKey: Self.noiseFloorKey)
            if stored > 0 {
                recognizer.seedNoiseFloor(stored)
                lastCalibratedNoiseFloor = stored
            }
        }
        recognizer.onNoteEvent = { [weak self] event in
            Task { @MainActor in
                guard let self, !self.suppressNoteEvents else { return }
                self.onNoteEvent?(event)
            }
        }
    }

    public var currentNoiseFloor: Float {
        recognizer.currentNoiseFloor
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
                self.collectCalibrationSample(rms)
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
        finishCalibrationIfNeeded(with: recognizer.currentNoiseFloor)
        recognizer.reset()
        state = .idle
        inputLevel = 0
        pendingWork = false
    }

    public enum CalibrationOutcome: Sendable {
        case saved(floor: Float)
        case rejectedTooNoisy(measured: Float)
        case unavailable
    }

    /// Sample ambient RMS for a few quiet seconds and seed the noise gate.
    /// Rejects contaminated measurements (talking/notes during the window).
    @discardableResult
    public func calibrateNoiseFloor(duration: TimeInterval = 2.0) async -> CalibrationOutcome {
        guard state == .running else { return .unavailable }
        guard !isCalibrating else {
            if let floor = lastCalibratedNoiseFloor { return .saved(floor: floor) }
            return .unavailable
        }

        isCalibrating = true
        suppressNoteEvents = true
        calibrationSamples = []
        calibrationDeadline = Date().addingTimeInterval(duration)

        let measured = await withCheckedContinuation { (continuation: CheckedContinuation<Float, Never>) in
            calibrationContinuation = continuation
        }

        isCalibrating = false
        suppressNoteEvents = false
        calibrationDeadline = nil
        let samples = calibrationSamples
        calibrationSamples = []

        guard !samples.isEmpty else { return .unavailable }

        let sorted = samples.sorted()
        let median = sorted[sorted.count / 2]
        let p90 = sorted[min(sorted.count - 1, Int(Double(sorted.count) * 0.9))]
        // Contaminated if loud spikes during "stay quiet".
        if p90 > max(median * 4, median + 0.002) || median > 0.004 {
            return .rejectedTooNoisy(measured: p90)
        }

        let seeded = max(median * 1.2, 0.00015)
        recognizer.seedNoiseFloor(seeded)
        lastCalibratedNoiseFloor = seeded
        UserDefaults.standard.set(seeded, forKey: Self.noiseFloorKey)
        return .saved(floor: seeded)
    }

    public func clearNoiseCalibration() {
        UserDefaults.standard.removeObject(forKey: Self.noiseFloorKey)
        lastCalibratedNoiseFloor = nil
        recognizer.clearSeededNoiseFloor()
    }

    private func collectCalibrationSample(_ rms: Float) {
        guard isCalibrating, let deadline = calibrationDeadline else { return }
        calibrationSamples.append(rms)
        guard Date() >= deadline else { return }

        let floor: Float
        if calibrationSamples.isEmpty {
            floor = recognizer.currentNoiseFloor
        } else {
            let sorted = calibrationSamples.sorted()
            floor = sorted[sorted.count / 2]
        }
        finishCalibrationIfNeeded(with: floor)
    }

    private func finishCalibrationIfNeeded(with floor: Float) {
        guard let continuation = calibrationContinuation else { return }
        calibrationContinuation = nil
        continuation.resume(returning: floor)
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
