import Foundation

/// YIN fundamental frequency estimator.
/// De Cheveigné & Kawahara (2002) — robust monophonic pitch detection.
public struct YINPitchDetector: Sendable {
    public let sampleRate: Double
    public let minFrequency: Double
    public let maxFrequency: Double
    public let threshold: Double

    public init(
        sampleRate: Double = 44100,
        minFrequency: Double = 27.5,   // A0
        maxFrequency: Double = 4186,   // C8
        threshold: Double = 0.15
    ) {
        self.sampleRate = sampleRate
        self.minFrequency = minFrequency
        self.maxFrequency = maxFrequency
        self.threshold = threshold
    }

    public func detect(in samples: [Float]) -> YINResult? {
        let count = samples.count
        guard count >= 64 else { return nil }

        let minTau = max(2, Int(sampleRate / maxFrequency))
        let maxTau = min(count / 2, Int(sampleRate / minFrequency))
        guard minTau < maxTau else { return nil }

        var difference = [Double](repeating: 0, count: maxTau + 1)
        var cumulativeMean = [Double](repeating: 1, count: maxTau + 1)

        for tau in 1...maxTau {
            var sum: Double = 0
            let limit = count - tau
            for i in 0..<limit {
                let delta = Double(samples[i]) - Double(samples[i + tau])
                sum += delta * delta
            }
            difference[tau] = sum
        }

        cumulativeMean[0] = 1
        var runningSum: Double = 0
        for tau in 1...maxTau {
            runningSum += difference[tau]
            cumulativeMean[tau] = difference[tau] * Double(tau) / runningSum
        }

        var bestTau = minTau
        var found = false
        for tau in minTau...maxTau {
            if cumulativeMean[tau] < threshold {
                // Local minimum search
                var t = tau
                while t + 1 <= maxTau && cumulativeMean[t + 1] < cumulativeMean[t] {
                    t += 1
                }
                bestTau = t
                found = true
                break
            }
        }

        if !found {
            var minVal = cumulativeMean[minTau]
            for tau in minTau...maxTau {
                if cumulativeMean[tau] < minVal {
                    minVal = cumulativeMean[tau]
                    bestTau = tau
                }
            }
        }

        let refinedTau = parabolicInterpolation(difference: cumulativeMean, tau: bestTau)
        let frequency = sampleRate / refinedTau
        guard frequency >= minFrequency && frequency <= maxFrequency else { return nil }

        let clarity = 1.0 - min(cumulativeMean[bestTau], 1.0)
        return YINResult(frequency: frequency, confidence: Float(clarity))
    }

    private func parabolicInterpolation(difference: [Double], tau: Int) -> Double {
        guard tau > 0 && tau < difference.count - 1 else { return Double(tau) }
        let s0 = difference[tau - 1]
        let s1 = difference[tau]
        let s2 = difference[tau + 1]
        let adjustment = (s0 - s2) / (2 * (s0 - 2 * s1 + s2))
        if adjustment.isFinite {
            return Double(tau) + adjustment
        }
        return Double(tau)
    }
}

public struct YINResult: Sendable {
    public let frequency: Double
    public let confidence: Float
}
