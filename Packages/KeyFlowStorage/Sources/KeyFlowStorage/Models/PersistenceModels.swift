import Foundation
import SwiftData
import KeyFlowLessons
import KeyFlowMusic

@Model
public final class UserProfile {
    @Attribute(.unique) public var id: UUID
    public var name: String
    public var avatarEmoji: String
    public var createdAt: Date
    public var isChild: Bool
    public var totalPracticeMinutes: Int
    public var currentStreak: Int
    public var level: Int

    @Relationship(deleteRule: .cascade) public var sessions: [PracticeSession]?

    public init(name: String, avatarEmoji: String = "🎹", isChild: Bool = false) {
        self.id = UUID()
        self.name = name
        self.avatarEmoji = avatarEmoji
        self.createdAt = Date()
        self.isChild = isChild
        self.totalPracticeMinutes = 0
        self.currentStreak = 0
        self.level = 1
        self.sessions = []
    }
}

@Model
public final class PracticeSession {
    @Attribute(.unique) public var id: UUID
    public var songTitle: String
    public var accuracy: Double
    public var durationSeconds: Int
    public var completedAt: Date
    public var tempoMultiplier: Double
    public var inputSource: String

    public var profile: UserProfile?

    public init(songTitle: String, accuracy: Double, durationSeconds: Int, tempoMultiplier: Double = 1.0, inputSource: String = "microphone") {
        self.id = UUID()
        self.songTitle = songTitle
        self.accuracy = accuracy
        self.durationSeconds = durationSeconds
        self.completedAt = Date()
        self.tempoMultiplier = tempoMultiplier
        self.inputSource = inputSource
    }
}

@Model
public final class LessonProgress {
    @Attribute(.unique) public var lessonId: UUID
    public var title: String
    public var bestAccuracy: Double
    public var timesCompleted: Int
    public var lastPlayedAt: Date?
    public var isUnlocked: Bool

    public init(lessonId: UUID, title: String) {
        self.lessonId = lessonId
        self.title = title
        self.bestAccuracy = 0
        self.timesCompleted = 0
        self.isUnlocked = false
    }
}

public enum StorageContainer {
    public static func make() throws -> ModelContainer {
        let schema = Schema([UserProfile.self, PracticeSession.self, LessonProgress.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
        return try ModelContainer(for: schema, configurations: [config])
    }
}
