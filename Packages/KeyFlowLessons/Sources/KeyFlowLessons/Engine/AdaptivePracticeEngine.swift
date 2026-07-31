import Foundation
import KeyFlowMusic
import KeyFlowRecognition

/// Adaptive practice recommendations based on performance history.
public struct AdaptivePracticeEngine: Sendable {
    public struct Weakness: Sendable, Identifiable {
        public let id = UUID()
        public let type: WeaknessType
        public let severity: Double  // 0–1
        public let recommendation: String
    }

    public enum WeaknessType: String, Sendable {
        case timing
        case pitch
        case handCoordination
        case tempo
        case specificNote
    }

    public struct SessionResult: Sendable {
        public let accuracy: Double
        public let timingErrors: [Double]
        public let wrongPitches: [Int]
        public let hand: Hand?
        public let tempo: Double
    }

    public init() {}

    public func analyze(sessions: [SessionResult]) -> [Weakness] {
        guard !sessions.isEmpty else { return [] }

        var weaknesses: [Weakness] = []

        let avgAccuracy = sessions.map(\.accuracy).reduce(0, +) / Double(sessions.count)
        if avgAccuracy < 0.8 {
            weaknesses.append(Weakness(
                type: .pitch,
                severity: 1 - avgAccuracy,
                recommendation: "Slow down and practice note accuracy with wait mode enabled."
            ))
        }

        let allTiming = sessions.flatMap(\.timingErrors)
        if !allTiming.isEmpty {
            let avgTiming = allTiming.map(abs).reduce(0, +) / Double(allTiming.count)
            if avgTiming > 100 {
                weaknesses.append(Weakness(
                    type: .timing,
                    severity: min(1, avgTiming / 300),
                    recommendation: "Use metronome at 75% tempo and focus on rhythmic precision."
                ))
            }
        }

        let wrongNotes = sessions.flatMap(\.wrongPitches)
        if !wrongNotes.isEmpty {
            let counts = Dictionary(wrongNotes.map { ($0, 1) }, uniquingKeysWith: +)
            if let (pitch, count) = counts.max(by: { $0.value < $1.value }), count >= 3 {
                weaknesses.append(Weakness(
                    type: .specificNote,
                    severity: min(1, Double(count) / 10),
                    recommendation: "Practice \(NoteEvent.noteName(for: pitch)) in isolation."
                ))
            }
        }

        return weaknesses.sorted { $0.severity > $1.severity }
    }

    public func suggestedTempoMultiplier(for sessions: [SessionResult]) -> Double {
        guard let last = sessions.last else { return 1.0 }
        if last.accuracy > 0.95 { return min(1.25, 1.0 + Double(sessions.count) * 0.05) }
        if last.accuracy < 0.7 { return max(0.5, 0.75) }
        return 1.0
    }
}
