import Foundation

/// Field-of-view maths for working out which part of the depth frame to look at.
/// All regions here are in *portrait view* coordinates (0...1, origin top-left, as the
/// user holds the phone upright). The app converts them to sensor coordinates with
/// ARKit's display transform.
public struct ScanGeometry: Equatable, Sendable {
    /// Full horizontal field of view in portrait, in degrees.
    public var horizontalFOVDegrees: Double
    /// Full vertical field of view in portrait, in degrees.
    public var verticalFOVDegrees: Double

    public init(horizontalFOVDegrees: Double, verticalFOVDegrees: Double) {
        self.horizontalFOVDegrees = horizontalFOVDegrees
        self.verticalFOVDegrees = verticalFOVDegrees
    }

    /// Typical iPhone Pro wide camera in portrait with a 4:3 frame. Used until the
    /// real intrinsics arrive and in tests.
    public static let typicalPortrait = ScanGeometry(horizontalFOVDegrees: 52, verticalFOVDegrees: 66)

    /// Builds the geometry from pinhole intrinsics of the *sensor* image (landscape).
    /// In portrait the sensor's x axis runs vertically, so it becomes the vertical FOV.
    public static func fromSensorIntrinsics(fx: Double, fy: Double,
                                            imageWidth: Double, imageHeight: Double) -> ScanGeometry {
        guard fx > 0, fy > 0, imageWidth > 0, imageHeight > 0 else { return .typicalPortrait }
        let sensorH = 2 * atan((imageWidth / 2) / fx) * 180 / .pi   // across the long side
        let sensorV = 2 * atan((imageHeight / 2) / fy) * 180 / .pi  // across the short side
        return ScanGeometry(horizontalFOVDegrees: sensorV, verticalFOVDegrees: sensorH)
    }

    /// Normalised half-extent covering `halfAngle` degrees off-centre, for a full FOV.
    static func halfExtent(halfAngleDegrees: Double, fullFOVDegrees: Double) -> Double {
        let half = min(max(halfAngleDegrees, 0.1), fullFOVDegrees / 2 - 0.01) * .pi / 180
        let fovHalf = fullFOVDegrees / 2 * .pi / 180
        return 0.5 * tan(half) / tan(fovHalf)
    }

    /// A square-ish cone straight ahead with the given full cone angle.
    public func coneRegion(coneDegrees: Double) -> NormalizedRect {
        let hw = Self.halfExtent(halfAngleDegrees: coneDegrees / 2, fullFOVDegrees: horizontalFOVDegrees)
        let hh = Self.halfExtent(halfAngleDegrees: coneDegrees / 2, fullFOVDegrees: verticalFOVDegrees)
        return .centered(x: 0.5, y: 0.5, halfWidth: hw, halfHeight: hh)
    }

    /// Wide scan: most of the frame width, a band around the middle.
    public func wideRegion() -> NormalizedRect {
        NormalizedRect(minX: 0.08, minY: 0.25, maxX: 0.92, maxY: 0.75)
    }

    /// The band above the cane beam used for head-height obstacles when the phone is upright.
    /// It covers from about `minDegreesUp` to `maxDegreesUp` above the camera axis.
    public func headRegion(minDegreesUp: Double = 12, maxDegreesUp: Double = 30,
                           halfWidthDegrees: Double = 14) -> NormalizedRect {
        let vHalf = verticalFOVDegrees / 2
        let top = 0.5 - Self.halfExtent(halfAngleDegrees: min(maxDegreesUp, vHalf - 0.5), fullFOVDegrees: verticalFOVDegrees)
        let bottom = 0.5 - Self.halfExtent(halfAngleDegrees: min(minDegreesUp, vHalf - 1), fullFOVDegrees: verticalFOVDegrees)
        let hw = Self.halfExtent(halfAngleDegrees: halfWidthDegrees, fullFOVDegrees: horizontalFOVDegrees)
        return NormalizedRect(minX: 0.5 - hw, minY: top, maxX: 0.5 + hw, maxY: bottom)
    }

    /// Angle in degrees *above* the camera axis for a portrait view row (0 = top, 1 = bottom).
    public func degreesAboveAxis(viewY: Double) -> Double {
        let fovHalf = verticalFOVDegrees / 2 * .pi / 180
        return atan((0.5 - viewY) * 2 * tan(fovHalf)) * 180 / .pi
    }
}
