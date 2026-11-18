import Foundation

/// One point along the ground profile ahead.
public struct GroundSample: Equatable, Sendable {
    /// Measured depth along the ray, metres (nil if no reliable depth).
    public var distance: Float?
    /// Angle of this ray below the horizon, degrees (positive = pointing down).
    public var degreesBelowHorizon: Double

    public init(distance: Float?, degreesBelowHorizon: Double) {
        self.distance = distance
        self.degreesBelowHorizon = degreesBelowHorizon
    }

    /// Vertical drop from the phone to the surface hit by this ray.
    public var heightBelowPhone: Double? {
        guard let d = distance, d.isFinite, degreesBelowHorizon > 0 else { return nil }
        return Double(d) * sin(degreesBelowHorizon * .pi / 180)
    }

    /// Distance along the ground from the phone to the surface hit by this ray.
    public var groundDistance: Double? {
        guard let d = distance, d.isFinite else { return nil }
        return Double(d) * cos(degreesBelowHorizon * .pi / 180)
    }
}

public enum DropOffResult: Equatable, Sendable {
    /// The phone isn't tilted down enough (or is tilted too far) to see the ground ahead.
    case notPointedDown
    /// Not enough reliable depth to judge.
    case insufficientData
    /// Ground looks continuous.
    case clear
    /// The surface falls away by `drop` metres, starting `distance` metres ahead along the ground.
    case dropOff(distance: Double, drop: Double)

    public var isDropOff: Bool {
        if case .dropOff = self { return true }
        return false
    }
}

/// Finds kerbs and steps down by converting each depth ray into a height below the
/// phone (using the phone's tilt from ARKit) and looking for a sudden fall in the ground.
public struct DropOffDetector: Equatable, Sendable {
    /// A fall in the ground bigger than this (metres) counts. A typical NZ kerb is ~0.10–0.15 m.
    public var minimumDrop: Double = 0.09
    /// The camera axis must be at least this far below the horizon.
    public var minimumTiltDegrees: Double = 20
    /// ...and no more than this (pointing straight at your feet sees nothing ahead).
    public var maximumTiltDegrees: Double = 80
    /// How many of the nearest valid samples define "the ground I'm standing on".
    public var baselineSamples: Int = 3
    /// The drop has to persist for this many consecutive samples (rejects single-pixel noise).
    public var confirmSamples: Int = 2
    /// Only report drop-offs within this ground distance (metres).
    public var maximumDistance: Double = 5

    public init() {}

    /// `samples` may be in any order; `cameraTiltDegrees` is the camera axis angle below the horizon.
    public func evaluate(_ samples: [GroundSample], cameraTiltDegrees: Double) -> DropOffResult {
        guard cameraTiltDegrees >= minimumTiltDegrees, cameraTiltDegrees <= maximumTiltDegrees else {
            return .notPointedDown
        }
        // Pair each usable sample with its ground distance and height, nearest first.
        let points: [(ground: Double, height: Double)] = samples.compactMap { s in
            guard let g = s.groundDistance, let h = s.heightBelowPhone, g > 0 else { return nil }
            return (g, h)
        }.sorted { $0.ground < $1.ground }

        guard points.count >= baselineSamples + confirmSamples else { return .insufficientData }

        let base = median(points.prefix(baselineSamples).map(\.height))
        var run = 0
        var runStart: Double = 0
        var runDrop: Double = 0
        for p in points.dropFirst(baselineSamples) {
            if p.ground > maximumDistance { break }
            let drop = p.height - base
            if drop >= minimumDrop {
                if run == 0 { runStart = p.ground; runDrop = drop } else { runDrop = min(runDrop, drop) }
                run += 1
                if run >= confirmSamples {
                    return .dropOff(distance: runStart, drop: runDrop)
                }
            } else {
                run = 0
            }
        }
        return .clear
    }

    func median(_ values: [Double]) -> Double {
        let s = values.sorted()
        if s.isEmpty { return 0 }
        if s.count % 2 == 1 { return s[s.count / 2] }
        return (s[s.count / 2 - 1] + s[s.count / 2]) / 2
    }
}

/// Requires a drop-off to be seen in `required` of the last `window` frames before
/// announcing it, and stays on briefly after it disappears, so the double buzz is steady.
public struct DropOffDebouncer: Sendable {
    public var window: Int = 4
    public var required: Int = 2
    private var history: [Bool] = []

    public init(window: Int = 4, required: Int = 2) {
        self.window = max(1, window)
        self.required = max(1, min(required, self.window))
    }

    public mutating func update(_ seen: Bool) -> Bool {
        history.append(seen)
        if history.count > window { history.removeFirst(history.count - window) }
        return history.filter { $0 }.count >= required
    }

    public mutating func reset() { history.removeAll() }
}
