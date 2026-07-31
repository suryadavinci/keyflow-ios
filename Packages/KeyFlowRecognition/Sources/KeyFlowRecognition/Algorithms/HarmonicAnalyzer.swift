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

        let pianoBins = magnitudes.enumerated().filter { i, _ in
            let freq = Double(i) * binFreq
            return freq >= 27 && freq <= 4200
        }.map(\.element).sorted()
        let noiseFloor = pianoBins.isEmpty ? 0.0001 : pianoBins[pianoBins.count / 2]
        let signalThreshold = max(noiseFloor * 3, 0.0005)

        var scores: [(pitch: Int, score: Float, fundamental: Float)] = []

        for pitch in 21...108 {
            let fundamental = NoteEvent.frequency(for: pitch)
            var harmonicSum: Float = 0
            var weightSum: Float = 0

            for harmonic in 1...8 {
                let freq = fundamental * Double(harmonic)
                if freq > sampleRate / 2 { break }
                let mag = interpolatedMagnitude(magnitudes: magnitudes, bin: freq / binFreq)
                let weight = 1.0 / Float(harmonic)
                harmonicSum += mag * weight
                weightSum += weight
            }

            guard weightSum > 0 else { continue }
            let avgHarmonic = harmonicSum / weightSum
            let fundMag = interpolatedMagnitude(magnitudes: magnitudes, bin: fundamental / binFreq)
            let harmonicRatio = fundMag / max(avgHarmonic, 1e-8)
            let score = avgHarmonic * max(harmonicRatio, 0.15)

            if score > signalThreshold {
                scores.append((pitch, score, fundMag))
            }
        }

        guard !scores.isEmpty else { return [] }

        let maxScore = scores.map(\.score).max() ?? 1
        scores.sort { $0.score > $1.score }

        var peaks: [Peak] = []
        for candidate in scores {
            guard candidate.score >= maxScore * 0.2 else { continue }
            let tooClose = peaks.contains { abs($0.pitch - candidate.pitch) < 2 }
            if !tooClose {
                let confidence = min(1, candidate.score / max(maxScore, signalThreshold))
                let velocity = min(1, max(candidate.fundamental * 8, candidate.score * 4))
                peaks.append(Peak(pitch: candidate.pitch, confidence: confidence, velocity: velocity))
            }
            if peaks.count >= maxNotes { break }
        }

        if let maxConfidence = peaks.map(\.confidence).max(), maxConfidence > 0 {
            peaks = peaks.map {
                Peak(
                    pitch: $0.pitch,
                    confidence: $0.confidence / maxConfidence,
                    velocity: $0.velocity
                )
            }
        }

        return peaks.filter { $0.confidence > 0.2 }
    }

    private func interpolatedMagnitude(magnitudes: [Float], bin: Double) -> Float {
        let b = Int(bin)
        guard b >= 0 && b < magnitudes.count else { return 0 }
        guard b < magnitudes.count - 1 else { return magnitudes[b] }
        let frac = Float(bin - Double(b))
        return magnitudes[b] * (1 - frac) + magnitudes[b + 1] * frac
    }
}
