import Foundation

/// An optional scene-mesh or plane raycast along the cane, supplied by the app.
/// The core stays free of ARKit.
public struct MeshHit: Equatable, Sendable {
    /// Distance from the camera to the hit, metres.
    public var distance: Float
    /// How squarely the surface faces the cane: 1 is a wall, 0 is a glancing ground hit.
    public var facing: Float
    /// ARKit mesh classification raw value of the hit face, when the scene mesh was hit.
    public var classification: UInt8?

    public init(distance: Float, facing: Float, classification: UInt8? = nil) {
        self.distance = distance
        self.facing = min(1, max(0, facing.isFinite ? facing : 0))
        self.classification = classification
    }
}

/// One reading at the virtual cane tip.
public struct CaneTipSample: Equatable, Sendable {
    /// Distance to the first surface along the sample ray, metres.
    public var hitDistance: Float?
    /// Distance at which the ground should be if the tip is resting on it, metres.
    public var expectedDistance: Float
    /// The cane length used this frame.
    public var length: Float
    public var projection: TipProjection
    /// 0 = smooth floor, 1 = very rough (gravel or long grass).
    public var roughness: Float
    /// 0 = soft or glancing, 1 = hard and facing, used for the clack.
    public var hardness: Float
    /// Hit height minus the expected tip height, metres. Positive is a step up, negative is a drop.
    public var heightDelta: Float?
    public var validFraction: Float
    /// Depth-only, high-confidence, median distance at the tip, metres. Used for step and drop-off
    /// detection only. Obstacles keep using `hitDistance`.
    public var floorHit: Float?
    /// Fraction of high-confidence depth pixels at the tip, 0...1.
    public var floorConfidence: Float
    /// Surface features of the floor patch around the tip (1.4), when measured.
    public var surface: SurfaceFeatures?

    public init(hitDistance: Float?, expectedDistance: Float, length: Float, projection: TipProjection,
                roughness: Float, hardness: Float, heightDelta: Float?, validFraction: Float,
                floorHit: Float? = nil, floorConfidence: Float? = nil, surface: SurfaceFeatures? = nil) {
        self.surface = surface
        self.hitDistance = hitDistance
        self.expectedDistance = expectedDistance
        self.length = length
        self.projection = projection
        self.roughness = min(1, max(0, roughness))
        self.hardness = min(1, max(0, hardness))
        self.heightDelta = heightDelta
        self.validFraction = validFraction
        if let floorConfidence {
            self.floorHit = floorHit
            self.floorConfidence = min(1, max(0, floorConfidence))
        } else {
            self.floorHit = floorHit ?? hitDistance
            self.floorConfidence = min(1, max(0, validFraction))
        }
    }

    /// How far the floor seen at the tip is below the phone, metres, or nil if not trustworthy.
    public var floorBelowPhone: Float? {
        guard let floorHit, floorHit.isFinite, floorHit > 0.15 else { return nil }
        let s = Float(sin(projection.rayDegreesBelowHorizon * .pi / 180))
        guard s > 0.2 else { return nil }   // rays within ~12 degrees of the horizon can't judge the floor well
        return floorHit * s
    }

    public static func empty(length: Float, expected: Float, projection: TipProjection) -> CaneTipSample {
        CaneTipSample(hitDistance: nil, expectedDistance: expected, length: length, projection: projection,
                      roughness: 0, hardness: 0.5, heightDelta: nil, validFraction: 0,
                      floorHit: nil, floorConfidence: 0)
    }
}

/// Samples the depth map (and an optional mesh hit) at the virtual cane tip.
public enum CaneTipSampler {
    /// Half-size of the tip sample, as a fraction of the shorter view axis. Small, so it stays tip-like.
    public static let tipHalfSize = 0.035
    /// A slightly larger neighbourhood used only for roughness.
    public static let textureHalfSize = 0.07

    public static func sample(grid: DepthGrid, geometry: ScanGeometry, calibration: CaneCalibration,
                              cameraTiltDegrees: Double,
                              viewToSensor: (Double, Double) -> (Double, Double),
                              meshHit: MeshHit? = nil,
                              minimumConfidence: DepthConfidence = .medium,
                              luma: LumaSampler? = nil,
                              surfaceDetail: SurfaceDetail = .off) -> CaneTipSample {
        let length = CaneCalibration.clampLength(calibration.length)
        let angle = calibration.usedAngle(cameraTiltDegrees: cameraTiltDegrees)
        let projection = CaneGeometry.projectTip(geometry: geometry, cameraTiltDegrees: cameraTiltDegrees,
                                                 length: length, pointingAngleDegrees: angle)
        let expected = CaneGeometry.expectedGroundDistance(length: length, pointingAngleDegrees: angle,
                                                           rayDegreesBelowHorizon: projection.rayDegreesBelowHorizon)

        var options = DepthSamplerOptions()
        options.minimumConfidence = minimumConfidence
        options.maximumDepth = 6
        options.nearPercentile = 0.15
        options.stride = 1
        options.minimumValidFraction = 0.12

        func sensorRect(cx: Double, cy: Double, half: Double) -> NormalizedRect {
            let corners = [
                viewToSensor(cx - half, cy - half), viewToSensor(cx + half, cy - half),
                viewToSensor(cx - half, cy + half), viewToSensor(cx + half, cy + half)
            ]
            return NormalizedRect(minX: clamp01(corners.map(\.0).min()!), minY: clamp01(corners.map(\.1).min()!),
                                  maxX: clamp01(corners.map(\.0).max()!), maxY: clamp01(corners.map(\.1).max()!))
        }

        let tipRect = sensorRect(cx: projection.viewX, cy: projection.viewY, half: tipHalfSize)
        let textureRect = sensorRect(cx: projection.viewX, cy: projection.viewY, half: textureHalfSize)
        let reading = DepthSampler.sample(grid, region: tipRect, options: options)
        // Floor reading: high confidence only, median rather than nearest, so a tilted floor patch
        // isn't biased short and single noisy pixels can't fake a step or a drop.
        var floorOptions = options
        floorOptions.minimumConfidence = .high
        floorOptions.nearPercentile = 0.5
        floorOptions.minimumValidFraction = 0.25
        let floorReading = projection.inFieldOfView
            ? DepthSampler.sample(grid, region: tipRect, options: floorOptions)
            : .empty
        let roughness = SurfaceTexture.roughness(in: grid, region: textureRect, options: options)

        var hit = reading.distance
        var facing: Float? = nil
        if let mesh = meshHit, mesh.distance.isFinite, mesh.distance > 0.15, mesh.distance < 6 {
            if let depth = hit {
                // Prefer the closer of the two, unless they disagree wildly; then the closer is safer.
                hit = min(depth, mesh.distance)
            } else {
                hit = mesh.distance
            }
            facing = mesh.facing
        }

        let hardness = SurfaceTexture.hardness(facing: facing, roughness: roughness)
        let heightDelta = heightOffset(hit: hit, expected: expected,
                                       rayDegreesBelowHorizon: projection.rayDegreesBelowHorizon)
        let surface = FloorPatchSampler.features(grid: grid, geometry: geometry, tip: projection,
                                                 cameraTiltDegrees: cameraTiltDegrees, viewToSensor: viewToSensor,
                                                 luma: luma, detail: surfaceDetail,
                                                 minimumConfidence: minimumConfidence,
                                                 meshClassification: meshHit?.classification)
        return CaneTipSample(hitDistance: hit, expectedDistance: expected, length: length,
                             projection: projection, roughness: roughness, hardness: hardness,
                             heightDelta: heightDelta, validFraction: reading.validFraction,
                             floorHit: floorReading.distance, floorConfidence: floorReading.validFraction,
                             surface: surface)
    }

    /// Vertical difference between the hit and the expected ground, metres. Positive means the surface is higher (a step up).
    public static func heightOffset(hit: Float?, expected: Float, rayDegreesBelowHorizon: Double) -> Float? {
        guard let hit, hit.isFinite, expected.isFinite, expected > 0 else { return nil }
        let beta = rayDegreesBelowHorizon * .pi / 180
        let s = sin(beta)
        // A closer hit is a higher surface: (expected - hit) * sin(ray angle).
        guard s > 0.04 else { return expected - hit }
        return (expected - hit) * Float(s)
    }
}

/// Surface feel from depth variation and, when available, a mesh normal.
public enum SurfaceTexture {
    /// Mean absolute neighbour difference that counts as "fully rough", in metres.
    public static let roughScale: Float = 0.028

    /// 0 = glass-smooth, 1 = very rough.
    public static func roughness(in grid: DepthGrid, region: NormalizedRect,
                                 options: DepthSamplerOptions = DepthSamplerOptions()) -> Float {
        let residual = highFrequencySpread(in: grid, region: region, options: options)
        guard residual > 0 else { return 0 }
        return min(1, max(0, residual / roughScale))
    }

    /// Average absolute difference between a pixel and its right and below neighbours, ignoring a slow slope.
    public static func highFrequencySpread(in grid: DepthGrid, region: NormalizedRect,
                                           options: DepthSamplerOptions) -> Float {
        let b = grid.pixelBounds(of: region)
        let step = max(1, options.stride)
        var sum: Float = 0
        var count = 0
        var y = b.y0
        while y <= b.y1 {
            var x = b.x0
            while x <= b.x1 {
                if let d = validDepth(grid, x, y, options) {
                    if x + step <= b.x1, let r = validDepth(grid, x + step, y, options) {
                        sum += abs(r - d)
                        count += 1
                    }
                    if y + step <= b.y1, let down = validDepth(grid, x, y + step, options) {
                        sum += abs(down - d)
                        count += 1
                    }
                }
                x += step
            }
            y += step
        }
        guard count >= 4 else { return 0 }
        return sum / Float(count)
    }

    /// A facing wall feels hard; a glancing or rough surface feels a little softer.
    public static func hardness(facing: Float?, roughness: Float) -> Float {
        let r = min(1, max(0, roughness))
        if let facing {
            return min(1, max(0, 0.25 + 0.75 * facing - 0.15 * r))
        }
        return min(1, max(0, 0.62 - 0.28 * r))
    }

    private static func validDepth(_ grid: DepthGrid, _ x: Int, _ y: Int, _ options: DepthSamplerOptions) -> Float? {
        let i = grid.index(x, y)
        let d = grid.depth[i]
        guard d.isFinite, d >= options.minimumDepth, d <= options.maximumDepth else { return nil }
        if let conf = grid.confidence, conf[i] < options.minimumConfidence.rawValue { return nil }
        return d
    }
}
