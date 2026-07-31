import XCTest
@testable import KeyFlowMusic

final class ScoreTests: XCTestCase {
    func testScoreNoteStartTimeAtTempo() {
        let note = ScoreNote(pitch: 60, startBeat: 4, durationBeats: 1)
        XCTAssertEqual(note.startTime(tempo: 60), 4.0, accuracy: 0.0001)
        XCTAssertEqual(note.duration(tempo: 120), 0.5, accuracy: 0.0001)
    }
}
