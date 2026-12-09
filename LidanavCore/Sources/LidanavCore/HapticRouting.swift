import Foundation

/// Where the cane haptics should play.
public enum HapticOutputChoice: String, CaseIterable, Codable, Identifiable, Sendable {
    case iPhone
    case dualSense
    case both

    public var id: String { rawValue }

    public var spokenName: String {
        switch self {
        case .iPhone: return "iPhone"
        case .dualSense: return "DualSense"
        case .both: return "iPhone and DualSense"
        }
    }

    public var hint: String {
        switch self {
        case .iPhone:
            return "Vibration comes from the phone only."
        case .dualSense:
            return "Vibration comes from the DualSense controller. If it isn't connected, Lidanav uses the phone and says so."
        case .both:
            return "Vibration comes from the phone and the DualSense together."
        }
    }
}

/// Which outputs are actually in use right now.
public struct HapticRoute: Equatable, Sendable {
    public var phone: Bool
    public var controller: Bool

    public init(phone: Bool, controller: Bool) {
        self.phone = phone
        self.controller = controller
    }

    public static let phoneOnly = HapticRoute(phone: true, controller: false)
}

public enum HapticRouting {
    /// The route for a choice. The phone is the automatic fallback whenever the controller is needed but missing,
    /// so the cane never goes silent just because a controller dropped out.
    public static func route(choice: HapticOutputChoice, controllerAvailable: Bool) -> HapticRoute {
        switch choice {
        case .iPhone:
            return HapticRoute(phone: true, controller: false)
        case .dualSense:
            return controllerAvailable ? HapticRoute(phone: false, controller: true) : .phoneOnly
        case .both:
            return HapticRoute(phone: true, controller: controllerAvailable)
        }
    }

    /// True when the user asked for the controller but is getting the phone instead.
    public static func isFallback(choice: HapticOutputChoice, controllerAvailable: Bool) -> Bool {
        choice == .dualSense && !controllerAvailable
    }
}

/// Spoken messages about the controller. Short, plain and the same every time.
public enum PadSpeech {
    public enum BatteryState: Equatable, Sendable { case discharging, charging, full, unknown }

    /// "Battery 80 percent", "Battery 80 percent, charging", "Battery full", or "Battery low, 15 percent".
    public static func battery(level: Float?, state: BatteryState) -> String? {
        guard let level, level.isFinite, level >= 0 else { return nil }
        let percent = Int((min(1, level) * 100).rounded())
        if state == .full || (state == .charging && percent >= 100) { return "Battery full" }
        if state == .charging { return "Battery \(percent) percent, charging" }
        if percent <= lowBatteryPercent { return "Battery low, \(percent) percent" }
        return "Battery \(percent) percent"
    }

    public static let lowBatteryPercent = 20

    public static func connected(choice: HapticOutputChoice, level: Float?, state: BatteryState) -> String {
        var text = "DualSense connected."
        if let battery = battery(level: level, state: state) { text += " \(battery)." }
        switch choice {
        case .iPhone: text += " Haptics are set to iPhone only."
        case .dualSense: text += " Haptics now come from the controller."
        case .both: text += " Haptics come from the phone and the controller."
        }
        return text
    }

    /// What to say when the controller drops out.
    public static func disconnected(choice: HapticOutputChoice) -> String {
        switch choice {
        case .iPhone: return "DualSense disconnected."
        case .dualSense, .both: return "DualSense disconnected. Using iPhone vibration."
        }
    }

    public static let hapticsStopped = "DualSense vibration stopped. Using iPhone vibration."
}
