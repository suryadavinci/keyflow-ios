import Foundation

/// Polyphonic piano note recognition from audio buffers.
public final class PolyphonicRecognizer: @unchecked Sendable {
    public private(set) var sampleRate: Double
    public let bufferSize: Int
    public let analysisWindowSize: Int

    private var yinDetector: YINPitchDetector
    private var onsetDetector: OnsetDetector
    private let noteTracker: NoteTracker
    private var harmonicAnalyzer: HarmonicAnalyzer
    private var noiseGate: NoiseGate
    private var ringBuffer: AnalysisRingBuffer
    private var pitchStabilizer: PitchStabilizer
    private var lastOnsetTime: TimeInterval = -1
    private let onsetRefractory: TimeInterval = 0.06
    private var stabilizerWindowOpenUntil: TimeInterval = -1
    private let stabilizerWindowDuration: TimeInterval = 0.08
    /// Minimum SNR (rms / gate threshold) before trusting pitch detections.
    private let minimumSNR: Float = 1.35

    private var sampleTime: TimeInterval = 0
    private let lock = NSLock()
    /// After a true onset, briefly allow new chord tones without re-triggering onset.
    private var chordLatchUntil: TimeInterval = -1
    private let chordLatchDuration: TimeInterval = 0.1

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
        self.onsetDetector = OnsetDetector(sampleRate: sampleRate, fftSize: analysisWindowSize, hopSize: bufferSize, threshold: 0.5)
        self.noteTracker = NoteTracker(sampleRate: sampleRate)
        self.harmonicAnalyzer = HarmonicAnalyzer(sampleRate: sampleRate, fftSize: analysisWindowSize)
        self.noiseGate = NoiseGate(holdDurationMs: 150, sampleRate: sampleRate, hopSize: bufferSize)
        self.ringBuffer = AnalysisRingBuffer(windowSize: analysisWindowSize, hopSize: bufferSize)
        self.pitchStabilizer = PitchStabilizer(requiredFrames: 2, minConfidence: 0.45)
    }

    public var currentNoiseFloor: Float {
        lock.lock()
        defer { lock.unlock() }
        return noiseGate.noiseFloor
    }

    /// Apply a quiet-room noise measurement so the gate survives resets.
    public func seedNoiseFloor(_ floor: Float) {
        lock.lock()
        defer { lock.unlock() }
        noiseGate.seed(noiseFloor: floor)
    }

    public func clearSeededNoiseFloor() {
        lock.lock()
        defer { lock.unlock() }
        noiseGate.clearSeed()
    }

    public func reconfigure(sampleRate: Double) {
        lock.lock()
        defer { lock.unlock() }
        guard abs(self.sampleRate - sampleRate) > 1 else { return }
        let seeded = noiseGate.seededFloor
        self.sampleRate = sampleRate
        yinDetector = YINPitchDetector(sampleRate: sampleRate)
        onsetDetector = OnsetDetector(sampleRate: sampleRate, fftSize: analysisWindowSize, hopSize: bufferSize, threshold: 0.5)
        harmonicAnalyzer = HarmonicAnalyzer(sampleRate: sampleRate, fftSize: analysisWindowSize)
        noiseGate = NoiseGate(holdDurationMs: 150, sampleRate: sampleRate, hopSize: bufferSize)
        if let seeded {
            noiseGate.seed(noiseFloor: seeded)
        }
        ringBuffer.reset(prefill: true)
        noteTracker.reset()
        pitchStabilizer.reset()
        sampleTime = 0
        lastOnsetTime = -1
    }

    public func reset() {
        lock.lock()
        defer { lock.unlock() }
        sampleTime = 0
        onsetDetector.reset()
        noteTracker.reset()
        noiseGate.reset()
        ringBuffer.reset(prefill: true)
        pitchStabilizer.reset()
        lastOnsetTime = -1
        stabilizerWindowOpenUntil = -1
        chordLatchUntil = -1
    }

    public func process(samples: [Float]) {
        lock.lock()
        defer { lock.unlock() }

        let timestamp = sampleTime
        sampleTime += Double(samples.count) / sampleRate

        guard let window = ringBuffer.append(samples) else { return }

        // Gate on full window energy for stability.
        let windowRMS = NoiseGate.rms(of: window)
        let hopGate = noiseGate.process(samples: samples)
        let gateOpen = hopGate.isOpen && windowRMS > hopGate.threshold
        let snr = hopGate.threshold > 1e-8 ? windowRMS / hopGate.threshold : 0

        if !gateOpen || snr < minimumSNR {
            pitchStabilizer.clearConfirmed()
            stabilizerWindowOpenUntil = -1
            let releases = noteTracker.processSilence(timestamp: timestamp)
            releases.forEach { onNoteEvent?($0) }
            return
        }

        var isOnset = onsetDetector.process(samples: window, timestamp: timestamp).isOnset
        if isOnset && timestamp - lastOnsetTime < onsetRefractory {
            isOnset = false
        }
        if isOnset {
            lastOnsetTime = timestamp
            stabilizerWindowOpenUntil = timestamp + stabilizerWindowDuration
            chordLatchUntil = timestamp + chordLatchDuration
        }

        let stabilizerOnset = isOnset || timestamp < stabilizerWindowOpenUntil

        var detectedPitches: [(pitch: Int, confidence: Float, velocity: Float)] = []
        let peaks = harmonicAnalyzer.analyze(samples: window, maxNotes: 6)
        for peak in peaks {
            // In noisier conditions, demand higher peak confidence.
            let noiseScale = min(1.2, max(0.7, snr / 3))
            let adjustedConfidence = peak.confidence * Float(noiseScale)
            detectedPitches.append((peak.pitch, min(1, adjustedConfidence), peak.velocity))
        }

        // Drop unreliable deep-bass ghosts (coarse FFT bins + chord partials).
        detectedPitches = detectedPitches.filter { $0.pitch >= 48 }

        // YIN always runs for monophonic octave arbitration (and as empty-peak fallback).
        let yinResult: YINResult? = {
            guard let yin = yinDetector.detect(in: window), yin.confidence >= 0.45 else { return nil }
            return yin
        }()

        if detectedPitches.isEmpty {
            if stabilizerOnset, let yin = yinResult {
                let pitch = NoteEvent.pitch(from: yin.frequency)
                if pitch >= 48 {
                    detectedPitches.append((pitch, yin.confidence, min(1, windowRMS * 10)))
                }
            }
        } else if detectedPitches.count == 1 {
            detectedPitches = Self.applyYINOctaveReferee(
                detections: detectedPitches,
                yin: yinResult
            )
        } else if let yin = yinResult, let best = detectedPitches.max(by: { $0.confidence < $1.confidence }) {
            // Polyphonic: only octave-correct the dominant peak; leave other chord tones alone.
            let head = Self.applyYINOctaveReferee(detections: [best], yin: yin)
            let rest = detectedPitches.filter { $0.pitch != best.pitch }
            detectedPitches = head + rest
        }

        // Polyphonic chords bypass single-note stabilizer; monophonic uses confirmation frames.
        if detectedPitches.count >= 2 {
            let ranked = detectedPitches.sorted { $0.1 > $1.1 }
            let peakConfidence = ranked[0].1
            detectedPitches = ranked
                .prefix(3)
                .filter { $0.1 >= max(peakConfidence * 0.55, 0.4) }
            // Within the post-onset latch, allow late chord tones without forcing a new onset
            // every frame (which previously created false attacks from partial flicker).
            if timestamp < chordLatchUntil {
                detectedPitches = detectedPitches.map { pitch in
                    (pitch.pitch, max(pitch.confidence, 0.51), pitch.velocity)
                }
            }
        } else if let confirmed = pitchStabilizer.process(
            pitches: detectedPitches,
            isOnset: stabilizerOnset,
            gateOpen: gateOpen
        ) {
            detectedPitches = [(confirmed.pitch, confirmed.confidence, confirmed.velocity)]
            isOnset = true
        } else if !stabilizerOnset {
            // During sustain: only update existing active notes, don't create new ones.
            detectedPitches = detectedPitches.filter { p in
                noteTracker.isTracking(pitch: p.pitch) && p.confidence >= 0.4
            }
        } else {
            // Onset but not yet confirmed — don't emit yet.
            detectedPitches = []
        }

        let events = noteTracker.update(
            detectedPitches: detectedPitches,
            isOnset: isOnset,
            timestamp: timestamp,
            overallEnergy: windowRMS
        )

        for event in events where event.confidence >= 0.35 {
            onNoteEvent?(event)
        }
    }

    /// Align harmonic peaks to YIN F0 when they share a pitch class but disagree on octave.
    /// Never raise the octave solely because YIN says so — acoustic piano YIN often locks to H2.
    static func applyYINOctaveReferee(
        detections: [(pitch: Int, confidence: Float, velocity: Float)],
        yin: YINResult?
    ) -> [(pitch: Int, confidence: Float, velocity: Float)] {
        guard let yin else { return detections }
        var yinPitch = NoteEvent.pitch(from: yin.frequency)
        // Keep referee inside the supported mic range (C3+).
        while yinPitch < 48 { yinPitch += 12 }
        while yinPitch > 108 { yinPitch -= 12 }
        guard yin.confidence >= 0.45 else { return detections }

        if detections.count == 1 {
            let peak = detections[0]
            if abs(peak.pitch - yinPitch) <= 1 {
                return [(peak.pitch, max(peak.confidence, yin.confidence), peak.velocity)]
            }
            if Self.samePitchClass(peak.pitch, yinPitch) {
                let aligned = Self.nearestOctave(of: peak.pitch, to: yinPitch)
                // Only trust YIN when it moves pitch down (fixes C5→C4), never up.
                if aligned < peak.pitch {
                    return [(aligned, max(peak.confidence, yin.confidence * 0.95), peak.velocity)]
                }
                return [peak]
            }
            // Strong YIN disagreement: only replace when YIN is lower (octave-down correction).
            if yin.confidence > peak.confidence + 0.2, yinPitch < peak.pitch, samePitchClass(yinPitch, peak.pitch) {
                return [(yinPitch, yin.confidence, peak.velocity)]
            }
            return detections
        }

        return detections.map { peak in
            guard Self.samePitchClass(peak.pitch, yinPitch) else { return peak }
            let aligned = Self.nearestOctave(of: peak.pitch, to: yinPitch)
            if aligned < peak.pitch {
                return (aligned, max(peak.confidence, yin.confidence * 0.9), peak.velocity)
            }
            return peak
        }
    }

    static func samePitchClass(_ a: Int, _ b: Int) -> Bool {
        ((a % 12) + 12) % 12 == ((b % 12) + 12) % 12
    }

    static func nearestOctave(of pitch: Int, to reference: Int) -> Int {
        var best = pitch
        var bestDist = abs(pitch - reference)
        for shift in -3...3 {
            let candidate = pitch + shift * 12
            guard candidate >= 21 && candidate <= 108 else { continue }
            let dist = abs(candidate - reference)
            if dist < bestDist {
                best = candidate
                bestDist = dist
            }
        }
        return best
    }

    public func analyzeRecording(samples: [Float]) -> [NoteEvent] {
        reset()
        var events: [NoteEvent] = []
        onNoteEvent = { events.append($0) }
        var offset = 0
        while offset + bufferSize <= samples.count {
            process(samples: Array(samples[offset..<(offset + bufferSize)]))
            offset += bufferSize
        }
        onNoteEvent = nil
        return events
    }
}

/// Tracks note attack/sustain/release with pitch stickiness.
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
    private let releaseTimeout: TimeInterval
    private let sustainTimeout: TimeInterval
    private let attackMinDuration: TimeInterval
    private let sustainEnergyDecayRatio: Float

    public init(
        sampleRate: Double,
        releaseTimeout: TimeInterval = 0.15,
        sustainTimeout: TimeInterval = 6.0,
        attackMinDuration: TimeInterval = 0.012,
        sustainEnergyDecayRatio: Float = 0.35
    ) {
        self.releaseTimeout = releaseTimeout
        self.sustainTimeout = sustainTimeout
        self.attackMinDuration = attackMinDuration
        self.sustainEnergyDecayRatio = sustainEnergyDecayRatio
    }

    public func reset() { activeNotes = [:] }

    public func isTracking(pitch: Int) -> Bool {
        activeNotes[pitch] != nil || activeNotes.keys.contains(where: { abs($0 - pitch) <= 1 })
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
        var currentPitches = Set<Int>()

        for detection in detectedPitches {
            let matchedPitch = matchActivePitch(detection.pitch)
            let pitchKey = matchedPitch ?? detection.pitch
            currentPitches.insert(pitchKey)

            if let existingPitch = matchedPitch, var note = activeNotes[existingPitch] {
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
                activeNotes[existingPitch] = note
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

    private func matchActivePitch(_ pitch: Int) -> Int? {
        if activeNotes[pitch] != nil { return pitch }
        return activeNotes.keys.first { abs($0 - pitch) <= 1 }
    }

    private func releaseStaleNotes(currentPitches: Set<Int>, timestamp: TimeInterval) -> [NoteEvent] {
        var events: [NoteEvent] = []
        var toRemove: [Int] = []

        for (pitch, note) in activeNotes {
            let stillActive = currentPitches.contains(pitch)
                || currentPitches.contains(where: { abs($0 - pitch) <= 1 })
            if stillActive { continue }

            if timestamp - note.lastSeen > releaseTimeout {
                events.append(makeEvent(note: note, phase: .release))
                toRemove.append(pitch)
            }
        }

        for pitch in toRemove { activeNotes.removeValue(forKey: pitch) }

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
