import Foundation
#if canImport(AVFoundation)
import AVFoundation
#endif

/// Generates metronome click schedules and optional audio playback during practice.
public struct MetronomeClickGenerator: Sendable {
    public enum Accent: String, Sendable, Equatable {
        case downbeat
        case beat
    }

    public struct Click: Sendable, Equatable {
        public let time: TimeInterval
        public let beatIndex: Int
        public let accent: Accent

        public init(time: TimeInterval, beatIndex: Int, accent: Accent) {
            self.time = time
            self.beatIndex = beatIndex
            self.accent = accent
        }
    }

    public init() {}

    /// Schedules metronome clicks for a score-time window.
    public static func scheduledClicks(
        tempo: Double,
        beatsPerMeasure: Int,
        from startTime: TimeInterval = 0,
        until endTime: TimeInterval
    ) -> [Click] {
        guard tempo > 0, endTime > startTime else { return [] }

        let beatDuration = 60.0 / tempo
        let firstBeat = Int(ceil(startTime / beatDuration - 1e-9))
        let lastBeat = Int(floor((endTime - 1e-9) / beatDuration))
        guard firstBeat <= lastBeat else { return [] }

        return (firstBeat...lastBeat).map { beatIndex in
            let accent: Accent = beatIndex % beatsPerMeasure == 0 ? .downbeat : .beat
            return Click(
                time: Double(beatIndex) * beatDuration,
                beatIndex: beatIndex,
                accent: accent
            )
        }
    }

    /// Generates a short sine-burst click sample suitable for AVAudio playback.
    public static func generateClickSample(
        sampleRate: Double = 44_100,
        accent: Accent = .beat,
        duration: TimeInterval = 0.03
    ) -> [Float] {
        let frequency = accent == .downbeat ? 1_200.0 : 880.0
        let amplitude: Float = accent == .downbeat ? 0.55 : 0.35
        let sampleCount = max(1, Int(sampleRate * duration))

        return (0..<sampleCount).map { index in
            let t = Double(index) / sampleRate
            let envelope = exp(-t * 90.0)
            return Float(sin(2 * .pi * frequency * t) * envelope) * amplitude
        }
    }
}

/// Tracks beat boundaries during playback and emits click events.
@MainActor
public final class MetronomeScheduler: ObservableObject {
    public private(set) var lastEmittedBeat: Int = -1
    public var onClick: ((MetronomeClickGenerator.Click) -> Void)?

    public init() {}

    public func reset() {
        lastEmittedBeat = -1
    }

    /// Call on each engine tick; returns newly crossed beats since the last call.
    @discardableResult
    public func advance(
        playheadTime: TimeInterval,
        tempo: Double,
        beatsPerMeasure: Int,
        enabled: Bool
    ) -> [MetronomeClickGenerator.Click] {
        guard enabled, tempo > 0, playheadTime >= 0 else { return [] }

        let beatDuration = 60.0 / tempo
        let currentBeat = Int(floor(playheadTime / beatDuration + 1e-9))
        guard currentBeat > lastEmittedBeat else { return [] }

        let startBeat = max(0, lastEmittedBeat + 1)
        let clicks = (startBeat...currentBeat).map { beatIndex in
            MetronomeClickGenerator.Click(
                time: Double(beatIndex) * beatDuration,
                beatIndex: beatIndex,
                accent: beatIndex % beatsPerMeasure == 0 ? .downbeat : .beat
            )
        }

        lastEmittedBeat = currentBeat
        clicks.forEach { onClick?($0) }
        return clicks
    }
}

#if canImport(AVFoundation)
/// Plays metronome clicks using pre-generated PCM buffers.
@MainActor
public final class MetronomeClickPlayer {
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private var downbeatBuffer: AVAudioPCMBuffer?
    private var beatBuffer: AVAudioPCMBuffer?
    private var isRunning = false

    public init(sampleRate: Double = 44_100) {
        let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)!
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)

        downbeatBuffer = makeBuffer(
            samples: MetronomeClickGenerator.generateClickSample(sampleRate: sampleRate, accent: .downbeat),
            format: format
        )
        beatBuffer = makeBuffer(
            samples: MetronomeClickGenerator.generateClickSample(sampleRate: sampleRate, accent: .beat),
            format: format
        )
    }

    public func start() throws {
        guard !isRunning else { return }
        try engine.start()
        player.play()
        isRunning = true
    }

    public func stop() {
        player.stop()
        engine.stop()
        isRunning = false
    }

    public func play(_ click: MetronomeClickGenerator.Click) {
        let buffer = click.accent == .downbeat ? downbeatBuffer : beatBuffer
        guard let buffer else { return }
        player.scheduleBuffer(buffer, completionHandler: nil)
    }

    private func makeBuffer(samples: [Float], format: AVAudioFormat) -> AVAudioPCMBuffer? {
        guard let buffer = AVAudioPCMBuffer(
            pcmFormat: format,
            frameCapacity: AVAudioFrameCount(samples.count)
        ) else { return nil }

        buffer.frameLength = AVAudioFrameCount(samples.count)
        samples.enumerated().forEach { index, sample in
            buffer.floatChannelData?[0][index] = sample
        }
        return buffer
    }
}
#endif
