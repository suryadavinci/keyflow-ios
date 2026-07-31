import Foundation

/// Adaptive noise gate with hysteresis for microphone piano input.
public struct NoiseGate: Sendable {
    public var noiseFloor: Float
    public var adaptationRate: Float
    public var openMultiplier: Float
    public var closeMultiplier: Float
    public var minimumThreshold: Float
    /// When set, `reset()` restores this floor instead of the factory default.
    public var seededFloor: Float?
    private var isOpen = false
    private var holdSamplesRemaining: Int
    private let holdSamples: Int
    private let defaultFloor: Float = 0.00015

    public init(
        noiseFloor: Float = 0.00015,
        adaptationRate: Float = 0.02,
        openMultiplier: Float = 3.0,
        closeMultiplier: Float = 1.8,
        minimumThreshold: Float = 0.0003,
        holdDurationMs: Double = 80,
        sampleRate: Double = 44100,
        hopSize: Int = 512
    ) {
        self.noiseFloor = noiseFloor
        self.adaptationRate = adaptationRate
        self.openMultiplier = openMultiplier
        self.closeMultiplier = closeMultiplier
        self.minimumThreshold = minimumThreshold
        self.holdSamples = Int(sampleRate * holdDurationMs / 1000.0 / Double(hopSize))
        self.holdSamplesRemaining = 0
    }

    public struct Result: Sendable {
        public let isOpen: Bool
        public let rms: Float
        public let threshold: Float
        public let snr: Float
    }

    public mutating func process(samples: [Float]) -> Result {
        let rms = Self.rms(of: samples)
        // In louder rooms, require clearer headroom above the floor.
        let dynamicOpen = openMultiplier + min(2.0, noiseFloor / 0.001)
        let openThreshold = max(minimumThreshold, noiseFloor * dynamicOpen)
        let closeThreshold = max(minimumThreshold * 0.6, noiseFloor * closeMultiplier)

        if isOpen {
            if rms < closeThreshold && holdSamplesRemaining <= 0 {
                isOpen = false
            } else if rms >= closeThreshold {
                holdSamplesRemaining = holdSamples
            } else if holdSamplesRemaining > 0 {
                holdSamplesRemaining -= 1
            }
        } else if rms > openThreshold {
            isOpen = true
            holdSamplesRemaining = holdSamples
        }

        if !isOpen {
            let adapted = noiseFloor * (1 - adaptationRate) + rms * adaptationRate
            if let seededFloor {
                // Stay near the quiet-room measurement; don't silently collapse or explode.
                let lo = seededFloor * 0.85
                let hi = seededFloor * 2.5
                noiseFloor = min(hi, max(lo, adapted))
            } else {
                noiseFloor = adapted
            }
        }

        let snr = openThreshold > 1e-8 ? rms / openThreshold : 0
        return Result(isOpen: isOpen, rms: rms, threshold: openThreshold, snr: snr)
    }

    /// Seed the adaptive floor from a quiet-room measurement.
    public mutating func seed(noiseFloor measured: Float) {
        let floored = max(measured, defaultFloor)
        seededFloor = floored
        noiseFloor = floored
        isOpen = false
        holdSamplesRemaining = 0
    }

    /// Forget a manual calibration and return to factory adaptive defaults.
    public mutating func clearSeed() {
        seededFloor = nil
        noiseFloor = defaultFloor
        isOpen = false
        holdSamplesRemaining = 0
    }

    public mutating func reset() {
        noiseFloor = seededFloor ?? defaultFloor
        isOpen = false
        holdSamplesRemaining = 0
    }

    public static func rms(of samples: [Float]) -> Float {
        guard !samples.isEmpty else { return 0 }
        let energy = samples.reduce(0) { $0 + $1 * $1 } / Float(samples.count)
        return sqrt(energy)
    }
}
