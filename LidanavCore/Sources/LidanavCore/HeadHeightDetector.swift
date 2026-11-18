import Foundation

/// Warns about things at head height (branches, signs, open truck doors) that a cane
/// would miss, when the phone is held upright and pointing roughly straight ahead.
public struct HeadHeightDetector: Equatable, Sendable {
    /// The camera axis has to be within this many degrees of horizontal.
    public var uprightToleranceDegrees: Double = 25
    /// Alert when a head-height obstacle is closer than this (metres), capped by the user's range.
    public var alertDistance: Float = 1.6
    /// The head-height obstacle must be this much closer than what's straight ahead,
    /// so a plain wall (which fills both regions) does not trigger it.
    public var marginOverMain: Float = 0.3

    public init() {}

    public func isUpright(cameraTiltDegrees: Double) -> Bool {
        abs(cameraTiltDegrees) <= uprightToleranceDegrees
    }

    public func shouldAlert(headDistance: Float?, mainDistance: Float?, range: Float,
                            cameraTiltDegrees: Double) -> Bool {
        guard isUpright(cameraTiltDegrees: cameraTiltDegrees), let head = headDistance, head.isFinite else {
            return false
        }
        guard head <= min(alertDistance, range) else { return false }
        if let main = mainDistance, main.isFinite, head > main - marginOverMain { return false }
        return true
    }
}
