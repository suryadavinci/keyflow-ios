import Foundation

/// Adaptive noise gate for microphone piano input.
/// Tracks a running noise floor and opens only when RMS exceeds a dynamic threshold.
public struct NoiseGate: Sendable {
    public var noiseFloor: Float
    public var adaptationRate: Float
    public var thresholdMultiplier: Float
    public var minimumThreshold: Float

    public init(
        noiseFloor: Float = 0.0004,
        adaptationRate: Float = 0.02,
        thresholdMultiplier: Float = 3.5,
        minimumThreshold: Float = 0.001
    ) {
        self.noiseFloor = noiseFloor
        self.adaptationRate = adaptationRate
        self.thresholdMultiplier = thresholdMultiplier
        self.minimumThreshold = minimumThreshold
    }

    public struct Result: Sendable {
        public let isOpen: Bool
        public let rms: Float
        public let threshold: Float
    }

    public mutating func process(samples: [Float]) -> Result {
        let rms = Self.rms(of: samples)
        let threshold = max(minimumThreshold, noiseFloor * thresholdMultiplier)
        let isOpen = rms > threshold

        if !isOpen {
            noiseFloor = noiseFloor * (1 - adaptationRate) + rms * adaptationRate
        } else if rms < threshold * 2 {
            // Slowly raise floor during quiet playing to reject bleed between notes.
            noiseFloor = min(noiseFloor * 1.001, rms * 0.5)
        }

        return Result(isOpen: isOpen, rms: rms, threshold: threshold)
    }

    public mutating func reset() {
        noiseFloor = 0.0004
    }

    public static func rms(of samples: [Float]) -> Float {
        guard !samples.isEmpty else { return 0 }
        let energy = samples.reduce(0) { $0 + $1 * $1 } / Float(samples.count)
        return sqrt(energy)
    }
}
