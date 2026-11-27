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
    /// Cane style aims for under 30 ms of sensing latency (50 Hz is 20 ms).
    public static let caneNormalRate: Double = 50
    public static let caneSavingRate: Double = 20
    public static let caneHotRate: Double = 12

    public static func decide(thermal: ThermalLevel, lowPowerMode: Bool, batteryLevel: Float?,
                              hapticStyle: HapticStyle = .classic) -> PowerDecision {
        let cane = hapticStyle == .cane
        let normal = cane ? caneNormalRate : normalRate
        let saving = cane ? caneSavingRate : savingRate
        let hot = cane ? caneHotRate : hotRate
        if thermal == .critical {
            return PowerDecision(analysisRate: 0, mustPause: true,
                                 notice: "Phone is too hot. Lidanav has paused. Let it cool down.")
        }
        if thermal == .serious {
            return PowerDecision(analysisRate: hot, mustPause: false,
                                 notice: "Phone is getting hot. Lidanav is slowing down to cool it.")
        }
        if let level = batteryLevel, level >= 0, level < 0.1 {
            return PowerDecision(analysisRate: hot, mustPause: false,
                                 notice: "Battery below 10 percent.")
        }
        if lowPowerMode || (batteryLevel.map { $0 >= 0 && $0 < 0.2 } ?? false) {
            return PowerDecision(analysisRate: saving, mustPause: false,
                                 notice: lowPowerMode ? nil : "Battery below 20 percent.")
        }
        return PowerDecision(analysisRate: normal, mustPause: false, notice: nil)
    }
}
