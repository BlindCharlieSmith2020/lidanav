import Foundation

// Lidanav - LiDAR cane haptics. GPL-2.0-or-later.
//
// Floor patch around the virtual cane tip, and the surface features measured from it.
// Pure Swift, no ARKit, so it is tested on Linux.
//
// Honest limits: the iPhone LiDAR is a sparse sensor (a few hundred points) that ARKit
// upsamples to a 256 x 192 depth map. At a 1.2 m cane tip one depth pixel covers roughly
// 1 cm of floor and the noise is around 1 cm, so height steps under about 1 to 2 cm, plank
// gaps and grout lines cannot be seen in depth. Those come from the camera image instead
// (luminance lines), which can be fooled by shadows, painted lines and patterned rugs.

/// The mean grey level (0...1) at one point of the camera image, and the fine pixel-to-pixel
/// detail around it (mean absolute neighbour difference, 0...1).
public struct LumaSample: Equatable, Sendable {
    public var mean: Float
    public var detail: Float
    public init(mean: Float, detail: Float) {
        self.mean = mean
        self.detail = detail
    }
}

/// Samples the camera image at sensor-normalised coordinates (0...1). Supplied by the app.
public typealias LumaSampler = (Double, Double) -> LumaSample?

/// One point on the floor near the tip. Lateral is right of the tip, forward is away from you, metres.
public struct FloorPoint: Equatable, Sendable {
    public var lateral: Float
    public var forward: Float
    /// Height above the phone's floor estimate, metres (depth points), or 0 for image points.
    public var up: Float
    public var value: Float
    public var detail: Float
    public var central: Bool
    public init(lateral: Float, forward: Float, up: Float = 0, value: Float = 0, detail: Float = 0, central: Bool = false) {
        self.lateral = lateral
        self.forward = forward
        self.up = up
        self.value = value
        self.detail = detail
        self.central = central
    }
}

/// Periodic lines in the floor patch: plank gaps, grout, bars or grate slots.
public struct GrainEstimate: Equatable, Sendable {
    /// Direction ACROSS the lines, degrees anticlockwise from your right, 0..<180, in the tip's frame.
    /// 0 means the lines run away from you (forward). 90 means they run left to right.
    public var acrossDegrees: Double
    /// Distance between neighbouring lines, metres.
    public var period: Float
    /// 0...1 how clearly periodic the lines are, after removing the noise floor.
    public var score: Float
    /// Size of the repeating pattern relative to the mean brightness (image) or metres (depth).
    public var contrast: Float
    /// A second set of lines at roughly a right angle (a tile or paver grid), if found.
    public var secondaryAcrossDegrees: Double?
    public var secondaryScore: Float

    public init(acrossDegrees: Double, period: Float, score: Float, contrast: Float,
                secondaryAcrossDegrees: Double? = nil, secondaryScore: Float = 0) {
        self.acrossDegrees = acrossDegrees
        self.period = period
        self.score = score
        self.contrast = contrast
        self.secondaryAcrossDegrees = secondaryAcrossDegrees
        self.secondaryScore = secondaryScore
    }
}

/// Features of the floor around the tip for one frame.
public struct SurfaceFeatures: Equatable, Sendable {
    /// 0 smooth ... 1 very rough, from depth (height spread after a plane fit, and normal spread).
    public var roughness: Float
    /// The same, for the small central area right at the tip. Used for edges between surfaces.
    public var tipRoughness: Float
    /// Height spread after the plane fit, metres (robust).
    public var heightSpread: Float
    /// 0...1 spread of surface normals.
    public var normalSpread: Float
    /// 0...1 fine pixel detail in the camera image, nil when the image isn't used.
    public var fineTexture: Float?
    public var tipFineTexture: Float?
    /// Mean brightness 0...1, nil when the image isn't used.
    public var brightness: Float?
    /// Colour saturation hint 0...1 and greenness -1...1 from the app, when available.
    public var greenness: Float?
    /// Specular, mirror-like hint 0...1 (bright small highlights with missing depth), for wet ground.
    public var wetHint: Float
    /// Periodic lines, when grain analysis ran this frame and found any.
    public var grain: GrainEstimate?
    /// True when grain analysis ran this frame (so a nil grain means "none found").
    public var grainAnalysed: Bool
    /// Fraction of usable depth points in the patch.
    public var validFraction: Float
    /// ARKit mesh classification raw value at the tip (0 none, 1 wall, 2 floor, 3 ceiling,
    /// 4 table, 5 seat, 6 window, 7 door), if the mesh was hit.
    public var meshClassification: UInt8?

    public init(roughness: Float = 0, tipRoughness: Float = 0, heightSpread: Float = 0, normalSpread: Float = 0,
                fineTexture: Float? = nil, tipFineTexture: Float? = nil, brightness: Float? = nil,
                greenness: Float? = nil, wetHint: Float = 0,
                grain: GrainEstimate? = nil, grainAnalysed: Bool = false, validFraction: Float = 0,
                meshClassification: UInt8? = nil) {
        self.roughness = roughness
        self.tipRoughness = tipRoughness
        self.heightSpread = heightSpread
        self.normalSpread = normalSpread
        self.fineTexture = fineTexture
        self.tipFineTexture = tipFineTexture
        self.brightness = brightness
        self.greenness = greenness
        self.wetHint = wetHint
        self.grain = grain
        self.grainAnalysed = grainAnalysed
        self.validFraction = validFraction
        self.meshClassification = meshClassification
    }

    /// The signature used to notice the tip crossing from one surface to another.
    public var edgeSignature: Float {
        0.6 * tipRoughness + 0.4 * (tipFineTexture ?? tipRoughness)
    }
}

/// How much work to do this frame. Grain analysis is the expensive part, so the app runs it
/// about 10 times a second and roughness every frame.
public enum SurfaceDetail: Sendable, Equatable {
    case off, roughness, full
}

public enum FloorPatchSampler {
    /// Half-size of the patch, as a fraction of the view, about 50 cm of floor at a 1.2 m tip.
    public static let halfSize = 0.17
    public static let depthLattice = 20
    public static let lumaLattice = 32

    /// Samples depth and (optionally) the camera image around the tip and measures the surface.
    public static func features(grid: DepthGrid, geometry: ScanGeometry, tip: TipProjection,
                                cameraTiltDegrees: Double,
                                viewToSensor: (Double, Double) -> (Double, Double),
                                luma: LumaSampler?, detail: SurfaceDetail,
                                minimumConfidence: DepthConfidence = .medium,
                                meshClassification: UInt8? = nil) -> SurfaceFeatures? {
        guard detail != .off, tip.inFieldOfView else { return nil }
        let theta = cameraTiltDegrees * .pi / 180
        let cosT = Float(cos(theta)), sinT = Float(sin(theta))
        let tanHalfH = tan(geometry.horizontalFOVDegrees / 2 * .pi / 180)
        let tanHalfV = tan(geometry.verticalFOVDegrees / 2 * .pi / 180)

        func ray(_ vx: Double, _ vy: Double) -> (lat: Float, up: Float, fwd: Float) {
            let th = Float((vx - 0.5) * 2 * tanHalfH)
            let tv = Float((0.5 - vy) * 2 * tanHalfV)
            // Per unit of distance along the camera axis.
            return (th, tv * cosT - sinT, cosT + tv * sinT)
        }

        // Depth lattice.
        let n = depthLattice
        var lattice = [SIMD3<Float>?](repeating: nil, count: n * n)
        var ups: [Float] = []
        let c0 = n / 3, c1 = n - 1 - n / 3
        for j in 0..<n {
            for i in 0..<n {
                let vx = tip.viewX + (Double(i) / Double(n - 1) * 2 - 1) * halfSize
                let vy = tip.viewY + (Double(j) / Double(n - 1) * 2 - 1) * halfSize
                guard vx > 0.005, vx < 0.995, vy > 0.005, vy < 0.995 else { continue }
                let s = viewToSensor(vx, vy)
                guard s.0 >= 0, s.0 < 1, s.1 >= 0, s.1 < 1 else { continue }
                let px = min(grid.width - 1, Int(s.0 * Double(grid.width)))
                let py = min(grid.height - 1, Int(s.1 * Double(grid.height)))
                let idx = grid.index(px, py)
                let d = grid.depth[idx]
                guard d.isFinite, d > 0.15, d < 6 else { continue }
                if let conf = grid.confidence, conf[idx] < minimumConfidence.rawValue { continue }
                let r = ray(vx, vy)
                let p = SIMD3<Float>(r.lat * d, r.up * d, r.fwd * d)
                lattice[j * n + i] = p
                ups.append(p.y)
            }
        }
        let valid = Float(ups.count) / Float(n * n)
        guard ups.count >= n * n / 5 else { return nil }
        let floorUp = median(ups)
        let tipRay = ray(tip.viewX, tip.viewY)
        guard tipRay.up < -0.05 else { return nil }
        let tipT = floorUp / tipRay.up
        let tipLat = tipRay.lat * tipT, tipFwd = tipRay.fwd * tipT

        var depthPoints: [FloorPoint] = []
        depthPoints.reserveCapacity(ups.count)
        for j in 0..<n {
            for i in 0..<n {
                guard let p = lattice[j * n + i] else { continue }
                let central = i >= c0 && i <= c1 && j >= c0 && j <= c1
                depthPoints.append(FloorPoint(lateral: p.x - tipLat, forward: p.z - tipFwd, up: p.y - floorUp,
                                              value: p.y - floorUp, central: central))
            }
        }
        let spread = planeResidualSpread(depthPoints)
        let tipSpread = planeResidualSpread(depthPoints.filter(\.central))
        let normals = normalSpread(lattice, n: n)
        let heightRough = min(1, spread.spread / 0.010)
        let tipHeightRough = min(1, tipSpread.spread / 0.010)
        let normalRough = min(1, normals / 0.08)
        var features = SurfaceFeatures(roughness: min(1, 0.65 * heightRough + 0.35 * normalRough),
                                       tipRoughness: min(1, 0.8 * tipHeightRough + 0.2 * normalRough),
                                       heightSpread: spread.spread, normalSpread: normals,
                                       validFraction: valid, meshClassification: meshClassification)

        // Camera image lattice: jittered so thin lines are hit at every phase.
        var imagePoints: [FloorPoint] = []
        if let luma {
            let m = lumaLattice
            let lc0 = m / 3, lc1 = m - 1 - m / 3
            imagePoints.reserveCapacity(m * m)
            for j in 0..<m {
                for i in 0..<m {
                    let jx = Double(PadTexture.noise(j * 977 + i * 31)) - 0.5
                    let jy = Double(PadTexture.noise(j * 131 + i * 7919 + 5)) - 0.5
                    let vx = tip.viewX + ((Double(i) + 0.5 + jx) / Double(m) * 2 - 1) * halfSize
                    let vy = tip.viewY + ((Double(j) + 0.5 + jy) / Double(m) * 2 - 1) * halfSize
                    guard vx > 0.005, vx < 0.995, vy > 0.005, vy < 0.995 else { continue }
                    let r = ray(vx, vy)
                    guard r.up < -0.05 else { continue }
                    let s = viewToSensor(vx, vy)
                    guard s.0 >= 0, s.0 < 1, s.1 >= 0, s.1 < 1, let l = luma(s.0, s.1) else { continue }
                    let t = floorUp / r.up
                    imagePoints.append(FloorPoint(lateral: r.lat * t - tipLat, forward: r.fwd * t - tipFwd,
                                                  value: l.mean, detail: l.detail,
                                                  central: i >= lc0 && i <= lc1 && j >= lc0 && j <= lc1))
                }
            }
            if imagePoints.count >= m * m / 4 {
                let mean = imagePoints.reduce(Float(0)) { $0 + $1.value } / Float(imagePoints.count)
                let norm = max(0.05, mean)
                features.brightness = mean
                features.fineTexture = min(1, median(imagePoints.map(\.detail)) / norm / 0.12)
                let central = imagePoints.filter(\.central)
                if !central.isEmpty {
                    features.tipFineTexture = min(1, median(central.map(\.detail)) / norm / 0.12)
                }
                // Wet ground: very bright small highlights where depth is missing (LiDAR is weak on mirrors).
                let bright = imagePoints.filter { $0.value > min(0.98, mean * 2.2) }.count
                features.wetHint = min(1, Float(bright) / Float(imagePoints.count) * 8) * (1 - min(1, valid * 1.2))
            } else {
                imagePoints.removeAll()
            }
        }

        if detail == .full {
            features.grainAnalysed = true
            var best: GrainEstimate?
            if !imagePoints.isEmpty {
                let mean = max(0.05, imagePoints.reduce(Float(0)) { $0 + $1.value } / Float(imagePoints.count))
                best = GrainAnalysis.analyse(detrended(imagePoints), minContrast: 0.012 * mean, contrastScale: mean)
            }
            if best == nil || (best?.score ?? 0) < 0.3,
               let fromDepth = GrainAnalysis.analyse(detrended(depthPoints), minContrast: 0.003, contrastScale: 1) {
                if best == nil || fromDepth.score > best!.score { best = fromDepth }
            }
            features.grain = best
        }
        return features
    }

    // MARK: Helpers

    static func median(_ v: [Float]) -> Float {
        guard !v.isEmpty else { return 0 }
        let s = v.sorted()
        return s.count % 2 == 1 ? s[s.count / 2] : (s[s.count / 2 - 1] + s[s.count / 2]) / 2
    }

    /// Least-squares plane value = a + b*lateral + c*forward. Returns nil if degenerate.
    static func fitPlane(_ pts: [FloorPoint]) -> (Float, Float, Float)? {
        guard pts.count >= 3 else { return nil }
        var sxx: Double = 0, sxy: Double = 0, syy: Double = 0, sx: Double = 0, sy: Double = 0
        var sv: Double = 0, sxv: Double = 0, syv: Double = 0
        let k = Double(pts.count)
        for p in pts {
            let x = Double(p.lateral), y = Double(p.forward), v = Double(p.value)
            sxx += x * x; sxy += x * y; syy += y * y; sx += x; sy += y
            sv += v; sxv += x * v; syv += y * v
        }
        // Solve [k sx sy; sx sxx sxy; sy sxy syy] [a b c] = [sv sxv syv]
        let m = [[k, sx, sy], [sx, sxx, sxy], [sy, sxy, syy]]
        let rhs = [sv, sxv, syv]
        func det3(_ a: [[Double]]) -> Double {
            a[0][0] * (a[1][1] * a[2][2] - a[1][2] * a[2][1])
                - a[0][1] * (a[1][0] * a[2][2] - a[1][2] * a[2][0])
                + a[0][2] * (a[1][0] * a[2][1] - a[1][1] * a[2][0])
        }
        let d = det3(m)
        guard abs(d) > 1e-12 else { return nil }
        var out: [Double] = []
        for col in 0..<3 {
            var mc = m
            for row in 0..<3 { mc[row][col] = rhs[row] }
            out.append(det3(mc) / d)
        }
        return (Float(out[0]), Float(out[1]), Float(out[2]))
    }

    /// Points with the best-fit plane removed from their value.
    static func detrended(_ pts: [FloorPoint]) -> [FloorPoint] {
        guard let (a, b, c) = fitPlane(pts) else { return pts }
        return pts.map { var p = $0; p.value -= a + b * p.lateral + c * p.forward; return p }
    }

    /// Robust (median absolute deviation) spread of the residuals from a plane fit, metres.
    static func planeResidualSpread(_ pts: [FloorPoint]) -> (spread: Float, count: Int) {
        guard pts.count >= 6 else { return (0, pts.count) }
        let res = detrended(pts).map { abs($0.value) }
        return (median(res) * 1.4826, pts.count)
    }

    /// 1 - mean resultant length of the lattice normals: 0 for a flat floor.
    static func normalSpread(_ lattice: [SIMD3<Float>?], n: Int) -> Float {
        var sum = SIMD3<Float>(0, 0, 0)
        var count = 0
        for j in 0..<(n - 1) {
            for i in 0..<(n - 1) {
                guard let p = lattice[j * n + i], let r = lattice[j * n + i + 1], let d = lattice[(j + 1) * n + i] else { continue }
                let a = r - p, b = d - p
                var nrm = SIMD3<Float>(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x)
                let len = (nrm * nrm).sum().squareRoot()
                guard len > 1e-9 else { continue }
                nrm /= len
                if nrm.y < 0 { nrm = -nrm }
                sum += nrm
                count += 1
            }
        }
        guard count >= 8 else { return 0 }
        let r = (sum * sum).sum().squareRoot() / Float(count)
        return max(0, 1 - r)
    }
}

/// Finds evenly spaced lines in a set of floor points by folding the values at each candidate
/// direction and spacing (a phase-folding periodogram). Thin dark lines such as plank gaps fold
/// into one sharp bin, so it works where a plain Fourier transform would spread over harmonics.
public enum GrainAnalysis {
    public static let angleStep = 7.5
    public static let minimumPeriod: Float = 0.035
    public static let maximumPeriod: Float = 0.40
    public static let minimumScore: Float = 0.22

    public static func analyse(_ pts: [FloorPoint], minContrast: Float, contrastScale: Float) -> GrainEstimate? {
        let count = pts.count
        guard count >= 60 else { return nil }
        let mean = pts.reduce(Float(0)) { $0 + $1.value } / Float(count)
        var total: Float = 0
        for p in pts { let d = p.value - mean; total += d * d }
        guard total > 1e-12 else { return nil }

        var scores: [(angle: Double, period: Float, score: Float, contrast: Float)] = []
        var angle = 0.0
        var proj = [Float](repeating: 0, count: count)
        while angle < 180 {
            let a = angle * .pi / 180
            let ca = Float(cos(a)), sa = Float(sin(a))
            var lo = Float.greatestFiniteMagnitude, hi = -Float.greatestFiniteMagnitude
            for k in 0..<count {
                let s = pts[k].lateral * ca + pts[k].forward * sa
                proj[k] = s
                lo = min(lo, s); hi = max(hi, s)
            }
            let extent = hi - lo
            let maxP = min(maximumPeriod, extent / 2.2)
            func fold(_ period: Float) -> (Float, Float) {
                let nb = max(5, min(24, Int((period / 0.008).rounded())))
                var sums = [Float](repeating: 0, count: nb)
                var ns = [Int](repeating: 0, count: nb)
                for k in 0..<count {
                    var ph = (proj[k] - lo) / period
                    ph -= ph.rounded(.down)
                    let b = min(nb - 1, Int(ph * Float(nb)))
                    sums[b] += pts[k].value
                    ns[b] += 1
                }
                var between: Float = 0
                for b in 0..<nb where ns[b] > 0 {
                    let mb = sums[b] / Float(ns[b])
                    between += Float(ns[b]) * (mb - mean) * (mb - mean)
                }
                let ratio = between / total
                let noise = Float(nb - 1) / Float(count)
                return (max(0, (ratio - noise) / max(0.05, 1 - noise)), (between / Float(count)).squareRoot())
            }
            var bestHere: (Float, Float, Float) = (0, 0, 0)
            var candidates: [(Float, Float, Float)] = []
            var period = minimumPeriod
            while period <= maxP {
                let r = fold(period)
                candidates.append((period, r.0, r.1))
                if r.0 > bestHere.1 { bestHere = (period, r.0, r.1) }
                period *= 1.07
            }
            // Multiples of the true spacing also fold well; prefer the smallest that is nearly as good.
            if let smallest = candidates.first(where: { $0.1 >= bestHere.1 * 0.8 && $0.2 >= minContrast }) {
                bestHere = smallest
            }
            // Refine the spacing in 1 percent steps.
            if bestHere.0 > 0 {
                let coarse = bestHere.0
                for step in -6...6 where step != 0 {
                    let p = coarse * (1 + Float(step) * 0.01)
                    guard p <= maxP * 1.07 else { continue }
                    let r = fold(p)
                    if r.0 > bestHere.1 { bestHere = (p, r.0, r.1) }
                }
            }
            scores.append((angle, bestHere.0, bestHere.1, bestHere.2))
            angle += angleStep
        }
        guard let best = scores.filter({ $0.contrast >= minContrast }).max(by: { $0.score < $1.score }),
              best.score >= minimumScore else { return nil }
        var estimate = GrainEstimate(acrossDegrees: best.angle, period: best.period, score: min(1, best.score),
                                     contrast: best.contrast / max(1e-6, contrastScale))
        let crossing = scores.filter {
            let d = angleDistance($0.angle, best.angle)
            return d >= 60 && d <= 120 && $0.contrast >= minContrast
        }
        if let second = crossing.max(by: { $0.score < $1.score }), second.score >= max(minimumScore, best.score * 0.55) {
            estimate.secondaryAcrossDegrees = second.angle
            estimate.secondaryScore = min(1, second.score)
        }
        return estimate
    }

    /// Distance between two line directions, 0...90 degrees.
    public static func angleDistance(_ a: Double, _ b: Double) -> Double {
        var d = abs(a - b).truncatingRemainder(dividingBy: 180)
        if d > 90 { d = 180 - d }
        return d
    }
}
