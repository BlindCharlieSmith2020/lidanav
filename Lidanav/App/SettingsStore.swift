import Foundation
import LidanavCore

/// User settings, saved on the phone.
@MainActor
final class SettingsStore: ObservableObject {
    private let defaults = UserDefaults.standard

    @Published var mode: ScanMode { didSet { defaults.set(mode.rawValue, forKey: Keys.mode) } }
    /// Metres, 0.5...5.
    @Published var range: Double { didSet { defaults.set(range, forKey: Keys.range) } }
    /// Cane beam width, degrees, 2...30.
    @Published var coneDegrees: Double { didSet { defaults.set(coneDegrees, forKey: Keys.cone) } }
    /// 0.2...1.
    @Published var hapticStrength: Double { didSet { defaults.set(hapticStrength, forKey: Keys.strength) } }
    @Published var headHeightEnabled: Bool { didSet { defaults.set(headHeightEnabled, forKey: Keys.head) } }
    @Published var speechEnabled: Bool { didSet { defaults.set(speechEnabled, forKey: Keys.speech) } }
    /// Seconds between spoken distances, 1...10.
    @Published var speechInterval: Double { didSet { defaults.set(speechInterval, forKey: Keys.speechInterval) } }
    @Published var tonesEnabled: Bool { didSet { defaults.set(tonesEnabled, forKey: Keys.tones) } }
    /// 0 = all depth, 1 = medium and high (normal), 2 = high only.
    @Published var confidence: Int { didSet { defaults.set(confidence, forKey: Keys.confidence) } }

    enum Keys {
        static let mode = "mode", range = "range", cone = "coneDegrees", strength = "hapticStrength"
        static let head = "headHeight", speech = "speech", speechInterval = "speechInterval"
        static let tones = "tones", confidence = "confidence"
    }

    init() {
        let defaults = UserDefaults.standard
        defaults.register(defaults: [
            Keys.mode: ScanMode.cane.rawValue, Keys.range: 2.5, Keys.cone: 8.0, Keys.strength: 1.0,
            Keys.head: true, Keys.speech: false, Keys.speechInterval: 3.0, Keys.tones: false, Keys.confidence: 1
        ])
        mode = ScanMode(rawValue: defaults.string(forKey: Keys.mode) ?? "") ?? .cane
        range = min(5, max(0.5, defaults.double(forKey: Keys.range)))
        coneDegrees = min(30, max(2, defaults.double(forKey: Keys.cone)))
        hapticStrength = min(1, max(0.2, defaults.double(forKey: Keys.strength)))
        headHeightEnabled = defaults.bool(forKey: Keys.head)
        speechEnabled = defaults.bool(forKey: Keys.speech)
        speechInterval = min(10, max(1, defaults.double(forKey: Keys.speechInterval)))
        tonesEnabled = defaults.bool(forKey: Keys.tones)
        confidence = min(2, max(0, defaults.integer(forKey: Keys.confidence)))
    }

    var scanSettings: ScanSettings {
        var s = ScanSettings()
        s.mode = mode
        s.range = Float(range)
        s.coneDegrees = coneDegrees
        s.headHeightEnabled = headHeightEnabled
        s.minimumConfidence = DepthConfidence(rawValue: UInt8(confidence)) ?? .medium
        return s
    }

    /// "2.5 metres"
    static func metres(_ value: Double) -> String {
        let text = String(format: "%g", (value * 100).rounded() / 100)
        return value == 1 ? "1 metre" : "\(text) metres"
    }
}
