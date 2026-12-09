import Foundation

/// Follows roughly where the cane is in its sweep, from the phone's yaw rate, so the controller can
/// pan the vibration towards the side the tip is on. Pure and clock-agnostic.
///
/// The phone can't know which way is straight ahead, so the angle slowly relaxes back to the middle.
/// A sweep of about 35 degrees either side is the full left or right.
public struct SweepTracker: Sendable {
    /// Degrees from the middle that count as fully left or fully right.
    public var fullDegrees: Double = 35
    /// Seconds for the angle to relax to half when the phone is still. Zero or less turns relaxing off.
    public var relaxHalfLife: Double = 1.2
    /// Largest time step accepted, seconds. A long gap (paused scanning) just recentres.
    public var maximumStep: Double = 0.25

    /// Degrees right of the estimated middle. Negative is left.
    public private(set) var angle: Double = 0
    private var lastTime: Double?

    public init() {}

    /// -1 (fully left) ... 1 (fully right).
    public var position: Float {
        Float(max(-1, min(1, angle / fullDegrees)))
    }

    public mutating func reset() {
        angle = 0
        lastTime = nil
    }

    /// Feed one frame. `yawRate` is degrees per second, positive when turning right.
    @discardableResult
    public mutating func update(yawRate: Double, now: Double) -> Float {
        defer { lastTime = now }
        guard let last = lastTime, now > last else { return position }
        let dt = now - last
        guard dt <= maximumStep else {
            angle = 0
            return position
        }
        if yawRate.isFinite {
            angle += yawRate * dt
        }
        if relaxHalfLife > 0 {
            angle *= pow(0.5, dt / relaxHalfLife)
        }
        let limit = fullDegrees * 1.25
        angle = max(-limit, min(limit, angle))
        return position
    }
}
