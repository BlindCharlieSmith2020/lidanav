import Foundation

/// What the haptic engine should be doing right now for the main obstacle reading.
public struct HapticCue: Equatable, Sendable {
    /// Seconds between taps. `nil` means no taps (nothing in range).
    public var interval: Double?
    /// 0...1 tap strength.
    public var intensity: Float
    /// 0...1 tap sharpness (crisper when closer).
    public var sharpness: Float
    /// Very close: switch to a continuous buzz instead of taps.
    public var continuous: Bool
    /// 0...1 closeness, used for tone pitch and accessibility values.
    public var closeness: Float

    public init(interval: Double?, intensity: Float, sharpness: Float, continuous: Bool, closeness: Float) {
        self.interval = interval
        self.intensity = intensity
        self.sharpness = sharpness
        self.continuous = continuous
        self.closeness = closeness
    }

    public static let silent = HapticCue(interval: nil, intensity: 0, sharpness: 0, continuous: false, closeness: 0)
}

/// Maps a distance to a cane-tip rhythm. Closer obstacles tap faster and harder.
public struct HapticMapper: Equatable, Sendable {
    /// User range setting in metres (0.5...5). Beyond this, the phone is quiet.
    public var range: Float
    /// Below this distance the taps merge into a continuous buzz.
    public var continuousBelow: Float = 0.35
    /// Slowest tap rhythm (at the edge of range), seconds.
    public var slowestInterval: Double = 0.85
    /// Fastest tap rhythm (just before continuous), seconds.
    public var fastestInterval: Double = 0.07
    /// Overall strength multiplier from settings, 0.2...1.
    public var strength: Float = 1.0
    /// Curve shape; >1 keeps taps slow until things get fairly close.
    public var curve: Double = 1.6

    public static let minimumRange: Float = 0.5
    public static let maximumRange: Float = 5.0

    public init(range: Float, strength: Float = 1.0) {
        self.range = HapticMapper.clampRange(range)
        self.strength = min(1, max(0.2, strength))
    }

    public static func clampRange(_ r: Float) -> Float {
        guard r.isFinite else { return 2.0 }
        return min(maximumRange, max(minimumRange, r))
    }

    /// 0 at the edge of range, 1 at (or inside) the continuous zone.
    public func closeness(for distance: Float) -> Float {
        let near = min(continuousBelow, range * 0.5)
        guard distance.isFinite else { return 0 }
        if distance >= range { return 0 }
        if distance <= near { return 1 }
        return 1 - (distance - near) / (range - near)
    }

    public func cue(for distance: Float?) -> HapticCue {
        guard let distance, distance.isFinite, distance < range else { return .silent }
        let c = closeness(for: distance)
        let shaped = pow(Double(c), curve)
        let interval = slowestInterval + (fastestInterval - slowestInterval) * shaped
        let intensity = (0.35 + 0.65 * c) * strength
        let sharpness = 0.35 + 0.55 * c
        let near = min(continuousBelow, range * 0.5)
        return HapticCue(interval: interval, intensity: min(1, intensity), sharpness: min(1, sharpness),
                         continuous: distance <= near, closeness: c)
    }
}

/// Exponential smoothing with a fast attack, so approaching obstacles are felt
/// immediately but readings do not flicker when they move away.
public struct DistanceSmoother: Sendable {
    /// Weight of a new reading when it is *closer* than the current value.
    public var attack: Float = 0.75
    /// Weight of a new reading when it is *farther*.
    public var release: Float = 0.3
    /// After this many consecutive missing readings the value is cleared.
    public var dropAfterMisses: Int = 4

    public private(set) var value: Float?
    private var misses = 0

    public init() {}

    public mutating func update(_ reading: Float?) -> Float? {
        guard let reading, reading.isFinite else {
            misses += 1
            if misses >= dropAfterMisses { value = nil }
            return value
        }
        misses = 0
        guard let current = value else {
            value = reading
            return value
        }
        let w = reading < current ? attack : release
        value = current + (reading - current) * w
        return value
    }

    public mutating func reset() {
        value = nil
        misses = 0
    }
}

/// Decides when the next cane "tap" is due. Pure and clock-agnostic.
public struct TapScheduler: Sendable {
    public private(set) var lastTap: Double?

    public init() {}

    /// Returns true when a tap should fire at time `now` for the given interval.
    /// If the interval shrinks (obstacle got closer) the next tap comes sooner straight away.
    public mutating func shouldTap(now: Double, interval: Double?) -> Bool {
        guard let interval, interval > 0 else {
            lastTap = nil
            return false
        }
        guard let last = lastTap else {
            lastTap = now
            return true
        }
        if now - last >= interval {
            lastTap = now
            return true
        }
        return false
    }

    public mutating func reset() { lastTap = nil }
}
