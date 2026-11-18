import XCTest
@testable import LidanavCore

/// Simulates rays from a phone `phoneHeight` above flat ground, tilted `tilt` degrees down.
/// Beyond `edgeAt` metres (ground distance) the ground is `drop` metres lower.
func groundProfile(tilt: Double, phoneHeight: Double = 1.2, edgeAt: Double? = nil, drop: Double = 0,
                   spread: Double = 30, count: Int = 24) -> [GroundSample] {
    (0..<count).map { i in
        let angle = tilt - spread + 2 * spread * Double(i) / Double(count - 1)
        guard angle > 1 else { return GroundSample(distance: nil, degreesBelowHorizon: angle) }
        let rad = angle * .pi / 180
        var h = phoneHeight
        if let edge = edgeAt, h / tan(rad) > edge {
            h = phoneHeight + drop
            // Rays that would hit the upper ground beyond the edge land on the lower ground.
        }
        if let edge = edgeAt, (phoneHeight + drop) / tan(rad) > edge { h = phoneHeight + drop }
        return GroundSample(distance: Float(h / sin(rad)), degreesBelowHorizon: angle)
    }
}

final class DropOffDetectorTests: XCTestCase {
    let detector = DropOffDetector()

    func testFlatGroundIsClear() {
        XCTAssertEqual(detector.evaluate(groundProfile(tilt: 45), cameraTiltDegrees: 45), .clear)
    }

    func testKerbIsDetected() {
        let result = detector.evaluate(groundProfile(tilt: 45, edgeAt: 1.5, drop: 0.15), cameraTiltDegrees: 45)
        guard case let .dropOff(distance, drop) = result else { return XCTFail("expected drop-off, got \(result)") }
        XCTAssertEqual(distance, 1.5, accuracy: 0.4)
        XCTAssertEqual(drop, 0.15, accuracy: 0.03)
    }

    func testStairsDownDetected() {
        let result = detector.evaluate(groundProfile(tilt: 40, edgeAt: 1.0, drop: 0.5), cameraTiltDegrees: 40)
        XCTAssertTrue(result.isDropOff)
    }

    func testSmallBumpIgnored() {
        // A 3 cm lip is not a drop-off.
        XCTAssertEqual(detector.evaluate(groundProfile(tilt: 45, edgeAt: 1.5, drop: 0.03), cameraTiltDegrees: 45), .clear)
    }

    func testMustPointDown() {
        XCTAssertEqual(detector.evaluate(groundProfile(tilt: 45), cameraTiltDegrees: 5), .notPointedDown)
        XCTAssertEqual(detector.evaluate(groundProfile(tilt: 45), cameraTiltDegrees: 88), .notPointedDown)
    }

    func testInsufficientData() {
        let samples = (0..<10).map { _ in GroundSample(distance: nil, degreesBelowHorizon: 45) }
        XCTAssertEqual(detector.evaluate(samples, cameraTiltDegrees: 45), .insufficientData)
    }

    func testSingleNoisySampleIgnored() {
        var p = groundProfile(tilt: 45)
        p[12].distance = (p[12].distance ?? 1) + 0.5
        XCTAssertEqual(detector.evaluate(p, cameraTiltDegrees: 45), .clear)
    }

    func testDebouncer() {
        var d = DropOffDebouncer(window: 4, required: 2)
        XCTAssertFalse(d.update(true))
        XCTAssertTrue(d.update(true))
        XCTAssertTrue(d.update(false))
        XCTAssertTrue(d.update(false))
        XCTAssertFalse(d.update(false))
    }
}

final class HeadHeightTests: XCTestCase {
    let h = HeadHeightDetector()

    func testAlertsForBranchAhead() {
        XCTAssertTrue(h.shouldAlert(headDistance: 1.0, mainDistance: nil, range: 3, cameraTiltDegrees: 5))
        XCTAssertTrue(h.shouldAlert(headDistance: 1.0, mainDistance: 2.5, range: 3, cameraTiltDegrees: -10))
    }

    func testNoAlertForWallOrWhenTilted() {
        XCTAssertFalse(h.shouldAlert(headDistance: 1.0, mainDistance: 1.1, range: 3, cameraTiltDegrees: 0))
        XCTAssertFalse(h.shouldAlert(headDistance: 1.0, mainDistance: nil, range: 3, cameraTiltDegrees: 45))
        XCTAssertFalse(h.shouldAlert(headDistance: 2.5, mainDistance: nil, range: 3, cameraTiltDegrees: 0))
        XCTAssertFalse(h.shouldAlert(headDistance: 0.9, mainDistance: nil, range: 0.75, cameraTiltDegrees: 0))
    }
}

final class AnalyzerTests: XCTestCase {
    /// Builds a "view-space" grid of the ground seen by a phone tilted down.
    func groundGrid(tilt: Double, height: Double = 1.2, edgeAt: Double? = nil, drop: Double = 0) -> DepthGrid {
        let geo = ScanGeometry.typicalPortrait
        let w = 48, hgt = 64
        var d = [Float](repeating: .nan, count: w * hgt)
        for y in 0..<hgt {
            let vy = (Double(y) + 0.5) / Double(hgt)
            let angle = tilt - geo.degreesAboveAxis(viewY: vy)
            guard angle > 1 else { continue }
            let rad = angle * .pi / 180
            var ph = height
            if let e = edgeAt, (height + drop) / tan(rad) > e { ph = height + drop }
            for x in 0..<w { d[y * w + x] = Float(ph / sin(rad)) }
        }
        return DepthGrid(width: w, height: hgt, depth: d, confidence: [UInt8](repeating: 2, count: w * hgt))
    }

    func testCaneModeReadsWall() {
        let g = makeGrid(width: 48, height: 64, fill: 1.8)
        var s = ScanSettings(); s.mode = .cane
        let r = ScanAnalyzer().analyze(grid: g, settings: s, cameraTiltDegrees: 0) { ($0, $1) }
        XCTAssertEqual(r.mainDistance!, 1.8, accuracy: 0.01)
        XCTAssertFalse(r.headAlert)
        XCTAssertFalse(r.noDepth)
    }

    func testHeadHeightBranch() {
        // Far background, with a branch in the upper part of the view.
        let g = makeGrid(width: 48, height: 64, fill: 4) { d, _ in
            for y in 4..<22 { for x in 10..<38 { d[y * 48 + x] = 1.1 } }
        }
        var s = ScanSettings(); s.range = 3
        let r = ScanAnalyzer().analyze(grid: g, settings: s, cameraTiltDegrees: 0) { ($0, $1) }
        XCTAssertTrue(r.headAlert)
        XCTAssertEqual(r.headDistance!, 1.1, accuracy: 0.01)
    }

    func testNoDepthFlag() {
        let g = makeGrid(width: 48, height: 64, fill: 2, confidence: 0)
        let r = ScanAnalyzer().analyze(grid: g, settings: ScanSettings(), cameraTiltDegrees: 0) { ($0, $1) }
        XCTAssertTrue(r.noDepth)
        XCTAssertNil(r.mainDistance)
    }

    func testDropOffModeEndToEnd() {
        var s = ScanSettings(); s.mode = .dropOff; s.range = 5
        let flat = ScanAnalyzer().analyze(grid: groundGrid(tilt: 45), settings: s, cameraTiltDegrees: 45) { ($0, $1) }
        XCTAssertEqual(flat.dropOff, .clear)
        let kerb = ScanAnalyzer().analyze(grid: groundGrid(tilt: 45, edgeAt: 1.4, drop: 0.15),
                                          settings: s, cameraTiltDegrees: 45) { ($0, $1) }
        XCTAssertTrue(kerb.dropOff?.isDropOff ?? false, "got \(String(describing: kerb.dropOff))")
    }

    func testViewToSensorRotationIsHonoured() {
        // Sensor is rotated 90° relative to the view: view (x, y) -> sensor (y, 1 - x).
        let g = makeGrid(width: 64, height: 48, fill: 3) { d, _ in
            for y in 18..<30 { for x in 26..<38 { d[y * 64 + x] = 0.9 } }
        }
        let r = ScanAnalyzer().analyze(grid: g, settings: ScanSettings(), cameraTiltDegrees: 0) { ($1, 1 - $0) }
        XCTAssertEqual(r.mainDistance!, 0.9, accuracy: 0.01)
    }
}

final class MiscTests: XCTestCase {
    func testPhrases() {
        XCTAssertEqual(SpokenDistance.phrase(for: nil), "Clear")
        XCTAssertEqual(SpokenDistance.phrase(for: 0.84), "80 centimetres")
        XCTAssertEqual(SpokenDistance.phrase(for: 0.97), "1 metre")
        XCTAssertEqual(SpokenDistance.phrase(for: 1.3), "1.5 metres")
        XCTAssertEqual(SpokenDistance.phrase(for: 2.1), "2 metres")
    }

    func testSpeechThrottle() {
        var s = SpokenDistance(minimumInterval: 2, repeatInterval: 8)
        XCTAssertEqual(s.phraseIfDue(distance: 2, now: 0), "2 metres")
        XCTAssertNil(s.phraseIfDue(distance: 1, now: 1))        // too soon
        XCTAssertEqual(s.phraseIfDue(distance: 1, now: 2.5), "1 metre")
        XCTAssertNil(s.phraseIfDue(distance: 1.05, now: 5))     // no real change
        XCTAssertEqual(s.phraseIfDue(distance: 1.05, now: 11), "1 metre")  // repeat
        XCTAssertEqual(s.phraseIfDue(distance: nil, now: 14), "Clear")
        XCTAssertNil(s.phraseIfDue(distance: nil, now: 30))     // don't keep saying clear
    }

    func testPowerPolicy() {
        XCTAssertEqual(PowerPolicy.decide(thermal: .nominal, lowPowerMode: false, batteryLevel: 0.8).analysisRate, PowerPolicy.normalRate)
        XCTAssertTrue(PowerPolicy.decide(thermal: .critical, lowPowerMode: false, batteryLevel: 0.8).mustPause)
        XCTAssertEqual(PowerPolicy.decide(thermal: .serious, lowPowerMode: false, batteryLevel: 0.8).analysisRate, PowerPolicy.hotRate)
        XCTAssertEqual(PowerPolicy.decide(thermal: .fair, lowPowerMode: true, batteryLevel: 0.8).analysisRate, PowerPolicy.savingRate)
        XCTAssertEqual(PowerPolicy.decide(thermal: .nominal, lowPowerMode: false, batteryLevel: -1).analysisRate, PowerPolicy.normalRate)
        XCTAssertNotNil(PowerPolicy.decide(thermal: .nominal, lowPowerMode: false, batteryLevel: 0.05).notice)
    }

    func testNoDepthMonitorHolds() {
        var m = NoDepthMonitor(holdSeconds: 0.5)
        XCTAssertFalse(m.update(noDepth: true, now: 0))
        XCTAssertFalse(m.update(noDepth: true, now: 0.3))
        XCTAssertTrue(m.update(noDepth: true, now: 0.6))
        XCTAssertFalse(m.update(noDepth: false, now: 0.7))
    }

    func testModeCycle() {
        XCTAssertEqual(ScanMode.cane.next, .wide)
        XCTAssertEqual(ScanMode.dropOff.next, .cane)
    }
}
