import Foundation

/// User settings that affect analysis.
public struct ScanSettings: Equatable, Sendable {
    public var mode: ScanMode = .cane
    /// Range in metres, 0.5...5.
    public var range: Float = 2.5
    /// Full cone angle for Cane mode, degrees (2...30).
    public var coneDegrees: Double = 8
    public var headHeightEnabled: Bool = true
    public var minimumConfidence: DepthConfidence = .medium
    /// Virtual cane calibration, used to sample the tip even in Classic style (Classic simply ignores it).
    public var cane: CaneCalibration = CaneCalibration()

    /// 1.4: measure the floor patch around the tip (textures, ridges, planks).
    public var surfaceAnalysis: Bool = false
    /// 1.4: also use the camera image for plank gaps, grout lines and fine texture.
    public var useCameraImage: Bool = true

    public static let coneRange: ClosedRange<Double> = 2...30

    public init() {}
}

/// Everything the feedback layer needs from one depth frame.
public struct ScanResult: Equatable, Sendable {
    /// Distance to the nearest obstacle in the active beam (metres), nil if nothing reliable.
    public var mainDistance: Float?
    /// Fraction of reliable pixels in the active beam.
    public var validFraction: Float
    /// Head-height obstacle detected (phone upright).
    public var headAlert: Bool
    public var headDistance: Float?
    /// Drop-off evaluation (only in drop-off mode).
    public var dropOff: DropOffResult?
    /// True when there was essentially no usable depth in the beam.
    public var noDepth: Bool
    /// Reading at the virtual cane tip, when it could be computed.
    public var tip: CaneTipSample?

    public init(mainDistance: Float?, validFraction: Float, headAlert: Bool, headDistance: Float?,
                dropOff: DropOffResult?, noDepth: Bool, tip: CaneTipSample? = nil) {
        self.mainDistance = mainDistance
        self.validFraction = validFraction
        self.headAlert = headAlert
        self.headDistance = headDistance
        self.dropOff = dropOff
        self.noDepth = noDepth
        self.tip = tip
    }
}

/// Turns one depth frame into a ScanResult. Pure: the caller supplies a function
/// mapping portrait-view rectangles/points into sensor-normalised coordinates
/// (ARFrame.displayTransform inverted, in the app; identity in tests).
public struct ScanAnalyzer: Sendable {
    public var geometry: ScanGeometry
    public var headDetector = HeadHeightDetector()
    public var dropDetector = DropOffDetector()
    /// Number of points sampled along the ground profile.
    public var profileBins = 24
    /// Below this valid fraction the frame counts as "no depth".
    public var noDepthFraction: Float = 0.05

    public init(geometry: ScanGeometry = .typicalPortrait) {
        self.geometry = geometry
    }

    public func analyze(grid: DepthGrid, settings: ScanSettings, cameraTiltDegrees: Double,
                        viewToSensor: (Double, Double) -> (Double, Double),
                        meshHit: MeshHit? = nil,
                        luma: LumaSampler? = nil,
                        surfaceDetail: SurfaceDetail = .off) -> ScanResult {
        var options = DepthSamplerOptions()
        options.minimumConfidence = settings.minimumConfidence
        options.maximumDepth = max(settings.range + 1, 3)

        func withTip(_ result: ScanResult) -> ScanResult {
            var r = result
            r.tip = CaneTipSampler.sample(grid: grid, geometry: geometry, calibration: settings.cane,
                                          cameraTiltDegrees: cameraTiltDegrees, viewToSensor: viewToSensor,
                                          meshHit: meshHit, minimumConfidence: settings.minimumConfidence,
                                          luma: luma, surfaceDetail: surfaceDetail)
            return r
        }

        func sensorRect(_ r: NormalizedRect) -> NormalizedRect {
            let corners = [viewToSensor(r.minX, r.minY), viewToSensor(r.maxX, r.minY),
                           viewToSensor(r.minX, r.maxY), viewToSensor(r.maxX, r.maxY)]
            return NormalizedRect(minX: clamp01(corners.map(\.0).min()!), minY: clamp01(corners.map(\.1).min()!),
                                  maxX: clamp01(corners.map(\.0).max()!), maxY: clamp01(corners.map(\.1).max()!))
        }

        switch settings.mode {
        case .cane, .wide:
            let viewRegion = settings.mode == .cane
                ? geometry.coneRegion(coneDegrees: min(max(settings.coneDegrees, ScanSettings.coneRange.lowerBound),
                                                       ScanSettings.coneRange.upperBound))
                : geometry.wideRegion()
            let main = DepthSampler.sample(grid, region: sensorRect(viewRegion), options: options)
            var headDistance: Float?
            var headAlert = false
            if settings.headHeightEnabled, headDetector.isUpright(cameraTiltDegrees: cameraTiltDegrees) {
                headDistance = DepthSampler.sample(grid, region: sensorRect(geometry.headRegion()), options: options).distance
                headAlert = headDetector.shouldAlert(headDistance: headDistance, mainDistance: main.distance,
                                                     range: settings.range, cameraTiltDegrees: cameraTiltDegrees)
            }
            return withTip(ScanResult(mainDistance: main.distance, validFraction: main.validFraction,
                              headAlert: headAlert, headDistance: headDistance, dropOff: nil,
                              noDepth: main.validFraction < noDepthFraction))

        case .dropOff:
            // Profile from the bottom of the view (near ground) to the top (far ground), centre column.
            let bins = max(4, profileBins)
            var samples: [GroundSample] = []
            samples.reserveCapacity(bins)
            var valid = 0
            for i in 0..<bins {
                let vy = 0.95 - 0.9 * (Double(i) + 0.5) / Double(bins)
                let half = 0.45 / Double(bins)
                let rect = sensorRect(NormalizedRect.centered(x: 0.5, y: vy, halfWidth: 0.06, halfHeight: half))
                var o = options
                o.nearPercentile = 0.5
                o.stride = 1
                o.minimumValidFraction = 0.3
                let d = DepthSampler.sample(grid, region: rect, options: o).distance
                if d != nil { valid += 1 }
                samples.append(GroundSample(distance: d,
                                            degreesBelowHorizon: cameraTiltDegrees - geometry.degreesAboveAxis(viewY: vy)))
            }
            // Nearest obstacle in the lower-middle part of the view still drives the tap rhythm,
            // so you also feel things standing on the ground ahead.
            let ahead = DepthSampler.sample(grid, region: sensorRect(geometry.coneRegion(coneDegrees: 12)), options: options)
            let drop = dropDetector.evaluate(samples, cameraTiltDegrees: cameraTiltDegrees)
            let fraction = Float(valid) / Float(bins)
            return withTip(ScanResult(mainDistance: ahead.distance, validFraction: fraction, headAlert: false,
                              headDistance: nil, dropOff: drop, noDepth: fraction < 0.2))
        }
    }
}

/// Only reports "no depth" after it has lasted a little while, so a single bad frame
/// does not trigger the warning buzz.
public struct NoDepthMonitor: Sendable {
    public var holdSeconds: Double = 0.7
    private var since: Double?

    public init(holdSeconds: Double = 0.7) { self.holdSeconds = holdSeconds }

    public mutating func update(noDepth: Bool, now: Double) -> Bool {
        guard noDepth else { since = nil; return false }
        if since == nil { since = now }
        return now - since! >= holdSeconds
    }

    public mutating func reset() { since = nil }
}
