import Foundation

/// Harmonic peak analysis with piano-aware octave correction and noise rejection.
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

        let pianoBins = magnitudes.enumerated().compactMap { i, mag -> Float? in
            let freq = Double(i) * binFreq
            guard freq >= 27 && freq <= 4200 else { return nil }
            return mag
        }.sorted()
        guard !pianoBins.isEmpty else { return [] }

        // Prefer a high percentile so broadband room noise raises the floor.
        let noiseFloor = percentile(pianoBins, fraction: 0.65)
        let signalThreshold = max(noiseFloor * 4.5, 0.0006)

        // Subtract ambient floor so quiet partials don't invent notes.
        let cleaned = magnitudes.map { max(0, $0 - noiseFloor) }

        var scores: [(pitch: Int, score: Float, fundamental: Float, oddSupport: Float)] = []

        for pitch in 21...108 {
            let fundamental = NoteEvent.frequency(for: pitch)
            var harmonicSum: Float = 0
            var weightSum: Float = 0
            var oddSum: Float = 0
            var oddWeight: Float = 0

            for harmonic in 1...8 {
                let freq = fundamental * Double(harmonic)
                if freq > sampleRate / 2 { break }
                let mag = interpolatedMagnitude(magnitudes: cleaned, bin: freq / binFreq)
                // Odd harmonics (incl. fundamental) are more diagnostic for piano F0.
                let oddBoost: Float = harmonic % 2 == 1 ? 1.35 : 0.55
                let weight = oddBoost / Float(harmonic)
                harmonicSum += mag * weight
                weightSum += weight
                if harmonic % 2 == 1 {
                    oddSum += mag * (1.0 / Float(harmonic))
                    oddWeight += 1.0 / Float(harmonic)
                }
            }

            guard weightSum > 0 else { continue }
            let avgHarmonic = harmonicSum / weightSum
            let fundMag = interpolatedMagnitude(magnitudes: cleaned, bin: fundamental / binFreq)
            let oddSupport = oddWeight > 0 ? oddSum / oddWeight : 0

            // Soft saliency: do not floor at 0.15 (that props up +1 octave impostors).
            let saliency = fundMag / max(avgHarmonic, 1e-8)
            let saliencyFactor = 0.25 + 0.75 * min(1, saliency)
            let oddFactor = 0.55 + 0.45 * min(1, oddSupport / max(avgHarmonic, 1e-8))
            let score = avgHarmonic * saliencyFactor * oddFactor

            // Require either a visible fundamental or clear odd-harmonic support.
            let hasPitchEvidence = fundMag > noiseFloor * 1.2 || oddSupport > noiseFloor * 1.5
            if score > signalThreshold && hasPitchEvidence {
                scores.append((pitch, score, fundMag, oddSupport))
            }
        }

        guard !scores.isEmpty else { return [] }

        scores = correctOctaveBias(scores)
        let maxScore = scores.map(\.score).max() ?? 1
        scores.sort { $0.score > $1.score }

        var peaks: [Peak] = []
        for candidate in scores {
            guard candidate.score >= maxScore * 0.22 else { continue }
            let tooClose = peaks.contains { abs($0.pitch - candidate.pitch) < 2 }
            let isOctaveDuplicate = peaks.contains { abs($0.pitch - candidate.pitch) % 12 == 0 && abs($0.pitch - candidate.pitch) >= 12 }
            if !tooClose && !isOctaveDuplicate {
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

        return peaks.filter { $0.confidence > 0.22 }
    }

    /// Prefer the true lower octave when a higher partial outscores a weak fundamental.
    private func correctOctaveBias(
        _ scores: [(pitch: Int, score: Float, fundamental: Float, oddSupport: Float)]
    ) -> [(pitch: Int, score: Float, fundamental: Float, oddSupport: Float)] {
        var byPitch: [Int: (pitch: Int, score: Float, fundamental: Float, oddSupport: Float)] = [:]
        for item in scores {
            if let existing = byPitch[item.pitch] {
                if item.score > existing.score { byPitch[item.pitch] = item }
            } else {
                byPitch[item.pitch] = item
            }
        }

        let pitches = Array(byPitch.keys)
        for pitch in pitches {
            guard var higher = byPitch[pitch] else { continue }
            let lowerPitch = pitch - 12
            guard lowerPitch >= 21 else { continue }

            if var lower = byPitch[lowerPitch] {
                let lowerLooksReal = lower.fundamental > 0 || lower.oddSupport > higher.fundamental * 0.35
                if lowerLooksReal && lower.score >= higher.score * 0.28 {
                    higher.score *= 0.55
                    lower.score = max(lower.score, higher.score / 0.55 * 0.92)
                    byPitch[pitch] = higher
                    byPitch[lowerPitch] = lower
                }
            } else {
                let thinFundamental = higher.fundamental < higher.oddSupport * 0.45
                if thinFundamental && higher.oddSupport > 0 {
                    byPitch[lowerPitch] = (
                        pitch: lowerPitch,
                        score: higher.score * 0.85,
                        fundamental: higher.fundamental * 0.5,
                        oddSupport: higher.oddSupport
                    )
                    higher.score *= 0.5
                    byPitch[pitch] = higher
                }
            }

            let upperPitch = pitch + 12
            if var upper = byPitch[upperPitch], upper.score > higher.score {
                if higher.oddSupport >= upper.fundamental * 0.4 || higher.fundamental > 0 {
                    upper.score *= 0.6
                    byPitch[upperPitch] = upper
                }
            }
        }

        return Array(byPitch.values)
    }

    private func percentile(_ sorted: [Float], fraction: Double) -> Float {
        guard !sorted.isEmpty else { return 0.0001 }
        let clamped = min(1, max(0, fraction))
        let index = Int(Double(sorted.count - 1) * clamped)
        return max(sorted[index], 0.00005)
    }

    private func interpolatedMagnitude(magnitudes: [Float], bin: Double) -> Float {
        let b = Int(bin)
        guard b >= 0 && b < magnitudes.count else { return 0 }
        guard b < magnitudes.count - 1 else { return magnitudes[b] }
        let frac = Float(bin - Double(b))
        return magnitudes[b] * (1 - frac) + magnitudes[b + 1] * frac
    }
}
