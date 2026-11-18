import Foundation

/// Formats distances for speech and decides when to speak, so speech is helpful, not chatty.
public struct SpokenDistance: Sendable {
    /// Minimum seconds between announcements.
    public var minimumInterval: Double
    /// Speak again sooner than `repeatInterval` only if the distance changed by at least this much.
    public var minimumChange: Float = 0.3
    /// Even if nothing changed, repeat after this long.
    public var repeatInterval: Double

    private var lastTime: Double?
    private var lastDistance: Float??

    public init(minimumInterval: Double = 2.0, repeatInterval: Double = 8.0) {
        self.minimumInterval = minimumInterval
        self.repeatInterval = max(minimumInterval, repeatInterval)
    }

    /// "1.5 metres", "80 centimetres", "Clear". Rounded so it is quick to hear.
    public static func phrase(for distance: Float?) -> String {
        guard let d = distance, d.isFinite else { return "Clear" }
        if d < 1 {
            let cm = max(10, Int((d * 10).rounded()) * 10)
            if cm >= 100 { return "1 metre" }
            return "\(cm) centimetres"
        }
        let rounded = (d * 2).rounded() / 2   // nearest half metre
        if rounded == rounded.rounded() {
            let whole = Int(rounded)
            return whole == 1 ? "1 metre" : "\(whole) metres"
        }
        return String(format: "%.1f metres", rounded)
    }

    /// Returns the phrase to speak now, or nil if it is too soon / nothing new.
    public mutating func phraseIfDue(distance: Float?, now: Double) -> String? {
        if let t = lastTime, now - t < minimumInterval { return nil }
        let changed: Bool
        switch (lastDistance, distance) {
        case (.none, _): changed = true
        case (.some(.none), .none): changed = false
        case (.some(.none), .some), (.some(.some), .none): changed = true
        case let (.some(.some(a)), .some(b)): changed = abs(a - b) >= minimumChange
        }
        let stale = lastTime.map { now - $0 >= repeatInterval } ?? true
        guard changed || (stale && distance != nil) else { return nil }
        lastTime = now
        lastDistance = .some(distance)
        return Self.phrase(for: distance)
    }

    public mutating func reset() {
        lastTime = nil
        lastDistance = nil
    }
}
