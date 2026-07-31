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

        var scores: [(pitch: Int, score: Float, fundamental: Float, oddSupport: Float, h3: Float)] = []

        for pitch in 21...108 {
            let fundamental = NoteEvent.frequency(for: pitch)
            var harmonicSum: Float = 0
            var weightSum: Float = 0
            var oddSum: Float = 0
            var oddWeight: Float = 0
            var h3: Float = 0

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
                if harmonic == 3 { h3 = mag }
            }

            guard weightSum > 0 else { continue }
            let avgHarmonic = harmonicSum / weightSum
            let fundMag = interpolatedMagnitude(magnitudes: cleaned, bin: fundamental / binFreq)
            let oddSupport = oddWeight > 0 ? oddSum / oddWeight : 0

            // Soft saliency — keep missing-fundamental piano notes alive.
            let saliency = fundMag / max(avgHarmonic, 1e-8)
            let saliencyFactor = 0.48 + 0.52 * min(1, saliency)
            let oddFactor = 0.55 + 0.45 * min(1, oddSupport / max(avgHarmonic, 1e-8))
            let score = avgHarmonic * saliencyFactor * oddFactor

            let hasPitchEvidence = fundMag > noiseFloor * 1.2
                || oddSupport > noiseFloor * 1.5
                || h3 > noiseFloor * 2.0
            if score > signalThreshold && hasPitchEvidence {
                scores.append((pitch, score, fundMag, oddSupport, h3))
            }
        }

        // Reject very low spurious peaks: FFT bins are coarse below ~E2.
        scores = scores.filter { candidate in
            if candidate.pitch < 48 {
                return candidate.fundamental > noiseFloor * 4.0 && candidate.h3 > noiseFloor * 2.0
            }
            return true
        }

        guard !scores.isEmpty else { return [] }

        scores = correctOctaveBias(scores, cleaned: cleaned, binFreq: binFreq, noiseFloor: noiseFloor)
        let maxScore = scores.map(\.score).max() ?? 1
        scores.sort { $0.score > $1.score }

        var peaks: [Peak] = []
        for candidate in scores {
            guard candidate.score >= maxScore * 0.22 else { continue }
            let tooClose = peaks.contains { abs($0.pitch - candidate.pitch) < 2 }
            let isOctaveDuplicate = peaks.contains {
                abs($0.pitch - candidate.pitch) % 12 == 0 && abs($0.pitch - candidate.pitch) >= 12
            }
            if !tooClose && !isOctaveDuplicate {
                let confidence = min(1, candidate.score / max(maxScore, signalThreshold))
                let velocity = min(1, max(candidate.fundamental * 8, candidate.score * 4))
                peaks.append(Peak(pitch: candidate.pitch, confidence: confidence, velocity: velocity))
            }
            if peaks.count >= maxNotes { break }
        }

        // Always try folding the dominant peak when it looks like a +1 octave impostor.
        // Full-list folding stays mono-only to avoid chord tone collisions.
        if var top = peaks.first,
           looksLikeOctaveUpPartial(
            higherPitch: top.pitch,
            cleaned: cleaned,
            binFreq: binFreq,
            noiseFloor: noiseFloor,
            competingPitches: Set(scores.prefix(6).map(\.pitch))
           ) {
            let lower = top.pitch - 12
            if lower >= 48 {
                top = Peak(pitch: lower, confidence: top.confidence, velocity: top.velocity)
                peaks[0] = top
                peaks = peaks.filter { abs($0.pitch - (lower + 12)) > 1 || $0.pitch == lower }
            }
        }

        let secondScore = scores.count > 1 ? scores[1].score : 0
        let looksMonophonic = secondScore < maxScore * 0.7
        if looksMonophonic && peaks.count > 1 {
            peaks = foldOctaveUpImpostors(
                peaks,
                cleaned: cleaned,
                binFreq: binFreq,
                noiseFloor: noiseFloor,
                competingPitches: Set(scores.prefix(8).map(\.pitch))
            )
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

    /// When both octaves already scored, prefer the real lower note on piano spectra.
    private func correctOctaveBias(
        _ scores: [(pitch: Int, score: Float, fundamental: Float, oddSupport: Float, h3: Float)],
        cleaned: [Float],
        binFreq: Double,
        noiseFloor: Float
    ) -> [(pitch: Int, score: Float, fundamental: Float, oddSupport: Float, h3: Float)] {
        var byPitch: [Int: (pitch: Int, score: Float, fundamental: Float, oddSupport: Float, h3: Float)] = [:]
        for item in scores {
            if let existing = byPitch[item.pitch] {
                if item.score > existing.score { byPitch[item.pitch] = item }
            } else {
                byPitch[item.pitch] = item
            }
        }

        // Ensure lower-octave candidates exist when a peak looks like a 2nd harmonic.
        // Skip when spectrum looks polyphonic (multiple strong competing fundamentals).
        let rankedForMono = Array(byPitch.values).sorted { $0.score > $1.score }
        let monoSpectrum = rankedForMono.count < 2
            || rankedForMono[1].score < rankedForMono[0].score * 0.7
        let competing = Set(byPitch.keys)

        if monoSpectrum {
            for pitch in Array(byPitch.keys) {
                guard let higher = byPitch[pitch] else { continue }
                let lowerPitch = pitch - 12
                guard lowerPitch >= 48, byPitch[lowerPitch] == nil else { continue }
                guard looksLikeOctaveUpPartial(
                    higherPitch: pitch,
                    cleaned: cleaned,
                    binFreq: binFreq,
                    noiseFloor: noiseFloor,
                    competingPitches: competing
                ) else { continue }

                let lowerFund = NoteEvent.frequency(for: lowerPitch)
                let fundMag = interpolatedMagnitude(magnitudes: cleaned, bin: lowerFund / binFreq)
                let h3 = interpolatedMagnitude(magnitudes: cleaned, bin: (lowerFund * 3) / binFreq)
                byPitch[lowerPitch] = (
                    pitch: lowerPitch,
                    score: higher.score * 1.05,
                    fundamental: fundMag,
                    oddSupport: max(higher.oddSupport * 0.8, h3),
                    h3: h3
                )
                var demoted = higher
                demoted.score *= 0.35
                byPitch[pitch] = demoted
            }
        }

        let pitches = Array(byPitch.keys)
        for pitch in pitches {
            guard var higher = byPitch[pitch] else { continue }
            let lowerPitch = pitch - 12
            guard lowerPitch >= 48, var lower = byPitch[lowerPitch] else { continue }

            let lowerHasEvidence = lower.fundamental > noiseFloor
                || lower.h3 > noiseFloor * 1.5
                || lower.oddSupport > higher.fundamental * 0.35
            let higherLooksLikePartial = looksLikeOctaveUpPartial(
                higherPitch: pitch,
                cleaned: cleaned,
                binFreq: binFreq,
                noiseFloor: noiseFloor,
                competingPitches: Set(byPitch.keys)
            )

            if monoSpectrum && lowerHasEvidence && higherLooksLikePartial {
                higher.score *= 0.4
                lower.score = max(lower.score, higher.score / 0.4 * 0.95)
                byPitch[pitch] = higher
                byPitch[lowerPitch] = lower
            } else if higher.fundamental > lower.fundamental * 1.6
                        && higher.score > lower.score * 1.15
                        && lower.h3 < noiseFloor * 1.5 {
                lower.score *= 0.35
                byPitch[lowerPitch] = lower
            }
        }

        return Array(byPitch.values)
    }

    /// Final safety: fold remaining +1 octave impostors using H3-of-lower evidence.
    /// Only folds once — never chains into deeper subharmonics.
    private func foldOctaveUpImpostors(
        _ peaks: [Peak],
        cleaned: [Float],
        binFreq: Double,
        noiseFloor: Float,
        competingPitches: Set<Int>
    ) -> [Peak] {
        var folded: [Peak] = []
        for peak in peaks {
            let lower = peak.pitch - 12
            if lower >= 48,
               looksLikeOctaveUpPartial(
                higherPitch: peak.pitch,
                cleaned: cleaned,
                binFreq: binFreq,
                noiseFloor: noiseFloor,
                competingPitches: competingPitches
               ),
               !peaks.contains(where: { abs($0.pitch - lower) < 2 }) {
                folded.append(Peak(pitch: lower, confidence: peak.confidence, velocity: peak.velocity))
            } else {
                folded.append(peak)
            }
        }

        // Drop octave duplicates, keeping the lower pitch when confidences are close.
        var result: [Peak] = []
        for peak in folded.sorted(by: { $0.confidence > $1.confidence }) {
            let octaveClash = result.contains {
                abs($0.pitch - peak.pitch) % 12 == 0 && abs($0.pitch - peak.pitch) >= 12
            }
            let nearClash = result.contains { abs($0.pitch - peak.pitch) < 2 }
            if !octaveClash && !nearClash {
                result.append(peak)
            }
        }
        return result
    }

    /// True when candidate pitch is likely the 2nd harmonic of pitch-12:
    /// H3 of the lower note is present, while H3 of the candidate itself is comparatively weak.
    private func looksLikeOctaveUpPartial(
        higherPitch: Int,
        cleaned: [Float],
        binFreq: Double,
        noiseFloor: Float,
        competingPitches: Set<Int> = []
    ) -> Bool {
        let lowerPitch = higherPitch - 12
        guard lowerPitch >= 48 else { return false }
        let lowerFund = NoteEvent.frequency(for: lowerPitch)
        let higherFund = NoteEvent.frequency(for: higherPitch)
        let lowerFundMag = interpolatedMagnitude(magnitudes: cleaned, bin: lowerFund / binFreq)
        let h2 = interpolatedMagnitude(magnitudes: cleaned, bin: (lowerFund * 2) / binFreq)
        let h3Lower = interpolatedMagnitude(magnitudes: cleaned, bin: (lowerFund * 3) / binFreq)
        let h3Higher = interpolatedMagnitude(magnitudes: cleaned, bin: (higherFund * 3) / binFreq)
        let higherFundMag = interpolatedMagnitude(magnitudes: cleaned, bin: higherFund / binFreq)

        let h2Strong = max(h2, higherFundMag) > noiseFloor * 3.0
        // Require real odd-harmonic energy, not FFT leakage above a tiny floor.
        let lowerOddEvidence = h3Lower > noiseFloor * 2.0
            && h3Lower > max(h2, higherFundMag) * 0.12
        let higherOddWeak = h3Higher < h3Lower * 0.85
        let weakOrMissingLowerFund = lowerFundMag < max(h2, higherFundMag) * 0.9
        let h3Pitch = NoteEvent.pitch(from: lowerFund * 3)

        // Only treat H3-of-lower as a chord-tone collision when that pitch has a *stronger*
        // fundamental than the H3 magnitude would imply for a partial — i.e. another real note.
        if competingPitches.contains(where: { abs($0 - h3Pitch) <= 1 && $0 != lowerPitch && $0 != higherPitch }) {
            let competitorFund = NoteEvent.frequency(for: h3Pitch)
            let competitorFundMag = interpolatedMagnitude(magnitudes: cleaned, bin: competitorFund / binFreq)
            let competitorH3 = interpolatedMagnitude(magnitudes: cleaned, bin: (competitorFund * 3) / binFreq)
            if competitorFundMag > h3Lower * 0.9 && competitorH3 > noiseFloor * 2 {
                return false
            }
        }

        return h2Strong && lowerOddEvidence && higherOddWeak && weakOrMissingLowerFund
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
