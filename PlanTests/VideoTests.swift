import XCTest
@testable import Plan

final class VideoTests: XCTestCase {

    func testDurationLimit() {
        XCTAssertTrue(VideoFrames.isWithinLimit(0.5))
        XCTAssertTrue(VideoFrames.isWithinLimit(30))
        XCTAssertTrue(VideoFrames.isWithinLimit(60))
        XCTAssertTrue(VideoFrames.isWithinLimit(60.4))
        XCTAssertFalse(VideoFrames.isWithinLimit(60.6))
        XCTAssertFalse(VideoFrames.isWithinLimit(61))
        XCTAssertFalse(VideoFrames.isWithinLimit(0))
        XCTAssertFalse(VideoFrames.isWithinLimit(-3))
        XCTAssertFalse(VideoFrames.isWithinLimit(.nan))
        XCTAssertFalse(VideoFrames.isWithinLimit(.infinity))
    }

    func testFrameTimesShortVideo() {
        XCTAssertTrue(VideoFrames.frameTimes(duration: 0).isEmpty)
        XCTAssertTrue(VideoFrames.frameTimes(duration: -5).isEmpty)

        let t1 = VideoFrames.frameTimes(duration: 1)
        XCTAssertEqual(t1.count, 1)
        XCTAssertEqual(t1[0], 0.5, accuracy: 0.01)

        let t5 = VideoFrames.frameTimes(duration: 5)
        XCTAssertEqual(t5.count, 1)
        XCTAssertEqual(t5[0], 2.5, accuracy: 0.01)
    }

    func testFrameTimesEvenlyDistributed() {
        let t30 = VideoFrames.frameTimes(duration: 30)
        XCTAssertEqual(t30.count, 6) // 30 / 5 = 6 帧
        XCTAssertEqual(t30.first ?? 0, 2.5, accuracy: 0.01)
        XCTAssertEqual(t30.last ?? 0, 27.5, accuracy: 0.01)
        for i in 1..<t30.count {
            XCTAssertGreaterThan(t30[i], t30[i - 1])
        }
    }

    func testFrameTimesCappedAtMax() {
        let t60 = VideoFrames.frameTimes(duration: 60)
        XCTAssertEqual(t60.count, VideoFrames.defaultMaxFrames) // 最多 8 帧
        for i in 1..<t60.count {
            XCTAssertGreaterThan(t60[i], t60[i - 1])
        }
        XCTAssertTrue(t60.allSatisfy { $0 > 0 && $0 < 60 })

        let custom = VideoFrames.frameTimes(duration: 60, maxFrames: 4)
        XCTAssertEqual(custom.count, 4)
    }
}
