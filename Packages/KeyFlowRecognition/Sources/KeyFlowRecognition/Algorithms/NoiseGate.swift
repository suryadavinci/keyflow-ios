import Foundation

/// Adaptive noise gate with hysteresis for microphone piano input.
public struct NoiseGate: Sendable {
    public var noiseFloor: Float
    public var adaptationRate: Float
    public var openMultiplier: Float
    public var closeMultiplier: Float
    public var minimumThreshold: Float
    private var isOpen = false
    private var holdSamplesRemaining: Int
    private let holdSamples: Int

    public init(
        noiseFloor: Float = 0.00015,
        adaptationRate: Float = 0.015,
        openMultiplier: Float = 2.5,
        closeMultiplier: Float = 1.6,
        minimumThreshold: Float = 0.00025,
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
    }

    public mutating func process(samples: [Float]) -> Result {
        let rms = Self.rms(of: samples)
        let openThreshold = max(minimumThreshold, noiseFloor * openMultiplier)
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
            noiseFloor = noiseFloor * (1 - adaptationRate) + rms * adaptationRate
        }

        return Result(isOpen: isOpen, rms: rms, threshold: openThreshold)
    }

    public mutating func reset() {
        noiseFloor = 0.00015
        isOpen = false
        holdSamplesRemaining = 0
    }

    public static func rms(of samples: [Float]) -> Float {
        guard !samples.isEmpty else { return 0 }
        let energy = samples.reduce(0) { $0 + $1 * $1 } / Float(samples.count)
        return sqrt(energy)
    }
}
