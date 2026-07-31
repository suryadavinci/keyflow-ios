import XCTest
@testable import KeyFlowRecognition

final class PitchStabilizerTests: XCTestCase {
    func testRequiresOnsetAndConsecutiveFrames() {
        var stabilizer = PitchStabilizer(requiredFrames: 3, minConfidence: 0.5)

        XCTAssertNil(stabilizer.process(
            pitches: [(60, 0.8, 0.7)],
            isOnset: true,
            gateOpen: true
        ))

        XCTAssertNil(stabilizer.process(
            pitches: [(60, 0.8, 0.7)],
            isOnset: false,
            gateOpen: true
        ))

        let confirmed = stabilizer.process(
            pitches: [(60, 0.8, 0.7)],
            isOnset: false,
            gateOpen: true
        )
        XCTAssertEqual(confirmed?.pitch, 60)
    }

    func testRejectsWhenGateClosed() {
        var stabilizer = PitchStabilizer(requiredFrames: 1, minConfidence: 0.5)
        XCTAssertNil(stabilizer.process(
            pitches: [(60, 0.9, 0.8)],
            isOnset: true,
            gateOpen: false
        ))
    }

    func testRejectsLowConfidence() {
        var stabilizer = PitchStabilizer(requiredFrames: 1, minConfidence: 0.7)
        XCTAssertNil(stabilizer.process(
            pitches: [(60, 0.4, 0.3)],
            isOnset: true,
            gateOpen: true
        ))
    }
}

final class SilenceRejectionTests: XCTestCase {
    func testSilenceProducesNoAttacks() {
        let recognizer = PolyphonicRecognizer(sampleRate: 44100, bufferSize: 512)
        var attacks: [Int] = []
        recognizer.onNoteEvent = { event in
            if event.phase == .attack { attacks.append(event.pitch) }
        }

        let silence = [Float](repeating: 0, count: 44100) // 1 second
        var offset = 0
        while offset + 512 <= silence.count {
            recognizer.process(samples: Array(silence[offset..<(offset + 512)]))
            offset += 512
        }

        XCTAssertTrue(attacks.isEmpty, "Silence should produce zero attacks, got \(attacks)")
    }
}
