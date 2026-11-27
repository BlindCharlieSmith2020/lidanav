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
        var c = [UInt8](repeating: 2, count: 48 * 48)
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
        var c = [UInt8](repeating: 2, count: 48 * 48)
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
    func tip(_ hit: Float?, expected: Float = 1.2, length: Float = 1.2,
             roughness: Float = 0, hardness: Float = 0.6, height: Float? = nil) -> CaneTipSample {
        let p = TipProjection(viewX: 0.5, viewY: 0.5, inFieldOfView: true,
                              rayDegreesBelowHorizon: 40, extraPitchDegrees: 0)
        let h = height ?? CaneTipSampler.heightOffset(hit: hit, expected: expected, rayDegreesBelowHorizon: 40)
        return CaneTipSample(hitDistance: hit, expectedDistance: expected, length: length, projection: p,
                             roughness: roughness, hardness: hardness, heightDelta: h, validFraction: hit == nil ? 0 : 1)
    }

    func testSilentInAirUntilTheTipTouches() {
        var m = CaneFeelMapper()
        let s = m.update(sample: tip(nil), yawRateDegreesPerSecond: 0, now: 0)
        XCTAssertEqual(s.contact, .none)
        XCTAssertEqual(s.surface, .silence)
        XCTAssertEqual(s.event, .none)
        let far = m.update(sample: tip(3.5), yawRateDegreesPerSecond: 0, now: 0.05)
        XCTAssertEqual(far.contact, .none)
        XCTAssertEqual(far.event, .none)
    }

    func testGroundContactIsALowSlideOnASmoothFloor() {
        var m = CaneFeelMapper()
        let s = m.update(sample: tip(1.2, roughness: 0), yawRateDegreesPerSecond: 0, now: 0)
        XCTAssertEqual(s.contact, .sliding)
        if case let .sliding(intensity, sharpness, ticks, _) = s.surface {
            XCTAssertGreaterThan(intensity, 0.05)
            XCTAssertLessThan(intensity, 0.3)
            XCTAssertLessThan(sharpness, 0.25)
            XCTAssertNil(ticks)
        } else {
            XCTFail("expected sliding, got \(s.surface)")
        }
    }

    func testRoughGroundIsGrainierAndTicked() {
        var m = CaneFeelMapper()
        let s = m.update(sample: tip(1.2, roughness: 0.85), yawRateDegreesPerSecond: 0, now: 0)
        if case let .sliding(intensity, sharpness, ticks, tickI) = s.surface {
            XCTAssertGreaterThan(sharpness, 0.4)
            XCTAssertGreaterThan(intensity, 0.15)
            XCTAssertNotNil(ticks)
            XCTAssertGreaterThan(tickI, 0.2)
        } else {
            XCTFail("expected sliding, got \(s.surface)")
        }
        let smooth = CaneFeelMapper().sliding(roughness: 0)
        let rough = CaneFeelMapper().sliding(roughness: 0.85)
        if case let .sliding(_, shSmooth, _, _) = smooth, case let .sliding(_, shRough, _, _) = rough {
            XCTAssertGreaterThan(shRough, shSmooth)
        }
    }

    func testObstacleClackThenPress() {
        var m = CaneFeelMapper()
        _ = m.update(sample: tip(1.2), yawRateDegreesPerSecond: 0, now: 0)
        let hit = m.update(sample: tip(0.6, hardness: 0.9), yawRateDegreesPerSecond: 0, now: 0.05)
        XCTAssertEqual(hit.contact, .obstacle)
        XCTAssertEqual(hit.event, .clack)
        XCTAssertEqual(hit.eventSequence, 1)
        if case let .pressing(intensity, sharpness) = hit.surface {
            XCTAssertGreaterThan(intensity, 0.6)
            XCTAssertGreaterThan(sharpness, 0.5)
        } else {
            XCTFail("expected pressing, got \(hit.surface)")
        }
        let hold = m.update(sample: tip(0.6, hardness: 0.9), yawRateDegreesPerSecond: 0, now: 0.1)
        XCTAssertEqual(hold.contact, .obstacle)
        XCTAssertEqual(hold.event, .none)
        XCTAssertEqual(hold.eventSequence, 1, "sequence must not increase without a new event")
        if case .pressing = hold.surface { } else { XCTFail("should keep pressing") }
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

    func testDropOffFallsThenThuds() {
        var m = CaneFeelMapper()
        _ = m.update(sample: tip(1.2), yawRateDegreesPerSecond: 0, now: 0)
        let start = m.update(sample: tip(2.4), yawRateDegreesPerSecond: 0, now: 0.05)
        XCTAssertEqual(start.contact, .falling)
        XCTAssertEqual(start.surface, .falling)
        XCTAssertEqual(start.event, .none, "the thud comes after a short fall, not instantly")
        let mid = m.update(sample: tip(2.4), yawRateDegreesPerSecond: 0, now: 0.10)
        XCTAssertEqual(mid.event, .none)
        let land = m.update(sample: tip(2.4), yawRateDegreesPerSecond: 0, now: 0.40)
        XCTAssertEqual(land.contact, .falling)
        XCTAssertEqual(land.event, .thud)
        let after = m.update(sample: tip(2.4), yawRateDegreesPerSecond: 0, now: 0.55)
        XCTAssertEqual(after.event, .none, "only one thud per fall")
        XCTAssertEqual(after.surface, .falling)
    }

    func testLandingOnALowerSurfaceThudsAndResumesSliding() {
        var m = CaneFeelMapper()
        _ = m.update(sample: tip(1.2), yawRateDegreesPerSecond: 0, now: 0)
        _ = m.update(sample: tip(2.0), yawRateDegreesPerSecond: 0, now: 0.05)
        // A new, lower ground at the new expected distance of 2.0 is a landing.
        let land = m.update(sample: tip(2.0, expected: 2.0), yawRateDegreesPerSecond: 0, now: 0.20)
        XCTAssertEqual(land.event, .thud)
        XCTAssertEqual(land.contact, .sliding)
    }

    func testStepUpIsABump() {
        var m = CaneFeelMapper()
        _ = m.update(sample: tip(1.2), yawRateDegreesPerSecond: 0, now: 0)
        // ~15 cm higher surface along a 40° ray: closer by 0.15/sin(40) ≈ 0.23 m.
        let closer: Float = 1.2 - 0.23
        let bump = m.update(sample: tip(closer), yawRateDegreesPerSecond: 0, now: 0.05)
        XCTAssertEqual(bump.event, .bump)
        XCTAssertEqual(bump.contact, .sliding)
        let stay = m.update(sample: tip(closer), yawRateDegreesPerSecond: 0, now: 0.10)
        XCTAssertEqual(stay.event, .none)
    }

    func testHighSensitivityFlagsASmallerDrop() {
        var high = CaneFeelMapper(calibration: CaneCalibration(sensitivity: 1))
        var low = CaneFeelMapper(calibration: CaneCalibration(sensitivity: 0.2))
        _ = high.update(sample: tip(1.2), yawRateDegreesPerSecond: 0, now: 0)
        _ = low.update(sample: tip(1.2), yawRateDegreesPerSecond: 0, now: 0)
        // 9 cm drop along the 40° ray: farther by 0.09/sin(40) ≈ 0.14 m.
        let farther: Float = 1.2 + 0.14
        XCTAssertLessThan(high.dropMargin(), low.dropMargin())
        let h = high.update(sample: tip(farther), yawRateDegreesPerSecond: 0, now: 0.05)
        let l = low.update(sample: tip(farther), yawRateDegreesPerSecond: 0, now: 0.05)
        XCTAssertEqual(h.contact, .falling, "high sensitivity should feel a 9 cm drop")
        XCTAssertEqual(l.contact, .sliding, "low sensitivity should ignore a 9 cm dip")
    }

    func testTwoPointTouchIsSilentWhileSlidingAndTapsOnReversal() {
        var m = CaneFeelMapper(technique: .twoPointTouch)
        let slide = m.update(sample: tip(1.2), yawRateDegreesPerSecond: 40, now: 0)
        XCTAssertEqual(slide.contact, .sliding)
        XCTAssertEqual(slide.surface, .silence)
        XCTAssertEqual(slide.event, .none)
        _ = m.update(sample: tip(1.2), yawRateDegreesPerSecond: 50, now: 0.1)
        let tap = m.update(sample: tip(1.2), yawRateDegreesPerSecond: -40, now: 0.2)
        XCTAssertEqual(tap.event, .sweepTap)
        let again = m.update(sample: tip(1.2), yawRateDegreesPerSecond: -40, now: 0.25)
        XCTAssertEqual(again.event, .none)
    }

    func testTwoPointStillClacksOnAnObstacle() {
        var m = CaneFeelMapper(technique: .twoPointTouch)
        _ = m.update(sample: tip(1.2), yawRateDegreesPerSecond: 0, now: 0)
        let hit = m.update(sample: tip(0.55), yawRateDegreesPerSecond: 0, now: 0.05)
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

    func testResetClearsFallState() {
        var m = CaneFeelMapper()
        _ = m.update(sample: tip(1.2), yawRateDegreesPerSecond: 0, now: 0)
        _ = m.update(sample: tip(2.4), yawRateDegreesPerSecond: 0, now: 0.05)
        m.reset()
        let s = m.update(sample: tip(nil), yawRateDegreesPerSecond: 0, now: 1)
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
