import Foundation

/// Spectral-flux + energy onset detector for piano attacks.
public struct OnsetDetector: Sendable {
    public let sampleRate: Double
    public let fftSize: Int
    public let hopSize: Int
    public let threshold: Float

    private let fft: VDSPFFT
    private var previousMagnitudes: [Float]
    private var energyHistory: [Float]
    private let historyLength = 8
    private let pianoMinBin: Int
    private let pianoMaxBin: Int

    public init(
        sampleRate: Double = 44100,
        fftSize: Int = 2048,
        hopSize: Int = 512,
        threshold: Float = 0.3
    ) {
        self.sampleRate = sampleRate
        self.fftSize = fftSize
        self.hopSize = hopSize
        self.threshold = threshold
        self.fft = VDSPFFT(fftSize: fftSize)
        self.previousMagnitudes = [Float](repeating: 0, count: fftSize / 2)
        self.energyHistory = []
        let binFreq = sampleRate / Double(fftSize)
        self.pianoMinBin = max(1, Int(27.5 / binFreq))
        self.pianoMaxBin = min(fftSize / 2 - 1, Int(4186 / binFreq))
    }

    public mutating func reset() {
        previousMagnitudes = [Float](repeating: 0, count: fftSize / 2)
        energyHistory = []
    }

    /// Returns onset strength 0–1 and whether an onset was detected.
    public mutating func process(samples: [Float], timestamp: TimeInterval) -> OnsetResult {
        let magnitudes = computeMagnitudes(samples: samples)
        let flux = spectralFlux(current: magnitudes, previous: previousMagnitudes)
        previousMagnitudes = magnitudes

        let energy = samples.reduce(0) { $0 + $1 * $1 } / Float(samples.count)
        energyHistory.append(energy)
        if energyHistory.count > historyLength {
            energyHistory.removeFirst()
        }

        let avgEnergy = energyHistory.reduce(0, +) / Float(energyHistory.count)
        let energyRatio = avgEnergy > 1e-8 ? energy / avgEnergy : 0

        let strength = min(1, flux * 2 + energyRatio * 0.5)
        let adaptiveThreshold = threshold * (energyHistory.count < historyLength ? 1.5 : 1.0)
        let isOnset = strength > adaptiveThreshold && flux > threshold * 0.5

        return OnsetResult(
            strength: strength,
            isOnset: isOnset,
            timestamp: timestamp,
            energy: energy
        )
    }

    private func computeMagnitudes(samples: [Float]) -> [Float] {
        fft.magnitudes(
            from: samples,
            hannWindow: true,
            binRange: pianoMinBin...pianoMaxBin
        )
    }

    private func spectralFlux(current: [Float], previous: [Float]) -> Float {
        var flux: Float = 0
        let count = min(current.count, previous.count)
        for i in 0..<count {
            let diff = current[i] - previous[i]
            if diff > 0 { flux += diff }
        }
        return flux / Float(count)
    }
}

public struct OnsetResult: Sendable {
    public let strength: Float
    public let isOnset: Bool
    public let timestamp: TimeInterval
    public let energy: Float
}
