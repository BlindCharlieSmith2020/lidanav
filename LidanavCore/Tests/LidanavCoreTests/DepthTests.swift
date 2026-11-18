import XCTest
@testable import LidanavCore

func makeGrid(width: Int = 64, height: Int = 48, fill: Float,
              confidence: UInt8 = 2, _ edit: (inout [Float], inout [UInt8]) -> Void = { _, _ in }) -> DepthGrid {
    var d = [Float](repeating: fill, count: width * height)
    var c = [UInt8](repeating: confidence, count: width * height)
    edit(&d, &c)
    return DepthGrid(width: width, height: height, depth: d, confidence: c)
}

final class DepthSamplerTests: XCTestCase {
    func testUniformDepth() {
        let g = makeGrid(fill: 2)
        let r = DepthSampler.sample(g, region: .centered(x: 0.5, y: 0.5, halfWidth: 0.1, halfHeight: 0.1))
        XCTAssertEqual(r.distance!, 2, accuracy: 0.001)
        XCTAssertEqual(r.validFraction, 1)
    }

    func testFindsNearObjectInRegion() {
        let g = makeGrid(fill: 4) { d, _ in
            for y in 20..<28 { for x in 28..<36 { d[y * 64 + x] = 1.2 } }
        }
        let r = DepthSampler.sample(g, region: .centered(x: 0.5, y: 0.5, halfWidth: 0.1, halfHeight: 0.15))
        XCTAssertEqual(r.distance!, 1.2, accuracy: 0.01)
    }

    func testSingleNoisyPixelIgnored() {
        let g = makeGrid(fill: 3) { d, _ in d[24 * 64 + 32] = 0.3 }
        var o = DepthSamplerOptions(); o.stride = 1
        let r = DepthSampler.sample(g, region: .centered(x: 0.5, y: 0.5, halfWidth: 0.2, halfHeight: 0.2), options: o)
        XCTAssertEqual(r.distance!, 3, accuracy: 0.01)
    }

    func testLowConfidenceFiltered() {
        let g = makeGrid(fill: 2, confidence: 0) { d, c in
            for i in 0..<10 { c[24 * 64 + 28 + i] = 2; d[24 * 64 + 28 + i] = 1 }
        }
        let r = DepthSampler.sample(g, region: .centered(x: 0.5, y: 0.5, halfWidth: 0.25, halfHeight: 0.25))
        XCTAssertNil(r.distance, "too few confident pixels")
        XCTAssertLessThan(r.validFraction, 0.15)
    }

    func testInvalidValuesIgnored() {
        let g = makeGrid(fill: .nan)
        XCTAssertNil(DepthSampler.sample(g, region: .centered(x: 0.5, y: 0.5, halfWidth: 0.1, halfHeight: 0.1)).distance)
        let g0 = makeGrid(fill: 0)
        XCTAssertNil(DepthSampler.sample(g0, region: .centered(x: 0.5, y: 0.5, halfWidth: 0.1, halfHeight: 0.1)).distance)
    }

    func testTinyRegionStillSamplesOnePixel() {
        let g = makeGrid(fill: 1.5)
        let r = DepthSampler.sample(g, region: .centered(x: 0.5, y: 0.5, halfWidth: 0.0001, halfHeight: 0.0001))
        XCTAssertEqual(r.sampleCount, 1)
        XCTAssertEqual(r.distance!, 1.5, accuracy: 0.001)
    }

    func testPercentile() {
        XCTAssertEqual(DepthSampler.percentile([5, 1, 3], 0.5), 3)
        XCTAssertEqual(DepthSampler.percentile([0, 10], 0.25), 2.5)
        XCTAssertEqual(DepthSampler.percentile([7], 0.9), 7)
    }
}

final class GeometryTests: XCTestCase {
    func testConeGrowsWithAngle() {
        let g = ScanGeometry.typicalPortrait
        XCTAssertLessThan(g.coneRegion(coneDegrees: 4).width, g.coneRegion(coneDegrees: 20).width)
        let full = g.coneRegion(coneDegrees: g.horizontalFOVDegrees)
        XCTAssertGreaterThan(full.width, 0.95)
    }

    func testHeadRegionIsAboveCentre() {
        let r = ScanGeometry.typicalPortrait.headRegion()
        XCTAssertLessThan(r.maxY, 0.5)
        XCTAssertGreaterThan(r.minY, 0)
    }

    func testDegreesAboveAxis() {
        let g = ScanGeometry.typicalPortrait
        XCTAssertEqual(g.degreesAboveAxis(viewY: 0.5), 0, accuracy: 1e-9)
        XCTAssertEqual(g.degreesAboveAxis(viewY: 0), g.verticalFOVDegrees / 2, accuracy: 1e-6)
        XCTAssertEqual(g.degreesAboveAxis(viewY: 1), -g.verticalFOVDegrees / 2, accuracy: 1e-6)
    }

    func testFromIntrinsicsSwapsAxesForPortrait() {
        // 1920x1440 sensor, fx = fy = 1500 → long side ~65°, short side ~51°.
        let g = ScanGeometry.fromSensorIntrinsics(fx: 1500, fy: 1500, imageWidth: 1920, imageHeight: 1440)
        XCTAssertEqual(g.verticalFOVDegrees, 65.2, accuracy: 0.5)
        XCTAssertEqual(g.horizontalFOVDegrees, 51.3, accuracy: 0.5)
        XCTAssertEqual(ScanGeometry.fromSensorIntrinsics(fx: 0, fy: 1, imageWidth: 1, imageHeight: 1), .typicalPortrait)
    }
}
