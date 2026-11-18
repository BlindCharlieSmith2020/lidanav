import Foundation

/// Mirrors ProcessInfo.ThermalState without importing UIKit/Foundation platform types.
public enum ThermalLevel: Int, Comparable, Sendable {
    case nominal = 0, fair, serious, critical
    public static func < (a: ThermalLevel, b: ThermalLevel) -> Bool { a.rawValue < b.rawValue }
}

public struct PowerDecision: Equatable, Sendable {
    /// Depth frames to analyse per second.
    public var analysisRate: Double
    /// Whether scanning must pause (phone too hot).
    public var mustPause: Bool
    /// Short spoken notice to give once when this decision changes, or nil.
    public var notice: String?
}

/// Battery- and heat-aware throttling.
public enum PowerPolicy {
    public static let normalRate: Double = 20
    public static let savingRate: Double = 12
    public static let hotRate: Double = 8

    public static func decide(thermal: ThermalLevel, lowPowerMode: Bool, batteryLevel: Float?) -> PowerDecision {
        if thermal == .critical {
            return PowerDecision(analysisRate: 0, mustPause: true,
                                 notice: "Phone is too hot. Lidanav has paused. Let it cool down.")
        }
        if thermal == .serious {
            return PowerDecision(analysisRate: hotRate, mustPause: false,
                                 notice: "Phone is getting hot. Lidanav is slowing down to cool it.")
        }
        if let level = batteryLevel, level >= 0, level < 0.1 {
            return PowerDecision(analysisRate: hotRate, mustPause: false,
                                 notice: "Battery below 10 percent.")
        }
        if lowPowerMode || (batteryLevel.map { $0 >= 0 && $0 < 0.2 } ?? false) {
            return PowerDecision(analysisRate: savingRate, mustPause: false,
                                 notice: lowPowerMode ? nil : "Battery below 20 percent.")
        }
        return PowerDecision(analysisRate: normalRate, mustPause: false, notice: nil)
    }
}
