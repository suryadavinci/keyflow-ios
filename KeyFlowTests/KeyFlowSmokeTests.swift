import XCTest
import KeyFlowRecognition

final class KeyFlowSmokeTests: XCTestCase {
    func testPitchFrequencyRoundTrip() {
        let pitch = NoteEvent.pitch(from: 440.0)
        XCTAssertEqual(pitch, 69)
        XCTAssertEqual(NoteEvent.frequency(for: 69), 440.0, accuracy: 0.01)
    }
}
