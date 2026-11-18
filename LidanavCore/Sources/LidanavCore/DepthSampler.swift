import Foundation

/// The result of sampling one region of a depth frame.
public struct DepthReading: Equatable, Sendable {
    /// Robust nearest distance in metres, or nil when too few pixels were trustworthy.
    public var distance: Float?
    /// Fraction (0...1) of pixels in the region that passed the confidence and range filters.
    public var validFraction: Float
    /// Number of pixels examined.
    public var sampleCount: Int

    public init(distance: Float?, validFraction: Float, sampleCount: Int) {
        self.distance = distance
        self.validFraction = validFraction
        self.sampleCount = sampleCount
    }

    public static let empty = DepthReading(distance: nil, validFraction: 0, sampleCount: 0)
}

public struct DepthSamplerOptions: Equatable, Sendable {
    /// Pixels below this confidence are ignored.
    public var minimumConfidence: DepthConfidence = .medium
    /// Use this percentile of valid depths as "nearest". A low percentile ignores single noisy pixels.
    public var nearPercentile: Double = 0.08
    /// Need at least this fraction of valid pixels for a reading.
    public var minimumValidFraction: Float = 0.15
    /// Depths outside this window are treated as invalid (LiDAR is unreliable below ~0.2 m).
    public var minimumDepth: Float = 0.15
    public var maximumDepth: Float = 6.0
    /// Sample every Nth pixel in each direction to save battery.
    public var stride: Int = 2

    public init() {}
}

public enum DepthSampler {
    /// Robust nearest distance inside a region of the grid.
    public static func sample(_ grid: DepthGrid, region: NormalizedRect,
                              options: DepthSamplerOptions = DepthSamplerOptions()) -> DepthReading {
        let b = grid.pixelBounds(of: region)
        let step = max(1, options.stride)
        var values: [Float] = []
        values.reserveCapacity(((b.x1 - b.x0) / step + 1) * ((b.y1 - b.y0) / step + 1))
        var total = 0
        var y = b.y0
        while y <= b.y1 {
            var x = b.x0
            while x <= b.x1 {
                total += 1
                let i = grid.index(x, y)
                let d = grid.depth[i]
                var ok = d.isFinite && d >= options.minimumDepth && d <= options.maximumDepth
                if ok, let conf = grid.confidence {
                    ok = conf[i] >= options.minimumConfidence.rawValue
                }
                if ok { values.append(d) }
                x += step
            }
            y += step
        }
        guard total > 0 else { return .empty }
        let fraction = Float(values.count) / Float(total)
        guard !values.isEmpty, fraction >= options.minimumValidFraction else {
            return DepthReading(distance: nil, validFraction: fraction, sampleCount: total)
        }
        return DepthReading(distance: percentile(values, options.nearPercentile),
                            validFraction: fraction, sampleCount: total)
    }

    /// Linear-interpolated percentile (p in 0...1) of an unsorted array.
    public static func percentile(_ values: [Float], _ p: Double) -> Float {
        precondition(!values.isEmpty)
        let sorted = values.sorted()
        if sorted.count == 1 { return sorted[0] }
        let pos = min(1, max(0, p)) * Double(sorted.count - 1)
        let lo = Int(pos.rounded(.down))
        let hi = min(sorted.count - 1, lo + 1)
        let frac = Float(pos - Double(lo))
        return sorted[lo] + (sorted[hi] - sorted[lo]) * frac
    }
}
