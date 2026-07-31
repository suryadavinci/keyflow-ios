import Foundation

/// Harmonic peak analysis with piano-aware rejection of noise and partials.
public struct HarmonicAnalyzer: Sendable {
    public let sampleRate: Double
    public let fftSize: Int
    private let fft: VDSPFFT

    public init(sampleRate: Double = 44100, fftSize: Int = 4096) {
        self.sampleRate = sampleRate
        self.fftSize = fftSize
        self.fft = VDSPFFT(fftSize: fftSize)
    }

    public struct Peak: Sendable {
        public let pitch: Int
        public let confidence: Float
        public let velocity: Float
    }

    public func analyze(samples: [Float], maxNotes: Int = 4) -> [Peak] {
        let magnitudes = fft.magnitudes(from: samples, hannWindow: true)
        let binFreq = sampleRate / Double(fftSize)

        // Absolute noise floor from median magnitude in piano range.
        let pianoBins = magnitudes.enumerated().filter { i, _ in
            let freq = Double(i) * binFreq
            return freq >= 27 && freq <= 4200
        }.map(\.element).sorted()
        let noiseFloor = pianoBins.isEmpty ? 0.0001 : pianoBins[pianoBins.count / 2]
        let signalThreshold = max(noiseFloor * 6, 0.002)

        var scores: [(pitch: Int, score: Float, fundamental: Float)] = []

        for pitch in 28...96 { // Focus on typical learning range C2–C7
            let fundamental = NoteEvent.frequency(for: pitch)
            let fundBin = fundamental / binFreq
            let fundMag = interpolatedMagnitude(magnitudes: magnitudes, bin: fundBin)

            guard fundMag > signalThreshold else { continue }

            var harmonicSum: Float = 0
            var weightSum: Float = 0
            for harmonic in 1...6 {
                let freq = fundamental * Double(harmonic)
                if freq > sampleRate / 2 { break }
                let mag = interpolatedMagnitude(magnitudes: magnitudes, bin: freq / binFreq)
                let weight = 1.0 / Float(harmonic)
                harmonicSum += mag * weight
                weightSum += weight
            }

            guard weightSum > 0 else { continue }
            let avgHarmonic = harmonicSum / weightSum

            // Reject peaks that are mostly a single partial (not piano-like).
            let harmonicRatio = fundMag / max(avgHarmonic, 1e-8)
            guard harmonicRatio > 0.25 else { continue }

            let score = fundMag * harmonicRatio
            if score > signalThreshold {
                scores.append((pitch, score, fundMag))
            }
        }

        guard !scores.isEmpty else { return [] }

        let maxScore = scores.map(\.score).max() ?? 1
        scores.sort { $0.score > $1.score }

        var peaks: [Peak] = []
        for candidate in scores {
            // Must be within 40% of strongest peak.
            guard candidate.score >= maxScore * 0.4 else { continue }
            let tooClose = peaks.contains { abs($0.pitch - candidate.pitch) < 3 }
            if !tooClose {
                let confidence = min(1, candidate.score / max(maxScore, signalThreshold))
                let velocity = min(1, candidate.fundamental * 8)
                peaks.append(Peak(pitch: candidate.pitch, confidence: confidence, velocity: velocity))
            }
            if peaks.count >= maxNotes { break }
        }

        return peaks.filter { $0.confidence >= 0.4 }
    }

    private func interpolatedMagnitude(magnitudes: [Float], bin: Double) -> Float {
        let b = Int(bin)
        guard b > 0 && b < magnitudes.count - 1 else {
            let idx = max(0, min(magnitudes.count - 1, b))
            return magnitudes[idx]
        }
        let frac = Float(bin - Double(b))
        let s0 = magnitudes[b - 1]
        let s1 = magnitudes[b]
        let s2 = magnitudes[b + 1]
        let denom = s0 - 2 * s1 + s2
        if abs(denom) < 1e-8 { return s1 }
        let delta = 0.5 * (s0 - s2) / denom
        let refined = b + Int(round(delta))
        return magnitudes[max(0, min(magnitudes.count - 1, refined))]
    }
}
