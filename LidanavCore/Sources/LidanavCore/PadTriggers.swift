import Foundation

/// An adaptive trigger setting, described without GameController types.
/// The app turns each one into the matching GCDualSenseAdaptiveTrigger call.
public enum TriggerPlan: Equatable, Sendable {
    case off
    /// Resistance from `start` (0...1 of the pull) to the end of the pull.
    case feedback(start: Float, strength: Float)
    /// Resistance between `start` and `end`, then it lets go, like a click.
    case weapon(start: Float, end: Float, strength: Float)
    /// The trigger buzzes from `start` onwards.
    case vibration(start: Float, amplitude: Float, frequency: Float)
}

public struct PadTriggers: Equatable, Sendable {
    public var left: TriggerPlan
    public var right: TriggerPlan
    public init(left: TriggerPlan = .off, right: TriggerPlan = .off) {
        self.left = left
        self.right = right
    }
    public static let off = PadTriggers()
}

/// Decides what the adaptive triggers do, with restraint.
///
/// - R2 is a distance gauge: the closer the nearest obstacle, the stiffer the trigger. Nothing ahead, no resistance.
/// - A drop-off buzzes R2 for half a second. A step up gives R2 a short click.
/// - L2 is left alone.
public struct TriggerPlanner: Sendable {
    public var enabled = true
    public var dropOffSeconds: Double = 0.5
    public var stepSeconds: Double = 0.35

    private var lastSequence: UInt64 = 0
    private var activeEffect: TriggerPlan?
    private var activeUntil: Double = 0

    public init(enabled: Bool = true) {
        self.enabled = enabled
    }

    public mutating func reset() {
        lastSequence = 0
        activeEffect = nil
        activeUntil = 0
    }

    /// `closeness` is 0 (nothing in range) ... 1 (touching), see `PadProximity`.
    public mutating func update(now: Double, closeness: Float, event: CaneEvent, eventSequence: UInt64) -> PadTriggers {
        guard enabled else { return .off }
        if event != .none, eventSequence != lastSequence {
            lastSequence = eventSequence
            switch event {
            case .thud:
                activeEffect = .vibration(start: 0, amplitude: 0.7, frequency: 0.45)
                activeUntil = now + dropOffSeconds
            case .bump:
                activeEffect = .weapon(start: 0.15, end: 0.55, strength: 0.7)
                activeUntil = now + stepSeconds
            default:
                break
            }
        }
        if let activeEffect, now < activeUntil {
            return PadTriggers(left: .off, right: activeEffect)
        }
        activeEffect = nil
        return PadTriggers(left: .off, right: TriggerPlanner.distanceResistance(closeness: closeness))
    }

    /// Stiffer as things get closer. Rounded to steps of 0.1, so the trigger isn't re-sent for tiny changes.
    public static func distanceResistance(closeness: Float) -> TriggerPlan {
        guard closeness.isFinite, closeness > 0.05 else { return .off }
        let c = min(1, closeness)
        let strength = ((0.15 + 0.85 * c) * 10).rounded() / 10
        return .feedback(start: 0.12, strength: min(1, strength))
    }
}

/// Stops the same trigger setting being sent again and again, and keeps changes to a sensible rate,
/// because every change is a Bluetooth message that shares the link with the vibration.
public struct TriggerThrottle: Sendable {
    public var minimumInterval: Double = 0.08
    private var sent: PadTriggers?
    private var lastSend: Double = -1_000

    public init() {}

    public mutating func reset() {
        sent = nil
        lastSend = -1_000
    }

    /// Returns the triggers to send now, or nil if nothing needs sending.
    public mutating func filter(_ wanted: PadTriggers, now: Double) -> PadTriggers? {
        if let sent, sent == wanted { return nil }
        // Turning the triggers off, or a new effect after quiet, goes out straight away.
        let urgent = wanted == .off || sent == nil || isEventStart(sent!, wanted)
        if !urgent, now - lastSend < minimumInterval { return nil }
        sent = wanted
        lastSend = now
        return wanted
    }

    private func isEventStart(_ old: PadTriggers, _ new: PadTriggers) -> Bool {
        switch (old.right, new.right) {
        case (.vibration, _), (_, .vibration), (.weapon, _), (_, .weapon): return true
        default: return false
        }
    }
}

/// How close the nearest obstacle is, for the trigger and the light bar.
public enum PadProximity {
    /// 0 (nothing ahead in range) ... 1 (against it). In Cane style this only counts things nearer than the floor
    /// would be, so the ground itself never reads as an obstacle.
    public static func caneCloseness(hitDistance: Float?, expectedDistance: Float, range: Float, contact: CaneContact) -> Float {
        switch contact {
        case .obstacle: return 1
        case .falling: return 0
        case .none, .sliding:
            guard let hit = hitDistance, hit.isFinite, expectedDistance.isFinite, hit < expectedDistance * 0.85 else { return 0 }
            return HapticMapper(range: range).closeness(for: hit)
        }
    }
}

/// The light bar's colour for what the cane is feeling. Harmless, and handy for anyone watching.
public struct PadLightColor: Equatable, Sendable {
    public var red: Float
    public var green: Float
    public var blue: Float

    public init(red: Float, green: Float, blue: Float) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    /// Green when clear, through amber, to red when against something. Purple for a drop-off, grey for no depth.
    public static func forDistance(closeness: Float, dropOff: Bool, noDepth: Bool) -> PadLightColor {
        if dropOff { return PadLightColor(red: 0.6, green: 0, blue: 1) }
        if noDepth { return PadLightColor(red: 0.3, green: 0.3, blue: 0.3) }
        let c = max(0, min(1, closeness.isFinite ? closeness : 0))
        // Quantised, so the light isn't re-sent for tiny changes.
        let q = (c * 8).rounded() / 8
        if q < 0.5 {
            let t = q / 0.5
            return PadLightColor(red: t, green: 0.8 - 0.1 * t, blue: 0.2 * (1 - t))
        }
        let t = (q - 0.5) / 0.5
        return PadLightColor(red: 1, green: 0.7 * (1 - t), blue: 0)
    }
}
