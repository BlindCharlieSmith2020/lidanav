import GameController
import LidanavCore

/// Watches for a DualSense controller connecting and disconnecting, using Apple's GameController framework.
@MainActor
final class ControllerMonitor {
    enum Event { case connected, disconnected }

    /// The DualSense in use, or nil.
    private(set) var controller: GCController?
    /// Called on the main actor when a DualSense connects or disconnects.
    var onEvent: ((Event) -> Void)?

    private var observers: [NSObjectProtocol] = []

    init() {
        controller = Self.findDualSense()
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: .GCControllerDidConnect, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        })
        observers.append(center.addObserver(forName: .GCControllerDidDisconnect, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        })
    }

    deinit {
        for o in observers { NotificationCenter.default.removeObserver(o) }
    }

    var isConnected: Bool { controller != nil }

    var batteryLevel: Float? {
        guard let battery = controller?.battery else { return nil }
        let level = battery.batteryLevel
        return level >= 0 ? level : nil
    }

    var batteryState: PadSpeech.BatteryState {
        switch controller?.battery?.batteryState {
        case .discharging?: return .discharging
        case .charging?: return .charging
        case .full?: return .full
        default: return .unknown
        }
    }

    /// "Battery 80 percent", or nil if the controller doesn't say.
    var batterySpeech: String? {
        PadSpeech.battery(level: batteryLevel, state: batteryState)
    }

    private func refresh() {
        let found = Self.findDualSense()
        if found === controller { return }
        let was = controller
        controller = found
        if found != nil {
            onEvent?(.connected)
        } else if was != nil {
            onEvent?(.disconnected)
        }
    }

    private static func findDualSense() -> GCController? {
        GCController.controllers().first { $0.extendedGamepad is GCDualSenseGamepad }
    }
}
