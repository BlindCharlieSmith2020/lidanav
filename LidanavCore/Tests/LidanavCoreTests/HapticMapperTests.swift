import XCTest
@testable import LidanavCore

final class HapticMapperTests: XCTestCase {
    func testRangeIsClamped() {
        XCTAssertEqual(HapticMapper(range: 0.1).range, 0.5)
        XCTAssertEqual(HapticMapper(range: 9).range, 5)
        XCTAssertEqual(HapticMapper(range: .nan).range, 2)
    }

    func testSilentBeyondRangeOrNoReading() {
        let m = HapticMapper(range: 2)
        XCTAssertEqual(m.cue(for: nil), .silent)
        XCTAssertEqual(m.cue(for: 2.0), .silent)
        XCTAssertEqual(m.cue(for: 3.5), .silent)
        XCTAssertEqual(m.cue(for: .infinity), .silent)
    }

    func testCloserMeansFasterAndStronger() {
        let m = HapticMapper(range: 4)
        var lastInterval = Double.infinity
        var lastIntensity: Float = -1
        for d in stride(from: Float(3.9), through: 0.4, by: -0.25) {
            let cue = m.cue(for: d)
            let interval = try! XCTUnwrap(cue.interval)
            XCTAssertLessThanOrEqual(interval, lastInterval, "interval should shrink at \(d) m")
            XCTAssertGreaterThanOrEqual(cue.intensity, lastIntensity, "intensity should grow at \(d) m")
            lastInterval = interval
            lastIntensity = cue.intensity
        }
    }

    func testIntervalBounds() {
        let m = HapticMapper(range: 3)
        let far = m.cue(for: 2.99)
        let near = m.cue(for: 0.36)
        XCTAssertEqual(far.interval!, m.slowestInterval, accuracy: 0.02)
        XCTAssertEqual(near.interval!, m.fastestInterval, accuracy: 0.02)
        XCTAssertFalse(far.continuous)
    }

    func testContinuousWhenVeryClose() {
        let m = HapticMapper(range: 3)
        XCTAssertTrue(m.cue(for: 0.3).continuous)
        XCTAssertEqual(m.cue(for: 0.3).closeness, 1)
        XCTAssertFalse(m.cue(for: 0.6).continuous)
    }

    func testShortRangeStillHasTapZone() {
        // With a 0.5 m range the continuous zone shrinks so there is still a tap zone.
        let m = HapticMapper(range: 0.5)
        XCTAssertFalse(m.cue(for: 0.4).continuous)
        XCTAssertTrue(m.cue(for: 0.2).continuous)
    }

    func testEvenDistantClassicTapsAreFirm() {
        let far = HapticMapper(range: 3).cue(for: 2.99)
        XCTAssertGreaterThanOrEqual(far.intensity, 0.55, "tap rate carries distance; a distant tap still has to be felt")
        XCTAssertGreaterThanOrEqual(far.sharpness, 0.5)
        let near = HapticMapper(range: 3).cue(for: 0.3)
        XCTAssertEqual(near.intensity, 1, accuracy: 0.001)
    }

    func testStrengthScalesIntensity() {
        let full = HapticMapper(range: 3, strength: 1).cue(for: 1)
        let soft = HapticMapper(range: 3, strength: 0.5).cue(for: 1)
        XCTAssertEqual(soft.intensity, full.intensity * 0.5, accuracy: 0.001)
        XCTAssertEqual(HapticMapper(range: 3, strength: 0).strength, 0.2)
    }
}

final class SmootherAndSchedulerTests: XCTestCase {
    func testSmootherFastAttackSlowRelease() {
        var s = DistanceSmoother()
        XCTAssertEqual(s.update(3), 3)
        let closer = s.update(1)!
        XCTAssertLessThan(closer, 1.6)                 // attacks quickly
        var t = DistanceSmoother(); _ = t.update(1)
        let farther = t.update(3)!
        XCTAssertLessThan(farther, 2)                  // releases slowly
    }

    func testSmootherDropsAfterMisses() {
        var s = DistanceSmoother()
        _ = s.update(2)
        for _ in 0..<3 { XCTAssertNotNil(s.update(nil)) }
        XCTAssertNil(s.update(nil))
    }

    func testSchedulerRhythm() {
        var t = TapScheduler()
        XCTAssertTrue(t.shouldTap(now: 0, interval: 0.5))
        XCTAssertFalse(t.shouldTap(now: 0.2, interval: 0.5))
        XCTAssertTrue(t.shouldTap(now: 0.5, interval: 0.5))
        // Obstacle suddenly closer: a shorter interval fires sooner.
        XCTAssertTrue(t.shouldTap(now: 0.62, interval: 0.1))
        XCTAssertFalse(t.shouldTap(now: 0.7, interval: nil))
        XCTAssertTrue(t.shouldTap(now: 0.71, interval: 0.5))  // restarts immediately
    }
}
