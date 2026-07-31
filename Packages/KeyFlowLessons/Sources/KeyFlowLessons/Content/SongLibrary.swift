import Foundation
import KeyFlowMusic

/// Catalog entry for lessons and songs.
public struct CatalogItem: Identifiable, Sendable, Codable {
    public let id: UUID
    public let title: String
    public let artist: String?
    public let difficulty: Difficulty
    public let category: ContentCategory
    public let durationSeconds: Int
    public let isPremium: Bool
    public let musicXMLResource: String?

    public init(
        id: UUID = UUID(),
        title: String,
        artist: String? = nil,
        difficulty: Difficulty,
        category: ContentCategory,
        durationSeconds: Int,
        isPremium: Bool = false,
        musicXMLResource: String? = nil
    ) {
        self.id = id
        self.title = title
        self.artist = artist
        self.difficulty = difficulty
        self.category = category
        self.durationSeconds = durationSeconds
        self.isPremium = isPremium
        self.musicXMLResource = musicXMLResource
    }
}

public enum Difficulty: String, Sendable, Codable, CaseIterable {
    case beginner
    case intermediate
    case advanced

    public var displayName: String {
        rawValue.capitalized
    }
}

public enum ContentCategory: String, Sendable, Codable, CaseIterable {
    case lesson
    case song
    case exercise
    case theory
}

/// Built-in and bundled content library.
public struct SongLibrary: Sendable {
    public static let shared = SongLibrary()

    public let items: [CatalogItem]

    public init() {
        items = Self.builtInItems
    }

    public func items(for difficulty: Difficulty) -> [CatalogItem] {
        items.filter { $0.difficulty == difficulty }
    }

    public func items(for category: ContentCategory) -> [CatalogItem] {
        items.filter { $0.category == category }
    }

    private static let builtInItems: [CatalogItem] = [
        CatalogItem(title: "Middle C Discovery", difficulty: .beginner, category: .lesson, durationSeconds: 120, musicXMLResource: "middle_c"),
        CatalogItem(title: "Five-Finger C Position", difficulty: .beginner, category: .lesson, durationSeconds: 180, musicXMLResource: "five_finger_c"),
        CatalogItem(title: "Hot Cross Buns", difficulty: .beginner, category: .song, durationSeconds: 60, musicXMLResource: "hot_cross_buns"),
        CatalogItem(title: "Ode to Joy", artist: "Beethoven", difficulty: .beginner, category: .song, durationSeconds: 120, musicXMLResource: "ode_to_joy"),
        CatalogItem(title: "Left Hand Bass Lines", difficulty: .intermediate, category: .exercise, durationSeconds: 240),
        CatalogItem(title: "Chord Transitions", difficulty: .intermediate, category: .exercise, durationSeconds: 300),
        CatalogItem(title: "Für Elise (Intro)", artist: "Beethoven", difficulty: .intermediate, category: .song, durationSeconds: 90, isPremium: true),
        CatalogItem(title: "Reading Ledger Lines", difficulty: .intermediate, category: .theory, durationSeconds: 180),
    ]
}

/// Generates beginner lesson scores programmatically.
public struct LessonContentFactory: Sendable {
    public init() {}

    public func makeMiddleCDiscovery() -> Score {
        let notes = [
            ScoreNote(pitch: 60, startBeat: 0, durationBeats: 1, hand: .right),
            ScoreNote(pitch: 60, startBeat: 1, durationBeats: 1, hand: .right),
            ScoreNote(pitch: 60, startBeat: 2, durationBeats: 1, hand: .right),
            ScoreNote(pitch: 60, startBeat: 3, durationBeats: 1, hand: .right),
            ScoreNote(pitch: 62, startBeat: 4, durationBeats: 1, hand: .right),
            ScoreNote(pitch: 62, startBeat: 5, durationBeats: 1, hand: .right),
            ScoreNote(pitch: 64, startBeat: 6, durationBeats: 1, hand: .right),
            ScoreNote(pitch: 64, startBeat: 7, durationBeats: 1, hand: .right),
        ]
        return Score(title: "Middle C Discovery", tempo: 80, notes: notes)
    }

    public func makeHotCrossBuns() -> Score {
        let melody = [64, 62, 60, 62, 64, 64, 64, 62, 62, 62, 64, 67, 67]
        let notes = melody.enumerated().map { index, pitch in
            ScoreNote(pitch: pitch, startBeat: Double(index), durationBeats: 1, hand: .right)
        }
        return Score(title: "Hot Cross Buns", tempo: 100, notes: notes)
    }

    public func makeOdeToJoy() -> Score {
        let pitches = [64, 64, 65, 67, 67, 65, 64, 62, 60, 60, 62, 64, 64, 62, 62]
        let durations: [Double] = [1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1.5, 0.5, 2]
        var beat: Double = 0
        var notes: [ScoreNote] = []
        for (i, pitch) in pitches.enumerated() {
            notes.append(ScoreNote(pitch: pitch, startBeat: beat, durationBeats: durations[i], hand: .right))
            beat += durations[i]
        }
        return Score(title: "Ode to Joy", composer: "Beethoven", tempo: 110, notes: notes)
    }

    public func score(for item: CatalogItem) -> Score? {
        switch item.musicXMLResource {
        case "middle_c": return makeMiddleCDiscovery()
        case "hot_cross_buns": return makeHotCrossBuns()
        case "ode_to_joy": return makeOdeToJoy()
        case "five_finger_c": return makeFiveFingerC()
        default: return nil
        }
    }

    private func makeFiveFingerC() -> Score {
        let pitches = [60, 62, 64, 65, 67, 65, 64, 62]
        let notes = pitches.enumerated().map { i, p in
            ScoreNote(pitch: p, startBeat: Double(i), durationBeats: 1, hand: .right)
        }
        return Score(title: "Five-Finger C Position", tempo: 90, notes: notes)
    }
}
