import CoreFoundation
import XCTest
@testable import KeyFlowLessons
@testable import KeyFlowMusic
@testable import KeyFlowRecognition

final class LessonEngineTests: XCTestCase {
    func testLoadScore() async {
        let engine = await LessonEngine()
        let score = LessonContentFactory().makeMiddleCDiscovery()
        await engine.load(score: score)
        let loadedTitle = await engine.score?.title
        let feedbackCount = await engine.noteFeedback.count
        XCTAssertEqual(loadedTitle, "Middle C Discovery")
        XCTAssertEqual(feedbackCount, score.notes.count)
    }

    func testProcessCorrectNote() async {
        let engine = await LessonEngine()
        let score = LessonContentFactory().makeMiddleCDiscovery()
        await engine.load(score: score)
        await engine.startPlaybackImmediately()

        let event = NoteEvent(
            pitch: 60,
            velocity: 0.8,
            timestamp: CFAbsoluteTimeGetCurrent(),
            phase: .attack,
            source: .microphone,
            confidence: 1.0
        )
        await engine.processNote(event)

        let feedback = await engine.noteFeedback
        let correctCount = feedback.values.filter { $0 == .correct || $0 == .early }.count
        XCTAssertGreaterThanOrEqual(correctCount, 1)
    }

    func testMetronomeEmitsDownbeatsInFourFour() async {
        var config = PracticeConfig()
        config.metronomeEnabled = true
        let engine = await LessonEngine()
        let score = LessonContentFactory().makeMiddleCDiscovery()
        await engine.load(score: score, config: config)
        await engine.startPlaybackImmediately()

        await engine.tickForTesting(playheadTime: 0)
        await engine.tickForTesting(playheadTime: 0.75)

        let clicks = await engine.recentMetronomeClicks
        XCTAssertEqual(clicks.map(\.beatIndex), [0, 1])
        XCTAssertEqual(clicks[0].accent, .downbeat)
        XCTAssertEqual(clicks[1].accent, .beat)
    }
}

final class NoteMatcherTests: XCTestCase {
    func testCorrectMatchUsesPlaybackEpoch() {
        let matcher = NoteMatcher()
        let expected = [ExpectedNote(pitch: 60, startTime: 1.0, duration: 0.5)]
        let epoch: TimeInterval = 100
        let played = NoteEvent(
            pitch: 60,
            velocity: 0.8,
            timestamp: epoch + 1.05,
            phase: .attack,
            source: .microphone,
            confidence: 0.9
        )

        let matches = matcher.match(
            played: played,
            expected: expected,
            playbackEpoch: epoch,
            tolerance: 0.2,
            alreadyMatched: []
        )

        XCTAssertEqual(matches.count, 1)
        XCTAssertEqual(matches[0].result, .correct)
    }

    func testWrongPitchAtScoreTime() {
        let matcher = NoteMatcher()
        let expected = [ExpectedNote(pitch: 60, startTime: 1.0, duration: 0.5)]
        let epoch: TimeInterval = 50
        let played = NoteEvent(
            pitch: 62,
            velocity: 0.8,
            timestamp: epoch + 1.0,
            phase: .attack,
            source: .microphone,
            confidence: 0.9
        )

        let matches = matcher.match(
            played: played,
            expected: expected,
            playbackEpoch: epoch,
            tolerance: 0.2,
            alreadyMatched: []
        )

        XCTAssertTrue(matches.contains { $0.result == .wrongPitch })
    }

    func testPlayheadTimeDoesNotSkewMatching() {
        let matcher = NoteMatcher()
        let expected = [ExpectedNote(pitch: 64, startTime: 2.0, duration: 0.5)]
        let epoch: TimeInterval = 1_000
        let played = NoteEvent(
            pitch: 64,
            velocity: 0.9,
            timestamp: epoch + 2.02,
            phase: .attack,
            source: .microphone,
            confidence: 1.0
        )

        let matches = matcher.match(
            played: played,
            expected: expected,
            playbackEpoch: epoch,
            tolerance: 0.2,
            alreadyMatched: []
        )

        XCTAssertEqual(matches.first?.result, .correct)
    }

    func testExpectedNoteTimingRespectsTempoMultiplier() {
        let score = Score(
            title: "Tempo Test",
            tempo: 120,
            notes: [ScoreNote(pitch: 60, startBeat: 2, durationBeats: 1, hand: .right)]
        )

        var config = PracticeConfig()
        config.tempoMultiplier = 0.5
        var effective = config
        _ = effective.apply(to: score)

        let startTime = score.notes[0].startTime(tempo: score.tempo)
        XCTAssertEqual(startTime, 1.0, accuracy: 0.001)
        XCTAssertEqual(effective.effectiveTempo, 60, accuracy: 0.001)
    }
}

final class MetronomeClickGeneratorTests: XCTestCase {
    func testSchedulesFourFourDownbeats() {
        let clicks = MetronomeClickGenerator.scheduledClicks(
            tempo: 120,
            beatsPerMeasure: 4,
            from: 0,
            until: 2.0
        )

        XCTAssertEqual(clicks.map(\.beatIndex), [0, 1, 2, 3, 4])
        XCTAssertEqual(clicks.filter { $0.accent == .downbeat }.map(\.beatIndex), [0, 4])
    }

    func testGeneratesNonEmptyClickSample() {
        let sample = MetronomeClickGenerator.generateClickSample(accent: .downbeat)
        XCTAssertFalse(sample.isEmpty)
        XCTAssertGreaterThan(sample.max() ?? 0, 0.01)
    }

    func testSchedulerDoesNotRepeatBeats() async {
        let scheduler = await MetronomeScheduler()
        let first = await scheduler.advance(playheadTime: 0.4, tempo: 120, beatsPerMeasure: 4, enabled: true)
        let second = await scheduler.advance(playheadTime: 0.9, tempo: 120, beatsPerMeasure: 4, enabled: true)

        XCTAssertEqual(first.map(\.beatIndex), [0])
        XCTAssertEqual(second.map(\.beatIndex), [1])
    }
}

final class AdaptivePracticeTests: XCTestCase {
    func testDetectsTimingWeakness() {
        let engine = AdaptivePracticeEngine()
        let sessions = [
            AdaptivePracticeEngine.SessionResult(
                accuracy: 0.85,
                timingErrors: [150, 200, 180],
                wrongPitches: [],
                hand: nil,
                tempo: 120
            )
        ]
        let weaknesses = engine.analyze(sessions: sessions)
        XCTAssertTrue(weaknesses.contains { $0.type == .timing })
    }

    func testSuggestsSlowerTempo() {
        let engine = AdaptivePracticeEngine()
        let sessions = [
            AdaptivePracticeEngine.SessionResult(accuracy: 0.6, timingErrors: [], wrongPitches: [60, 62], hand: nil, tempo: 120)
        ]
        XCTAssertLessThan(engine.suggestedTempoMultiplier(for: sessions), 1.0)
    }
}

final class MusicXMLParserTests: XCTestCase {
    func testParsesSimpleScore() {
        let xml = """
        <score-partwise>
          <work><work-title>Test Song</work-title></work>
          <part>
            <measure>
              <attributes><divisions>1</divisions></attributes>
              <note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration></note>
              <note><pitch><step>D</step><octave>4</octave></pitch><duration>1</duration></note>
            </measure>
          </part>
        </score-partwise>
        """
        let score = try! MusicXMLParser().parse(xml: xml)
        XCTAssertEqual(score.title, "Test Song")
        XCTAssertEqual(score.notes.count, 2)
        XCTAssertEqual(score.notes[0].pitch, 60)
        XCTAssertEqual(score.notes[1].pitch, 62)
    }
}

final class SongLibraryTests: XCTestCase {
    func testBuiltInContent() {
        let library = SongLibrary.shared
        XCTAssertGreaterThan(library.items.count, 5)
        XCTAssertFalse(library.items(for: .beginner).isEmpty)
    }

    func testContentFactory() {
        let factory = LessonContentFactory()
        let score = factory.makeHotCrossBuns()
        XCTAssertEqual(score.title, "Hot Cross Buns")
        XCTAssertGreaterThan(score.notes.count, 10)
    }
}
