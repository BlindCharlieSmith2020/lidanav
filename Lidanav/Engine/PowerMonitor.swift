import Foundation
import LidanavCore
import UIKit

/// Watches heat, Low Power Mode and battery, and tells the controller what rate to run at.
@MainActor
final class PowerMonitor {
    var onChange: (@MainActor (PowerDecision) -> Void)?
    var hapticStyle: HapticStyle = .classic {
        didSet {
            if hapticStyle != oldValue { evaluate(force: true) }
        }
    }
    private(set) var decision = PowerPolicy.decide(thermal: .nominal, lowPowerMode: false, batteryLevel: nil)
    private var observers: [NSObjectProtocol] = []

    func start() {
        UIDevice.current.isBatteryMonitoringEnabled = true
        let center = NotificationCenter.default
        let names: [Notification.Name] = [
            ProcessInfo.thermalStateDidChangeNotification,
            .NSProcessInfoPowerStateDidChange,
            UIDevice.batteryLevelDidChangeNotification
        ]
        observers = names.map { name in
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.evaluate() }
            }
        }
        evaluate(force: true)
    }

    func stop() {
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers.removeAll()
        UIDevice.current.isBatteryMonitoringEnabled = false
    }

    private func evaluate(force: Bool = false) {
        let info = ProcessInfo.processInfo
        let thermal: ThermalLevel
        switch info.thermalState {
        case .nominal: thermal = .nominal
        case .fair: thermal = .fair
        case .serious: thermal = .serious
        case .critical: thermal = .critical
        @unknown default: thermal = .fair
        }
        let level = UIDevice.current.batteryLevel   // -1 when unknown
        let charging = UIDevice.current.batteryState == .charging || UIDevice.current.batteryState == .full
        let new = PowerPolicy.decide(thermal: thermal, lowPowerMode: info.isLowPowerModeEnabled,
                                     batteryLevel: charging ? nil : level, hapticStyle: hapticStyle)
        if force || new != decision {
            decision = new
            onChange?(new)
        }
    }
}
