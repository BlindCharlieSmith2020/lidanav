import Foundation

// Lidanav - LiDAR cane haptics. GPL-2.0-or-later.
//
// Cane-tip texture: surface tracking, ridges and thresholds, and plank or grout rhythm.

/// Which texture features are on. Obstacles, drop-offs, steps and head-height are never affected.
public struct CaneTextureOptions: Equatable, Sendable {
    /// The continuous surface feel (carpet, tiles, gravel...). Off gives the 1.3 roughness rumble.
    public var textures: Bool = true
    /// Ticks when the tip crosses a ridge, threshold, lip or an edge between two surfaces.
    public var ridges: Bool = true
    /// Clicks when sweeping across planks, grout or bars, a smooth buzz along them.
    public var grain: Bool = true
    /// 0...1. Higher notices smaller ridges and weaker surface edges.
    public var ridgeSensitivity: Float = 0.6
    public init() {}
}

/// How the tip moves over the floor, in the tip's own frame. Lateral is to your right.
public struct TipMotion: Equatable, Sendable {
    /// Compass-like heading, degrees, clockwise (to the right) positive.
    public var headingDegrees: Double
    public var lateralSpeed: Float
    public var forwardSpeed: Float
    public init(headingDegrees: Double, lateralSpeed: Float, forwardSpeed: Float) {
        self.headingDegrees = headingDegrees
        self.lateralSpeed = lateralSpeed
        self.forwardSpeed = forwardSpeed
    }
    public var speed: Float { (lateralSpeed * lateralSpeed + forwardSpeed * forwardSpeed).squareRoot() }

    /// Tip velocity from the sweep (yaw rate times the horizontal reach of the cane) plus walking.
    public static func estimate(headingDegrees: Double, yawRateDegreesPerSecond: Double, reach: Float,
                                walkingLateral: Float = 0, walkingForward: Float = 0) -> TipMotion {
        let sweep = yawRateDegreesPerSecond.isFinite ? Float(yawRateDegreesPerSecond * .pi / 180) * reach : 0
        return TipMotion(headingDegrees: headingDegrees, lateralSpeed: sweep + walkingLateral, forwardSpeed: walkingForward)
    }
}

/// Heading maths for ARKit's gravity-aligned world (x right, y up, z towards you at the start).
public enum CaneHeading {
    /// Heading of a horizontal look direction, degrees, clockwise positive (turning right increases it).
    public static func headingDegrees(lookX: Double, lookZ: Double) -> Double {
        // atan2(x, z) grows when turning LEFT in a right-handed y-up world, so negate it.
        -atan2(lookX, lookZ) * 180 / .pi
    }

    /// Signed change from a to b, -180...180.
    public static func delta(from a: Double, to b: Double) -> Double {
        var d = (b - a).truncatingRemainder(dividingBy: 360)
        if d > 180 { d -= 360 }
        if d < -180 { d += 360 }
        return d
    }

    /// Splits a world-frame velocity (x, z) into the walker's frame for a heading.
    public static func walkingFrame(vx: Double, vz: Double, headingDegrees: Double) -> (lateral: Float, forward: Float) {
        // Forward is the look direction: (sin h, -cos h) for clockwise heading h measured from -z.
        // At heading 180 (looking -z after the negation) the walker looks along -z.
        let h = -headingDegrees * .pi / 180          // back to atan2(x, z)
        let fx = sin(h), fz = cos(h)                  // look direction
        let rx = -fz, rz = fx                         // right of the look direction
        return (Float(vx * rx + vz * rz), Float(vx * fx + vz * fz))
    }
}

/// The surface kinds Lidanav can tell apart. See SurfaceLibrary for names and feels.
public enum SurfaceKind: String, CaseIterable, Codable, Sendable, Equatable, Identifiable {
    case unknown
    /// Smooth hard floor: tile without visible grout, laminate, vinyl, lino, polished concrete.
    case smooth
    /// Soft pile: carpet and rugs.
    case carpet
    /// Gritty: rough concrete, asphalt.
    case gritty
    /// Soft, irregular and rough: grass, gravel, bark, dirt.
    case rough
    /// One set of parallel lines: decking, balcony planks, floorboards.
    case planks
    /// Two sets of lines at right angles: tiles with grout, pavers, brick.
    case grid
    /// Irregular stone blocks: a harder, uneven grid with rounded impacts.
    case cobbles
    /// A ribbed entrance or tactile mat: soft bed with close, directional ridges.
    case ridgedMatting
    /// Flexible rubber flooring or playground surfacing.
    case rubber
    /// Loose, fine granular ground such as sand or fine dirt.
    case sand
    /// Soft, low-contrast ground such as packed snow or frost.
    case snow
    /// Irregular woody fragments: bark chips, mulch or wood chips.
    case bark
    /// Open metal bars or drainage grating.
    case metalGrating
    /// Open, flexible crossed strands such as safety netting or mesh flooring.
    case netting
    /// Regular raised guidance or warning studs used in tactile paving.
    case tactilePaving

    public var id: String { rawValue }

    public var spokenName: String {
        switch self {
        case .unknown: return "Unknown surface"
        case .smooth: return "Smooth hard floor"
        case .carpet: return "Carpet or rug"
        case .gritty: return "Gritty, like concrete or asphalt"
        case .rough: return "Rough, like grass or gravel"
        case .planks: return "Planks"
        case .grid: return "Tiles or pavers"
        case .cobbles: return "Cobblestones"
        case .ridgedMatting: return "Ridged matting"
        case .rubber: return "Rubber flooring"
        case .sand: return "Sand or fine dirt"
        case .snow: return "Snow or frost"
        case .bark: return "Bark or wood chips"
        case .metalGrating: return "Metal grating"
        case .netting: return "Netting or mesh"
        case .tactilePaving: return "Tactile paving"
        }
    }
}

/// Smooths per-frame surface features and keeps plank or grout lines fixed to the world, so they
/// stay put while you sweep.
public struct SurfaceTracker: Sendable {
    public private(set) var roughness: Float = 0
    public private(set) var fineTexture: Float?
    public private(set) var kind: SurfaceKind = .unknown
    public private(set) var lastFeatures: SurfaceFeatures?
    private var pendingKind: SurfaceKind = .unknown
    private var pendingSince: Double = 0
    private var lastTime: Double?
    private var lastSeen: Double = -1_000

    // Grain in the world frame, as a doubled-angle vector so 0 and 180 degrees agree.
    private var grainX: Float = 0, grainY: Float = 0
    private var grainPeriod: Float = 0
    private var grainScore: Float = 0
    private var grainSecondary: Float = 0
    private var grainContrast: Float = 0
    private var lastGrainTime: Double = -1_000

    public var smoothing: Double = 0.15
    public var grainSmoothing: Double = 0.35
    public var kindHold: Double = 0.3
    public var forgetAfter: Double = 0.6

    public init() {}

    public mutating func reset() { self = SurfaceTracker() }

    public mutating func update(_ f: SurfaceFeatures?, headingDegrees: Double?, now: Double) {
        let dt = lastTime.map { max(0, min(0.25, now - $0)) } ?? 0.02
        lastTime = now
        guard let f else {
            if now - lastSeen > forgetAfter { kind = .unknown; pendingKind = .unknown; grainScore = 0 }
            return
        }
        lastSeen = now
        lastFeatures = f
        let a = Float(1 - exp(-dt / smoothing))
        roughness += (f.roughness - roughness) * a
        if let ft = f.fineTexture {
            fineTexture = (fineTexture ?? ft) + (ft - (fineTexture ?? ft)) * a
        } else {
            fineTexture = nil
        }
        if f.grainAnalysed {
            let g = Float(1 - exp(-max(dt, 0.08) / grainSmoothing))
            if let grain = f.grain {
                let world = grain.acrossDegrees - (headingDegrees ?? 0)
                let r = world * 2 * .pi / 180
                grainX += (grain.score * Float(cos(r)) - grainX) * g
                grainY += (grain.score * Float(sin(r)) - grainY) * g
                grainPeriod = grainPeriod == 0 ? grain.period : grainPeriod + (grain.period - grainPeriod) * g
                grainScore += (grain.score - grainScore) * g
                grainSecondary += ((grain.secondaryAcrossDegrees == nil ? 0 : 1) - grainSecondary) * g
                grainContrast += (grain.contrast - grainContrast) * g
            } else {
                grainX -= grainX * g; grainY -= grainY * g
                grainScore -= grainScore * g
                grainSecondary -= grainSecondary * g
            }
            lastGrainTime = now
        } else if now - lastGrainTime > 1.0 {
            grainScore = 0
        }
        let raw = SurfaceClassifier.classify(roughness: roughness, fineTexture: fineTexture,
                                             grain: currentGrain(headingDegrees: headingDegrees),
                                             meshClassification: f.meshClassification)
        if raw == kind {
            pendingKind = raw
        } else if raw != pendingKind {
            pendingKind = raw
            pendingSince = now
        } else if now - pendingSince >= kindHold {
            kind = raw
        }
    }

    /// The smoothed lines in the tip's frame right now, or nil when there are none.
    public func currentGrain(headingDegrees: Double?) -> GrainEstimate? {
        let mag = (grainX * grainX + grainY * grainY).squareRoot()
        guard grainScore >= GrainAnalysis.minimumScore * 0.9, mag >= GrainAnalysis.minimumScore * 0.8, grainPeriod > 0 else { return nil }
        var world = Double(atan2(grainY, grainX)) * 90 / .pi
        if world < 0 { world += 180 }
        var across = (world + (headingDegrees ?? 0)).truncatingRemainder(dividingBy: 180)
        if across < 0 { across += 180 }
        return GrainEstimate(acrossDegrees: across, period: grainPeriod, score: min(1, grainScore),
                             contrast: grainContrast,
                             secondaryAcrossDegrees: grainSecondary > 0.5 ? (across + 90).truncatingRemainder(dividingBy: 180) : nil,
                             secondaryScore: grainSecondary > 0.5 ? grainScore : 0)
    }
}

/// Rules from features to a kind. Deliberately cautious: when unsure it says less, not more.
public enum SurfaceClassifier {
    public static func classify(roughness: Float, fineTexture: Float?, grain: GrainEstimate?,
                                meshClassification: UInt8?) -> SurfaceKind {
        // The mesh says the tip is on furniture, a wall or a door, not the floor: don't name a floor.
        if let c = meshClassification, c != 0, c != 2 { return .unknown }
        if let g = grain {
            if g.secondaryAcrossDegrees != nil, g.period >= 0.05 {
                // A two-way pattern with more depth/image contrast or roughness is more
                // likely to be block joints than a flat tile grid.
                if roughness >= 0.32 || (g.contrast >= 0.12 && g.period >= 0.09) { return .cobbles }
                // Large, open crossed strands have a softer, less contrasty signature than
                // stone or tile. This is intentionally a tentative name: netting should not
                // override obstacle, step or drop-off warnings.
                if g.period >= 0.16 && roughness < 0.28 && g.contrast < 0.12 { return .netting }
                // Fine, high-contrast crossed bars are more likely drainage or metal grating.
                if g.period < 0.09 && g.contrast >= 0.10 && roughness < 0.32 { return .metalGrating }
                return .grid
            }
            // Regular raised dots or short bars: a tactile warning/guidance surface.
            if g.period >= 0.025, g.period < 0.05, roughness >= 0.22, g.contrast >= 0.07 {
                return .tactilePaving
            }
            if g.period >= 0.035, g.period < 0.075,
               roughness >= 0.18 || g.contrast >= 0.06 {
                return .ridgedMatting
            }
            // Narrow, low contrast parallel ribs are commonly rubber safety surfacing.
            if g.period >= 0.075, g.period < 0.12, roughness < 0.24, g.contrast < 0.09 {
                return .rubber
            }
            if g.period >= 0.05, g.period <= 0.30 { return .planks }
        }
        // These names are useful mobility cues, but remain conservative and only fire where
        // the feature ranges are well separated from the existing generic rough classes.
        if roughness >= 0.42, let ft = fineTexture, ft >= 0.55 { return .sand }
        if roughness < 0.16, let ft = fineTexture, ft >= 0.18, ft < 0.38 { return .snow }
        if roughness >= 0.48, let ft = fineTexture, ft >= 0.35, ft < 0.58 { return .bark }
        if roughness >= 0.12, roughness < 0.28, let ft = fineTexture, ft >= 0.22, ft < 0.45 { return .rubber }
        if roughness >= 0.6 { return .rough }
        if roughness >= 0.3 { return .gritty }
        if let ft = fineTexture, ft >= 0.45 { return .carpet }
        return .smooth
    }
}

/// What the tip crossed.
public enum RidgeKind: String, Equatable, Sendable {
    /// The floor rose a little: a threshold strip, a lip or the edge of a mat, onto something higher.
    case up
    /// The floor fell a little: off a threshold or a mat, into a joint.
    case down
    /// No height change, but the surface changed, for example carpet to tiles.
    case edge
}

/// Finds small ridges and surface edges under the tip over time. Bigger changes are steps and
/// drop-offs, which the cane mapper handles and which always win.
public struct RidgeDetector: Sendable {
    public var sensitivity: Float = 0.6
    public var cooldown: Double = 0.15
    public var heightTimeConstant: Double = 0.3
    public var edgeTimeConstant: Double = 0.4
    private var refHeight: Float?
    private var refEdge: Float?
    private var lastTime: Double?
    private var lastFire: Double = -1_000
    private var sign: Float = 0
    private var count = 0
    private var firstValue: Float = 0
    private var edgeCount = 0

    public init(sensitivity: Float = 0.6) { self.sensitivity = sensitivity }

    public mutating func reset() {
        refHeight = nil; refEdge = nil; lastTime = nil; sign = 0; count = 0; edgeCount = 0
    }

    /// Smallest height change that counts, metres. LiDAR noise is about a centimetre at cane distance.
    public func heightThreshold() -> Float { mix(0.035, 0.012, sensitivity) }
    public func edgeThreshold() -> Float { mix(0.45, 0.2, sensitivity) }

    /// heightUp: tip floor height relative to the learned floor, metres, up positive.
    /// signature: the surface edge signature at the tip. maxHeight: above this it's a step, not a ridge.
    public mutating func update(heightUp: Float?, signature: Float?, maxHeight: Float, now: Double,
                                moving: Bool) -> (kind: RidgeKind, strength: Float)? {
        let dt = lastTime.map { max(0, min(0.25, now - $0)) } ?? 0.02
        lastTime = now
        var result: (RidgeKind, Float)?
        let cooled = now - lastFire >= cooldown

        if let h = heightUp, h.isFinite {
            let ref = refHeight ?? h
            let diff = h - ref
            let thr = heightThreshold()
            if abs(diff) >= thr, abs(diff) < maxHeight, moving {
                let s: Float = diff > 0 ? 1 : -1
                if s == sign, abs(h - firstValue) <= 0.015 { count += 1 } else { sign = s; count = 1; firstValue = h }
                if count >= 2 {
                    if cooled {
                        result = (s > 0 ? .up : .down, min(1, 0.4 + abs(diff) / (thr * 4)))
                    }
                    refHeight = h
                    count = 0
                    sign = 0
                }
            } else {
                count = 0
                sign = 0
                // A step or drop-off: the cane mapper owns it. Take it as the new reference at once.
                if abs(diff) >= maxHeight { refHeight = h }
            }
            if result == nil, abs(diff) < maxHeight {
                let a = Float(1 - exp(-dt / heightTimeConstant))
                refHeight = ref + (h - ref) * a
            }
        } else {
            count = 0
        }

        if result == nil, let sig = signature, sig.isFinite {
            let ref = refEdge ?? sig
            if abs(sig - ref) >= edgeThreshold(), moving {
                edgeCount += 1
                if edgeCount >= 3 {
                    if cooled { result = (.edge, min(1, 0.3 + abs(sig - ref))) }
                    refEdge = sig
                    edgeCount = 0
                }
            } else {
                edgeCount = 0
            }
            if edgeCount == 0, result == nil {
                let a = Float(1 - exp(-dt / edgeTimeConstant))
                refEdge = ref + (sig - ref) * a
            }
        }
        if result != nil { lastFire = now }
        return result
    }
}

/// Rhythm of lines under a moving tip: clicks across them, a smooth buzz along them.
public enum GrainFeel {
    /// Above this many lines a second, the clicks blur into a buzz.
    public static let maximumClickRate: Double = 28

    public static func compute(grain: GrainEstimate, motion: TipMotion) -> (clickRate: Double, alongBuzz: Float) {
        let speed = motion.speed
        guard speed >= 0.04, grain.period > 0.01 else { return (0, 0) }
        func across(_ deg: Double) -> Float {
            let a = deg * .pi / 180
            return abs(motion.lateralSpeed * Float(cos(a)) + motion.forwardSpeed * Float(sin(a)))
        }
        var rate = Double(across(grain.acrossDegrees) / grain.period)
        var buzz: Float = 0
        if let second = grain.secondaryAcrossDegrees {
            rate += Double(across(second) / grain.period)
        } else {
            let along = abs(motion.lateralSpeed * Float(-sin(grain.acrossDegrees * .pi / 180))
                            + motion.forwardSpeed * Float(cos(grain.acrossDegrees * .pi / 180)))
            buzz = along / speed * min(1, speed / 0.3)
        }
        if rate > maximumClickRate {
            buzz = min(1, buzz + 0.5)
            rate = 0
        }
        return (rate, min(1, buzz))
    }
}

/// Turns a click rate into individual clicks with a phase accumulator, so the rhythm is even and
/// follows speed changes at once. Run it from the 100 Hz haptic loop.
public struct GrooveClicker: Sendable {
    public private(set) var phase: Double = 0
    public init() {}
    public mutating func reset() { phase = 0 }
    public mutating func update(rate: Double, dt: Double) -> Bool {
        guard rate > 0.2, rate.isFinite, dt > 0 else { phase = 0; return false }
        phase += rate * min(dt, 0.05)
        if phase >= 1 {
            phase -= phase.rounded(.down)
            return true
        }
        return false
    }
}

/// The texture part of the cane feel, sent alongside the 1.3 surface and events.
public struct CaneTextureFeel: Equatable, Sendable {
    public var kind: SurfaceKind = .unknown
    /// Lines crossed per second (plank gaps, grout, bars). Zero for none.
    public var grooveRate: Double = 0
    public var grooveIntensity: Float = 0
    public var grooveSharpness: Float = 0.85
    /// 0...1, how much the sweep runs along the grain.
    public var alongBuzz: Float = 0
    /// 0 steady ... 1 irregular ticks.
    public var irregularity: Float = 0
    /// Bumps each time a ridge or edge is crossed.
    public var ridgeSequence: UInt64 = 0
    public var ridge: RidgeKind?
    public var ridgeStrength: Float = 0
    public init() {}
}

/// After an obstacle, drop-off, step or head-height warning, textures stay quiet this long so the
/// warning is felt clearly.
public enum TexturePriority {
    public static let quietAfterWarning: Double = 0.3
}
