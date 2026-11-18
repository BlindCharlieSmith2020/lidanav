import Foundation

/// A rectangle in normalised coordinates (0...1 on both axes, origin top-left).
public struct NormalizedRect: Equatable, Sendable {
    public var minX: Double
    public var minY: Double
    public var maxX: Double
    public var maxY: Double

    public init(minX: Double, minY: Double, maxX: Double, maxY: Double) {
        self.minX = min(minX, maxX)
        self.minY = min(minY, maxY)
        self.maxX = max(minX, maxX)
        self.maxY = max(minY, maxY)
    }

    /// A rectangle centred on (centerX, centerY) with the given half sizes, clamped to 0...1.
    public static func centered(x centerX: Double, y centerY: Double,
                                halfWidth: Double, halfHeight: Double) -> NormalizedRect {
        NormalizedRect(minX: clamp01(centerX - halfWidth), minY: clamp01(centerY - halfHeight),
                       maxX: clamp01(centerX + halfWidth), maxY: clamp01(centerY + halfHeight))
    }

    public var width: Double { maxX - minX }
    public var height: Double { maxY - minY }
}

@inline(__always) func clamp01(_ v: Double) -> Double { min(1, max(0, v)) }

/// Depth confidence, matching ARKit's ARConfidenceLevel raw values (low 0, medium 1, high 2).
public enum DepthConfidence: UInt8, Comparable, Sendable {
    case low = 0, medium = 1, high = 2
    public static func < (a: DepthConfidence, b: DepthConfidence) -> Bool { a.rawValue < b.rawValue }
}

/// A copy of one depth frame, in the sensor's own pixel layout.
/// Depth values are metres; confidence values follow `DepthConfidence`.
public struct DepthGrid: Sendable {
    public let width: Int
    public let height: Int
    public let depth: [Float]
    public let confidence: [UInt8]?

    public init(width: Int, height: Int, depth: [Float], confidence: [UInt8]? = nil) {
        precondition(width > 0 && height > 0, "DepthGrid needs a positive size")
        precondition(depth.count == width * height, "depth count must equal width * height")
        if let confidence { precondition(confidence.count == depth.count, "confidence count mismatch") }
        self.width = width
        self.height = height
        self.depth = depth
        self.confidence = confidence
    }

    @inline(__always) public func index(_ x: Int, _ y: Int) -> Int { y * width + x }

    /// The pixel bounds covered by a normalised rectangle (at least one pixel).
    public func pixelBounds(of rect: NormalizedRect) -> (x0: Int, y0: Int, x1: Int, y1: Int) {
        let x0 = min(width - 1, max(0, Int((rect.minX * Double(width)).rounded(.down))))
        let y0 = min(height - 1, max(0, Int((rect.minY * Double(height)).rounded(.down))))
        let x1 = min(width - 1, max(x0, Int((rect.maxX * Double(width)).rounded(.up)) - 1))
        let y1 = min(height - 1, max(y0, Int((rect.maxY * Double(height)).rounded(.up)) - 1))
        return (x0, y0, x1, y1)
    }
}
