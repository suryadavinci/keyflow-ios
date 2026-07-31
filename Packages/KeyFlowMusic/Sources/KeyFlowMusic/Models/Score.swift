import Foundation
import KeyFlowRecognition

/// A single note in a musical score.
public struct ScoreNote: Identifiable, Hashable, Sendable, Codable {
    public let id: UUID
    public let pitch: Int
    public let startBeat: Double
    public let durationBeats: Double
    public let hand: Hand?
    public let staff: Staff
    public let accidental: Accidental?

    public init(
        id: UUID = UUID(),
        pitch: Int,
        startBeat: Double,
        durationBeats: Double,
        hand: Hand? = nil,
        staff: Staff = .treble,
        accidental: Accidental? = nil
    ) {
        self.id = id
        self.pitch = pitch
        self.startBeat = startBeat
        self.durationBeats = durationBeats
        self.hand = hand
        self.staff = staff
        self.accidental = accidental
    }

    public func startTime(tempo: Double) -> TimeInterval {
        (startBeat / tempo) * 60.0
    }

    public func duration(tempo: Double) -> TimeInterval {
        (durationBeats / tempo) * 60.0
    }
}

public enum Staff: String, Sendable, Codable {
    case treble
    case bass
}

public enum Accidental: String, Sendable, Codable {
    case sharp, flat, natural
}

/// Complete musical score for a lesson or song.
public struct Score: Sendable, Codable {
    public let id: UUID
    public let title: String
    public let composer: String?
    public let timeSignature: TimeSignature
    public let keySignature: KeySignature
    public let tempo: Double          // BPM
    public let notes: [ScoreNote]
    public let measures: Int

    public init(
        id: UUID = UUID(),
        title: String,
        composer: String? = nil,
        timeSignature: TimeSignature = .fourFour,
        keySignature: KeySignature = .cMajor,
        tempo: Double = 120,
        notes: [ScoreNote],
        measures: Int? = nil
    ) {
        self.id = id
        self.title = title
        self.composer = composer
        self.timeSignature = timeSignature
        self.keySignature = keySignature
        self.tempo = tempo
        self.notes = notes.sorted { $0.startBeat < $1.startBeat }
        self.measures = measures ?? Self.inferMeasures(notes: notes, timeSignature: timeSignature)
    }

    public var expectedNotes: [ExpectedNote] {
        notes.map { note in
            ExpectedNote(
                pitch: note.pitch,
                startTime: note.startTime(tempo: tempo),
                duration: note.duration(tempo: tempo),
                hand: note.hand
            )
        }
    }

    public func notes(for hand: Hand?) -> [ScoreNote] {
        guard let hand, hand != .both else { return notes }
        return notes.filter { $0.hand == hand || $0.hand == nil }
    }

    private static func inferMeasures(notes: [ScoreNote], timeSignature: TimeSignature) -> Int {
        guard let maxBeat = notes.map({ $0.startBeat + $0.durationBeats }).max() else { return 1 }
        return Int(ceil(maxBeat / Double(timeSignature.beatsPerMeasure)))
    }
}

public struct TimeSignature: Sendable, Codable, Hashable {
    public let beatsPerMeasure: Int
    public let beatUnit: Int

    public init(beatsPerMeasure: Int, beatUnit: Int) {
        self.beatsPerMeasure = beatsPerMeasure
        self.beatUnit = beatUnit
    }

    public static let fourFour = TimeSignature(beatsPerMeasure: 4, beatUnit: 4)
    public static let threeFour = TimeSignature(beatsPerMeasure: 3, beatUnit: 4)
}

public enum KeySignature: String, Sendable, Codable {
    case cMajor, gMajor, dMajor, fMajor, bbMajor
}

/// Minimal MusicXML parser for score import.
public struct MusicXMLParser: Sendable {
    public init() {}

    public func parse(xml: String) throws -> Score {
        // Extract title
        let title = extractTag("work-title", from: xml)
            ?? extractTag("movement-title", from: xml)
            ?? "Untitled"

        var notes: [ScoreNote] = []
        var currentBeat: Double = 0
        var divisions: Double = 1
        var tempo: Double = 120

        if let tempoMatch = xml.range(of: #"<sound[^>]*tempo="([0-9.]+)""#, options: .regularExpression) {
            let snippet = String(xml[tempoMatch])
            if let value = snippet.components(separatedBy: "tempo=\"").last?.components(separatedBy: "\"").first,
               let bpm = Double(value) {
                tempo = bpm
            }
        }

        let notePattern = #"<note>[\s\S]*?</note>"#
        let regex = try NSRegularExpression(pattern: notePattern)
        let range = NSRange(xml.startIndex..., in: xml)
        let matches = regex.matches(in: xml, range: range)

        for match in matches {
            guard let noteRange = Range(match.range, in: xml) else { continue }
            let noteXML = String(xml[noteRange])

            if noteXML.contains("<rest/>") { continue }

            if let divRange = xml.range(of: #"<divisions>([0-9]+)</divisions>"#, options: .regularExpression) {
                let divStr = String(xml[divRange])
                if let val = divStr.components(separatedBy: ">").last?.components(separatedBy: "<").first,
                   let d = Double(val) {
                    divisions = d
                }
            }

            guard let step = extractTag("step", from: noteXML),
                  let octaveStr = extractTag("octave", from: noteXML),
                  let octave = Int(octaveStr) else { continue }

            let alter = Int(extractTag("alter", from: noteXML) ?? "0") ?? 0
            let duration = Double(extractTag("duration", from: noteXML) ?? "1") ?? 1
            let durationBeats = duration / divisions

            let pitch = stepToPitch(step: step, octave: octave, alter: alter)
            let staff: Staff = noteXML.contains("<staff>2</staff>") ? .bass : .treble
            let hand: Hand? = staff == .bass ? .left : .right

            notes.append(ScoreNote(
                pitch: pitch,
                startBeat: currentBeat,
                durationBeats: durationBeats,
                hand: hand,
                staff: staff
            ))

            if !noteXML.contains("<chord/>") {
                currentBeat += durationBeats
            }
        }

        return Score(title: title, tempo: tempo, notes: notes)
    }

    private func extractTag(_ tag: String, from xml: String) -> String? {
        guard let start = xml.range(of: "<\(tag)>"),
              let end = xml.range(of: "</\(tag)>") else { return nil }
        return String(xml[start.upperBound..<end.lowerBound])
    }

    private func stepToPitch(step: String, octave: Int, alter: Int) -> Int {
        let steps = ["C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11]
        let base = (steps[step] ?? 0) + alter
        return (octave + 1) * 12 + base
    }
}
