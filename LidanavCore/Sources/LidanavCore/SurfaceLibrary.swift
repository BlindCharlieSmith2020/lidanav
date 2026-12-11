import Foundation

// Lidanav - LiDAR cane haptics. GPL-2.0-or-later.
//
// How each surface feels, and the texture preview scripts. The same numbers drive the live
// cane and the preview, so what you learn in the preview is what you feel while scanning.

public struct SurfaceFeelProfile: Equatable, Sendable {
    /// Continuous rumble, before texture and vibration strength.
    public var intensity: Float
    public var sharpness: Float
    /// Little ticks: seconds between them, nil for none.
    public var tickInterval: Double?
    public var tickIntensity: Float
    /// 0 even ... 1 very uneven tick spacing.
    public var irregularity: Float
    /// How the DualSense moves the rumble.
    public var pad: PadTexture

    public static func profile(for kind: SurfaceKind) -> SurfaceFeelProfile {
        switch kind {
        case .unknown:
            return SurfaceFeelProfile(intensity: 0.14, sharpness: 0.15, tickInterval: nil, tickIntensity: 0, irregularity: 0, pad: .smooth)
        case .smooth:
            // Glassy and light: the tip glides.
            return SurfaceFeelProfile(intensity: 0.10, sharpness: 0.32, tickInterval: nil, tickIntensity: 0, irregularity: 0, pad: .smooth)
        case .carpet:
            // Soft and fuzzy: a dull, slightly fuller rumble with no ticks.
            return SurfaceFeelProfile(intensity: 0.22, sharpness: 0.04, tickInterval: nil, tickIntensity: 0, irregularity: 0, pad: .carpet)
        case .gritty:
            // Fine, dense grit.
            return SurfaceFeelProfile(intensity: 0.20, sharpness: 0.62, tickInterval: 0.045, tickIntensity: 0.28, irregularity: 0.7, pad: .gravel)
        case .rough:
            // Soft and uneven, with sparse irregular bumps.
            return SurfaceFeelProfile(intensity: 0.24, sharpness: 0.14, tickInterval: 0.12, tickIntensity: 0.32, irregularity: 0.9, pad: .grass)
        case .planks:
            // Smooth wood; the gaps come from the groove clicks.
            return SurfaceFeelProfile(intensity: 0.13, sharpness: 0.26, tickInterval: nil, tickIntensity: 0, irregularity: 0, pad: .smooth)
        case .grid:
            // Hard and smooth between grout lines.
            return SurfaceFeelProfile(intensity: 0.11, sharpness: 0.40, tickInterval: nil, tickIntensity: 0, irregularity: 0, pad: .smooth)
        case .cobbles:
            // Rounded stone blocks: a fuller hard rumble with irregular, separated impacts.
            return SurfaceFeelProfile(intensity: 0.28, sharpness: 0.48, tickInterval: 0.085, tickIntensity: 0.48, irregularity: 0.72, pad: .gravel)
        case .ridgedMatting:
            // Softer rubber mat: dull bed, with the ridge rhythm supplied by GrainFeel.
            return SurfaceFeelProfile(intensity: 0.25, sharpness: 0.16, tickInterval: 0.10, tickIntensity: 0.24, irregularity: 0.28, pad: .carpet)
        case .rubber:
            // Resilient safety flooring: quieter and rounder than hard paving, with a regular
            // low-amplitude pulse that can be learned as a distinct “give” under the tip.
            return SurfaceFeelProfile(intensity: 0.21, sharpness: 0.10, tickInterval: 0.16, tickIntensity: 0.18, irregularity: 0.12, pad: .carpet)
        case .sand:
            // Fine granular drag: dense, soft grit without the separated stone impacts of gravel.
            return SurfaceFeelProfile(intensity: 0.27, sharpness: 0.34, tickInterval: 0.032, tickIntensity: 0.20, irregularity: 0.45, pad: .gravel)
        case .snow:
            // Muffled, yielding contact with very little edge or grain.
            return SurfaceFeelProfile(intensity: 0.16, sharpness: 0.03, tickInterval: 0.22, tickIntensity: 0.10, irregularity: 0.35, pad: .carpet)
        case .bark:
            // Wood chips are soft-bodied but have intermittent, asymmetric knocks.
            return SurfaceFeelProfile(intensity: 0.30, sharpness: 0.22, tickInterval: 0.14, tickIntensity: 0.40, irregularity: 0.88, pad: .grass)
        case .metalGrating:
            // Firm, high-contrast bars: crisp crossings and a light body between them.
            return SurfaceFeelProfile(intensity: 0.18, sharpness: 0.76, tickInterval: 0.075, tickIntensity: 0.42, irregularity: 0.08, pad: .smooth)
        case .netting:
            // Flexible crossed strands: a compliant buzz with less impact than metal grating.
            return SurfaceFeelProfile(intensity: 0.20, sharpness: 0.22, tickInterval: 0.12, tickIntensity: 0.23, irregularity: 0.22, pad: .carpet)
        case .tactilePaving:
            // Deliberate, evenly spaced raised cues: crisp but not as hard as a metal bar.
            return SurfaceFeelProfile(intensity: 0.23, sharpness: 0.66, tickInterval: 0.10, tickIntensity: 0.38, irregularity: 0.05, pad: .smooth)
        }
    }

    /// Tick spacing with irregularity, repeatable for a given index.
    public func tickGap(index: Int) -> Double? {
        guard let base = tickInterval else { return nil }
        let n = Double(PadTexture.noise(index &* 7 &+ 3))
        return base * (1 - Double(irregularity) * 0.45 + Double(irregularity) * 0.9 * n)
    }
}

/// Ridge and groove sensations, shared by the iPhone and the DualSense.
public enum TexturePulses {
    /// A ridge: a crisp tick and a short low knock. Rising is tick then knock, falling is knock then tick,
    /// a surface edge is a single lighter tick. Distinct from the step-up "da-dum" and the two-point tap.
    public static func ridge(_ kind: RidgeKind, strength: Float, locality: PadLocality = .bothHandles) -> [PadPulse] {
        let s = max(0.25, min(1, strength))
        switch kind {
        case .up:
            return [PadPulse(kind: .transient, locality: locality, time: 0, intensity: 0.8 * s, sharpness: 0.95),
                    PadPulse(kind: .continuous, locality: locality, time: 0.018, duration: 0.03, intensity: 0.45 * s, sharpness: 0.2,
                             endIntensity: 0.05, endSharpness: 0.1)]
        case .down:
            return [PadPulse(kind: .continuous, locality: locality, time: 0, duration: 0.03, intensity: 0.45 * s, sharpness: 0.2,
                             endIntensity: 0.05, endSharpness: 0.1),
                    PadPulse(kind: .transient, locality: locality, time: 0.035, intensity: 0.7 * s, sharpness: 0.9)]
        case .edge:
            return [PadPulse(kind: .transient, locality: locality, time: 0, intensity: 0.55 * s, sharpness: 0.75)]
        }
    }

    /// One plank gap, grout line or bar.
    public static func groove(intensity: Float, sharpness: Float, locality: PadLocality = .bothHandles) -> PadPulse {
        PadPulse(kind: .transient, locality: locality, time: 0, intensity: max(0, min(1, intensity)), sharpness: max(0, min(1, sharpness)))
    }
}

/// The texture preview: each one plays about 2.4 seconds of a sweep, so you can learn the feel.
public enum TexturePreview: String, CaseIterable, Identifiable, Sendable {
    case smooth, carpet, gritty, rough, cobbles, ridgedMatting, rubber, sand, snow, bark, metalGrating, netting, tactilePaving, tiles, planksAcross, planksAlong, ridgeUp, ridgeDown, surfaceEdge

    public var id: String { rawValue }

    public var spokenName: String {
        switch self {
        case .smooth: return "Smooth hard floor"
        case .carpet: return "Carpet or rug"
        case .gritty: return "Gritty, concrete or asphalt"
        case .rough: return "Rough, grass or gravel"
        case .cobbles: return "Cobblestones"
        case .ridgedMatting: return "Ridged matting"
        case .rubber: return "Rubber flooring"
        case .sand: return "Sand or fine dirt"
        case .snow: return "Snow or frost"
        case .bark: return "Bark or wood chips"
        case .metalGrating: return "Metal grating"
        case .netting: return "Netting or mesh"
        case .tactilePaving: return "Tactile paving"
        case .tiles: return "Tiles or pavers, grout lines"
        case .planksAcross: return "Planks, sweeping across them"
        case .planksAlong: return "Planks, sweeping along them"
        case .ridgeUp: return "Ridge up, onto a threshold or mat"
        case .ridgeDown: return "Ridge down, off a threshold or mat"
        case .surfaceEdge: return "Edge between two surfaces"
        }
    }

    public var detail: String {
        switch self {
        case .smooth: return "A light, glassy glide with no ticks."
        case .carpet: return "A soft, dull, fuzzy rumble."
        case .gritty: return "A crisp rumble with fine, dense, uneven grit."
        case .rough: return "A soft, uneven rumble with sparse bumps."
        case .cobbles: return "A firm, uneven stone rumble with separated rounded impacts."
        case .ridgedMatting: return "A soft rubbery bed with close ridge clicks across it and a low buzz along it."
        case .rubber: return "A quiet, resilient floor with a regular soft pulse and little sharpness."
        case .sand: return "A dense, soft granular drag with fine irregular grit."
        case .snow: return "A muffled, yielding feel with almost no sharp clicks."
        case .bark: return "A soft woody bed with sparse, irregular knocks from chips."
        case .metalGrating: return "A firm crisp bar-crossing rhythm with even metal-like clicks."
        case .netting: return "A compliant crossed-strand buzz with softer, wider-spaced clicks."
        case .tactilePaving: return "Even, deliberate crisp pulses from raised tactile studs or bars."
        case .tiles: return "A smooth glide with a click at each grout line, both ways."
        case .planksAcross: return "Rhythmic clicks, one per plank gap. Faster when you sweep faster or the planks are narrower."
        case .planksAlong: return "A smooth, continuous buzz, with no clicks."
        case .ridgeUp: return "A crisp tick, then a short low knock."
        case .ridgeDown: return "A short low knock, then a tick."
        case .surfaceEdge: return "A single light tick, for example carpet to tiles."
        }
    }

    public static let duration: Double = 2.4

    /// The pulses for this preview. `scale` is texture strength times vibration strength.
    /// Sweeps from left to right and back, so the DualSense handles follow it.
    public func pulses(scale: Float, directional: Bool = true) -> [PadPulse] {
        // Previews should teach the same clearly perceptible strength used by the live cane.
        let k = max(0.3, min(1.5, scale * CaneFeelMapper.textureOutputGain))
        let step = 0.05
        var out: [PadPulse] = []
        func side(_ t: Double) -> PadLocality {
            guard directional else { return .bothHandles }
            let pan = -cos(t / TexturePreview.duration * 2 * .pi)
            return pan < -0.25 ? .leftHandle : (pan > 0.25 ? .rightHandle : .bothHandles)
        }
        func rumble(_ kind: SurfaceKind, buzz: Float = 0) {
            let p = SurfaceFeelProfile.profile(for: kind)
            var t = 0.0
            var idx = 0
            var nextTick = 0.05
            while t < TexturePreview.duration {
                let mod = PadTexture.modulation(p.pad, time: t)
                let i = min(1, p.intensity * CaneFeelMapper.surfaceBodyGain * (1 + 0.6 * buzz) * mod.intensity * k)
                let s = min(1, max(0, p.sharpness + mod.sharpness + 0.15 * buzz))
                out.append(PadPulse(kind: .continuous, locality: .bothHandles, time: t, duration: step + 0.005,
                                    intensity: i, sharpness: s))
                if let gap = p.tickGap(index: idx), t >= nextTick {
                    out.append(PadPulse(kind: .transient, locality: side(t), time: t, intensity: min(1, p.tickIntensity * k), sharpness: min(1, p.sharpness + 0.2)))
                    nextTick = t + gap
                    idx += 1
                }
                t += step
            }
        }
        func grooves(rateAtPeak: Double, sharpness: Float) {
            var clicker = GrooveClicker()
            var t = 0.0
            let dt = 0.01
            while t < TexturePreview.duration {
                // Sweep speed follows a sine: slow at the ends, fastest in the middle.
                let speed = abs(sin(t / TexturePreview.duration * 2 * .pi))
                if clicker.update(rate: rateAtPeak * speed, dt: dt) {
                    out.append(TexturePulses.groove(intensity: 0.55 * min(1, k), sharpness: sharpness, locality: side(t)))
                    out[out.count - 1].time = t
                }
                t += dt
            }
        }
        switch self {
        case .smooth: rumble(.smooth)
        case .carpet: rumble(.carpet)
        case .gritty: rumble(.gritty)
        case .rough: rumble(.rough)
        case .cobbles: rumble(.cobbles)
        case .ridgedMatting:
            rumble(.ridgedMatting)
            grooves(rateAtPeak: 12, sharpness: 0.82)
        case .rubber: rumble(.rubber)
        case .sand: rumble(.sand)
        case .snow: rumble(.snow)
        case .bark: rumble(.bark)
        case .metalGrating:
            rumble(.metalGrating)
            grooves(rateAtPeak: 13, sharpness: 0.95)
        case .netting:
            rumble(.netting)
            grooves(rateAtPeak: 7, sharpness: 0.58)
        case .tactilePaving:
            rumble(.tactilePaving)
            grooves(rateAtPeak: 10, sharpness: 0.86)
        case .tiles: rumble(.grid); grooves(rateAtPeak: 5, sharpness: 0.7)
        case .planksAcross: rumble(.planks); grooves(rateAtPeak: 9, sharpness: 0.9)
        case .planksAlong: rumble(.planks, buzz: 0.8)
        case .ridgeUp, .ridgeDown, .surfaceEdge:
            let before: SurfaceKind = self == .ridgeDown ? .carpet : .smooth
            let after: SurfaceKind = self == .ridgeUp ? .carpet : (self == .surfaceEdge ? .carpet : .smooth)
            rumble(before)
            out = out.filter { $0.time < 1.0 }
            var later: [PadPulse] = []
            let saved = out
            out = []
            rumble(after)
            later = out.filter { $0.time >= 1.1 }
            out = saved + later
            let kind: RidgeKind = self == .ridgeUp ? .up : (self == .ridgeDown ? .down : .edge)
            out += TexturePulses.ridge(kind, strength: min(1, 0.8 * k)).map { var p = $0; p.time += 1.02; return p }
        }
        return out.sorted { $0.time < $1.time }
    }
}

/// Speaks the surface name when it changes and has stayed the same for a moment. Off by default in Settings.
public struct SurfaceNameSpeech: Sendable {
    public var stableSeconds: Double = 1.2
    public var minimumInterval: Double = 4
    private var candidate: SurfaceKind = .unknown
    private var since: Double = 0
    private var lastSpoken: SurfaceKind = .unknown
    private var lastTime: Double = -1_000
    public init() {}
    public mutating func reset() { self = SurfaceNameSpeech() }
    public mutating func phraseIfDue(kind: SurfaceKind, now: Double) -> String? {
        if kind != candidate { candidate = kind; since = now; return nil }
        guard kind != .unknown, kind != lastSpoken, now - since >= stableSeconds, now - lastTime >= minimumInterval else { return nil }
        lastSpoken = kind
        lastTime = now
        return kind.spokenName
    }
}
