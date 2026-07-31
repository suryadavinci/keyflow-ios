import Foundation

/// Harmonic peak analysis for polyphonic piano recognition.
/// Identifies multiple simultaneous fundamentals via harmonic summation.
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

    public func analyze(samples: [Float], maxNotes: Int = 6) -> [Peak] {
        let magnitudes = computeMagnitudes(samples: samples)
        let binFreq = sampleRate / Double(fftSize)

        // Piano range: A0 (21) to C8 (108)
        var scores: [(pitch: Int, score: Float, velocity: Float)] = []

        for pitch in 21...108 {
            let fundamental = NoteEvent.frequency(for: pitch)
            var harmonicSum: Float = 0
            var weightSum: Float = 0

            for harmonic in 1...8 {
                let freq = fundamental * Double(harmonic)
                if freq > sampleRate / 2 { break }
                let bin = Int(freq / binFreq)
                if bin >= 0 && bin < magnitudes.count {
                    let weight = 1.0 / Float(harmonic)
                    harmonicSum += magnitudes[bin] * weight
                    weightSum += weight
                }
            }

            guard weightSum > 0 else { continue }
            let score = harmonicSum / weightSum
            if score > 0.001 {
                scores.append((pitch, score, min(1, score * 5)))
            }
        }

        // Non-maximum suppression: keep peaks separated by at least a semitone cluster
        scores.sort { $0.score > $1.score }
        var peaks: [Peak] = []

        for candidate in scores {
            let tooClose = peaks.contains { abs($0.pitch - candidate.pitch) < 2 }
            if !tooClose {
                let confidence = min(1, candidate.score * 3)
                peaks.append(Peak(pitch: candidate.pitch, confidence: confidence, velocity: candidate.velocity))
            }
            if peaks.count >= maxNotes { break }
        }

        // Normalize confidence relative to strongest peak
        if let maxScore = peaks.map(\.confidence).max(), maxScore > 0 {
            peaks = peaks.map { Peak(pitch: $0.pitch, confidence: $0.confidence / maxScore, velocity: $0.velocity) }
        }

        return peaks.filter { $0.confidence > 0.2 }
    }

    private func computeMagnitudes(samples: [Float]) -> [Float] {
        fft.magnitudes(from: samples, hannWindow: true)
    }
}
