import XCTest
@testable import Slowglot

/// The parts of dictation that can be checked without a microphone: the level
/// arithmetic, the transcript joining rule, the timer string, and the failure
/// copy. The audio engine itself is exercised on a device.
@MainActor
final class DictationTests: XCTestCase {

    // MARK: Levels

    func testNormalizeMapsDecibelsAcrossTheRange() {
        let floor = DictationLevels.normalize(decibels: DictationLevels.floorDecibels)
        let ceiling = DictationLevels.normalize(decibels: DictationLevels.ceilingDecibels)
        XCTAssertEqual(floor, 0, accuracy: 0.001)
        XCTAssertEqual(ceiling, 1, accuracy: 0.001)
        XCTAssertEqual(DictationLevels.normalize(decibels: -30), 0.5, accuracy: 0.001)
    }

    func testNormalizeClampsOutsideTheRange() {
        XCTAssertEqual(DictationLevels.normalize(decibels: -160), 0, accuracy: 0.001)
        XCTAssertEqual(DictationLevels.normalize(decibels: 12), 1, accuracy: 0.001)
        XCTAssertEqual(DictationLevels.normalize(decibels: 0), 1, accuracy: 0.001)
    }

    func testNormalizeRejectsGarbage() {
        // A buffer with no signal can produce a non-finite level on some routes;
        // the bar must not get a NaN height from it.
        XCTAssertEqual(DictationLevels.normalize(decibels: -.infinity), 0, accuracy: 0.001)
        XCTAssertEqual(DictationLevels.normalize(decibels: .nan), 0, accuracy: 0.001)
    }

    func testSmoothRisesFasterThanItFalls() {
        let rise = DictationLevels.smooth(previous: 0.2, next: 0.8) - 0.2
        let fall = 0.8 - DictationLevels.smooth(previous: 0.8, next: 0.2)
        XCTAssertGreaterThan(rise, fall * 2, "the attack should reach the level in a few frames")
        XCTAssertLessThan(fall, rise * 2, "the release must lag behind the attack")
    }

    func testSmoothStaysInsideTheRangeAndAtRest() {
        XCTAssertEqual(DictationLevels.smooth(previous: 0.5, next: 0.5), 0.5, accuracy: 0.0001)
        // A caller that ignores the normalizer must not push a bar off the scale.
        XCTAssertEqual(DictationLevels.smooth(previous: 0.98, next: 4), 1, accuracy: 0.0001)
        XCTAssertEqual(DictationLevels.smooth(previous: 0.02, next: -4), 0, accuracy: 0.0001)
    }

    // MARK: Transcript

    func testMergeOnlyUsesThePartialWhenNothingIsCommitted() {
        XCTAssertEqual(DictationTranscript.merge(committed: "", partial: "hello"), "hello")
        XCTAssertEqual(DictationTranscript.merge(committed: "hello", partial: ""), "hello")
    }

    func testMergeJoinsSegmentsWithOneSpace() {
        XCTAssertEqual(
            DictationTranscript.merge(committed: "the meeting is", partial: "at noon"),
            "the meeting is at noon"
        )
        // Speech pads results with whitespace; the join must not double it.
        XCTAssertEqual(
            DictationTranscript.merge(committed: "the meeting is ", partial: " at noon "),
            "the meeting is at noon"
        )
    }

    func testMergeAttachesPunctuation() {
        XCTAssertEqual(
            DictationTranscript.merge(committed: "Really", partial: ", I think so"),
            "Really, I think so"
        )
    }

    func testMergeDoesNotSpaceScriptsThatDoNotUseIt() {
        XCTAssertEqual(DictationTranscript.merge(committed: "你好", partial: "世界"), "你好世界")
        XCTAssertEqual(
            DictationTranscript.merge(committed: "こんにちは", partial: "世界"),
            "こんにちは世界"
        )
    }

    // MARK: Clock

    func testClockFormatsMinutesAndSeconds() {
        XCTAssertEqual(DictationController.clock(0), "0:00")
        XCTAssertEqual(DictationController.clock(7), "0:07")
        XCTAssertEqual(DictationController.clock(7.9), "0:07", "the timer floors rather than rounds")
        XCTAssertEqual(DictationController.clock(61), "1:01")
        XCTAssertEqual(DictationController.clock(3599), "59:59")
    }

    func testClockDoesNotWrapAtAnHourAndIgnoresNegatives() {
        XCTAssertEqual(DictationController.clock(3600), "60:00")
        XCTAssertEqual(DictationController.clock(-4), "0:00")
    }

    // MARK: Failure copy

    func testEveryFailureHasASentence() {
        let failures: [DictationFailure] = [
            .microphoneDenied,
            .speechDenied,
            .unavailable,
            .audio("The audio device disappeared."),
        ]
        for failure in failures {
            XCTAssertFalse(failure.message.isEmpty)
        }
        // The permission failures have to send the user somewhere useful; the
        // audio failure is the system's own sentence and is passed through.
        XCTAssertTrue(DictationFailure.microphoneDenied.message.contains("Settings"))
        XCTAssertTrue(DictationFailure.speechDenied.message.contains("Settings"))
        XCTAssertEqual(DictationFailure.audio("The audio device disappeared.").message,
                       "The audio device disappeared.")
    }

    // MARK: Controller surface

    func testControllerStartsIdleWithAFullWaveform() {
        let controller = DictationController()
        XCTAssertEqual(controller.phase, .idle)
        XCTAssertEqual(controller.levels.count, DictationLevels.count)
        XCTAssertEqual(controller.levels, Array(repeating: 0, count: DictationLevels.count))
        XCTAssertEqual(controller.transcript, "")
        XCTAssertNil(controller.failure)
        XCTAssertEqual(controller.elapsed, 0)
    }

    func testResetFromIdleIsSafeAndClearsTheSurface() {
        let controller = DictationController()
        controller.reset()
        XCTAssertEqual(controller.phase, .idle)
        XCTAssertEqual(controller.transcript, "")
        XCTAssertNil(controller.failure)
    }
}
