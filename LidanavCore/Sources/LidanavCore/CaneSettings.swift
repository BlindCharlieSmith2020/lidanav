import Foundation

/// How vibrations should feel: the 1.1 virtual cane, or the original 1.0 distance taps.
public enum HapticStyle: String, CaseIterable, Codable, Identifiable, Sendable {
    /// A virtual long-cane tip that slides, taps, clacks and falls.
    case cane
    /// Lidanav 1.0: a tap rhythm that gets faster as things get closer.
    case classic

    public var id: String { rawValue }

    public var spokenName: String {
        switch self {
        case .cane: return "Cane"
        case .classic: return "Classic"
        }
    }

    public var hint: String {
        switch self {
        case .cane:
            return "Feels like the tip of a long cane on the ground, with a clack when it hits something."
        case .classic:
            return "The original Lidanav 1.0 feel: taps that get faster and stronger as things get closer."
        }
    }
}

/// Long-cane sweeping technique.
public enum SweepTechnique: String, CaseIterable, Codable, Identifiable, Sendable {
    /// The tip stays on the ground through the sweep, like constant-contact technique.
    case constantContact
    /// Quiet during the sweep, with a crisp tap at each end, like two-point touch.
    case twoPointTouch

    public var id: String { rawValue }

    public var spokenName: String {
        switch self {
        case .constantContact: return "Constant contact"
        case .twoPointTouch: return "Two-point touch"
        }
    }

    public var hint: String {
        switch self {
        case .constantContact:
            return "A low rolling rumble while the tip slides on the ground. Rough ground adds little ticks."
        case .twoPointTouch:
            return "A crisp tap each time you reverse the sweep, detected from the phone's motion."
        }
    }
}

/// User-adjustable virtual cane: length, pointing angle, sensitivity and texture.
public struct CaneCalibration: Equatable, Sendable {
    /// Shaft length in metres, typically 0.9 to 1.7.
    public var length: Float
    /// Degrees below the horizon the virtual cane points, used when `matchPhoneTilt` is off.
    public var pointingAngleDegrees: Double
    /// When true, the cane points the same way as the phone. When false, it uses `pointingAngleDegrees`.
    public var matchPhoneTilt: Bool
    /// How readily contacts, drop-offs and sweep taps trigger, 0.2...1.
    public var sensitivity: Float
    /// Strength of the sliding rumble and texture ticks, 0...1.
    public var textureStrength: Float

    public static let defaultLength: Float = 1.2
    public static let lengthRange: ClosedRange<Float> = 0.9...1.7
    public static let defaultAngle: Double = 40
    public static let angleRange: ClosedRange<Double> = 15...70
    public static let sensitivityRange: ClosedRange<Float> = 0.2...1.0
    public static let minimumTiltForMatch: Double = 15

    public init(length: Float = CaneCalibration.defaultLength,
                pointingAngleDegrees: Double = CaneCalibration.defaultAngle,
                matchPhoneTilt: Bool = true,
                sensitivity: Float = 0.6,
                textureStrength: Float = 0.8) {
        self.length = CaneCalibration.clampLength(length)
        self.pointingAngleDegrees = CaneCalibration.clampAngle(pointingAngleDegrees)
        self.matchPhoneTilt = matchPhoneTilt
        self.sensitivity = min(Self.sensitivityRange.upperBound, max(Self.sensitivityRange.lowerBound, sensitivity))
        self.textureStrength = min(1, max(0, textureStrength))
    }

    public static func clampLength(_ value: Float) -> Float {
        guard value.isFinite else { return defaultLength }
        return min(lengthRange.upperBound, max(lengthRange.lowerBound, value))
    }

    public static func clampAngle(_ value: Double) -> Double {
        guard value.isFinite else { return defaultAngle }
        return min(angleRange.upperBound, max(angleRange.lowerBound, value))
    }

    /// The pointing angle actually used this frame, in degrees below the horizon.
    public func usedAngle(cameraTiltDegrees: Double) -> Double {
        if matchPhoneTilt, cameraTiltDegrees.isFinite,
           cameraTiltDegrees >= Self.minimumTiltForMatch {
            return Self.clampAngle(cameraTiltDegrees)
        }
        return pointingAngleDegrees
    }
}
