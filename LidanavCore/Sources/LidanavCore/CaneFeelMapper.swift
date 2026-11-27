import Foundation

/// A one-shot sensation the haptic engine should play now.
public enum CaneEvent: Equatable, Sendable {
    case none
    /// The tip has just struck an obstacle.
    case clack
    /// The tip has just landed after falling, or dropped off a kerb.
    case thud
    /// The tip has just ridden up a step or kerb.
    case bump
    /// Two-point touch: the sweep has just reversed.
    case sweepTap
}

/// What the cane tip is doing, for status speech and tests.
public enum CaneContact: Equatable, Sendable {
    case none
    case sliding
    case obstacle
    case falling
}

/// The continuous and transient haptic state of the virtual cane.
public struct CaneHapticState: Equatable, Sendable {
    public enum Surface: Equatable, Sendable {
        /// No continuous vibration.
        case silence
        /// Low rolling rumble, with optional roughness ticks.
        case sliding(intensity: Float, sharpness: Float, tickInterval: Double?, tickIntensity: Float)
        /// A firm sustained press, like the cane resting on an obstacle.
        case pressing(intensity: Float, sharpness: Float)
        /// Near silence while the tip is falling.
        case falling
    }

    public var surface: Surface
    public var event: CaneEvent
    /// Increments each time a new event is emitted, so the player can fire it once.
    public var eventSequence: UInt64
    public var contact: CaneContact
    public var roughness: Float
    public var hardness: Float

    public init(surface: Surface = .silence, event: CaneEvent = .none, eventSequence: UInt64 = 0,
                contact: CaneContact = .none, roughness: Float = 0, hardness: Float = 0.5) {
        self.surface = surface
        self.event = event
        self.eventSequence = eventSequence
        self.contact = contact
        self.roughness = roughness
        self.hardness = hardness
    }

    public static let idle = CaneHapticState()
}

/// Maps tip samples and sweep motion into cane-like haptic state. Pure and clock-agnostic.
public struct CaneFeelMapper: Sendable {
    public var calibration: CaneCalibration
    public var technique: SweepTechnique
    /// Overall vibration strength from settings, 0.2...1.
    public var strength: Float

    public var reversal = SweepReversalDetector()

    private var contact: CaneContact = .none
    private var fallingSince: Double?
    private var thudPlayed = false
    /// True once the tip has been on the ground or an obstacle in this session.
    private var hadSurface = false
    /// Smoothed height of the ground relative to the geometric tip, metres.
    private var baselineHeight: Float?
    private var eventSequence: UInt64 = 0

    public init(calibration: CaneCalibration = CaneCalibration(),
                technique: SweepTechnique = .constantContact,
                strength: Float = 1) {
        self.calibration = calibration
        self.technique = technique
        self.strength = min(1, max(0.2, strength))
    }

    public mutating func reset() {
        contact = .none
        fallingSince = nil
        thudPlayed = false
        hadSurface = false
        baselineHeight = nil
        reversal.reset()
    }

    /// Metres of slack around the expected ground distance. Tighter when sensitivity is high.
    public func contactMargin() -> Float {
        mix(0.20, 0.07, calibration.sensitivity)
    }

    public func dropMargin() -> Float {
        mix(0.16, 0.07, calibration.sensitivity)
    }

    public func stepMargin() -> Float {
        mix(0.13, 0.06, calibration.sensitivity)
    }

    /// Seconds before a fall becomes a thud. A little longer for a bigger drop.
    public func fallDuration(heightDelta: Float?) -> Double {
        let drop = Double(abs(heightDelta ?? dropMargin()))
        return min(0.28, max(0.10, 0.10 + drop * 0.8))
    }

    public mutating func update(sample: CaneTipSample, yawRateDegreesPerSecond: Double,
                                now: Double) -> CaneHapticState {
        let eventFromSweep = reversal.update(rate: yawRateDegreesPerSecond, now: now,
                                             sensitivity: calibration.sensitivity)
        let classified = classify(sample: sample, now: now)
        var event = classified.event
        var surface = classified.surface
        let contact = classified.contact

        if technique == .twoPointTouch, contact == .sliding {
            surface = .silence
            if event == .none, eventFromSweep {
                event = .sweepTap
            }
        }

        if event != .none {
            eventSequence &+= 1
        }
        self.contact = contact
        return CaneHapticState(surface: surface, event: event, eventSequence: eventSequence,
                               contact: contact, roughness: sample.roughness, hardness: sample.hardness)
    }

    private struct Classified {
        var surface: CaneHapticState.Surface
        var event: CaneEvent
        var contact: CaneContact
    }

    private mutating func classify(sample: CaneTipSample, now: Double) -> Classified {
        let expected = sample.expectedDistance
        let dropM = dropMargin()
        let stepM = stepMargin()
        let contactM = contactMargin()

        guard let hit = sample.hitDistance, hit.isFinite else {
            return beginOrContinueFall(now: now, heightDelta: sample.heightDelta, hadSurface: hadSurface)
        }

        let height = sample.heightDelta
        // A kerb or step only rises a short way; a closer hit that is still low is a bump, not a clack.
        let maxStepHeight: Float = 0.28
        let obstacle: Bool
        if let height {
            obstacle = hit < expected - contactM && height > maxStepHeight
        } else {
            obstacle = hit < expected - contactM
        }
        if obstacle {
            fallingSince = nil
            thudPlayed = false
            hadSurface = true
            let event: CaneEvent = contact == .obstacle ? .none : .clack
            contact = .obstacle
            return Classified(surface: pressing(hardness: sample.hardness), event: event, contact: .obstacle)
        }

        let dropped: Bool
        if let height, let base = baselineHeight, contact == .sliding || contact == .falling {
            dropped = (base - height) >= dropM
        } else {
            dropped = hit > expected + dropM && hadSurface
        }
        if dropped {
            return beginOrContinueFall(now: now, heightDelta: height ?? (expected - hit), hadSurface: hadSurface)
        }

        let wasFalling = contact == .falling || fallingSince != nil
        let wasSliding = contact == .sliding
        var event: CaneEvent = .none
        if wasFalling {
            event = .thud
        } else if wasSliding, let height, let base = baselineHeight, height - base >= stepM {
            event = .bump
        }

        fallingSince = nil
        thudPlayed = false
        hadSurface = true
        contact = .sliding
        if let height {
            if event == .bump || baselineHeight == nil || wasFalling {
                baselineHeight = height
            } else if let base = baselineHeight {
                baselineHeight = base + (height - base) * 0.35
            }
        }
        return Classified(surface: sliding(roughness: sample.roughness), event: event, contact: .sliding)
    }

    private mutating func beginOrContinueFall(now: Double, heightDelta: Float?, hadSurface: Bool) -> Classified {
        // A fall only starts if the tip was on a surface. Otherwise it is simply in the air.
        guard hadSurface || contact == .falling || fallingSince != nil else {
            fallingSince = nil
            thudPlayed = false
            contact = .none
            return Classified(surface: .silence, event: .none, contact: .none)
        }
        if fallingSince == nil {
            fallingSince = now
            thudPlayed = false
        }
        contact = .falling
        let waited = now - (fallingSince ?? now)
        var event: CaneEvent = .none
        if !thudPlayed, waited >= fallDuration(heightDelta: heightDelta) {
            event = .thud
            thudPlayed = true
        }
        return Classified(surface: .falling, event: event, contact: .falling)
    }

    public func sliding(roughness: Float) -> CaneHapticState.Surface {
        let t = calibration.textureStrength * strength
        let r = min(1, max(0, roughness))
        let intensity = (0.12 + 0.20 * r) * t
        let sharpness = 0.08 + 0.58 * r
        var tickInterval: Double? = nil
        var tickIntensity: Float = 0
        if r > 0.22, t > 0.05 {
            tickInterval = 0.15 - 0.09 * Double(r)
            tickIntensity = (0.18 + 0.50 * r) * t
        }
        return .sliding(intensity: min(1, intensity), sharpness: min(1, sharpness),
                        tickInterval: tickInterval, tickIntensity: min(1, tickIntensity))
    }

    public func pressing(hardness: Float) -> CaneHapticState.Surface {
        let h = min(1, max(0, hardness))
        let intensity = (0.48 + 0.42 * h) * strength
        let sharpness = 0.32 + 0.45 * h
        return .pressing(intensity: min(1, intensity), sharpness: min(1, sharpness))
    }
}

/// Detects a left-to-right or right-to-left sweep reversal from yaw rate, in degrees per second.
public struct SweepReversalDetector: Sendable {
    public enum Side: Equatable, Sendable {
        case left, right, still
    }

    /// Below this speed (deg/s) the phone is treated as still, so jitter does not count as a reversal.
    public var stillRate: Double = 8
    /// Seconds of stillness after which a leftover peak is forgotten.
    public var stillReset: Double = 0.6
    /// Minimum seconds between taps.
    public var minimumPause: Double = 0.20

    private var lastSide: Side = .still
    private var peak: Double = 0
    private var lastFire: Double = -1_000
    private var stillSince: Double?

    public init() {}

    public mutating func reset() {
        lastSide = .still
        peak = 0
        lastFire = -1_000
        stillSince = nil
    }

    /// Returns true when a two-point touch tap should fire.
    public mutating func update(rate: Double, now: Double, sensitivity: Float) -> Bool {
        let minPeak = Double(mix(30, 12, sensitivity))
        let side: Side
        if !rate.isFinite || abs(rate) < stillRate {
            side = .still
        } else {
            side = rate > 0 ? .right : .left
        }

        if side == .still {
            if stillSince == nil { stillSince = now }
            if let start = stillSince, now - start >= stillReset {
                peak = 0
                lastSide = .still
            }
            return false
        }

        stillSince = nil
        peak = max(peak, abs(rate))
        var fire = false
        if lastSide != .still, side != lastSide, peak >= minPeak, now - lastFire >= minimumPause {
            fire = true
            lastFire = now
            peak = abs(rate)
        }
        lastSide = side
        return fire
    }
}

@inline(__always)
func mix(_ a: Float, _ b: Float, _ t: Float) -> Float {
    let u = min(1, max(0, t))
    return a + (b - a) * u
}
