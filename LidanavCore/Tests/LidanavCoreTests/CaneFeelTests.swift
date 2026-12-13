import XCTest
@testable import LidanavCore

final class CaneGeometryTests: XCTestCase {
    let geo = ScanGeometry.typicalPortrait

    func testTipOnAxisWhenCaneMatchesPhoneTilt() {
        let p = CaneGeometry.projectTip(geometry: geo, cameraTiltDegrees: 40, length: 1.2, pointingAngleDegrees: 40)
        XCTAssertEqual(p.viewX, 0.5, accuracy: 1e-6)
        XCTAssertEqual(p.viewY, 0.5, accuracy: 1e-6)
        XCTAssertTrue(p.inFieldOfView)
        XCTAssertEqual(p.extraPitchDegrees, 0, accuracy: 1e-9)
        XCTAssertEqual(p.rayDegreesBelowHorizon, 40, accuracy: 0.01)
    }

    func testTipSitsBelowCentreWhenCanePointsDownMoreThanPhone() {
        let p = CaneGeometry.projectTip(geometry: geo, cameraTiltDegrees: 20, length: 1.2, pointingAngleDegrees: 40)
        XCTAssertEqual(p.viewX, 0.5, accuracy: 1e-6)
        XCTAssertGreaterThan(p.viewY, 0.5)
        XCTAssertTrue(p.inFieldOfView)
        XCTAssertEqual(p.extraPitchDegrees, 20, accuracy: 1e-9)
    }

    func testTipClampedWhenOutsideFieldOfView() {
        // Vertical FOV is 66°, so 33° below the axis is the bottom edge. A 50° cane with an upright phone is outside.
        let p = CaneGeometry.projectTip(geometry: geo, cameraTiltDegrees: 0, length: 1.2, pointingAngleDegrees: 50)
        XCTAssertFalse(p.inFieldOfView)
        XCTAssertGreaterThan(p.viewY, 0.95)
        XCTAssertEqual(p.viewX, 0.5, accuracy: 0.05)
    }

    func testExpectedGroundDistanceAlongCaneIsTheLength() {
        let d = CaneGeometry.expectedGroundDistance(length: 1.2, pointingAngleDegrees: 40, rayDegreesBelowHorizon: 40)
        XCTAssertEqual(d, 1.2, accuracy: 0.001)
    }

    func testExpectedGroundDistanceOnAShallowerRay() {
        // Same tip height, shallower ray: the ground is farther along that ray.
        let d = CaneGeometry.expectedGroundDistance(length: 1.2, pointingAngleDegrees: 40, rayDegreesBelowHorizon: 30)
        let expected = 1.2 * sin(40 * Double.pi / 180) / sin(30 * Double.pi / 180)
        XCTAssertEqual(d, Float(expected), accuracy: 0.001)
        XCTAssertGreaterThan(d, 1.2)
    }

    func testUsedAngleMatchesPhoneWhenTiltedDown() {
        let c = CaneCalibration(pointingAngleDegrees: 30, matchPhoneTilt: true)
        XCTAssertEqual(c.usedAngle(cameraTiltDegrees: 45), 45)
        XCTAssertEqual(c.usedAngle(cameraTiltDegrees: 5), 30, "too flat to match; fall back to the set angle")
    }

    func testLengthAndAngleAreClamped() {
        XCTAssertEqual(CaneCalibration.clampLength(0.2), 0.9)
        XCTAssertEqual(CaneCalibration.clampLength(3), 1.7)
        XCTAssertEqual(CaneCalibration.clampLength(.nan), 1.2)
        XCTAssertEqual(CaneCalibration.clampAngle(0), 15)
        XCTAssertEqual(CaneCalibration.clampAngle(90), 70)
    }

    func testHeightOffsetPositiveForACloserHit() {
        let step = CaneTipSampler.heightOffset(hit: 1.05, expected: 1.2, rayDegreesBelowHorizon: 40)!
        let expectedStep = Float((1.2 - 1.05) * sin(40 * Double.pi / 180))
        XCTAssertEqual(step, expectedStep, accuracy: 0.002)
        XCTAssertGreaterThan(step, 0, "a closer surface is a step up")
        let drop = CaneTipSampler.heightOffset(hit: 1.4, expected: 1.2, rayDegreesBelowHorizon: 40)!
        XCTAssertLessThan(drop, 0, "a farther surface is a drop")
    }
}

final class SurfaceTextureTests: XCTestCase {
    func testSmoothPlaneHasLowRoughness() {
        let g = makeGrid(width: 48, height: 48, fill: 1.2)
        var o = DepthSamplerOptions(); o.stride = 1
        let r = SurfaceTexture.roughness(in: g, region: .centered(x: 0.5, y: 0.5, halfWidth: 0.2, halfHeight: 0.2), options: o)
        XCTAssertLessThan(r, 0.08)
    }

    func testGentleSlopeStillCountsAsSmooth() {
        // A ramping plane has a slope, but little high-frequency variation... actually neighbour diffs are constant and non-zero.
        // A 1% slope across 48 pixels of a 1.2 m surface is small. 0.01m * 2 / 48 ≈ 0.0004 per pixel, well below roughScale.
        var d = [Float](repeating: 0, count: 48 * 48)
        let c = [UInt8](repeating: 2, count: 48 * 48)
        for y in 0..<48 {
            for x in 0..<48 { d[y * 48 + x] = 1.2 + 0.002 * Float(x) }
        }
        let g = DepthGrid(width: 48, height: 48, depth: d, confidence: c)
        var o = DepthSamplerOptions(); o.stride = 1
        let r = SurfaceTexture.roughness(in: g, region: .centered(x: 0.5, y: 0.5, halfWidth: 0.3, halfHeight: 0.3), options: o)
        XCTAssertLessThan(r, 0.2, "a gentle slope should not feel like gravel, got \(r)")
    }

    func testNoisyDepthHasHighRoughness() {
        var d = [Float](repeating: 1.2, count: 48 * 48)
        let c = [UInt8](repeating: 2, count: 48 * 48)
        for y in 0..<48 {
            for x in 0..<48 {
                d[y * 48 + x] = 1.2 + ((x + y) % 2 == 0 ? 0.04 : -0.04)
            }
        }
        let g = DepthGrid(width: 48, height: 48, depth: d, confidence: c)
        var o = DepthSamplerOptions(); o.stride = 1
        let r = SurfaceTexture.roughness(in: g, region: .centered(x: 0.5, y: 0.5, halfWidth: 0.3, halfHeight: 0.3), options: o)
        XCTAssertGreaterThan(r, 0.5, "checkerboard of 8 cm swings should feel rough, got \(r)")
    }

    func testHardnessUsesFacingAndRoughness() {
        XCTAssertGreaterThan(SurfaceTexture.hardness(facing: 1, roughness: 0), 0.9)
        XCTAssertLessThan(SurfaceTexture.hardness(facing: 0, roughness: 0), 0.35)
        XCTAssertGreaterThan(SurfaceTexture.hardness(facing: nil, roughness: 0),
                             SurfaceTexture.hardness(facing: nil, roughness: 1))
    }
}

final class CaneTipSamplerTests: XCTestCase {
    func testSamplesCentreWhenCaneMatchesTilt() {
        let g = makeGrid(width: 48, height: 64, fill: 1.2)
        let cal = CaneCalibration(length: 1.2, pointingAngleDegrees: 40, matchPhoneTilt: true)
        let s = CaneTipSampler.sample(grid: g, geometry: .typicalPortrait, calibration: cal,
                                      cameraTiltDegrees: 40, viewToSensor: { ($0, $1) })
        XCTAssertEqual(s.hitDistance!, 1.2, accuracy: 0.01)
        XCTAssertEqual(s.expectedDistance, 1.2, accuracy: 0.01)
        XCTAssertTrue(s.projection.inFieldOfView)
        XCTAssertEqual(s.roughness, 0, accuracy: 0.05)
        XCTAssertEqual(s.floorHit!, 1.2, accuracy: 0.01)
        XCTAssertEqual(s.floorConfidence, 1, accuracy: 0.01)
    }

    func testFloorReadingIgnoresLowConfidencePixels() {
        let g = makeGrid(width: 48, height: 64, fill: 1.2, confidence: 1)
        let cal = CaneCalibration(length: 1.2, pointingAngleDegrees: 40, matchPhoneTilt: true)
        let s = CaneTipSampler.sample(grid: g, geometry: .typicalPortrait, calibration: cal,
                                      cameraTiltDegrees: 40, viewToSensor: { ($0, $1) })
        XCTAssertNotNil(s.hitDistance, "obstacle reading still uses the normal confidence setting")
        XCTAssertNil(s.floorHit, "floor reading needs high confidence")
        XCTAssertEqual(s.floorConfidence, 0)
    }

    func testPrefersCloserMeshHit() {
        let g = makeGrid(width: 48, height: 64, fill: 1.2)
        let cal = CaneCalibration(length: 1.2, pointingAngleDegrees: 40, matchPhoneTilt: true)
        let s = CaneTipSampler.sample(grid: g, geometry: .typicalPortrait, calibration: cal,
                                      cameraTiltDegrees: 40, viewToSensor: { ($0, $1) },
                                      meshHit: MeshHit(distance: 0.7, facing: 0.95))
        XCTAssertEqual(s.hitDistance!, 0.7, accuracy: 0.01)
        XCTAssertGreaterThan(s.hardness, 0.8)
    }
}

final class CaneFeelMapperTests: XCTestCase {
    static let s40 = Float(sin(40 * Double.pi / 180))
    /// Floor 1.2 m along a 40 degree ray is 0.771 m below the phone.
    static let floorBelow: Float = 1.2 * s40
    static let kerbHit: Float = (floorBelow + 0.15) / s40   // 15 cm drop
    static let stepHit: Float = (floorBelow - 0.15) / s40   // 15 cm step up

    func tip(_ hit: Float?, expected: Float = 1.2, ray: Double = 40, roughness: Float = 0,
             hardness: Float = 0.6, floorConfidence: Float = 1) -> CaneTipSample {
        let p = TipProjection(viewX: 0.5, viewY: 0.5, inFieldOfView: true,
                              rayDegreesBelowHorizon: ray, extraPitchDegrees: 0)
        let h = CaneTipSampler.heightOffset(hit: hit, expected: expected, rayDegreesBelowHorizon: ray)
        return CaneTipSample(hitDistance: hit, expectedDistance: expected, length: 1.2, projection: p,
                             roughness: roughness, hardness: hardness, heightDelta: h,
                             validFraction: hit == nil ? 0 : 1,
                             floorHit: hit, floorConfidence: hit == nil ? 0 : floorConfidence)
    }

    /// Learns the floor with a few steady frames, 20 ms apart. Returns the next time.
    @discardableResult
    func settle(_ m: inout CaneFeelMapper, roughness: Float = 0, at t0: Double = 0) -> Double {
        var t = t0
        for _ in 0..<6 {
            _ = m.update(sample: tip(1.2, roughness: roughness), yawRateDegreesPerSecond: 0, now: t)
            t += 0.02
        }
        return t
    }

    /// Feeds the same sample for `seconds` at 50 frames a second and returns every event.
    func feed(_ m: inout CaneFeelMapper, _ sample: CaneTipSample, from t0: Double, seconds: Double,
              last: inout CaneHapticState) -> (events: [CaneEvent], next: Double) {
        var events: [CaneEvent] = []
        var t = t0
        while t < t0 + seconds - 1e-9 {
            last = m.update(sample: sample, yawRateDegreesPerSecond: 0, now: t)
            if last.event != .none { events.append(last.event) }
            t += 0.02
        }
        return (events, t)
    }

    func testSilentInAirUntilTheTipTouches() {
        var m = CaneFeelMapper()
        let s = m.update(sample: tip(nil), yawRateDegreesPerSecond: 0, now: 0)
        XCTAssertEqual(s.contact, .none)
        XCTAssertEqual(s.surface, .silence)
        let far = m.update(sample: tip(3.5), yawRateDegreesPerSecond: 0, now: 0.05)
        XCTAssertEqual(far.contact, .none)
        XCTAssertEqual(far.event, .none)
        XCTAssertNil(m.floorBaseline)
    }

    func testLearnsTheFloorThenSlidesFirmly() {
        var m = CaneFeelMapper()
        let t = settle(&m)
        XCTAssertEqual(m.floorBaseline!, Self.floorBelow, accuracy: 0.005)
        let s = m.update(sample: tip(1.2), yawRateDegreesPerSecond: 0, now: t)
        XCTAssertEqual(s.contact, .sliding)
        XCTAssertEqual(s.event, .none)
        if case let .sliding(intensity, sharpness, ticks, _) = s.surface {
            XCTAssertGreaterThan(intensity, 0.3, "constant contact must be unmistakable while walking")
            XCTAssertLessThan(intensity, 0.55)
            XCTAssertGreaterThan(sharpness, 0.25)
            XCTAssertLessThan(sharpness, 0.45)
            XCTAssertNil(ticks)
        } else {
            XCTFail("expected sliding, got \(s.surface)")
        }
    }

    func testRoughGroundIsGrainierAndTicked() {
        var m = CaneFeelMapper()
        let t = settle(&m, roughness: 0.85)
        let s = m.update(sample: tip(1.2, roughness: 0.85), yawRateDegreesPerSecond: 0, now: t)
        if case let .sliding(intensity, sharpness, ticks, tickI) = s.surface {
            XCTAssertGreaterThan(sharpness, 0.6)
            XCTAssertGreaterThan(intensity, 0.45)
            XCTAssertNotNil(ticks)
            XCTAssertGreaterThan(tickI, 0.45)
        } else {
            XCTFail("expected sliding, got \(s.surface)")
        }
    }

    // MARK: Obstacles: must behave exactly as before

    func testObstacleClackThenPress() {
        var m = CaneFeelMapper()
        let t = settle(&m)
        let hit = m.update(sample: tip(0.6, hardness: 0.9), yawRateDegreesPerSecond: 0, now: t)
        XCTAssertEqual(hit.contact, .obstacle)
        XCTAssertEqual(hit.event, .clack)
        if case let .pressing(intensity, sharpness) = hit.surface {
            XCTAssertGreaterThan(intensity, 0.85)
            XCTAssertGreaterThan(sharpness, 0.8)
        } else {
            XCTFail("expected pressing, got \(hit.surface)")
        }
        let hold = m.update(sample: tip(0.6, hardness: 0.9), yawRateDegreesPerSecond: 0, now: t + 0.02)
        XCTAssertEqual(hold.event, .none)
        XCTAssertEqual(hold.eventSequence, hit.eventSequence, "no new event while resting on it")
        if case .pressing = hold.surface { } else { XCTFail("should keep pressing") }
    }

    func testObstacleClacksStraightAwayEvenBeforeTheFloorIsLearned() {
        var m = CaneFeelMapper()
        let s = m.update(sample: tip(0.6, hardness: 0.9), yawRateDegreesPerSecond: 0, now: 0)
        XCTAssertEqual(s.event, .clack, "obstacles need no persistence or floor")
    }

    func testObstacleClacksEvenWhenFloorConfidenceIsLow() {
        var m = CaneFeelMapper()
        let t = settle(&m)
        let s = m.update(sample: tip(0.6, floorConfidence: 0.05), yawRateDegreesPerSecond: 0, now: t)
        XCTAssertEqual(s.event, .clack)
    }

    func testLosingTheObstacleIsNotADropOff() {
        var m = CaneFeelMapper()
        var t = settle(&m)
        _ = m.update(sample: tip(0.6), yawRateDegreesPerSecond: 0, now: t); t += 0.02
        var last = CaneHapticState.idle
        let r = feed(&m, tip(nil), from: t, seconds: 1, last: &last)
        XCTAssertTrue(r.events.isEmpty, "got \(r.events)")
        XCTAssertEqual(last.surface, .silence)
    }

    func testHarderObstacleMakesAStrongerPress() {
        let soft = CaneFeelMapper().pressing(hardness: 0.2)
        let hard = CaneFeelMapper().pressing(hardness: 1)
        if case let .pressing(iSoft, sSoft) = soft, case let .pressing(iHard, sHard) = hard {
            XCTAssertGreaterThan(iHard, iSoft)
            XCTAssertGreaterThan(sHard, sSoft)
        } else {
            XCTFail("expected pressing")
        }
    }

    // MARK: No false steps or drop-offs

    func testASingleFrameSpikeIsIgnored() {
        var m = CaneFeelMapper()
        var t = settle(&m)
        for hit in [Self.kerbHit, 1.2, Self.stepHit, 1.2, Self.kerbHit, Self.kerbHit, 1.2] {
            let s = m.update(sample: tip(hit), yawRateDegreesPerSecond: 0, now: t)
            XCTAssertEqual(s.event, .none)
            XCTAssertEqual(s.contact, .sliding)
            t += 0.02
        }
    }

    func testNoisyFloorNeverAnnounces() {
        var m = CaneFeelMapper(calibration: CaneCalibration(sensitivity: 1))
        var t = settle(&m)
        var seed: UInt32 = 12345
        for _ in 0..<500 {
            seed = seed &* 1_103_515_245 &+ 12345
            let noise = (Float(seed >> 16 & 0x7fff) / 32767 - 0.5) * 0.10   // +/- 5 cm of floor height
            let hit = (Self.floorBelow + noise) / Self.s40
            let s = m.update(sample: tip(hit), yawRateDegreesPerSecond: 0, now: t)
            XCTAssertEqual(s.event, .none, "false event at \(t)")
            t += 0.02
        }
    }

    func testLowConfidenceReadingsNeverMakeADropOffOrStep() {
        var m = CaneFeelMapper()
        let t = settle(&m)
        var last = CaneHapticState.idle
        let r1 = feed(&m, tip(Self.kerbHit, floorConfidence: 0.1), from: t, seconds: 1, last: &last)
        XCTAssertTrue(r1.events.isEmpty)
        XCTAssertEqual(last.contact, .none, "goes quiet once confidence has been low for a while")
        let r2 = feed(&m, tip(Self.stepHit, floorConfidence: 0.1), from: r1.next, seconds: 1, last: &last)
        XCTAssertTrue(r2.events.isEmpty)
    }

    func testLostDepthIsNotADropOff() {
        var m = CaneFeelMapper()
        let t = settle(&m)
        var last = CaneHapticState.idle
        let r = feed(&m, tip(nil), from: t, seconds: 1, last: &last)
        XCTAssertTrue(r.events.isEmpty, "got \(r.events)")
        XCTAssertEqual(last.surface, .silence)
    }

    func testTiltingThePhoneDoesNotFakeAStepOrDrop() {
        // With "match the phone's tilt", the cane angle follows the phone, but the floor stays put.
        var m = CaneFeelMapper()
        var t = settle(&m)
        for ray in [40.0, 50, 60, 55, 45, 35, 30, 40] {
            let s = Float(sin(ray * Double.pi / 180))
            let hit = Self.floorBelow / s
            for _ in 0..<15 {
                let st = m.update(sample: tip(hit, expected: 1.2, ray: ray), yawRateDegreesPerSecond: 0, now: t)
                XCTAssertEqual(st.event, .none, "false event at \(ray) degrees")
                t += 0.02
            }
        }
    }

    // MARK: Real steps and drop-offs

    func testRealKerbFallsThenThudsOnce() {
        var m = CaneFeelMapper()
        let t = settle(&m)
        var last = CaneHapticState.idle
        var sawFalling = false
        var events: [CaneEvent] = []
        var now = t
        for _ in 0..<40 {
            last = m.update(sample: tip(Self.kerbHit), yawRateDegreesPerSecond: 0, now: now)
            if last.surface == .falling { sawFalling = true }
            if last.event != .none { events.append(last.event) }
            now += 0.02
        }
        XCTAssertTrue(sawFalling, "the rumble should drop away before the thud")
        XCTAssertEqual(events, [.thud])
        XCTAssertEqual(last.contact, .falling)
    }

    func testKerbNeedsSeveralFramesBeforeFalling() {
        var m = CaneFeelMapper()
        var t = settle(&m)
        for _ in 0..<3 {
            let s = m.update(sample: tip(Self.kerbHit), yawRateDegreesPerSecond: 0, now: t)
            XCTAssertEqual(s.contact, .sliding)
            t += 0.02
        }
    }

    func testStepUpBumpsOnceAndReturningIsQuiet() {
        var m = CaneFeelMapper()
        let t = settle(&m)
        var last = CaneHapticState.idle
        let up = feed(&m, tip(Self.stepHit), from: t, seconds: 0.5, last: &last)
        XCTAssertEqual(up.events, [.bump])
        XCTAssertEqual(last.contact, .sliding)
        let back = feed(&m, tip(1.2), from: up.next, seconds: 0.5, last: &last)
        XCTAssertTrue(back.events.isEmpty)
    }

    func testWalkingDownAKerbBecomesTheNewFloorSilently() {
        var m = CaneFeelMapper()
        let t = settle(&m)
        var last = CaneHapticState.idle
        let r = feed(&m, tip(Self.kerbHit), from: t, seconds: 3, last: &last)
        XCTAssertEqual(r.events, [.thud])
        XCTAssertEqual(m.level, .floor)
        XCTAssertEqual(m.floorBaseline!, Self.floorBelow + 0.15, accuracy: 0.01)
        XCTAssertEqual(last.contact, .sliding)
    }

    func testHighSensitivityFlagsASmallerDrop() {
        let ninecm = (Self.floorBelow + 0.09) / Self.s40
        var high = CaneFeelMapper(calibration: CaneCalibration(sensitivity: 1))
        var low = CaneFeelMapper(calibration: CaneCalibration(sensitivity: 0.2))
        let t = settle(&high)
        settle(&low)
        var lh = CaneHapticState.idle, ll = CaneHapticState.idle
        let h = feed(&high, tip(ninecm), from: t, seconds: 0.6, last: &lh)
        let l = feed(&low, tip(ninecm), from: t, seconds: 0.6, last: &ll)
        XCTAssertEqual(h.events, [.thud])
        XCTAssertTrue(l.events.isEmpty)
    }

    // MARK: Technique, texture, reset

    func testTwoPointTouchIsSilentWhileSlidingAndTapsOnReversal() {
        var m = CaneFeelMapper(technique: .twoPointTouch)
        let t = settle(&m)
        let slide = m.update(sample: tip(1.2), yawRateDegreesPerSecond: 40, now: t)
        XCTAssertEqual(slide.contact, .sliding)
        XCTAssertEqual(slide.surface, .silence)
        _ = m.update(sample: tip(1.2), yawRateDegreesPerSecond: 50, now: t + 0.1)
        let tap = m.update(sample: tip(1.2), yawRateDegreesPerSecond: -40, now: t + 0.2)
        XCTAssertEqual(tap.event, .sweepTap)
        let again = m.update(sample: tip(1.2), yawRateDegreesPerSecond: -40, now: t + 0.25)
        XCTAssertEqual(again.event, .none)
    }

    func testTwoPointStillClacksOnAnObstacle() {
        var m = CaneFeelMapper(technique: .twoPointTouch)
        let t = settle(&m)
        let hit = m.update(sample: tip(0.55), yawRateDegreesPerSecond: 0, now: t)
        XCTAssertEqual(hit.event, .clack)
        if case .pressing = hit.surface { } else { XCTFail("obstacle press should still play in two-point touch") }
    }

    func testTextureStrengthScalesTheSlide() {
        var cal = CaneCalibration(); cal.textureStrength = 0.5
        let half = CaneFeelMapper(calibration: cal, strength: 1).sliding(roughness: 0.5)
        let full = CaneFeelMapper(strength: 1).sliding(roughness: 0.5)
        if case let .sliding(iHalf, _, _, tHalf) = half, case let .sliding(iFull, _, _, tFull) = full {
            XCTAssertEqual(iHalf, iFull * 0.5 / 0.8, accuracy: 0.02)
            XCTAssertLessThan(tHalf, tFull)
        }
    }

    func testResetForgetsTheFloor() {
        var m = CaneFeelMapper()
        settle(&m)
        XCTAssertNotNil(m.floorBaseline)
        m.reset()
        XCTAssertNil(m.floorBaseline)
        let s = m.update(sample: tip(nil), yawRateDegreesPerSecond: 0, now: 5)
        XCTAssertEqual(s.contact, .none)
        XCTAssertEqual(s.event, .none)
    }
}

final class SweepReversalTests: XCTestCase {
    func testFiresOnDirectionChangeAfterARealSweep() {
        var d = SweepReversalDetector()
        XCTAssertFalse(d.update(rate: 40, now: 0, sensitivity: 0.6))
        XCTAssertFalse(d.update(rate: 50, now: 0.1, sensitivity: 0.6))
        XCTAssertTrue(d.update(rate: -30, now: 0.2, sensitivity: 0.6))
    }

    func testJitterDoesNotFire() {
        var d = SweepReversalDetector()
        XCTAssertFalse(d.update(rate: 5, now: 0, sensitivity: 0.6), "below the still threshold")
        XCTAssertFalse(d.update(rate: -5, now: 0.05, sensitivity: 0.6))
        XCTAssertFalse(d.update(rate: 6, now: 0.1, sensitivity: 0.6))
    }

    func testPausePreventsADoubleTap() {
        var d = SweepReversalDetector()
        _ = d.update(rate: 40, now: 0, sensitivity: 0.6)
        XCTAssertTrue(d.update(rate: -40, now: 0.2, sensitivity: 0.6))
        XCTAssertFalse(d.update(rate: 40, now: 0.25, sensitivity: 0.6), "too soon")
        // The 0.25 sample already turned right, so the next counted tap is the following left reversal.
        XCTAssertTrue(d.update(rate: -40, now: 0.5, sensitivity: 0.6))
    }

    func testALongStillPeriodForgetsTheOldSweep() {
        var d = SweepReversalDetector()
        _ = d.update(rate: 50, now: 0, sensitivity: 0.6)
        XCTAssertFalse(d.update(rate: 0, now: 0.1, sensitivity: 0.6))
        XCTAssertFalse(d.update(rate: 0, now: 0.8, sensitivity: 0.6))
        XCTAssertFalse(d.update(rate: -12, now: 0.9, sensitivity: 0.6), "a nudge after a long pause is not a sweep end")
    }

    func testHigherSensitivityAcceptsASlowerSweep() {
        var high = SweepReversalDetector()
        var low = SweepReversalDetector()
        _ = high.update(rate: 16, now: 0, sensitivity: 1)
        _ = low.update(rate: 16, now: 0, sensitivity: 0.2)
        XCTAssertTrue(high.update(rate: -16, now: 0.3, sensitivity: 1))
        XCTAssertFalse(low.update(rate: -16, now: 0.3, sensitivity: 0.2))
    }
}

final class CanePowerPolicyTests: XCTestCase {
    func testCaneStyleMeetsTheLatencyTarget() {
        let d = PowerPolicy.decide(thermal: .nominal, lowPowerMode: false, batteryLevel: 0.8, hapticStyle: .cane)
        XCTAssertFalse(d.mustPause)
        XCTAssertGreaterThanOrEqual(d.analysisRate, 34, "period must stay under 30 ms in normal conditions")
        XCTAssertEqual(1.0 / d.analysisRate, 1.0 / PowerPolicy.caneNormalRate, accuracy: 1e-9)
    }

    func testClassicRateIsUnchanged() {
        let d = PowerPolicy.decide(thermal: .nominal, lowPowerMode: false, batteryLevel: 0.8)
        XCTAssertEqual(d.analysisRate, PowerPolicy.normalRate)
    }

    func testCaneStyleStillSlowsWhenHotOrSaving() {
        let hot = PowerPolicy.decide(thermal: .serious, lowPowerMode: false, batteryLevel: 0.8, hapticStyle: .cane)
        XCTAssertEqual(hot.analysisRate, PowerPolicy.caneHotRate)
        let save = PowerPolicy.decide(thermal: .nominal, lowPowerMode: true, batteryLevel: 0.8, hapticStyle: .cane)
        XCTAssertEqual(save.analysisRate, PowerPolicy.caneSavingRate)
        XCTAssertTrue(PowerPolicy.decide(thermal: .critical, lowPowerMode: false, batteryLevel: 1, hapticStyle: .cane).mustPause)
    }
}
