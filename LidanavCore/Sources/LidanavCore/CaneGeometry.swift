import Foundation

/// Pure field-of-view maths for a virtual long-cane tip in front of the phone.
///
/// Camera space is X right, Y up, Z towards the user: the camera looks along -Z.
/// A positive pointing angle is degrees below the horizon, like a real cane.
public enum CaneGeometry {
    /// Camera-space position of the tip, in metres, for a cane of `length`
    /// pointed `extraPitchDegrees` further down than the camera axis.
    public static func tipInCameraSpace(length: Float, extraPitchDegrees: Double) -> (x: Double, y: Double, z: Double) {
        let L = Double(max(0.1, length))
        let phi = extraPitchDegrees * .pi / 180
        // Pitch down: rotate the look vector (0, 0, -L) towards -Y.
        return (0, -L * sin(phi), -L * cos(phi))
    }

    /// Angles of the tip from the camera axis, in degrees. `up` is positive above the axis, `right` is positive to the right.
    public static func tipAngles(length: Float, extraPitchDegrees: Double) -> (right: Double, up: Double) {
        let t = tipInCameraSpace(length: length, extraPitchDegrees: extraPitchDegrees)
        let forward = max(1e-6, -t.z)
        let right = atan(t.x / forward) * 180 / .pi
        let up = atan(t.y / forward) * 180 / .pi
        return (right, up)
    }

    /// Signed offset from the centre of a view axis: 0.5 * tan(angle) / tan(FOV/2).
    /// Positive `angleDegrees` moves in the positive direction of that axis.
    public static func signedExtent(angleDegrees: Double, fullFOVDegrees: Double) -> Double {
        guard fullFOVDegrees > 0.2 else { return 0 }
        let a = angleDegrees * .pi / 180
        let half = fullFOVDegrees / 2 * .pi / 180
        return 0.5 * tan(a) / tan(half)
    }

    /// Where the tip lands in portrait view coordinates (origin top-left), and whether it is inside the field of view.
    public static func projectTip(geometry: ScanGeometry, cameraTiltDegrees: Double,
                                  length: Float, pointingAngleDegrees: Double,
                                  inset: Double = 0.03) -> TipProjection {
        let extra = pointingAngleDegrees - cameraTiltDegrees
        let angles = tipAngles(length: length, extraPitchDegrees: extra)
        let rawX = 0.5 + signedExtent(angleDegrees: angles.right, fullFOVDegrees: geometry.horizontalFOVDegrees)
        let rawY = 0.5 - signedExtent(angleDegrees: angles.up, fullFOVDegrees: geometry.verticalFOVDegrees)
        let inFOV = rawX > 0 && rawX < 1 && rawY > 0 && rawY < 1
            && abs(angles.right) < geometry.horizontalFOVDegrees / 2
            && abs(angles.up) < geometry.verticalFOVDegrees / 2
        let x = min(1 - inset, max(inset, rawX))
        let y = min(1 - inset, max(inset, rawY))
        let rayBelow = cameraTiltDegrees - geometry.degreesAboveAxis(viewY: y)
        return TipProjection(viewX: x, viewY: y, inFieldOfView: inFOV,
                             rayDegreesBelowHorizon: rayBelow,
                             extraPitchDegrees: extra)
    }

    /// Distance along a ray at `rayDegreesBelowHorizon` to a surface that sits at the same
    /// height as the cane tip (the expected ground, if the tip is resting on it).
    public static func expectedGroundDistance(length: Float, pointingAngleDegrees: Double,
                                              rayDegreesBelowHorizon: Double) -> Float {
        let L = Double(max(0.1, length))
        let alpha = pointingAngleDegrees * .pi / 180
        let beta = rayDegreesBelowHorizon * .pi / 180
        guard sin(beta) > 0.04 else { return length }
        let expected = L * sin(alpha) / sin(beta)
        guard expected.isFinite, expected > 0 else { return length }
        return Float(min(6, max(0.15, expected)))
    }
}

/// The projected virtual tip in the portrait view.
public struct TipProjection: Equatable, Sendable {
    public var viewX: Double
    public var viewY: Double
    public var inFieldOfView: Bool
    /// Angle of the sampled ray below the horizon, degrees.
    public var rayDegreesBelowHorizon: Double
    /// How much further down than the camera the cane points, degrees.
    public var extraPitchDegrees: Double

    public init(viewX: Double, viewY: Double, inFieldOfView: Bool,
                rayDegreesBelowHorizon: Double, extraPitchDegrees: Double) {
        self.viewX = viewX
        self.viewY = viewY
        self.inFieldOfView = inFieldOfView
        self.rayDegreesBelowHorizon = rayDegreesBelowHorizon
        self.extraPitchDegrees = extraPitchDegrees
    }
}
