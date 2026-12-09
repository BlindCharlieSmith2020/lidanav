import XCTest
@testable import LidanavCore

final class HapticRoutingTests: XCTestCase {
    func testIPhoneChoiceNeverUsesTheController() {
        XCTAssertEqual(HapticRouting.route(choice: .iPhone, controllerAvailable: true), HapticRoute(phone: true, controller: false))
        XCTAssertEqual(HapticRouting.route(choice: .iPhone, controllerAvailable: false), .phoneOnly)
    }

    func testDualSenseChoiceUsesControllerAndFallsBackToPhone() {
        XCTAssertEqual(HapticRouting.route(choice: .dualSense, controllerAvailable: true), HapticRoute(phone: false, controller: true))
        XCTAssertEqual(HapticRouting.route(choice: .dualSense, controllerAvailable: false), .phoneOnly)
        XCTAssertTrue(HapticRouting.isFallback(choice: .dualSense, controllerAvailable: false))
        XCTAssertFalse(HapticRouting.isFallback(choice: .dualSense, controllerAvailable: true))
        XCTAssertFalse(HapticRouting.isFallback(choice: .iPhone, controllerAvailable: false))
    }

    func testBothChoiceAlwaysKeepsThePhone() {
        XCTAssertEqual(HapticRouting.route(choice: .both, controllerAvailable: true), HapticRoute(phone: true, controller: true))
        XCTAssertEqual(HapticRouting.route(choice: .both, controllerAvailable: false), .phoneOnly)
    }

    func testRouteIsNeverSilent() {
        for choice in HapticOutputChoice.allCases {
            for connected in [true, false] {
                let route = HapticRouting.route(choice: choice, controllerAvailable: connected)
                XCTAssertTrue(route.phone || route.controller, "\(choice) connected=\(connected) would be silent")
            }
        }
    }

    func testSpokenMessages() {
        XCTAssertEqual(PadSpeech.battery(level: 0.8, state: .discharging), "Battery 80 percent")
        XCTAssertEqual(PadSpeech.battery(level: 0.5, state: .charging), "Battery 50 percent, charging")
        XCTAssertEqual(PadSpeech.battery(level: 1, state: .full), "Battery full")
        XCTAssertEqual(PadSpeech.battery(level: 0.15, state: .discharging), "Battery low, 15 percent")
        XCTAssertNil(PadSpeech.battery(level: nil, state: .unknown))
        XCTAssertNil(PadSpeech.battery(level: -1, state: .unknown))
        XCTAssertEqual(PadSpeech.connected(choice: .dualSense, level: 0.8, state: .discharging),
                       "DualSense connected. Battery 80 percent. Haptics now come from the controller.")
        XCTAssertTrue(PadSpeech.connected(choice: .iPhone, level: nil, state: .unknown).contains("iPhone only"))
        XCTAssertEqual(PadSpeech.disconnected(choice: .dualSense), "DualSense disconnected. Using iPhone vibration.")
        XCTAssertEqual(PadSpeech.disconnected(choice: .iPhone), "DualSense disconnected.")
    }
}

final class SweepTrackerTests: XCTestCase {
    func testSweepingRightMovesPositionRightAndLeftMovesLeft() {
        var t = SweepTracker()
        t.relaxHalfLife = 0
        var now = 0.0
        for _ in 0..<30 { now += 0.02; t.update(yawRate: 40, now: now) }   // 24 degrees right
        XCTAssertGreaterThan(t.position, 0.5)
        for _ in 0..<60 { now += 0.02; t.update(yawRate: -40, now: now) }  // 48 degrees back, so 24 left
        XCTAssertLessThan(t.position, -0.5)
    }

    func testPositionIsClampedAndRelaxesToTheMiddleWhenStill() {
        var t = SweepTracker()
        var now = 0.0
        for _ in 0..<200 { now += 0.02; t.update(yawRate: 200, now: now) }
        XCTAssertEqual(t.position, 1, accuracy: 0.001)
        for _ in 0..<400 { now += 0.02; t.update(yawRate: 0, now: now) }
        XCTAssertEqual(t.position, 0, accuracy: 0.05)
    }

    func testLongGapRecentres() {
        var t = SweepTracker()
        t.update(yawRate: 90, now: 0)
        t.update(yawRate: 90, now: 0.1)
        XCTAssertGreaterThan(t.position, 0)
        t.update(yawRate: 0, now: 5)
        XCTAssertEqual(t.position, 0)
    }

    func testBadYawRateIsIgnored() {
        var t = SweepTracker()
        t.update(yawRate: 0, now: 0)
        t.update(yawRate: .nan, now: 0.02)
        XCTAssertEqual(t.position, 0)
    }
}

final class PadPlannerTests: XCTestCase {
    func testPanGainsAreFullInTheMiddleAndFollowTheSide() {
        let p = PadPlanner()
        let mid = p.gains(pan: 0)
        XCTAssertEqual(mid.left, 1, accuracy: 0.001)
        XCTAssertEqual(mid.right, 1, accuracy: 0.001)
        let right = p.gains(pan: 1)
        XCTAssertEqual(right.right, 1, accuracy: 0.001)
        XCTAssertEqual(right.left, p.quietSideGain, accuracy: 0.001)
        let left = p.gains(pan: -1)
        XCTAssertEqual(left.left, 1, accuracy: 0.001)
        XCTAssertEqual(left.right, p.quietSideGain, accuracy: 0.001)
    }

    func testPanIsSmoothAndMonotonic() {
        let p = PadPlanner()
        var lastLeft: Float = 2
        var lastRight: Float = -1
        for step in 0...40 {
            let pan = -1 + Float(step) / 20
            let g = p.gains(pan: pan)
            XCTAssertLessThanOrEqual(g.left, lastLeft + 0.0001)
            XCTAssertGreaterThanOrEqual(g.right, lastRight - 0.0001)
            if step > 0 {
                XCTAssertLessThan(abs(g.left - lastLeft), 0.15, "left gain jumped at \(pan)")
                XCTAssertLessThan(abs(g.right - lastRight), 0.15, "right gain jumped at \(pan)")
            }
            lastLeft = g.left
            lastRight = g.right
        }
    }

    func testDirectionOffMeansBothHandlesEqually() {
        let p = PadPlanner(directional: false)
        let g = p.gains(pan: 1)
        XCTAssertEqual(g.left, 1)
        XCTAssertEqual(g.right, 1)
        XCTAssertEqual(p.locality(pan: -1), .bothHandles)
        for event in [CaneEvent.clack, .bump, .sweepTap] {
            for pulse in p.pulses(for: event, hardness: 0.5, pan: -1) {
                XCTAssertEqual(pulse.locality, .bothHandles, "\(event) should not pick a side")
            }
        }
    }

    func testLocalityFollowsTheSideOfTheSweep() {
        let p = PadPlanner()
        XCTAssertEqual(p.locality(pan: -0.8), .leftHandle)
        XCTAssertEqual(p.locality(pan: 0.8), .rightHandle)
        XCTAssertEqual(p.locality(pan: 0), .bothHandles)
        XCTAssertEqual(p.locality(pan: 0.1), .bothHandles)
        XCTAssertEqual(p.locality(pan: .nan), .bothHandles)
    }

    func testClackOnTheLeftPulsesTheLeftHandleHardest() {
        let p = PadPlanner()
        let pulses = p.pulses(for: .clack, hardness: 0.8, pan: -0.9)
        let first = pulses.first { $0.kind == .transient && $0.time == 0 }!
        XCTAssertEqual(first.locality, .leftHandle)
        XCTAssertGreaterThan(first.intensity, 0.8)
        let echo = pulses.first { $0.locality == .rightHandle }
        XCTAssertNotNil(echo)
        XCTAssertLessThan(echo!.intensity, first.intensity * 0.5)
        let right = p.pulses(for: .clack, hardness: 0.8, pan: 0.9)
        XCTAssertEqual(right.first!.locality, .rightHandle)
    }

    func testClackStraightAheadUsesBothHandles() {
        let pulses = PadPlanner().pulses(for: .clack, hardness: 0.5, pan: 0)
        XCTAssertTrue(pulses.allSatisfy { $0.locality == .bothHandles })
    }

    func testHarderObstaclesClackHarder() {
        let p = PadPlanner()
        let soft = p.pulses(for: .clack, hardness: 0.1, pan: 0).first!
        let hard = p.pulses(for: .clack, hardness: 1, pan: 0).first!
        XCTAssertGreaterThan(hard.intensity, soft.intensity)
        XCTAssertGreaterThan(hard.sharpness, soft.sharpness)
        XCTAssertGreaterThan(p.pulses(for: .clack, hardness: 1, pan: 0).count, p.pulses(for: .clack, hardness: 0.1, pan: 0).count)
    }

    func testDropOffAndStepUpHaveDifferentRhythms() {
        let p = PadPlanner()
        let drop = p.pulses(for: .thud, hardness: 0.5, pan: -1)
        XCTAssertTrue(drop.allSatisfy { $0.locality == .bothHandles }, "a drop is straight ahead, so both handles")
        XCTAssertGreaterThanOrEqual(drop.first { $0.kind == .continuous }!.intensity, 0.85)
        XCTAssertTrue(drop.contains { $0.time >= 0.15 }, "a drop has an aftershock")

        let step = p.pulses(for: .bump, hardness: 0.5, pan: 0.9)
        XCTAssertTrue(step.allSatisfy { $0.locality == .rightHandle })
        let transients = step.filter { $0.kind == .transient }.sorted { $0.time < $1.time }
        XCTAssertEqual(transients.count, 2)
        XCTAssertLessThan(transients[0].intensity, transients[1].intensity, "a step up rises")
        XCTAssertGreaterThan(transients[1].sharpness, transients[0].sharpness)
        XCTAssertNotEqual(drop, step)
    }

    func testSweepTapLandsOnTheSideWhereTheSweepTurned() {
        let p = PadPlanner()
        XCTAssertEqual(p.pulses(for: .sweepTap, hardness: 0, pan: -0.9).first?.locality, .leftHandle)
        XCTAssertEqual(p.pulses(for: .sweepTap, hardness: 0, pan: 0.9).first?.locality, .rightHandle)
    }

    func testNoEventGivesNoPulses() {
        XCTAssertTrue(PadPlanner().pulses(for: .none, hardness: 1, pan: 0).isEmpty)
    }

    func testHeadAlertJumpsFromLeftToRight() {
        let pulses = PadPlanner().headAlert()
        XCTAssertEqual(pulses[0].locality, .leftHandle)
        XCTAssertEqual(pulses[1].locality, .rightHandle)
        XCTAssertLessThan(pulses[0].time, pulses[1].time)
    }

    func testIntensitySettingScalesAndCaps() {
        let quiet = PadPlanner(intensity: 0.5).pulses(for: .clack, hardness: 0.5, pan: 0).first!
        let loud = PadPlanner(intensity: 1.5).pulses(for: .clack, hardness: 0.5, pan: 0).first!
        XCTAssertLessThan(quiet.intensity, loud.intensity)
        for event in [CaneEvent.clack, .thud, .bump, .sweepTap] {
            for pulse in PadPlanner(intensity: 1.5).pulses(for: event, hardness: 1, pan: 0) {
                XCTAssertLessThanOrEqual(pulse.intensity, 1)
                XCTAssertGreaterThanOrEqual(pulse.intensity, 0)
                XCTAssertLessThanOrEqual(pulse.sharpness, 1)
            }
        }
        XCTAssertEqual(PadPlanner(intensity: 9).intensity, 1.5)
        XCTAssertEqual(PadPlanner(intensity: 0).intensity, 0.2)
        XCTAssertEqual(PadPlanner(intensity: .nan).intensity, 1)
    }

    func testSlidingPansTowardsTheSweepSide() {
        let p = PadPlanner()
        let surface = CaneHapticState.Surface.sliding(intensity: 0.3, sharpness: 0.3, tickInterval: nil, tickIntensity: 0)
        let left = p.surface(surface, roughness: 0, pan: -1, time: 0)
        XCTAssertGreaterThan(left.left.intensity, left.right.intensity * 2)
        let right = p.surface(surface, roughness: 0, pan: 1, time: 0)
        XCTAssertGreaterThan(right.right.intensity, right.left.intensity * 2)
        let mid = p.surface(surface, roughness: 0, pan: 0, time: 0)
        XCTAssertEqual(mid.left.intensity, mid.right.intensity, accuracy: 0.01)
    }

    func testSilenceAndFallingMakeNoRumble() {
        let p = PadPlanner()
        XCTAssertTrue(p.surface(.silence, roughness: 0, pan: 0, time: 0).isSilent)
        XCTAssertTrue(p.surface(.falling, roughness: 0, pan: 0, time: 0).isSilent)
    }

    func testPressingIsFirmOnBothHandles() {
        let p = PadPlanner()
        let s = p.surface(.pressing(intensity: 0.7, sharpness: 0.5), roughness: 0, pan: -1, time: 0)
        XCTAssertGreaterThan(s.left.intensity, s.right.intensity)
        XCTAssertGreaterThan(s.right.intensity, 0.3, "the far handle still feels the press")
    }

    func testTexturesAreClassifiedAndFeelDifferent() {
        XCTAssertEqual(PadTexture.classify(roughness: 0), .smooth)
        XCTAssertEqual(PadTexture.classify(roughness: 0.3), .grass)
        XCTAssertEqual(PadTexture.classify(roughness: 0.9), .gravel)

        func range(_ t: PadTexture) -> Float {
            var lo: Float = 10, hi: Float = -10
            for step in 0..<400 {
                let m = PadTexture.modulation(t, time: Double(step) * 0.005).intensity
                lo = min(lo, m); hi = max(hi, m)
            }
            return hi - lo
        }
        XCTAssertLessThan(range(.smooth), 0.15)
        XCTAssertGreaterThan(range(.grass), 0.5)
        XCTAssertGreaterThan(range(.gravel), 0.25)
    }

    func testModulationIsRepeatable() {
        for t in [PadTexture.smooth, .grass, .gravel] {
            XCTAssertEqual(PadTexture.modulation(t, time: 1.234).intensity, PadTexture.modulation(t, time: 1.234).intensity)
        }
    }

    func testTicksAlternateHandlesAndVaryOnGravel() {
        let p = PadPlanner()
        let a = p.tick(index: 0, intensity: 0.5, sharpness: 0.6, texture: .gravel, pan: 0)
        let b = p.tick(index: 1, intensity: 0.5, sharpness: 0.6, texture: .gravel, pan: 0)
        XCTAssertEqual(a.locality, .leftHandle)
        XCTAssertEqual(b.locality, .rightHandle)
        let strengths = Set((0..<20).map { p.tick(index: $0 * 2, intensity: 0.5, sharpness: 0.6, texture: .gravel, pan: 0).intensity })
        XCTAssertGreaterThan(strengths.count, 5)
        let flat = p.tick(index: 0, intensity: 0.5, sharpness: 0.6, texture: .smooth, pan: 0)
        XCTAssertLessThanOrEqual(flat.intensity, 0.55)
        let noDirection = PadPlanner(directional: false).tick(index: 0, intensity: 0.5, sharpness: 0.6, texture: .gravel, pan: 1)
        XCTAssertEqual(noDirection.locality, .bothHandles)
    }

    func testJitteredIntervalStaysInBounds() {
        for i in 0..<50 {
            let g = PadTexture.jitteredInterval(0.1, texture: .gravel, index: i)
            XCTAssertGreaterThanOrEqual(g, 0.065 - 0.0001)
            XCTAssertLessThanOrEqual(g, 0.135 + 0.0001)
        }
        XCTAssertEqual(PadTexture.jitteredInterval(0.1, texture: .smooth, index: 3), 0.1)
    }

    func testClassicPatternsPlayOnBothHandles() {
        let p = PadPlanner()
        let cue = HapticMapper(range: 3).cue(for: 1)
        XCTAssertEqual(p.classicTap(cue).count, 1)
        XCTAssertEqual(p.classicDoubleBuzz().count, 2)
        XCTAssertEqual(p.classicHeadAlert().count, 3)
        XCTAssertTrue((p.classicTap(cue) + p.classicDoubleBuzz() + p.classicHeadAlert() + p.warning() + p.confirm())
            .allSatisfy { $0.locality == .bothHandles })
    }
}

final class TriggerPlannerTests: XCTestCase {
    func testResistanceRisesAsObstacleGetsCloser() {
        var last: Float = 0
        for c in stride(from: Float(0.1), through: 1, by: 0.1) {
            guard case let .feedback(_, strength) = TriggerPlanner.distanceResistance(closeness: c) else {
                return XCTFail("expected feedback at \(c)")
            }
            XCTAssertGreaterThanOrEqual(strength, last)
            XCTAssertLessThanOrEqual(strength, 1)
            last = strength
        }
        XCTAssertEqual(last, 1, accuracy: 0.001)
    }

    func testNothingAheadMeansNoResistance() {
        XCTAssertEqual(TriggerPlanner.distanceResistance(closeness: 0), .off)
        XCTAssertEqual(TriggerPlanner.distanceResistance(closeness: .nan), .off)
    }

    func testDisabledPlannerKeepsTriggersOff() {
        var planner = TriggerPlanner(enabled: false)
        XCTAssertEqual(planner.update(now: 0, closeness: 1, event: .thud, eventSequence: 1), .off)
    }

    func testDropOffBuzzesR2ThenReturnsToResistance() {
        var planner = TriggerPlanner()
        let during = planner.update(now: 10, closeness: 0, event: .thud, eventSequence: 1)
        guard case .vibration = during.right else { return XCTFail("expected a buzz") }
        XCTAssertEqual(during.left, .off)
        let still = planner.update(now: 10.3, closeness: 0, event: .thud, eventSequence: 1)
        guard case .vibration = still.right else { return XCTFail("buzz should last") }
        let after = planner.update(now: 10.7, closeness: 0.6, event: .none, eventSequence: 1)
        guard case .feedback = after.right else { return XCTFail("expected resistance after the buzz") }
    }

    func testStepUpClicksR2() {
        var planner = TriggerPlanner()
        let t = planner.update(now: 0, closeness: 0, event: .bump, eventSequence: 4)
        guard case .weapon = t.right else { return XCTFail("expected a click") }
        XCTAssertEqual(planner.update(now: 1, closeness: 0, event: .none, eventSequence: 4).right, .off)
    }

    func testSameEventIsNotReplayed() {
        var planner = TriggerPlanner()
        _ = planner.update(now: 0, closeness: 0, event: .thud, eventSequence: 2)
        let later = planner.update(now: 2, closeness: 0, event: .thud, eventSequence: 2)
        XCTAssertEqual(later.right, .off)
    }

    func testL2IsAlwaysLeftAlone() {
        var planner = TriggerPlanner()
        for (i, event) in [CaneEvent.none, .thud, .bump, .clack].enumerated() {
            XCTAssertEqual(planner.update(now: Double(i) * 3, closeness: 1, event: event, eventSequence: UInt64(i + 1)).left, .off)
        }
    }

    func testThrottleSendsChangesOnlyAndRespectsTheRate() {
        var throttle = TriggerThrottle()
        let a = PadTriggers(right: .feedback(start: 0.12, strength: 0.4))
        let b = PadTriggers(right: .feedback(start: 0.12, strength: 0.5))
        XCTAssertEqual(throttle.filter(a, now: 0), a)
        XCTAssertNil(throttle.filter(a, now: 0.01), "unchanged")
        XCTAssertNil(throttle.filter(b, now: 0.02), "too soon")
        XCTAssertEqual(throttle.filter(b, now: 0.2), b)
        XCTAssertEqual(throttle.filter(.off, now: 0.21), .off, "off is never held back")
        throttle.reset()
        XCTAssertEqual(throttle.filter(.off, now: 0.22), .off)
    }

    func testThrottleLetsEventsThroughAtOnce() {
        var throttle = TriggerThrottle()
        let a = PadTriggers(right: .feedback(start: 0.12, strength: 0.4))
        let buzz = PadTriggers(right: .vibration(start: 0, amplitude: 0.7, frequency: 0.45))
        _ = throttle.filter(a, now: 0)
        XCTAssertEqual(throttle.filter(buzz, now: 0.01), buzz)
    }
}

final class PadProximityTests: XCTestCase {
    func testGroundAtTheTipIsNotAnObstacle() {
        XCTAssertEqual(PadProximity.caneCloseness(hitDistance: 1.2, expectedDistance: 1.2, range: 2.5, contact: .sliding), 0)
        XCTAssertEqual(PadProximity.caneCloseness(hitDistance: nil, expectedDistance: 1.2, range: 2.5, contact: .none), 0)
    }

    func testObstacleNearerThanTheFloorCounts() {
        let far = PadProximity.caneCloseness(hitDistance: 1.0, expectedDistance: 1.2, range: 2.5, contact: .none)
        let near = PadProximity.caneCloseness(hitDistance: 0.5, expectedDistance: 1.2, range: 2.5, contact: .none)
        XCTAssertGreaterThan(far, 0)
        XCTAssertGreaterThan(near, far)
    }

    func testContactAndFalling() {
        XCTAssertEqual(PadProximity.caneCloseness(hitDistance: 1, expectedDistance: 1.2, range: 2.5, contact: .obstacle), 1)
        XCTAssertEqual(PadProximity.caneCloseness(hitDistance: 0.3, expectedDistance: 1.2, range: 2.5, contact: .falling), 0)
    }

    func testLightBarGoesFromGreenToRed() {
        let clear = PadLightColor.forDistance(closeness: 0, dropOff: false, noDepth: false)
        let near = PadLightColor.forDistance(closeness: 1, dropOff: false, noDepth: false)
        XCTAssertGreaterThan(clear.green, clear.red)
        XCTAssertEqual(near.red, 1)
        XCTAssertEqual(near.green, 0)
        let drop = PadLightColor.forDistance(closeness: 0, dropOff: true, noDepth: false)
        XCTAssertGreaterThan(drop.blue, 0.9)
        let none = PadLightColor.forDistance(closeness: 0, dropOff: false, noDepth: true)
        XCTAssertEqual(none.red, none.green)
        XCTAssertEqual(PadLightColor.forDistance(closeness: .nan, dropOff: false, noDepth: false), clear)
    }
}
