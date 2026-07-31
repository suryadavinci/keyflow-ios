import XCTest
@testable import KeyFlowRecognition

final class YINPitchDetectorTests: XCTestCase {
    let sampleRate = 44100.0
    lazy var detector = YINPitchDetector(sampleRate: sampleRate)

    func testDetectsMiddleC() {
        let frequency = 261.63 // C4
        let samples = generateSine(frequency: frequency, duration: 0.1)
        let result = detector.detect(in: samples)
        XCTAssertNotNil(result)
        let pitch = NoteEvent.pitch(from: result!.frequency)
        XCTAssertEqual(pitch, 60, "Expected C4 (MIDI 60), got \(pitch)")
        XCTAssertGreaterThan(result!.confidence, 0.3)
    }

    func testDetectsA440() {
        let samples = generateSine(frequency: 440.0, duration: 0.1)
        let result = detector.detect(in: samples)
        XCTAssertNotNil(result)
        XCTAssertEqual(NoteEvent.pitch(from: result!.frequency), 69)
    }

    func testRejectsSilence() {
        let samples = [Float](repeating: 0, count: 2048)
        let result = detector.detect(in: samples)
        if let result {
            XCTAssertLessThan(result.confidence, 0.5)
        }
    }

    func testDetectsLowA() {
        let samples = generateSine(frequency: 27.5, duration: 0.2)
        let result = detector.detect(in: samples)
        XCTAssertNotNil(result)
        XCTAssertEqual(NoteEvent.pitch(from: result!.frequency), 21, "Expected A0")
    }

    private func generateSine(frequency: Double, duration: Double) -> [Float] {
        let count = Int(sampleRate * duration)
        return (0..<count).map { i in
            Float(sin(2 * .pi * frequency * Double(i) / sampleRate))
        }
    }
}

final class HarmonicAnalyzerTests: XCTestCase {
    func testDetectsSingleNote() {
        let analyzer = HarmonicAnalyzer()
        let samples = generatePianoLikeTone(frequency: 261.63)
        let peaks = analyzer.analyze(samples: samples, maxNotes: 3)
        XCTAssertFalse(peaks.isEmpty)
        XCTAssertTrue(peaks.contains { $0.pitch == 60 })
    }

    func testDetectsChord() {
        let analyzer = HarmonicAnalyzer()
        let c = generatePianoLikeTone(frequency: 261.63)
        let e = generatePianoLikeTone(frequency: 329.63)
        let g = generatePianoLikeTone(frequency: 392.0)
        let combined = zip(zip(c, e), g).map { Float($0.0.0 + $0.0.1 + $0.1) * 0.33 }
        let peaks = analyzer.analyze(samples: combined, maxNotes: 6)
        let pitches = Set(peaks.map(\.pitch))
        XCTAssertTrue(pitches.contains(60) || pitches.contains(64) || pitches.contains(67),
                      "Expected C major chord notes, got \(pitches)")
    }

    func testWeakFundamentalMiddleCIsNotC5() {
        let analyzer = HarmonicAnalyzer(sampleRate: 44100, fftSize: 4096)
        let samples = BenchmarkFixtures.weakFundamentalTone(frequency: 261.63, sampleCount: 4096)
        let peaks = analyzer.analyze(samples: samples, maxNotes: 4)
        XCTAssertFalse(peaks.isEmpty, "Expected peaks for weak-fundamental C4")
        XCTAssertEqual(peaks[0].pitch, 60, "Top peak should be C4 (60), got \(peaks[0].pitch) \(NoteEvent.noteName(for: peaks[0].pitch))")
        XCTAssertFalse(peaks.contains { $0.pitch == 72 }, "Must not report C5 as a competing peak")
    }

    func testWeakFundamentalNearbyNotes() {
        let analyzer = HarmonicAnalyzer(sampleRate: 44100, fftSize: 4096)
        let cases: [(Double, Int)] = [
            (220.0, 57),
            (246.94, 59),
            (261.63, 60),
            (293.66, 62),
            (329.63, 64),
        ]
        for (freq, expected) in cases {
            let samples = BenchmarkFixtures.weakFundamentalTone(frequency: freq, sampleCount: 4096)
            let peaks = analyzer.analyze(samples: samples, maxNotes: 3)
            XCTAssertFalse(peaks.isEmpty, "No peaks for \(expected)")
            XCTAssertEqual(
                peaks[0].pitch,
                expected,
                "Expected MIDI \(expected), got \(peaks[0].pitch) for \(freq) Hz"
            )
        }
    }

    func testRejectsNoiseOnlyBuffer() {
        let analyzer = HarmonicAnalyzer(sampleRate: 44100, fftSize: 4096)
        let noise = (0..<4096).map { _ in Float.random(in: -0.02...0.02) }
        let peaks = analyzer.analyze(samples: noise, maxNotes: 4)
        XCTAssertTrue(peaks.isEmpty, "Noise-only audio should not invent notes, got \(peaks.map(\.pitch))")
    }

    func testWeakFundamentalSurvivesModerateNoise() {
        let analyzer = HarmonicAnalyzer(sampleRate: 44100, fftSize: 4096)
        var samples = BenchmarkFixtures.weakFundamentalTone(frequency: 261.63, sampleCount: 4096, amplitude: 0.6)
        samples = BenchmarkFixtures.addWhiteNoise(to: samples, amplitude: 0.03)
        let peaks = analyzer.analyze(samples: samples, maxNotes: 3)
        XCTAssertFalse(peaks.isEmpty)
        XCTAssertEqual(peaks[0].pitch, 60, "Noisy weak C4 should still top-rank as 60, got \(peaks[0].pitch)")
    }

    private func generatePianoLikeTone(frequency: Double, sampleRate: Double = 44100) -> [Float] {
        let count = 4096
        return (0..<count).map { i in
            let t = Double(i) / sampleRate
            let fundamental = sin(2 * .pi * frequency * t)
            let h2 = 0.5 * sin(2 * .pi * frequency * 2 * t)
            let h3 = 0.25 * sin(2 * .pi * frequency * 3 * t)
            return Float(fundamental + h2 + h3) * 0.5
        }
    }
}

final class OctaveRefereeTests: XCTestCase {
    func testYINCorrectsOctaveUpHarmonicPeak() {
        let yin = YINResult(frequency: 261.63, confidence: 0.85)
        let corrected = PolyphonicRecognizer.applyYINOctaveReferee(
            detections: [(72, 0.9, 0.7)],
            yin: yin
        )
        XCTAssertEqual(corrected.count, 1)
        XCTAssertEqual(corrected[0].pitch, 60)
    }

    func testYINLeavesMatchingPitchAlone() {
        let yin = YINResult(frequency: 261.63, confidence: 0.8)
        let corrected = PolyphonicRecognizer.applyYINOctaveReferee(
            detections: [(60, 0.85, 0.7)],
            yin: yin
        )
        XCTAssertEqual(corrected[0].pitch, 60)
    }

    func testYINWrongOctaveDoesNotUndoHarmonicFold() {
        // Harmonic analyzer already chose C4; YIN wrongly locked to H2 (C5).
        let yin = YINResult(frequency: 523.25, confidence: 0.9)
        let corrected = PolyphonicRecognizer.applyYINOctaveReferee(
            detections: [(60, 0.88, 0.7)],
            yin: yin
        )
        XCTAssertEqual(corrected[0].pitch, 60, "YIN must not raise octave back to C5")
    }

    func testEndToEndWeakFundamentalMiddleC() {
        let recognizer = PolyphonicRecognizer(sampleRate: 44100, bufferSize: 512)
        let tone = BenchmarkFixtures.weakFundamentalTone(
            frequency: 261.63,
            sampleCount: Int(44100 * 0.55),
            amplitude: 0.55
        )
        let silence = BenchmarkFixtures.silence(duration: 0.08)
        let events = recognizer.analyzeRecording(samples: silence + tone + silence)
        let attacks = events.filter { $0.phase == .attack }.map(\.pitch)
        XCTAssertFalse(attacks.isEmpty, "Expected an attack for weak-fundamental C4")
        XCTAssertEqual(attacks.first, 60, "End-to-end should hear C4, got \(attacks)")
        XCTAssertFalse(attacks.contains(72), "Must not attack on C5")
    }
}

final class NoiseGateTests: XCTestCase {
    func testSeedSurvivesReset() {
        var gate = NoiseGate()
        gate.seed(noiseFloor: 0.002)
        XCTAssertEqual(gate.noiseFloor, 0.002, accuracy: 0.00001)
        gate.reset()
        XCTAssertEqual(gate.noiseFloor, 0.002, accuracy: 0.00001)
    }

    func testClearSeedRestoresDefault() {
        var gate = NoiseGate()
        gate.seed(noiseFloor: 0.003)
        gate.clearSeed()
        XCTAssertNil(gate.seededFloor)
        XCTAssertEqual(gate.noiseFloor, 0.00015, accuracy: 0.00001)
    }

    func testSilenceKeepsGateClosed() {
        var gate = NoiseGate(noiseFloor: 0.001, openMultiplier: 3.0, minimumThreshold: 0.0003)
        let silence = [Float](repeating: 0.0001, count: 512)
        let result = gate.process(samples: silence)
        XCTAssertFalse(result.isOpen)
    }

    func testSeededFloorClampsAdaptation() {
        var gate = NoiseGate(adaptationRate: 1.0)
        gate.seed(noiseFloor: 0.002)
        // Huge quiet reading would otherwise collapse the floor.
        _ = gate.process(samples: [Float](repeating: 0, count: 512))
        XCTAssertGreaterThanOrEqual(gate.noiseFloor, 0.002 * 0.85 - 0.00001)
    }
}

final class NoteTrackerTests: XCTestCase {
    func testAttackAndRelease() {
        let tracker = NoteTracker(sampleRate: 44100)
        let events = tracker.update(
            detectedPitches: [(60, 0.9, 0.8)],
            isOnset: true,
            timestamp: 0.0,
            overallEnergy: 0.5
        )
        XCTAssertEqual(events.count, 1)
        XCTAssertEqual(events[0].phase, .attack)
        XCTAssertEqual(events[0].pitch, 60)

        let release = tracker.update(
            detectedPitches: [],
            isOnset: false,
            timestamp: 0.2,
            overallEnergy: 0.001
        )
        XCTAssertTrue(release.contains { $0.phase == .release && $0.pitch == 60 })
    }

    func testSustainHeuristicAfterEnergyDecay() {
        let tracker = NoteTracker(sampleRate: 44100)
        _ = tracker.update(
            detectedPitches: [(60, 0.85, 0.8)],
            isOnset: true,
            timestamp: 0.0,
            overallEnergy: 0.6
        )

        let sustain = tracker.update(
            detectedPitches: [(60, 0.8, 0.7)],
            isOnset: false,
            timestamp: 0.02,
            overallEnergy: 0.25
        )
        XCTAssertTrue(sustain.contains { $0.phase == .sustain && $0.pitch == 60 })
    }
}

final class RecognitionBenchmarkTests: XCTestCase {
    func testMonophonicMelodyAccuracy() {
        let recognizer = PolyphonicRecognizer(sampleRate: 44100, bufferSize: 512)
        let melody = [60, 62, 64, 65, 67]
        let allSamples = BenchmarkFixtures.monophonicMelody(pitches: melody)

        let events = recognizer.analyzeRecording(samples: allSamples)
        let detectedPitches = BenchmarkFixtures.attackPitches(from: events)
        let recall = BenchmarkFixtures.recall(detected: detectedPitches, expected: melody)

        XCTAssertGreaterThanOrEqual(recall, 0.6, "Monophonic recall \(recall) below threshold; detected=\(detectedPitches.sorted()) expected=\(melody)")
    }

    func testCMajorChordAccuracy() {
        let recognizer = PolyphonicRecognizer(sampleRate: 44100, bufferSize: 512)
        let expected: Set<Int> = [60, 64, 67]
        let samples = BenchmarkFixtures.chord(pitches: Array(expected), duration: 0.6)

        let events = recognizer.analyzeRecording(samples: samples)
        let detected = BenchmarkFixtures.attackPitches(from: events)
        let metrics = BenchmarkFixtures.ChordAccuracy(expected: expected, detected: detected)

        XCTAssertGreaterThan(metrics.recall, 0.55, "Chord recall \(metrics.recall) below threshold; detected=\(detected.sorted()) expected=\(expected.sorted())")
        XCTAssertGreaterThan(metrics.f1, 0.45, "Chord F1 \(metrics.f1) below threshold; precision=\(metrics.precision) recall=\(metrics.recall) detected=\(detected.sorted())")
    }

    func testChordProgressionAccuracy() {
        let recognizer = PolyphonicRecognizer(sampleRate: 44100, bufferSize: 512)
        let chords: [[Int]] = [[60, 64, 67], [65, 69, 72], [67, 71, 74]]
        let expectedPitches = Set(chords.flatMap { $0 })
        let samples = BenchmarkFixtures.chordProgression(chords: chords)

        let events = recognizer.analyzeRecording(samples: samples)
        let detected = BenchmarkFixtures.attackPitches(from: events)
        let metrics = BenchmarkFixtures.ChordAccuracy(expected: expectedPitches, detected: detected)

        XCTAssertGreaterThan(metrics.recall, 0.45, "Progression recall \(metrics.recall) below threshold")
        XCTAssertGreaterThan(metrics.precision, 0.28, "Progression precision \(metrics.precision) below threshold")
    }

    func testNoisyMiddleCStillRecognized() {
        let recognizer = PolyphonicRecognizer(sampleRate: 44100, bufferSize: 512)
        recognizer.seedNoiseFloor(0.001)
        let tone = BenchmarkFixtures.weakFundamentalTone(
            frequency: 261.63,
            sampleCount: Int(44100 * 0.5),
            amplitude: 0.7
        )
        let noisy = BenchmarkFixtures.addWhiteNoise(to: tone, amplitude: 0.025)
        let samples = BenchmarkFixtures.silence(duration: 0.1) + noisy + BenchmarkFixtures.silence(duration: 0.1)
        let events = recognizer.analyzeRecording(samples: samples)
        let attacks = BenchmarkFixtures.attackPitches(from: events)
        XCTAssertTrue(attacks.contains(60), "Noisy C4 should be recognized, got \(attacks)")
        XCTAssertFalse(attacks.contains(72), "Noisy C4 must not become C5, got \(attacks)")
    }
}

final class AnalysisRingBufferTests: XCTestCase {
    func testAccumulatesFullWindow() {
        var buffer = AnalysisRingBuffer(windowSize: 8, hopSize: 2)
        buffer.reset(prefill: false)
        XCTAssertNil(buffer.append([1, 2]))
        XCTAssertNil(buffer.append([3, 4]))
        let window = buffer.append([5, 6, 7, 8])
        XCTAssertEqual(window?.count, 8)
    }

    func testSlidesWindowOnSubsequentHops() {
        var buffer = AnalysisRingBuffer(windowSize: 4, hopSize: 2)
        buffer.reset(prefill: false)
        _ = buffer.append([1, 2, 3, 4])
        let second = buffer.append([5, 6])
        XCTAssertEqual(second, [3, 4, 5, 6])
    }
}
