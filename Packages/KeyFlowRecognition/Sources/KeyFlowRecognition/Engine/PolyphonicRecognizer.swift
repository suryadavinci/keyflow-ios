import Foundation

/// Polyphonic piano note recognition from audio buffers.
public final class PolyphonicRecognizer: @unchecked Sendable {
    public let sampleRate: Double
    public let bufferSize: Int
    public let analysisWindowSize: Int

    private let yinDetector: YINPitchDetector
    private var onsetDetector: OnsetDetector
    private let noteTracker: NoteTracker
    private let harmonicAnalyzer: HarmonicAnalyzer
    private var noiseGate: NoiseGate
    private var ringBuffer: AnalysisRingBuffer

    private var sampleTime: TimeInterval = 0
    private let lock = NSLock()

    public var onNoteEvent: ((NoteEvent) -> Void)?

    public init(
        sampleRate: Double = 44100,
        bufferSize: Int = 512,
        analysisWindowSize: Int = 4096
    ) {
        self.sampleRate = sampleRate
        self.bufferSize = bufferSize
        self.analysisWindowSize = analysisWindowSize
        self.yinDetector = YINPitchDetector(sampleRate: sampleRate)
        self.onsetDetector = OnsetDetector(sampleRate: sampleRate, fftSize: 2048, hopSize: bufferSize)
        self.noteTracker = NoteTracker(sampleRate: sampleRate)
        self.harmonicAnalyzer = HarmonicAnalyzer(sampleRate: sampleRate, fftSize: analysisWindowSize)
        self.noiseGate = NoiseGate()
        self.ringBuffer = AnalysisRingBuffer(windowSize: analysisWindowSize, hopSize: bufferSize)
    }

    public func reset() {
        lock.lock()
        defer { lock.unlock() }
        sampleTime = 0
        onsetDetector.reset()
        noteTracker.reset()
        noiseGate.reset()
        ringBuffer.reset()
    }

    /// Process an audio buffer and emit note events via callback.
    public func process(samples: [Float]) {
        lock.lock()
        defer { lock.unlock() }

        let timestamp = sampleTime
        sampleTime += Double(samples.count) / sampleRate

        // Adaptive noise gate on hop-sized buffer
        let gate = noiseGate.process(samples: samples)
        guard gate.isOpen else {
            let releases = noteTracker.processSilence(timestamp: timestamp)
            releases.forEach { onNoteEvent?($0) }
            return
        }

        guard let window = ringBuffer.append(samples) else { return }

        let rms = gate.rms
        let onset = onsetDetector.process(samples: window, timestamp: timestamp)

        // Full-window analysis for polyphonic pitch and YIN bass coverage
        let peaks = harmonicAnalyzer.analyze(samples: window, maxNotes: 6)
        let yinResult = yinDetector.detect(in: window)

        // Merge YIN fundamental with harmonic peaks
        var detectedPitches: [(pitch: Int, confidence: Float, velocity: Float)] = []

        for peak in peaks {
            detectedPitches.append((peak.pitch, peak.confidence, peak.velocity))
        }

        if let yin = yinResult {
            let pitch = NoteEvent.pitch(from: yin.frequency)
            if !detectedPitches.contains(where: { $0.pitch == pitch }) {
                detectedPitches.append((pitch, yin.confidence, rms * 10))
            }
        }

        // Normalize velocity
        for i in 0..<detectedPitches.count {
            detectedPitches[i].velocity = min(1, detectedPitches[i].velocity)
        }

        let events = noteTracker.update(
            detectedPitches: detectedPitches,
            isOnset: onset.isOnset,
            timestamp: timestamp,
            overallEnergy: rms
        )

        for event in events {
            onNoteEvent?(event)
        }
    }

    /// Offline analysis for benchmark testing.
    public func analyzeRecording(samples: [Float]) -> [NoteEvent] {
        reset()
        var events: [NoteEvent] = []
        onNoteEvent = { events.append($0) }

        var offset = 0
        while offset + bufferSize <= samples.count {
            let buffer = Array(samples[offset..<(offset + bufferSize)])
            process(samples: buffer)
            offset += bufferSize
        }

        onNoteEvent = nil
        return events
    }
}

/// Tracks note attack/sustain/release across frames.
public final class NoteTracker: @unchecked Sendable {
    private struct ActiveNote {
        var pitch: Int
        var velocity: Float
        var startTime: TimeInterval
        var lastSeen: TimeInterval
        var confidence: Float
        var phase: NotePhase
        var peakEnergy: Float
        var sustainFrames: Int
    }

    private var activeNotes: [Int: ActiveNote] = [:]
    private let sampleRate: Double
    private let releaseTimeout: TimeInterval
    private let sustainTimeout: TimeInterval
    private let attackMinDuration: TimeInterval
    private let sustainEnergyDecayRatio: Float

    public init(
        sampleRate: Double,
        releaseTimeout: TimeInterval = 0.15,
        sustainTimeout: TimeInterval = 2.0,
        attackMinDuration: TimeInterval = 0.012,
        sustainEnergyDecayRatio: Float = 0.35
    ) {
        self.sampleRate = sampleRate
        self.releaseTimeout = releaseTimeout
        self.sustainTimeout = sustainTimeout
        self.attackMinDuration = attackMinDuration
        self.sustainEnergyDecayRatio = sustainEnergyDecayRatio
    }

    public func reset() {
        activeNotes = [:]
    }

    public func processSilence(timestamp: TimeInterval) -> [NoteEvent] {
        releaseStaleNotes(currentPitches: [], timestamp: timestamp)
    }

    public func update(
        detectedPitches: [(pitch: Int, confidence: Float, velocity: Float)],
        isOnset: Bool,
        timestamp: TimeInterval,
        overallEnergy: Float
    ) -> [NoteEvent] {
        var events: [NoteEvent] = []
        let currentPitches = Set(detectedPitches.map(\.pitch))

        for detection in detectedPitches {
            if let existing = activeNotes[detection.pitch] {
                var note = existing
                note.lastSeen = timestamp
                note.confidence = max(note.confidence, detection.confidence)
                note.velocity = max(note.velocity, detection.velocity)
                note.peakEnergy = max(note.peakEnergy, overallEnergy)
                note.sustainFrames += 1

                if note.phase == .attack && shouldEnterSustain(
                    note: note,
                    detection: detection,
                    overallEnergy: overallEnergy,
                    timestamp: timestamp
                ) {
                    note.phase = .sustain
                    events.append(makeEvent(note: note, phase: .sustain))
                }
                activeNotes[detection.pitch] = note
            } else if isOnset || detection.confidence > 0.5 {
                let note = ActiveNote(
                    pitch: detection.pitch,
                    velocity: detection.velocity,
                    startTime: timestamp,
                    lastSeen: timestamp,
                    confidence: detection.confidence,
                    phase: .attack,
                    peakEnergy: overallEnergy,
                    sustainFrames: 0
                )
                activeNotes[detection.pitch] = note
                events.append(makeEvent(note: note, phase: .attack))
            }
        }

        events += releaseStaleNotes(currentPitches: currentPitches, timestamp: timestamp)
        return events
    }

    /// Microphone sustain heuristic: harmonic confidence persists while RMS decays from the attack peak.
    private func shouldEnterSustain(
        note: ActiveNote,
        detection: (pitch: Int, confidence: Float, velocity: Float),
        overallEnergy: Float,
        timestamp: TimeInterval
    ) -> Bool {
        let attackDuration = timestamp - note.startTime
        guard attackDuration >= attackMinDuration else { return false }

        let energyDecayed = note.peakEnergy > 0
            && overallEnergy <= note.peakEnergy * (1 - sustainEnergyDecayRatio)
        let harmonicStable = detection.confidence >= note.confidence * 0.65
        let framesStable = note.sustainFrames >= 1

        return harmonicStable && (energyDecayed || framesStable)
    }

    private func releaseStaleNotes(currentPitches: Set<Int>, timestamp: TimeInterval) -> [NoteEvent] {
        var events: [NoteEvent] = []
        var toRemove: [Int] = []

        for (pitch, note) in activeNotes {
            if currentPitches.contains(pitch) { continue }
            let gap = timestamp - note.lastSeen
            if gap > releaseTimeout {
                events.append(makeEvent(note: note, phase: .release))
                toRemove.append(pitch)
            }
        }

        for pitch in toRemove {
            activeNotes.removeValue(forKey: pitch)
        }

        // Force release very old notes
        for (pitch, note) in activeNotes where timestamp - note.startTime > sustainTimeout {
            events.append(makeEvent(note: note, phase: .release))
            activeNotes.removeValue(forKey: pitch)
        }

        return events
    }

    private func makeEvent(note: ActiveNote, phase: NotePhase) -> NoteEvent {
        NoteEvent(
            pitch: note.pitch,
            velocity: note.velocity,
            timestamp: phase == .release ? note.lastSeen : note.startTime,
            phase: phase,
            source: .microphone,
            confidence: note.confidence
        )
    }
}
