import Foundation

/// Unified note representation from microphone recognition or on-screen piano.
public struct NoteEvent: Identifiable, Hashable, Sendable, Codable {
    public let id: UUID
    public let pitch: Int          // MIDI-compatible note number 0-127
    public let velocity: Float     // 0.0–1.0 normalized
    public let timestamp: TimeInterval
    public let phase: NotePhase
    public let source: InputSource
    public let confidence: Float     // 0.0–1.0; 1.0 for on-screen piano
    public let hand: Hand?

    public init(
        id: UUID = UUID(),
        pitch: Int,
        velocity: Float,
        timestamp: TimeInterval,
        phase: NotePhase,
        source: InputSource,
        confidence: Float,
        hand: Hand? = nil
    ) {
        self.id = id
        self.pitch = pitch
        self.velocity = max(0, min(1, velocity))
        self.timestamp = timestamp
        self.phase = phase
        self.source = source
        self.confidence = max(0, min(1, confidence))
        self.hand = hand
    }

    public var noteName: String {
        Self.noteName(for: pitch)
    }

    public static func noteName(for pitch: Int) -> String {
        let names = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
        let octave = (pitch / 12) - 1
        return "\(names[pitch % 12])\(octave)"
    }

    public static func pitch(from frequency: Double) -> Int {
        let midi = 69.0 + 12.0 * log2(frequency / 440.0)
        return Int(round(midi))
    }

    public static func frequency(for pitch: Int) -> Double {
        440.0 * pow(2.0, Double(pitch - 69) / 12.0)
    }
}

public enum NotePhase: String, Sendable, Codable {
    case attack
    case sustain
    case release
}

public enum InputSource: String, Sendable, Codable {
    case microphone
    case onscreen
}

public enum Hand: String, Sendable, Codable, CaseIterable {
    case left
    case right
    case both
}

/// A chord or single note expected at a point in the score.
public struct ExpectedNote: Hashable, Sendable, Codable {
    public let pitch: Int
    public let startTime: TimeInterval
    public let duration: TimeInterval
    public let hand: Hand?
    public let velocity: Float?

    public init(pitch: Int, startTime: TimeInterval, duration: TimeInterval, hand: Hand? = nil, velocity: Float? = nil) {
        self.pitch = pitch
        self.startTime = startTime
        self.duration = duration
        self.hand = hand
        self.velocity = velocity
    }
}

/// Result of matching a played note against expectations.
public enum MatchResult: String, Sendable, Codable {
    case correct
    case early
    case late
    case wrongPitch
    case missed
    case extra
}

public struct NoteMatch: Sendable {
    public let expected: ExpectedNote?
    public let played: NoteEvent?
    public let result: MatchResult
    public let timingErrorMs: Double
    public let confidence: Float

    public init(expected: ExpectedNote?, played: NoteEvent?, result: MatchResult, timingErrorMs: Double, confidence: Float) {
        self.expected = expected
        self.played = played
        self.result = result
        self.timingErrorMs = timingErrorMs
        self.confidence = confidence
    }
}
