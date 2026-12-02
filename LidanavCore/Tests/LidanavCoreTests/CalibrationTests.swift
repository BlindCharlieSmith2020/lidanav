// SPDX-License-Identifier: GPL-2.0-or-later
import XCTest
@testable import LidanavCore

final class CalibrationRecorderTests: XCTestCase {
    /// Feeds steady readings at 30 frames a second and returns the last feedback.
    func run(_ r: inout CalibrationRecorder, seconds: Double, from t0: Double = 0, tilt: Double = 40,
             height: Float? = 0.95, conf: Float = 1, yaw: Double = 0,
             jitter: (Int) -> Float = { _ in 0 }) -> (CalibrationFeedback, Double, [CalibrationFeedback]) {
        var t = t0
        var i = 0
        var last = CalibrationFeedback.cantSeeFloor
        var all: [CalibrationFeedback] = []
        while t < t0 + seconds - 1e-9 {
            last = r.update(tiltDegrees: tilt, yawRateDegreesPerSecond: yaw,
                            floorBelowPhone: height.map { $0 + jitter(i) }, floorConfidence: conf, now: t)
            all.append(last)
            if case .done = last { return (last, t, all) }
            t += 1.0 / 30
            i += 1
        }
        return (last, t, all)
    }

    func testSteadyHoldCalibratesAfterAboutThreeSeconds() {
        var r = CalibrationRecorder()
        let (fb, t, _) = run(&r, seconds: 5, jitter: { i in i % 2 == 0 ? 0.01 : -0.01 })
        guard case let .done(c) = fb else { return XCTFail("expected done, got \(fb)") }
        XCTAssertEqual(c.phoneHeight, 0.95, accuracy: 0.011)
        XCTAssertEqual(c.tiltDegrees, 40, accuracy: 0.01)
        XCTAssertLessThanOrEqual(c.spread, 0.021)
        XCTAssertEqual(t, 3, accuracy: 0.1)
    }

    func testProgressRisesWhileHoldingStill() {
        var r = CalibrationRecorder()
        let (_, _, all) = run(&r, seconds: 2)
        let progress = all.compactMap { fb -> Double? in
            if case let .holdStill(p) = fb { return p } else { return nil }
        }
        XCTAssertEqual(progress, progress.sorted())
        XCTAssertGreaterThan(progress.last!, 0.6)
    }

    func testTurningIsTooMuchMovementAndNeverFinishes() {
        var r = CalibrationRecorder()
        let (fb, _, _) = run(&r, seconds: 6, yaw: 40)
        XCTAssertEqual(fb, .tooMuchMovement)
    }

    func testBobbingUpAndDownRestartsTheWindow() {
        var r = CalibrationRecorder()
        // 8 cm swings every half second.
        let (fb, _, all) = run(&r, seconds: 6, jitter: { i in (i / 15) % 2 == 0 ? 0 : 0.08 })
        if case .done = fb { XCTFail("should not calibrate while bobbing") }
        XCTAssertTrue(all.contains(.tooMuchMovement))
    }

    func testTiltingRestartsTheWindow() {
        var r = CalibrationRecorder()
        var t = 0.0
        for i in 0..<120 {
            let tilt = 40 + 20 * sin(Double(i) / 10)   // nodding
            let fb = r.update(tiltDegrees: tilt, yawRateDegreesPerSecond: 0, floorBelowPhone: 0.95,
                              floorConfidence: 1, now: t)
            if case .done = fb { XCTFail("should not calibrate while nodding") }
            t += 1.0 / 30
        }
    }

    func testFlatPhoneAsksToTiltDown() {
        var r = CalibrationRecorder()
        XCTAssertEqual(run(&r, seconds: 1, tilt: 5).0, .tiltDown)
        XCTAssertEqual(run(&r, seconds: 1, tilt: 85).0, .tiltUp)
    }

    func testNoFloorOrLowConfidenceOrImplausibleHeight() {
        var r = CalibrationRecorder()
        XCTAssertEqual(run(&r, seconds: 1, height: nil).0, .cantSeeFloor)
        XCTAssertEqual(run(&r, seconds: 1, conf: 0.2).0, .cantSeeFloor)
        XCTAssertEqual(run(&r, seconds: 1, height: 3).0, .cantSeeFloor)
    }

    func testRecoversAfterAProblem() {
        var r = CalibrationRecorder()
        let (bad, t, _) = run(&r, seconds: 1, yaw: 60)
        XCTAssertEqual(bad, .tooMuchMovement)
        let (fb, _, _) = run(&r, seconds: 5, from: t)
        guard case .done = fb else { return XCTFail("expected done after holding still, got \(fb)") }
    }

    func testPromptsAreSpeakable() {
        let c = FloorCalibration(phoneHeight: 0.95, tiltDegrees: 40.4, spread: 0.01, samples: 90)
        XCTAssertEqual(c.spokenHeight, "95 centimetres")
        XCTAssertEqual(c.spokenTilt, "40 degrees down")
        XCTAssertEqual(FloorCalibration(phoneHeight: 1.12, tiltDegrees: 1, spread: 0, samples: 1).spokenHeight, "1.1 metres")
        XCTAssertTrue(CalibrationFeedback.done(c).prompt.contains("95 centimetres"))
        XCTAssertFalse(CalibrationFeedback.tooMuchMovement.prompt.isEmpty)
    }

    func testCalibrationRoundTripsThroughJSON() throws {
        let c = FloorCalibration(phoneHeight: 0.95, tiltDegrees: 40, spread: 0.01, samples: 90)
        let back = try JSONDecoder().decode(FloorCalibration.self, from: JSONEncoder().encode(c))
        XCTAssertEqual(back, c)
    }
}

final class CalibrationSpeechThrottleTests: XCTestCase {
    func testSpeaksChangesButNotEveryFrame() {
        var s = CalibrationSpeechThrottle()
        XCTAssertNotNil(s.phrase(for: .tooMuchMovement, now: 0))
        XCTAssertNil(s.phrase(for: .tooMuchMovement, now: 1))          // same problem, too soon
        XCTAssertNil(s.phrase(for: .cantSeeFloor, now: 1.5))           // new problem, still too soon
        XCTAssertNotNil(s.phrase(for: .cantSeeFloor, now: 3))
        XCTAssertNotNil(s.phrase(for: .cantSeeFloor, now: 8.1))        // repeat after 5 s
    }

    func testHoldStillThenCountdownThenDone() {
        var s = CalibrationSpeechThrottle()
        XCTAssertEqual(s.phrase(for: .holdStill(progress: 0), now: 0), "Good. Hold still.")
        XCTAssertNil(s.phrase(for: .holdStill(progress: 0.2), now: 0.6))
        XCTAssertEqual(s.phrase(for: .holdStill(progress: 0.4), now: 1.2), "2")
        XCTAssertNil(s.phrase(for: .holdStill(progress: 0.5), now: 1.5))
        XCTAssertEqual(s.phrase(for: .holdStill(progress: 0.7), now: 2.1), "1")
        let c = FloorCalibration(phoneHeight: 0.95, tiltDegrees: 40, spread: 0.01, samples: 90)
        XCTAssertNotNil(s.phrase(for: .done(c), now: 3))
    }
}

final class CalibratedCaneFeelTests: XCTestCase {
    static let s40 = Float(sin(40 * Double.pi / 180))
    static let floorBelow: Float = 1.2 * s40          // 0.771 m
    static let cal = FloorCalibration(phoneHeight: floorBelow, tiltDegrees: 40, spread: 0.01, samples: 90)

    func tip(_ hit: Float?, ray: Double = 40, floorConfidence: Float = 1) -> CaneTipSample {
        let p = TipProjection(viewX: 0.5, viewY: 0.5, inFieldOfView: true,
                              rayDegreesBelowHorizon: ray, extraPitchDegrees: 0)
        let h = CaneTipSampler.heightOffset(hit: hit, expected: 1.2, rayDegreesBelowHorizon: ray)
        return CaneTipSample(hitDistance: hit, expectedDistance: 1.2, length: 1.2, projection: p,
                             roughness: 0, hardness: 0.6, heightDelta: h, validFraction: hit == nil ? 0 : 1,
                             floorHit: hit, floorConfidence: hit == nil ? 0 : floorConfidence)
    }

    func hitFor(below: Float, ray: Double = 40) -> Float { below / Float(sin(ray * Double.pi / 180)) }

    func calibrated(sensitivity: Float = 0.6) -> CaneFeelMapper {
        var m = CaneFeelMapper(calibration: CaneCalibration(sensitivity: sensitivity))
        m.floorCalibration = Self.cal
        return m
    }

    func feed(_ m: inout CaneFeelMapper, _ hit: Float?, from t0: Double, seconds: Double, yaw: Double = 0,
              last: inout CaneHapticState) -> ([CaneEvent], Double) {
        var events: [CaneEvent] = []
        var t = t0
        while t < t0 + seconds - 1e-9 {
            last = m.update(sample: tip(hit), yawRateDegreesPerSecond: yaw, now: t)
            if last.event != .none { events.append(last.event) }
            t += 0.02
        }
        return (events, t)
    }

    func testFloorIsAnchoredToTheCalibration() {
        var m = calibrated()
        var last = CaneHapticState.idle
        // Held 6 cm higher than calibrated: still the floor, no events, baseline stays near the calibration.
        let r = feed(&m, hitFor(below: Self.floorBelow + 0.06), from: 0, seconds: 2, last: &last)
        XCTAssertTrue(r.0.isEmpty)
        XCTAssertEqual(last.contact, .sliding)
        XCTAssertLessThanOrEqual(abs(m.floorBaseline! - Self.floorBelow), m.anchorTolerance + 1e-4)
    }

    func testWrongFloorFarFromTheCalibrationIsNotLearned() {
        // A low platform 27 cm up at the start (below the obstacle height) must not become "the floor".
        var m = calibrated()
        var last = CaneHapticState.idle
        let r = feed(&m, hitFor(below: Self.floorBelow - 0.27), from: 0, seconds: 1, last: &last)
        XCTAssertTrue(r.0.isEmpty)
        XCTAssertNil(m.floorBaseline)
        XCTAssertEqual(last.contact, .none)
    }

    func testSlowDriftCannotWalkTheFloorAway() {
        var m = calibrated(sensitivity: 1)
        var last = CaneHapticState.idle
        var t = feed(&m, hitFor(below: Self.floorBelow), from: 0, seconds: 0.5, last: &last).1
        // Creep 2 mm per frame lower for 3 s: an uncalibrated floor could follow this.
        var b = Self.floorBelow
        for _ in 0..<150 {
            b += 0.002
            _ = m.update(sample: tip(hitFor(below: b)), yawRateDegreesPerSecond: 0, now: t)
            t += 0.02
        }
        XCTAssertLessThanOrEqual(m.floorBaseline!, Self.floorBelow + m.anchorTolerance + 1e-4)
    }

    func testRealKerbStillThudsOnceWhenCalibrated() {
        var m = calibrated()
        var last = CaneHapticState.idle
        let t = feed(&m, hitFor(below: Self.floorBelow), from: 0, seconds: 0.3, last: &last).1
        let r = feed(&m, hitFor(below: Self.floorBelow + 0.15), from: t, seconds: 3, last: &last)
        XCTAssertEqual(r.0, [.thud])
        XCTAssertEqual(last.contact, .falling, "standing at a kerb keeps it marked as a drop-off")
    }

    func testRealStepStillBumpsOnceWhenCalibrated() {
        var m = calibrated()
        var last = CaneHapticState.idle
        let t = feed(&m, hitFor(below: Self.floorBelow), from: 0, seconds: 0.3, last: &last).1
        let r = feed(&m, hitFor(below: Self.floorBelow - 0.15), from: t, seconds: 1, last: &last)
        XCTAssertEqual(r.0, [.bump])
    }

    func testFastSweepsDoNotMakeStepsOrDrops() {
        var m = calibrated()
        var last = CaneHapticState.idle
        let t = feed(&m, hitFor(below: Self.floorBelow), from: 0, seconds: 0.3, last: &last).1
        let r = feed(&m, hitFor(below: Self.floorBelow + 0.2), from: t, seconds: 1, yaw: 200, last: &last)
        XCTAssertTrue(r.0.isEmpty, "got \(r.0)")
    }

    func testInconsistentReadingsDoNotMakeAStep() {
        var m = calibrated()
        var last = CaneHapticState.idle
        var t = feed(&m, hitFor(below: Self.floorBelow), from: 0, seconds: 0.3, last: &last).1
        // Flickering between 12 and 26 cm up: the readings disagree, so it isn't a real step.
        for i in 0..<60 {
            let up: Float = i % 2 == 0 ? 0.12 : 0.26
            let s = m.update(sample: tip(hitFor(below: Self.floorBelow - up)), yawRateDegreesPerSecond: 0, now: t)
            XCTAssertNotEqual(s.event, .bump)
            t += 0.02
        }
    }

    func testGrazingRaysAreNotTrustedForTheFloor() {
        let s = tip(hitFor(below: Self.floorBelow, ray: 10), ray: 10)
        XCTAssertNil(s.floorBelowPhone)
    }

    func testObstacleStillClacksWhenCalibrated() {
        var m = calibrated()
        let s = m.update(sample: tip(0.6), yawRateDegreesPerSecond: 0, now: 0)
        XCTAssertEqual(s.event, .clack)
    }
}
