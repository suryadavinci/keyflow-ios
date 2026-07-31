import Foundation
@testable import KeyFlowRecognition

/// Synthetic audio fixtures for recognition benchmarks.
enum BenchmarkFixtures {
    static let sampleRate = 44100.0

    struct ChordAccuracy {
        let expected: Set<Int>
        let detected: Set<Int>
        let precision: Double
        let recall: Double
        let f1: Double

        init(expected: Set<Int>, detected: Set<Int>) {
            self.expected = expected
            self.detected = detected
            let truePositives = expected.intersection(detected).count
            precision = detected.isEmpty ? 0 : Double(truePositives) / Double(detected.count)
            recall = expected.isEmpty ? 0 : Double(truePositives) / Double(expected.count)
            if precision + recall > 0 {
                f1 = 2 * precision * recall / (precision + recall)
            } else {
                f1 = 0
            }
        }
    }

    static func pianoLikeTone(frequency: Double, sampleCount: Int = 4096, amplitude: Float = 0.5) -> [Float] {
        (0..<sampleCount).map { i in
            let t = Double(i) / sampleRate
            let fundamental = sin(2 * .pi * frequency * t)
            let h2 = 0.5 * sin(2 * .pi * frequency * 2 * t)
            let h3 = 0.25 * sin(2 * .pi * frequency * 3 * t)
            let h4 = 0.125 * sin(2 * .pi * frequency * 4 * t)
            return Float(fundamental + h2 + h3 + h4) * amplitude
        }
    }

    /// Acoustic-piano-like mid register: weak fundamental, strong 2nd harmonic.
    static func weakFundamentalTone(
        frequency: Double,
        sampleCount: Int = 4096,
        amplitude: Float = 0.55,
        fundamentalWeight: Double = 0.25,
        secondHarmonicWeight: Double = 1.0,
        thirdHarmonicWeight: Double = 0.65,
        fourthHarmonicWeight: Double = 0.4
    ) -> [Float] {
        (0..<sampleCount).map { i in
            let t = Double(i) / sampleRate
            let h1 = fundamentalWeight * sin(2 * .pi * frequency * t)
            let h2 = secondHarmonicWeight * sin(2 * .pi * frequency * 2 * t)
            let h3 = thirdHarmonicWeight * sin(2 * .pi * frequency * 3 * t)
            let h4 = fourthHarmonicWeight * sin(2 * .pi * frequency * 4 * t)
            return Float(h1 + h2 + h3 + h4) * amplitude
        }
    }

    static func addWhiteNoise(to samples: [Float], amplitude: Float) -> [Float] {
        samples.map { sample in
            sample + Float.random(in: -amplitude...amplitude)
        }
    }

    static func sineTone(frequency: Double, duration: Double, amplitude: Float = 0.7) -> [Float] {
        let count = Int(sampleRate * duration)
        return (0..<count).map { i in
            Float(sin(2 * .pi * frequency * Double(i) / sampleRate)) * amplitude
        }
    }

    static func silence(duration: Double) -> [Float] {
        [Float](repeating: 0, count: Int(sampleRate * duration))
    }

    static func combine(_ tones: [[Float]], normalize: Bool = true) -> [Float] {
        guard let longest = tones.map(\.count).max(), longest > 0 else { return [] }
        var combined = [Float](repeating: 0, count: longest)
        let scale = normalize ? Float(1.0 / Double(max(1, tones.count))) : 1
        for tone in tones {
            for i in 0..<min(tone.count, longest) {
                combined[i] += tone[i] * scale
            }
        }
        return combined
    }

    static func monophonicMelody(
        pitches: [Int],
        noteDuration: Double = 0.3,
        gapDuration: Double = 0.05
    ) -> [Float] {
        var samples: [Float] = []
        for pitch in pitches {
            let freq = NoteEvent.frequency(for: pitch)
            samples += sineTone(frequency: freq, duration: noteDuration)
            samples += silence(duration: gapDuration)
        }
        return samples
    }

    static func chord(
        pitches: [Int],
        duration: Double = 0.5,
        amplitude: Float = 0.45
    ) -> [Float] {
        let tones = pitches.map { pitch in
            pianoLikeTone(
                frequency: NoteEvent.frequency(for: pitch),
                sampleCount: Int(sampleRate * duration),
                amplitude: amplitude
            )
        }
        return combine(tones)
    }

    static func chordProgression(
        chords: [[Int]],
        chordDuration: Double = 0.45,
        gapDuration: Double = 0.08
    ) -> [Float] {
        var samples: [Float] = []
        for pitches in chords {
            samples += chord(pitches: pitches, duration: chordDuration)
            samples += silence(duration: gapDuration)
        }
        return samples
    }

    static func attackPitches(from events: [NoteEvent]) -> Set<Int> {
        Set(events.filter { $0.phase == .attack }.map(\.pitch))
    }

    static func recall(detected: Set<Int>, expected: [Int]) -> Double {
        guard !expected.isEmpty else { return 0 }
        let correct = expected.filter { detected.contains($0) }.count
        return Double(correct) / Double(expected.count)
    }
}
