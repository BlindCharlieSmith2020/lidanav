import Foundation

/// The three ways Lidanav can scan.
public enum ScanMode: String, CaseIterable, Codable, Identifiable, Sendable {
    /// Narrow beam straight ahead. Sweep it by moving the phone, like a cane tip.
    case cane
    /// A wide box ahead; reports the nearest thing anywhere in it.
    case wide
    /// Point the phone at the ground ahead to find kerbs and steps down.
    case dropOff

    public var id: String { rawValue }

    public var spokenName: String {
        switch self {
        case .cane: return "Cane"
        case .wide: return "Wide scan"
        case .dropOff: return "Drop-off detection"
        }
    }

    public var hint: String {
        switch self {
        case .cane:
            return "Narrow beam straight ahead. Sweep the phone left and right like a cane."
        case .wide:
            return "Reports the nearest obstacle anywhere in a wide area ahead."
        case .dropOff:
            return "Tilt the phone down towards the ground ahead. A double buzz means a kerb or step down."
        }
    }

    /// The next mode, used by the cycle-mode control.
    public var next: ScanMode {
        let all = ScanMode.allCases
        let index = all.firstIndex(of: self)!
        return all[(index + 1) % all.count]
    }
}
