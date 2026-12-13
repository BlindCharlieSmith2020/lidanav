import Foundation

/// Which DualSense handle (or both) a vibration plays on.
public enum PadLocality: Equatable, Sendable {
    case leftHandle
    case rightHandle
    case bothHandles

    public var opposite: PadLocality {
        switch self {
        case .leftHandle: return .rightHandle
        case .rightHandle: return .leftHandle
        case .bothHandles: return .bothHandles
        }
    }
}

/// One piece of a controller vibration, described without any Core Haptics types so it can be tested anywhere.
public struct PadPulse: Equatable, Sendable {
    public enum Kind: Equatable, Sendable { case transient, continuous }

    public var kind: Kind
    public var locality: PadLocality
    /// Seconds after the pattern starts.
    public var time: Double
    /// Seconds. Zero for transients.
    public var duration: Double
    public var intensity: Float
    public var sharpness: Float
    /// For continuous pulses: the intensity and sharpness at the end, played as a smooth curve. Nil keeps them steady.
    public var endIntensity: Float?
    public var endSharpness: Float?

    public init(kind: Kind, locality: PadLocality, time: Double = 0, duration: Double = 0,
                intensity: Float, sharpness: Float, endIntensity: Float? = nil, endSharpness: Float? = nil) {
        self.kind = kind
        self.locality = locality
        self.time = time
        self.duration = duration
        self.intensity = intensity
        self.sharpness = sharpness
        self.endIntensity = endIntensity
        self.endSharpness = endSharpness
    }
}

/// How hard and how sharp one handle should be buzzing right now.
public struct PadLevel: Equatable, Sendable {
    public var intensity: Float
    public var sharpness: Float
    public init(intensity: Float, sharpness: Float) {
        self.intensity = intensity
        self.sharpness = sharpness
    }
    public static let off = PadLevel(intensity: 0, sharpness: 0)
}

public struct PadSurfaceLevels: Equatable, Sendable {
    public var left: PadLevel
    public var right: PadLevel
    public init(left: PadLevel, right: PadLevel) {
        self.left = left
        self.right = right
    }
    public static let off = PadSurfaceLevels(left: .off, right: .off)
    public var isSilent: Bool { left.intensity <= 0.001 && right.intensity <= 0.001 }
}

/// The ground under the cane tip, as the controller plays it.
public enum PadTexture: Equatable, Sendable {
    case smooth, grass, gravel
    /// Soft pile (1.4): a fast, small, fuzzy flutter.
    case carpet

    /// Roughness is 0 (smooth floor) ... 1 (gravel).
    public static func classify(roughness: Float) -> PadTexture {
        if roughness >= 0.55 { return .gravel }
        if roughness >= 0.2 { return .grass }
        return .smooth
    }

    /// A repeatable value 0...1 for a whole number, so grain doesn't need a random number generator.
    public static func noise(_ n: Int) -> Float {
        var x = UInt32(truncatingIfNeeded: n) &* 2_654_435_761
        x ^= x >> 15
        x = x &* 2_246_822_519
        x ^= x >> 13
        return Float(x & 0xFFFF) / 65_535
    }

    /// Slow movement added to the steady rumble so each ground feels different:
    /// smooth is almost still, grass swishes, gravel crackles.
    /// Returns a multiplier for the intensity and an amount to add to the sharpness.
    public static func modulation(_ texture: PadTexture, time: Double) -> (intensity: Float, sharpness: Float) {
        let tau = 2 * Double.pi
        switch texture {
        case .smooth:
            return (Float(1 + 0.06 * sin(tau * 1.3 * time)), 0)
        case .grass:
            let swell = 0.35 * sin(tau * 2.2 * time) + 0.12 * sin(tau * 5.1 * time)
            return (Float(1 + swell), Float(0.08 * sin(tau * 1.7 * time)))
        case .gravel:
            let bucket = Int(time * 40)
            return (0.8 + 0.4 * noise(bucket), 0.1 * (noise(bucket &+ 9_999) - 0.5) + 0.06)
        case .carpet:
            let bucket = Int(time * 25)
            return (0.88 + 0.24 * noise(bucket &+ 4_242), -0.04)
        }
    }

    /// Makes the gap between texture ticks uneven on rough ground, so gravel doesn't feel like a metronome.
    public static func jitteredInterval(_ interval: Double, texture: PadTexture, index: Int) -> Double {
        switch texture {
        case .smooth: return interval
        case .grass: return interval * Double(0.9 + 0.2 * noise(index &+ 17))
        case .gravel: return interval * Double(0.65 + 0.7 * noise(index &+ 31))
        case .carpet: return interval * Double(0.85 + 0.3 * noise(index &+ 53))
        }
    }
}

/// Turns the cane's haptic state into DualSense vibration: which handle, how strong, how sharp.
/// Pure and clock-agnostic. The app side only has to play what this returns.
public struct PadPlanner: Equatable, Sendable {
    /// Use the left and right handles for direction. When false everything plays on both handles equally.
    public var directional: Bool
    /// The user's DualSense intensity, 0.2...1.5. Each output is still capped at 1.
    public var intensity: Float
    /// How far from the middle the sweep has to be before one handle is chosen over both.
    public var sideThreshold: Float = 0.25
    /// The quieter handle never goes fully silent while panning, so the vibration stays continuous.
    public var quietSideGain: Float = 0.12

    public static let intensityRange: ClosedRange<Float> = 0.2...1.5

    public init(directional: Bool = true, intensity: Float = 1) {
        self.directional = directional
        self.intensity = PadPlanner.clampIntensity(intensity)
    }

    public static func clampIntensity(_ v: Float) -> Float {
        guard v.isFinite else { return 1 }
        return min(intensityRange.upperBound, max(intensityRange.lowerBound, v))
    }

    // MARK: Direction

    /// Smooth, equal-power left and right gains for a sweep position -1 (left) ... 1 (right).
    /// In the middle both handles are at full gain.
    public func gains(pan: Float, weight: Float = 1) -> (left: Float, right: Float) {
        guard directional, pan.isFinite else { return (1, 1) }
        let p = max(-1, min(1, pan * min(1, max(0, weight))))
        let theta = (Double(p) + 1) / 2 * Double.pi / 2
        let l = min(1, Float(cos(theta) * 2.0.squareRoot()))
        let r = min(1, Float(sin(theta) * 2.0.squareRoot()))
        return (max(quietSideGain, l), max(quietSideGain, r))
    }

    /// The handle for a one-shot event at this sweep position.
    public func locality(pan: Float) -> PadLocality {
        guard directional, pan.isFinite else { return .bothHandles }
        if pan <= -sideThreshold { return .leftHandle }
        if pan >= sideThreshold { return .rightHandle }
        return .bothHandles
    }

    private func scaled(_ value: Float) -> Float {
        max(0, min(1, value * intensity))
    }

    private func pulse(_ kind: PadPulse.Kind, _ locality: PadLocality, at time: Double = 0, for duration: Double = 0,
                       _ i: Float, _ s: Float, to endI: Float? = nil, _ endS: Float? = nil) -> PadPulse {
        PadPulse(kind: kind, locality: locality, time: time, duration: duration,
                 intensity: scaled(i), sharpness: max(0, min(1, s)),
                 endIntensity: endI.map(scaled), endSharpness: endS.map { max(0, min(1, $0)) })
    }

    // MARK: Steady surface

    /// The continuous rumble on each handle.
    public func surface(_ surface: CaneHapticState.Surface, roughness: Float, pan: Float, time: Double,
                        kind: SurfaceKind = .unknown, alongBuzz: Float = 0) -> PadSurfaceLevels {
        switch surface {
        case .silence, .falling:
            return .off
        case let .sliding(i0, s0, _, _):
            let texture = kind == .unknown ? PadTexture.classify(roughness: roughness) : SurfaceFeelProfile.profile(for: kind).pad
            let i = i0 * (1 + 0.6 * alongBuzz)
            let s = min(1, s0 + 0.15 * alongBuzz)
            let mod = PadTexture.modulation(texture, time: time)
            let g = gains(pan: pan)
            let base = i * mod.intensity
            // The left handle carries a little more body and the right a little more grain,
            // the "woofer and tweeter" idea in Apple's documentation.
            return PadSurfaceLevels(
                left: PadLevel(intensity: scaled(base * g.left), sharpness: clamp01(s * 0.9 + mod.sharpness - 0.04)),
                right: PadLevel(intensity: scaled(base * g.right), sharpness: clamp01(s * 1.05 + mod.sharpness + 0.05)))
        case let .pressing(i, s):
            // An obstacle pushes back on both handles, a little more on the side it's on.
            let g = gains(pan: pan, weight: 0.6)
            return PadSurfaceLevels(
                left: PadLevel(intensity: scaled(i * g.left), sharpness: clamp01(s)),
                right: PadLevel(intensity: scaled(i * g.right), sharpness: clamp01(s)))
        }
    }

    /// The steady rumble for a Classic-style close-range buzz.
    public func classicContinuous(_ cue: HapticCue) -> PadSurfaceLevels {
        let level = PadLevel(intensity: scaled(cue.intensity), sharpness: clamp01(cue.sharpness))
        return PadSurfaceLevels(left: level, right: level)
    }

    /// One grain on rough ground. Alternates left and right so gravel crunches across the controller,
    /// and varies the strength so it isn't mechanical.
    public func tick(index: Int, intensity tickIntensity: Float, sharpness: Float, texture: PadTexture, pan: Float) -> PadPulse {
        let left = index % 2 == 0
        let g = gains(pan: pan)
        let gain = left ? g.left : g.right
        let spread: Float = texture == .gravel ? 0.5 : 0.2
        let variation = 1 - spread / 2 + spread * PadTexture.noise(index)
        let locality: PadLocality = directional ? (left ? .leftHandle : .rightHandle) : .bothHandles
        let sharp = clamp01(sharpness + (texture == .gravel ? 0.1 : 0))
        return pulse(.transient, locality, tickIntensity * variation * (directional ? gain : 1), sharp)
    }

    // MARK: Texture (1.4)

    /// A ridge or surface edge under the tip, on the side of the sweep.
    public func ridge(_ kind: RidgeKind, strength: Float, pan: Float) -> [PadPulse] {
        TexturePulses.ridge(kind, strength: strength, locality: locality(pan: pan)).map {
            var p = $0; p.intensity = scaled(p.intensity); p.endIntensity = p.endIntensity.map(scaled); return p
        }
    }

    /// One plank gap or grout line, on the side of the sweep.
    public func groove(intensity: Float, sharpness: Float, pan: Float) -> PadPulse {
        var p = TexturePulses.groove(intensity: intensity, sharpness: sharpness, locality: locality(pan: pan))
        p.intensity = scaled(p.intensity)
        return p
    }

    // MARK: One-shot events

    /// The pulses for one cane event. `pan` is where the tip was in the sweep when it happened.
    public func pulses(for event: CaneEvent, hardness: Float, pan: Float) -> [PadPulse] {
        let h = max(0, min(1, hardness))
        let side = locality(pan: pan)
        switch event {
        case .none:
            return []
        case .clack:
            let i = 0.85 + 0.15 * h
            let s = 0.85 + 0.15 * h
            var out = [
                pulse(.transient, side, i, s),
                pulse(.continuous, side, at: 0.02, for: 0.07, i * 0.7, 0.4 + 0.3 * h, to: i * 0.1, 0.2)
            ]
            if side == .bothHandles {
                // A dull thump under the crack, so a hit straight ahead feels solid.
                out.append(pulse(.continuous, .bothHandles, at: 0.03, for: 0.08, i * 0.5, 0.2, to: 0.05, 0.1))
            } else {
                // The far handle answers faintly, like the shaft carrying the shock into your hand.
                out.append(pulse(.transient, side.opposite, at: 0.012, i * 0.3, s * 0.6))
            }
            if h > 0.7 {
                out.append(pulse(.transient, side, at: 0.035, i * 0.6, s * 0.8))
            }
            return out
        case .thud:
            // A drop-off: a heavy landing on both handles, then a softer aftershock. Falling, so no side.
            return [
                pulse(.transient, .bothHandles, 0.95, 0.2),
                pulse(.continuous, .bothHandles, at: 0, for: 0.12, 1.0, 0.12, to: 0.15, 0.05),
                pulse(.continuous, .bothHandles, at: 0.2, for: 0.08, 0.55, 0.15, to: 0.08, 0.05)
            ]
        case .bump:
            // A step up: a light tap then a firmer one, rising, the opposite of the falling thud.
            return [
                pulse(.transient, side, 0.60, 0.3),
                pulse(.transient, side, at: 0.05, 0.90, 0.6),
                pulse(.continuous, side, at: 0.05, for: 0.05, 0.50, 0.5, to: 0, 0.4)
            ]
        case .sweepTap:
            // Two-point touch: the tap lands on the side where the sweep turned round.
            return [
                pulse(.transient, side, 0.90, 0.80),
                pulse(.continuous, side, at: 0.01, for: 0.03, 0.45, 0.3, to: 0, 0.2)
            ]
        }
    }

    /// Head-height: a double pulse that jumps from the left handle to the right, so it can't be mistaken for the cane.
    public func headAlert() -> [PadPulse] {
        [pulse(.transient, .leftHandle, 1, 1),
         pulse(.transient, .rightHandle, at: 0.10, 1, 1),
         pulse(.transient, .bothHandles, at: 0.20, 0.6, 0.8)]
    }

    /// No depth: a long, clear rumble that fades.
    public func warning() -> [PadPulse] {
        [pulse(.continuous, .bothHandles, at: 0, for: 0.5, 0.85, 0, to: 0.17, 0)]
    }

    /// Start, stop and mode confirmation.
    public func confirm() -> [PadPulse] {
        [pulse(.transient, .bothHandles, 0.9, 0.5)]
    }

    public func classicTap(_ cue: HapticCue) -> [PadPulse] {
        [pulse(.transient, .bothHandles, cue.intensity, cue.sharpness)]
    }

    public func classicDoubleBuzz() -> [PadPulse] {
        [pulse(.continuous, .bothHandles, at: 0, for: 0.1, 1, 0.15),
         pulse(.continuous, .bothHandles, at: 0.18, for: 0.1, 1, 0.15)]
    }

    public func classicHeadAlert() -> [PadPulse] {
        [0.0, 0.07, 0.14].map { pulse(.transient, .bothHandles, at: $0, 1, 1) }
    }

    private func clamp01(_ v: Float) -> Float { max(0, min(1, v)) }
}
