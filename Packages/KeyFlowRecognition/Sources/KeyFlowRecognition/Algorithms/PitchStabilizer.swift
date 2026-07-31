import Foundation

/// Temporal pitch confirmation — eliminates spurious note flicker from noise.
public struct PitchStabilizer: Sendable {
    public struct ConfirmedPitch: Sendable {
        public let pitch: Int
        public let confidence: Float
        public let velocity: Float
    }

    private struct Candidate {
        var pitch: Int
        var frames: Int
        var confidence: Float
        var velocity: Float
    }

    public let requiredFrames: Int
    public let minConfidence: Float

    private var candidate: Candidate?
    private var confirmed: ConfirmedPitch?

    public init(requiredFrames: Int = 3, minConfidence: Float = 0.45) {
        self.requiredFrames = requiredFrames
        self.minConfidence = minConfidence
    }

    public mutating func reset() {
        candidate = nil
        confirmed = nil
    }

    /// Feed raw detections. Returns newly confirmed pitch if promotion happened this frame.
    public mutating func process(
        pitches: [(pitch: Int, confidence: Float, velocity: Float)],
        isOnset: Bool,
        gateOpen: Bool
    ) -> ConfirmedPitch? {
        guard gateOpen else {
            candidate = nil
            return nil
        }

        guard let best = pitches.max(by: { $0.confidence < $1.confidence }),
              best.confidence >= minConfidence else {
            if pitches.isEmpty { candidate = nil }
            return nil
        }

        // Require onset only to START a candidate; allow continuation within latch window.
        if var c = candidate, abs(c.pitch - best.pitch) <= 1 {
            c.frames += 1
            c.confidence = max(c.confidence, best.confidence)
            c.velocity = max(c.velocity, best.velocity)
            candidate = c
        } else if isOnset {
            candidate = Candidate(pitch: best.pitch, frames: 1, confidence: best.confidence, velocity: best.velocity)
        } else {
            return nil
        }

        guard let c = candidate, c.frames >= requiredFrames else { return nil }

        let pitch = c.pitch
        if confirmed?.pitch != pitch {
            confirmed = ConfirmedPitch(pitch: pitch, confidence: c.confidence, velocity: c.velocity)
            return confirmed
        }
        return nil
    }

    public var currentConfirmed: ConfirmedPitch? { confirmed }

    public mutating func clearConfirmed() {
        confirmed = nil
        candidate = nil
    }
}
