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
        // May return low confidence or nil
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
    /// Benchmark: monophonic melody recognition accuracy on synthetic signal.
    func testMonophonicMelodyAccuracy() {
        let recognizer = PolyphonicRecognizer(sampleRate: 44100, bufferSize: 512)
        let melody = [60, 62, 64, 65, 67]
        let allSamples = BenchmarkFixtures.monophonicMelody(pitches: melody)

        let events = recognizer.analyzeRecording(samples: allSamples)
        let detectedPitches = BenchmarkFixtures.attackPitches(from: events)
        let recall = BenchmarkFixtures.recall(detected: detectedPitches, expected: melody)

        XCTAssertGreaterThanOrEqual(recall, 0.6, "Monophonic recall \(recall) below threshold")
    }

    func testCMajorChordAccuracy() {
        let recognizer = PolyphonicRecognizer(sampleRate: 44100, bufferSize: 512)
        let expected: Set<Int> = [60, 64, 67]
        let samples = BenchmarkFixtures.chord(pitches: Array(expected), duration: 0.6)

        let events = recognizer.analyzeRecording(samples: samples)
        let detected = BenchmarkFixtures.attackPitches(from: events)
        let metrics = BenchmarkFixtures.ChordAccuracy(expected: expected, detected: detected)

        XCTAssertGreaterThan(metrics.recall, 0.55, "Chord recall \(metrics.recall) below threshold")
        XCTAssertGreaterThan(metrics.f1, 0.45, "Chord F1 \(metrics.f1) below threshold")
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
