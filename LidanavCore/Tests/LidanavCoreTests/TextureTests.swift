import XCTest
@testable import LidanavCore

final class TextureTests: XCTestCase {

    // MARK: Heading and motion

    func testHeadingIncreasesWhenTurningRight() {
        // Looking along -z, turning right swings the look towards +x.
        let start = CaneHeading.headingDegrees(lookX: 0, lookZ: -1)
        let right = CaneHeading.headingDegrees(lookX: 0.1, lookZ: -0.995)
        XCTAssertGreaterThan(CaneHeading.delta(from: start, to: right), 0)
    }

    func testWalkingFrameSplitsVelocity() {
        let h = CaneHeading.headingDegrees(lookX: 0, lookZ: -1)
        let right = CaneHeading.walkingFrame(vx: 1, vz: 0, headingDegrees: h)
        XCTAssertEqual(right.lateral, 1, accuracy: 1e-4)
        XCTAssertEqual(right.forward, 0, accuracy: 1e-4)
        let ahead = CaneHeading.walkingFrame(vx: 0, vz: -1, headingDegrees: h)
        XCTAssertEqual(ahead.forward, 1, accuracy: 1e-4)
    }

    func testTipMotionFromSweep() {
        let m = TipMotion.estimate(headingDegrees: 0, yawRateDegreesPerSecond: 57.29578, reach: 0.9)
        XCTAssertEqual(m.lateralSpeed, 0.9, accuracy: 1e-3)
    }

    // MARK: Grain analysis

    /// A 50 cm floor patch of image points with dark lines every \(period) m across \(acrossDegrees).
    func linePatch(period: Float, acrossDegrees: Double, second: Double? = nil, lineWidth: Float = 0.008, noise: Float = 0.02) -> [FloorPoint] {
        var pts: [FloorPoint] = []
        for j in 0..<32 {
            for i in 0..<32 {
                let u = (Float(i) + PadTexture.noise(i * 31 + j * 977)) / 32 * 0.5 - 0.25
                let w = (Float(j) + PadTexture.noise(i * 7919 + j * 131 + 5)) / 32 * 0.5 - 0.25
                var v: Float = 0.5 + noise * (PadTexture.noise(i * 13 + j * 101 + 7) - 0.5)
                for a in [acrossDegrees] + (second.map { [$0] } ?? []) {
                    let r = a * .pi / 180
                    let s = u * Float(cos(r)) + w * Float(sin(r)) + 1
                    var ph = s / period
                    ph -= ph.rounded(.down)
                    if ph * period < lineWidth { v -= 0.25 }
                }
                pts.append(FloorPoint(lateral: u, forward: w, value: v))
            }
        }
        return pts
    }

    func testFindsPlankLinesAndTheirDirection() {
        let g = GrainAnalysis.analyse(linePatch(period: 0.14, acrossDegrees: 0), minContrast: 0.006, contrastScale: 0.5)
        XCTAssertNotNil(g)
        XCTAssertEqual(g!.period, 0.14, accuracy: 0.015)
        XCTAssertLessThanOrEqual(GrainAnalysis.angleDistance(g!.acrossDegrees, 0), 8)
        XCTAssertNil(g!.secondaryAcrossDegrees)

        let g2 = GrainAnalysis.analyse(linePatch(period: 0.10, acrossDegrees: 90), minContrast: 0.006, contrastScale: 0.5)
        XCTAssertNotNil(g2)
        XCTAssertLessThanOrEqual(GrainAnalysis.angleDistance(g2!.acrossDegrees, 90), 8)
    }

    func testFindsAGridForTiles() {
        let g = GrainAnalysis.analyse(linePatch(period: 0.15, acrossDegrees: 30, second: 120), minContrast: 0.006, contrastScale: 0.5)
        XCTAssertNotNil(g)
        XCTAssertNotNil(g?.secondaryAcrossDegrees)
    }

    func testClassifiesCoarseRoughGridAsCobbles() {
        let kind = SurfaceClassifier.classify(
            roughness: 0.42,
            fineTexture: nil,
            grain: GrainEstimate(acrossDegrees: 25, period: 0.14, score: 0.65, contrast: 0.15,
                                 secondaryAcrossDegrees: 115, secondaryScore: 0.6),
            meshClassification: 2)
        XCTAssertEqual(kind, .cobbles)
    }

    func testClassifiesCloseRoughRibsAsRidgedMatting() {
        let kind = SurfaceClassifier.classify(
            roughness: 0.24,
            fineTexture: 0.5,
            grain: GrainEstimate(acrossDegrees: 90, period: 0.055, score: 0.6, contrast: 0.08),
            meshClassification: 2)
        XCTAssertEqual(kind, .ridgedMatting)
    }

    func testClassifiesRealWorldSurfaceFamilies() {
        XCTAssertEqual(SurfaceClassifier.classify(roughness: 0.20, fineTexture: 0.30,
                                                  grain: GrainEstimate(acrossDegrees: 0, period: 0.10, score: 0.6, contrast: 0.05),
                                                  meshClassification: 2), .rubber)
        XCTAssertEqual(SurfaceClassifier.classify(roughness: 0.50, fineTexture: 0.62,
                                                  grain: nil, meshClassification: 2), .sand)
        XCTAssertEqual(SurfaceClassifier.classify(roughness: 0.10, fineTexture: 0.25,
                                                  grain: nil, meshClassification: 2), .snow)
        XCTAssertEqual(SurfaceClassifier.classify(roughness: 0.52, fineTexture: 0.45,
                                                  grain: nil, meshClassification: 2), .bark)
        XCTAssertEqual(SurfaceClassifier.classify(roughness: 0.18, fineTexture: nil,
                                                  grain: GrainEstimate(acrossDegrees: 0, period: 0.07, score: 0.7, contrast: 0.14,
                                                                       secondaryAcrossDegrees: 90, secondaryScore: 0.7),
                                                  meshClassification: 2), .metalGrating)
        XCTAssertEqual(SurfaceClassifier.classify(roughness: 0.20, fineTexture: nil,
                                                  grain: GrainEstimate(acrossDegrees: 0, period: 0.18, score: 0.6, contrast: 0.08,
                                                                       secondaryAcrossDegrees: 90, secondaryScore: 0.5),
                                                  meshClassification: 2), .netting)
        XCTAssertEqual(SurfaceClassifier.classify(roughness: 0.28, fineTexture: nil,
                                                  grain: GrainEstimate(acrossDegrees: 0, period: 0.035, score: 0.6, contrast: 0.10),
                                                  meshClassification: 2), .tactilePaving)
    }

    func testNoLinesInNoise() {
        var pts: [FloorPoint] = []
        for k in 0..<1000 {
            pts.append(FloorPoint(lateral: PadTexture.noise(k) * 0.5 - 0.25, forward: PadTexture.noise(k + 50_000) * 0.5 - 0.25,
                                  value: 0.5 + 0.1 * (PadTexture.noise(k + 99_999) - 0.5)))
        }
        XCTAssertNil(GrainAnalysis.analyse(pts, minContrast: 0.006, contrastScale: 0.5))
    }

    // MARK: Plank rhythm

    func testClicksWhenSweepingAcrossPlanksAndBuzzAlongThem() {
        // Lines run forward (across = 0 degrees). A sideways sweep crosses them.
        let grain = GrainEstimate(acrossDegrees: 0, period: 0.12, score: 0.6, contrast: 0.1)
        let across = GrainFeel.compute(grain: grain, motion: TipMotion(headingDegrees: 0, lateralSpeed: 0.6, forwardSpeed: 0))
        XCTAssertEqual(across.clickRate, 5, accuracy: 0.01)
        XCTAssertLessThan(across.alongBuzz, 0.05)
        // Lines run left to right (across = 90). The same sweep runs along them.
        let along = GrainFeel.compute(grain: GrainEstimate(acrossDegrees: 90, period: 0.12, score: 0.6, contrast: 0.1),
                                      motion: TipMotion(headingDegrees: 0, lateralSpeed: 0.6, forwardSpeed: 0))
        XCTAssertLessThan(along.clickRate, 0.1)
        XCTAssertGreaterThan(along.alongBuzz, 0.9)
        // Walking forward over left-to-right planks crosses them.
        let walk = GrainFeel.compute(grain: GrainEstimate(acrossDegrees: 90, period: 0.12, score: 0.6, contrast: 0.1),
                                     motion: TipMotion(headingDegrees: 0, lateralSpeed: 0, forwardSpeed: 1.2))
        XCTAssertEqual(walk.clickRate, 10, accuracy: 0.01)
    }

    func testFasterSweepOrNarrowerPlanksClickFaster() {
        let wide = GrainFeel.compute(grain: GrainEstimate(acrossDegrees: 0, period: 0.15, score: 0.6, contrast: 0.1),
                                     motion: TipMotion(headingDegrees: 0, lateralSpeed: 0.5, forwardSpeed: 0)).clickRate
        let narrow = GrainFeel.compute(grain: GrainEstimate(acrossDegrees: 0, period: 0.09, score: 0.6, contrast: 0.1),
                                       motion: TipMotion(headingDegrees: 0, lateralSpeed: 0.5, forwardSpeed: 0)).clickRate
        let fast = GrainFeel.compute(grain: GrainEstimate(acrossDegrees: 0, period: 0.15, score: 0.6, contrast: 0.1),
                                     motion: TipMotion(headingDegrees: 0, lateralSpeed: 1.0, forwardSpeed: 0)).clickRate
        XCTAssertGreaterThan(narrow, wide)
        XCTAssertGreaterThan(fast, wide)
    }

    func testStillTipMakesNoClicks() {
        let r = GrainFeel.compute(grain: GrainEstimate(acrossDegrees: 0, period: 0.12, score: 0.6, contrast: 0.1),
                                  motion: TipMotion(headingDegrees: 0, lateralSpeed: 0.01, forwardSpeed: 0))
        XCTAssertEqual(r.clickRate, 0)
        XCTAssertEqual(r.alongBuzz, 0)
    }

    func testGrooveClickerKeepsTheRate() {
        var c = GrooveClicker()
        var clicks = 0
        for _ in 0..<100 { if c.update(rate: 5, dt: 0.01) { clicks += 1 } }
        XCTAssertEqual(clicks, 5)
        XCTAssertFalse(c.update(rate: 0, dt: 0.01))
    }

    func testTrackerKeepsLinesFixedToTheWorld() {
        var t = SurfaceTracker()
        let f = SurfaceFeatures(roughness: 0.05, grain: GrainEstimate(acrossDegrees: 10, period: 0.12, score: 0.6, contrast: 0.1),
                                grainAnalysed: true, validFraction: 1)
        for k in 0..<30 { t.update(f, headingDegrees: 0, now: Double(k) * 0.1) }
        XCTAssertEqual(t.kind, .planks)
        // Turn right by 30 degrees: in the tip's frame the lines appear turned by +30.
        let g = t.currentGrain(headingDegrees: 30)!
        XCTAssertEqual(g.acrossDegrees, 40, accuracy: 1)
    }

    // MARK: Ridges

    func testRidgeUpAndDownButNotNoiseOrSteps() {
        var r = RidgeDetector(sensitivity: 0.6)
        var fired: [RidgeKind] = []
        var t = 0.0
        func feed(_ h: Float, frames: Int) {
            for _ in 0..<frames {
                if let e = r.update(heightUp: h, signature: 0.1, maxHeight: 0.098, now: t, moving: true) { fired.append(e.kind) }
                t += 0.02
            }
        }
        // Noise of +-5 mm: nothing.
        for k in 0..<50 { feed(0.005 * (PadTexture.noise(k) - 0.5) * 2, frames: 1) }
        XCTAssertTrue(fired.isEmpty)
        feed(0.03, frames: 20)
        XCTAssertEqual(fired, [.up])
        feed(0.0, frames: 20)
        XCTAssertEqual(fired, [.up, .down])
        // A 20 cm step is not a ridge: the step logic owns it.
        feed(0.2, frames: 20)
        XCTAssertEqual(fired, [.up, .down])
    }

    func testNoRidgeWhileStill() {
        var r = RidgeDetector(sensitivity: 1)
        var any = false
        for k in 0..<40 {
            if r.update(heightUp: k < 20 ? 0 : 0.04, signature: nil, maxHeight: 0.1, now: Double(k) * 0.02, moving: false) != nil { any = true }
        }
        XCTAssertFalse(any)
    }

    func testSurfaceEdgeFromTextureChange() {
        var r = RidgeDetector(sensitivity: 0.6)
        var fired: [RidgeKind] = []
        for k in 0..<60 {
            let sig: Float = k < 30 ? 0.05 : 0.7
            if let e = r.update(heightUp: 0, signature: sig, maxHeight: 0.1, now: Double(k) * 0.02, moving: true) { fired.append(e.kind) }
        }
        XCTAssertEqual(fired, [.edge])
    }

    // MARK: Mapper integration

    func sample(_ hit: Float, surface: SurfaceFeatures? = nil) -> CaneTipSample {
        let proj = TipProjection(viewX: 0.5, viewY: 0.5, inFieldOfView: true, rayDegreesBelowHorizon: 40, extraPitchDegrees: 0)
        return CaneTipSample(hitDistance: hit, expectedDistance: 1.2, length: 1.2, projection: proj, roughness: 0,
                             hardness: 0.5, heightDelta: nil, validFraction: 1, floorHit: hit, floorConfidence: 1,
                             surface: surface)
    }

    func testMapperGivesRidgeTickOnASmallThreshold() {
        var m = CaneFeelMapper()
        var t = 0.0
        let motion = TipMotion(headingDegrees: 0, lateralSpeed: 0.4, forwardSpeed: 0)
        var last = CaneHapticState.idle
        for _ in 0..<40 { last = m.update(sample: sample(1.2), yawRateDegreesPerSecond: 30, now: t, motion: motion); t += 0.02 }
        XCTAssertEqual(last.contact, .sliding)
        let seq = last.texture.ridgeSequence
        // 3 cm higher: below the step margin, above the ridge threshold.
        let hit = (1.2 * Float(sin(40 * Double.pi / 180)) - 0.03) / Float(sin(40 * Double.pi / 180))
        var ridges: [RidgeKind] = []
        for _ in 0..<10 {
            last = m.update(sample: sample(hit), yawRateDegreesPerSecond: 30, now: t, motion: motion); t += 0.02
            if let r = last.texture.ridge { ridges.append(r) }
            XCTAssertEqual(last.event, .none, "a ridge is not a step")
        }
        XCTAssertEqual(ridges, [.up])
        XCTAssertGreaterThan(last.texture.ridgeSequence, seq)
    }

    func testRidgesOffWhenSwitchedOff() {
        var m = CaneFeelMapper()
        m.textureOptions.ridges = false
        var t = 0.0
        let motion = TipMotion(headingDegrees: 0, lateralSpeed: 0.4, forwardSpeed: 0)
        for _ in 0..<40 { _ = m.update(sample: sample(1.2), yawRateDegreesPerSecond: 30, now: t, motion: motion); t += 0.02 }
        let hit = (1.2 * Float(sin(40 * Double.pi / 180)) - 0.03) / Float(sin(40 * Double.pi / 180))
        for _ in 0..<10 {
            let s = m.update(sample: sample(hit), yawRateDegreesPerSecond: 30, now: t, motion: motion); t += 0.02
            XCTAssertNil(s.texture.ridge)
        }
    }

    func testObstacleWinsOverTexture() {
        var m = CaneFeelMapper()
        var t = 0.0
        let planks = SurfaceFeatures(roughness: 0.05, grain: GrainEstimate(acrossDegrees: 0, period: 0.12, score: 0.7, contrast: 0.1),
                                     grainAnalysed: true, validFraction: 1)
        let motion = TipMotion(headingDegrees: 0, lateralSpeed: 0.6, forwardSpeed: 0)
        var last = CaneHapticState.idle
        for _ in 0..<40 { last = m.update(sample: sample(1.2, surface: planks), yawRateDegreesPerSecond: 30, now: t, motion: motion); t += 0.02 }
        XCTAssertEqual(last.texture.kind, .planks)
        XCTAssertGreaterThan(last.texture.grooveRate, 3)
        // A wall at 0.6 m.
        last = m.update(sample: sample(0.6, surface: planks), yawRateDegreesPerSecond: 30, now: t, motion: motion)
        XCTAssertEqual(last.event, .clack)
        XCTAssertEqual(last.texture.grooveRate, 0)
        XCTAssertNil(last.texture.ridge)
        if case .pressing = last.surface {} else { XCTFail("obstacle press expected") }
    }

    func testCarpetFeelsDullerThanSmoothFloor() {
        let m = CaneFeelMapper()
        guard case let .sliding(ci, cs, _, _) = m.textureSurface(kind: .carpet, roughness: 0.1),
              case let .sliding(si, ss, _, _) = m.textureSurface(kind: .smooth, roughness: 0.1) else { return XCTFail() }
        XCTAssertLessThan(cs, ss)
        XCTAssertGreaterThan(ci, si)
    }

    func testSurfaceBodyUsesTheStrongerCaneGain() {
        let m = CaneFeelMapper(calibration: CaneCalibration(textureStrength: 0.8))
        guard case let .sliding(intensity, _, _, _) = m.textureSurface(kind: .cobbles, roughness: 0.4) else {
            return XCTFail("cobblestones should produce a sliding surface")
        }
        XCTAssertGreaterThan(intensity, 0.4)
    }

    func testCobblesAreSharperAndMoreIrregularThanRidgedMatting() {
        let cobbles = SurfaceFeelProfile.profile(for: .cobbles)
        let mat = SurfaceFeelProfile.profile(for: .ridgedMatting)
        XCTAssertGreaterThan(cobbles.sharpness, mat.sharpness)
        XCTAssertGreaterThan(cobbles.tickIntensity, mat.tickIntensity)
        XCTAssertGreaterThan(cobbles.irregularity, mat.irregularity)
    }

    // MARK: Patch sampling

    func floorGrid(noise: Float) -> DepthGrid {
        // Phone 1 m above a flat floor, tilted 40 degrees down, identity view-to-sensor (portrait).
        let geo = ScanGeometry.typicalPortrait
        let w = 192, h = 256
        var depth = [Float](repeating: 0, count: w * h)
        let tilt = 40.0 * .pi / 180
        for y in 0..<h {
            for x in 0..<w {
                let tv = (0.5 - (Double(y) + 0.5) / Double(h)) * 2 * tan(geo.verticalFOVDegrees / 2 * .pi / 180)
                let up = tv * cos(tilt) - sin(tilt)
                let d = up < -0.05 ? Float(1.0 / -up) : 6
                depth[y * w + x] = d + noise * (PadTexture.noise(x * 1_000 + y) - 0.5) * 2
            }
        }
        return DepthGrid(width: w, height: h, depth: depth)
    }

    func testFlatFloorIsSmoothAndNoisyFloorIsRough() {
        let geo = ScanGeometry.typicalPortrait
        let tip = CaneGeometry.projectTip(geometry: geo, cameraTiltDegrees: 40, length: 1.2, pointingAngleDegrees: 40)
        let flat = FloorPatchSampler.features(grid: floorGrid(noise: 0), geometry: geo, tip: tip, cameraTiltDegrees: 40,
                                              viewToSensor: { ($0, $1) }, luma: nil, detail: .roughness)
        XCTAssertNotNil(flat)
        XCTAssertLessThan(flat!.roughness, 0.15)
        let rough = FloorPatchSampler.features(grid: floorGrid(noise: 0.03), geometry: geo, tip: tip, cameraTiltDegrees: 40,
                                               viewToSensor: { ($0, $1) }, luma: nil, detail: .roughness)
        XCTAssertGreaterThan(rough!.roughness, 0.5)
    }

    func testPatchFindsPlanksInTheCameraImage() {
        let geo = ScanGeometry.typicalPortrait
        let tip = CaneGeometry.projectTip(geometry: geo, cameraTiltDegrees: 40, length: 1.2, pointingAngleDegrees: 40)
        // Image: dark lines on the floor every 12 cm running away from you (constant lateral position).
        let tilt = 40.0 * .pi / 180
        let tanH = tan(geo.horizontalFOVDegrees / 2 * .pi / 180), tanV = tan(geo.verticalFOVDegrees / 2 * .pi / 180)
        let luma: LumaSampler = { x, y in
            let th = (x - 0.5) * 2 * tanH, tv = (0.5 - y) * 2 * tanV
            let up = tv * cos(tilt) - sin(tilt)
            guard up < -0.05 else { return nil }
            let lat = th / -up
            var ph = (lat + 10) / 0.12
            ph -= ph.rounded(.down)
            return LumaSample(mean: ph * 0.12 < 0.008 ? 0.25 : 0.6, detail: 0.01)
        }
        let f = FloorPatchSampler.features(grid: floorGrid(noise: 0), geometry: geo, tip: tip, cameraTiltDegrees: 40,
                                           viewToSensor: { ($0, $1) }, luma: luma, detail: .full)
        let g = f?.grain
        XCTAssertNotNil(g)
        XCTAssertEqual(g?.period ?? 0, 0.12, accuracy: 0.015)
        XCTAssertLessThanOrEqual(GrainAnalysis.angleDistance(g?.acrossDegrees ?? 90, 0), 10)
    }

    // MARK: Preview

    func testEveryPreviewPlaysInsideItsTime() {
        for p in TexturePreview.allCases {
            let pulses = p.pulses(scale: 0.8)
            XCTAssertFalse(pulses.isEmpty, p.rawValue)
            XCTAssertTrue(pulses.allSatisfy { $0.time >= 0 && $0.time <= TexturePreview.duration + 0.1 }, p.rawValue)
            XCTAssertTrue(pulses.allSatisfy { $0.intensity >= 0 && $0.intensity <= 1 }, p.rawValue)
        }
        let across = TexturePreview.planksAcross.pulses(scale: 1).filter { $0.kind == .transient }.count
        let along = TexturePreview.planksAlong.pulses(scale: 1).filter { $0.kind == .transient }.count
        XCTAssertGreaterThan(across, 6)
        XCTAssertEqual(along, 0)
        XCTAssertGreaterThan(TexturePreview.cobbles.pulses(scale: 1).filter { $0.kind == .transient }.count, 5)
        XCTAssertGreaterThan(TexturePreview.ridgedMatting.pulses(scale: 1).filter { $0.kind == .transient }.count, 5)
        XCTAssertGreaterThan(TexturePreview.metalGrating.pulses(scale: 1).filter { $0.kind == .transient }.count, 5)
        XCTAssertGreaterThan(TexturePreview.tactilePaving.pulses(scale: 1).filter { $0.kind == .transient }.count, 5)
    }
}
