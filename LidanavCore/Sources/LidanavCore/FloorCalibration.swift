// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation

/// How Charlie usually holds the phone, measured during the calibration phase.
public struct FloorCalibration: Codable, Equatable, Sendable {
    /// How far the floor is below the phone, metres.
    public var phoneHeight: Float
    /// Usual camera tilt below the horizon, degrees.
    public var tiltDegrees: Double
    /// Spread of the floor height readings while calibrating, metres (smaller is steadier).
    public var spread: Float
    /// Number of readings used.
    public var samples: Int

    public init(phoneHeight: Float, tiltDegrees: Double, spread: Float, samples: Int) {
        self.phoneHeight = phoneHeight
        self.tiltDegrees = tiltDegrees
        self.spread = spread
        self.samples = samples
    }

    /// Plausible hand-held phone heights, metres.
    public static let plausibleHeight: ClosedRange<Float> = 0.4...1.8

    /// "95 centimetres", "1.1 metres"
    public var spokenHeight: String {
        let cm = Int((phoneHeight * 100).rounded())
        if cm < 100 { return "\(cm) centimetres" }
        let m = (Double(phoneHeight) * 10).rounded() / 10
        return m == 1 ? "1 metre" : String(format: "%g metres", m)
    }

    public var spokenTilt: String {
        let d = Int(tiltDegrees.rounded())
        return d == 1 ? "1 degree down" : "\(d) degrees down"
    }
}

/// What the calibration phase should tell Charlie right now.
public enum CalibrationFeedback: Equatable, Sendable {
    /// Point the phone further down, towards the floor ahead.
    case tiltDown
    /// The phone points too steeply at your feet; raise it a little.
    case tiltUp
    /// No trustworthy floor depth.
    case cantSeeFloor
    /// The phone is moving too much.
    case tooMuchMovement
    /// Steady; collecting. Progress 0...1.
    case holdStill(progress: Double)
    case done(FloorCalibration)

    /// Short spoken prompt for VoiceOver users.
    public var prompt: String {
        switch self {
        case .tiltDown: return "Tilt the phone down towards the floor ahead."
        case .tiltUp: return "Tilt the phone up a little, towards the floor ahead, not your feet."
        case .cantSeeFloor: return "I can't see the floor. Point the phone at open floor a metre or two ahead."
        case .tooMuchMovement: return "Too much movement. Hold the phone still."
        case .holdStill: return "Good. Hold still."
        case let .done(c): return "Calibrated. Phone height \(c.spokenHeight), tilt \(c.spokenTilt)."
        }
    }

    /// Feedback kind ignoring progress, for deciding when to speak.
    public var kind: Int {
        switch self {
        case .tiltDown: return 0
        case .tiltUp: return 1
        case .cantSeeFloor: return 2
        case .tooMuchMovement: return 3
        case .holdStill: return 4
        case .done: return 5
        }
    }
}

/// Collects a few seconds of steady readings and turns them into a FloorCalibration. Pure and clock-agnostic.
public struct CalibrationRecorder: Sendable {
    /// Seconds of steady readings needed.
    public var requiredSeconds: Double = 3
    public var minimumTilt: Double = 20
    public var maximumTilt: Double = 75
    /// Maximum turning speeds while calibrating, degrees per second.
    public var maximumYawRate: Double = 15
    public var maximumPitchRate: Double = 12
    /// A reading this far from the running median means the phone moved, metres.
    public var maximumHeightJump: Float = 0.04
    /// Final spread allowed, metres.
    public var maximumSpread: Float = 0.06
    public var minimumConfidence: Float = 0.5

    private var heights: [Float] = []
    private var tilts: [Double] = []
    private var windowStart: Double?
    private var lastTilt: Double?
    private var lastTime: Double?

    public init() {}

    public mutating func reset() {
        restartWindow()
        lastTilt = nil
        lastTime = nil
    }

    private mutating func restartWindow() {
        heights.removeAll()
        tilts.removeAll()
        windowStart = nil
    }

    public mutating func update(tiltDegrees: Double, yawRateDegreesPerSecond: Double,
                                floorBelowPhone: Float?, floorConfidence: Float,
                                now: Double) -> CalibrationFeedback {
        var pitchRate = 0.0
        if let lt = lastTilt, let t = lastTime, now > t, now - t < 0.5 {
            pitchRate = (tiltDegrees - lt) / (now - t)
        }
        lastTilt = tiltDegrees
        lastTime = now

        guard tiltDegrees.isFinite, tiltDegrees >= minimumTilt else { restartWindow(); return .tiltDown }
        guard tiltDegrees <= maximumTilt else { restartWindow(); return .tiltUp }
        if abs(yawRateDegreesPerSecond) > maximumYawRate || abs(pitchRate) > maximumPitchRate {
            restartWindow()
            return .tooMuchMovement
        }
        guard let h = floorBelowPhone, h.isFinite, floorConfidence >= minimumConfidence,
              FloorCalibration.plausibleHeight.contains(h) else {
            restartWindow()
            return .cantSeeFloor
        }
        if heights.count >= 3 {
            let med = Self.median(heights)
            if abs(h - med) > maximumHeightJump {
                restartWindow()
                return .tooMuchMovement
            }
        }
        if windowStart == nil { windowStart = now }
        heights.append(h)
        tilts.append(tiltDegrees)
        let elapsed = now - (windowStart ?? now)
        if elapsed >= requiredSeconds, heights.count >= 10 {
            let spread = heights.max()! - heights.min()!
            guard spread <= maximumSpread else {
                restartWindow()
                return .tooMuchMovement
            }
            let result = FloorCalibration(phoneHeight: Self.median(heights),
                                          tiltDegrees: Self.median(tilts),
                                          spread: spread, samples: heights.count)
            restartWindow()
            return .done(result)
        }
        return .holdStill(progress: min(1, elapsed / requiredSeconds))
    }

    static func median<T: Comparable & FloatingPoint>(_ v: [T]) -> T {
        let s = v.sorted()
        if s.count % 2 == 1 { return s[s.count / 2] }
        return (s[s.count / 2 - 1] + s[s.count / 2]) / 2
    }
}

/// Decides when to speak calibration feedback, so speech is clear and not chatty.
public struct CalibrationSpeechThrottle: Sendable {
    public var minimumInterval: Double = 2.5
    /// Repeat the same problem prompt after this long.
    public var repeatInterval: Double = 5
    private var lastKind: Int?
    private var lastTime: Double = -1_000
    private var lastSecondSpoken = -1

    public init() {}

    public mutating func reset() {
        lastKind = nil
        lastTime = -1_000
        lastSecondSpoken = -1
    }

    /// Returns text to speak now, or nil.
    public mutating func phrase(for feedback: CalibrationFeedback, now: Double, requiredSeconds: Double = 3) -> String? {
        if case .done = feedback {
            lastKind = feedback.kind
            lastTime = now
            return feedback.prompt
        }
        if case let .holdStill(progress) = feedback {
            if lastKind != feedback.kind {
                guard now - lastTime >= 0.8 || lastKind == nil else { return nil }
                lastKind = feedback.kind
                lastTime = now
                lastSecondSpoken = 0
                return feedback.prompt
            }
            // A short countdown: "2", "1".
            let remaining = Int((requiredSeconds * (1 - progress)).rounded(.up))
            if remaining >= 1, remaining < Int(requiredSeconds.rounded()), remaining != lastSecondSpoken,
               now - lastTime >= 0.8 {
                lastSecondSpoken = remaining
                lastTime = now
                return "\(remaining)"
            }
            return nil
        }
        let changed = lastKind != feedback.kind
        if (changed && now - lastTime >= minimumInterval) || (!changed && now - lastTime >= repeatInterval) {
            lastKind = feedback.kind
            lastTime = now
            return feedback.prompt
        }
        return nil
    }
}
