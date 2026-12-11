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

    @Published var hapticStyle: HapticStyle { didSet { defaults.set(hapticStyle.rawValue, forKey: Keys.style) } }
    @Published var sweepTechnique: SweepTechnique { didSet { defaults.set(sweepTechnique.rawValue, forKey: Keys.technique) } }
    /// Metres, 0.9...1.7.
    @Published var caneLength: Double { didSet { defaults.set(caneLength, forKey: Keys.caneLength) } }
    /// Degrees below the horizon, used when `matchPhoneTilt` is off.
    @Published var pointingAngle: Double { didSet { defaults.set(pointingAngle, forKey: Keys.pointingAngle) } }
    @Published var matchPhoneTilt: Bool { didSet { defaults.set(matchPhoneTilt, forKey: Keys.matchTilt) } }
    /// 0.2...1.
    @Published var sensitivity: Double { didSet { defaults.set(sensitivity, forKey: Keys.sensitivity) } }
    /// 0...1.
    @Published var textureStrength: Double { didSet { defaults.set(textureStrength, forKey: Keys.texture) } }

    /// The stored floor calibration, or nil if Lidanav hasn't been calibrated yet.
    @Published var floorCalibration: FloorCalibration? {
        didSet {
            if let floorCalibration, let data = try? JSONEncoder().encode(floorCalibration) {
                defaults.set(data, forKey: Keys.calibration)
            } else {
                defaults.removeObject(forKey: Keys.calibration)
            }
        }
    }
    /// Run the calibration phase every time scanning starts, not just the first time.
    @Published var calibrateEachStart: Bool { didSet { defaults.set(calibrateEachStart, forKey: Keys.calibrateEachStart) } }

    /// Where the haptics play: the iPhone, a connected DualSense, or both.
    @Published var hapticOutput: HapticOutputChoice { didSet { defaults.set(hapticOutput.rawValue, forKey: Keys.output) } }
    /// DualSense intensity, 0.2...1.5.
    @Published var padIntensity: Double { didSet { defaults.set(padIntensity, forKey: Keys.padIntensity) } }
    /// Adaptive triggers: R2 gets stiffer as an obstacle gets closer, and buzzes at drop-offs.
    @Published var padTriggers: Bool { didSet { defaults.set(padTriggers, forKey: Keys.padTriggers) } }
    /// Left and right handles show which side the cane is on.
    @Published var padDirectional: Bool { didSet { defaults.set(padDirectional, forKey: Keys.padDirectional) } }
    /// The light bar changes colour with distance.
    @Published var padLightBar: Bool { didSet { defaults.set(padLightBar, forKey: Keys.padLight) } }

    // 1.4 cane-tip textures.
    /// The continuous surface feel (carpet, tiles, gravel...).
    @Published var surfaceTextures: Bool { didSet { defaults.set(surfaceTextures, forKey: Keys.surfaceTextures) } }
    /// Ticks for ridges, thresholds, lips and edges between surfaces.
    @Published var ridgesEnabled: Bool { didSet { defaults.set(ridgesEnabled, forKey: Keys.ridges) } }
    /// Clicks across planks, grout and bars, a smooth buzz along them.
    @Published var grainEnabled: Bool { didSet { defaults.set(grainEnabled, forKey: Keys.grain) } }
    /// 0.2...1.
    @Published var ridgeSensitivity: Double { didSet { defaults.set(ridgeSensitivity, forKey: Keys.ridgeSensitivity) } }
    /// Use the camera image as well as LiDAR for lines and fine texture.
    @Published var useCameraImage: Bool { didSet { defaults.set(useCameraImage, forKey: Keys.cameraImage) } }
    /// Speak the surface name when it changes. Off by default.
    @Published var speakSurfaces: Bool { didSet { defaults.set(speakSurfaces, forKey: Keys.speakSurfaces) } }

    enum Keys {
        static let surfaceTextures = "surfaceTextures", ridges = "ridges", grain = "grainRhythm"
        static let ridgeSensitivity = "ridgeSensitivity", cameraImage = "useCameraImage", speakSurfaces = "speakSurfaces"
        static let output = "hapticOutput", padIntensity = "padIntensity", padTriggers = "padTriggers"
        static let padDirectional = "padDirectional", padLight = "padLightBar"
        static let mode = "mode", range = "range", cone = "coneDegrees", strength = "hapticStrength"
        static let head = "headHeight", speech = "speech", speechInterval = "speechInterval"
        static let tones = "tones", confidence = "confidence"
        static let style = "hapticStyle", technique = "sweepTechnique"
        static let caneLength = "caneLength", pointingAngle = "pointingAngle", matchTilt = "matchPhoneTilt"
        static let sensitivity = "sensitivity", texture = "textureStrength"
        static let calibration = "floorCalibration", calibrateEachStart = "calibrateEachStart"
    }

    init() {
        let defaults = UserDefaults.standard
        defaults.register(defaults: [
            Keys.mode: ScanMode.cane.rawValue, Keys.range: 2.5, Keys.cone: 8.0, Keys.strength: 1.0,
            Keys.head: true, Keys.speech: false, Keys.speechInterval: 3.0, Keys.tones: false, Keys.confidence: 1,
            Keys.style: HapticStyle.cane.rawValue, Keys.technique: SweepTechnique.constantContact.rawValue,
            Keys.caneLength: Double(CaneCalibration.defaultLength),
            Keys.pointingAngle: CaneCalibration.defaultAngle,
            Keys.matchTilt: true, Keys.sensitivity: 0.6, Keys.texture: 0.8,
            Keys.calibrateEachStart: false,
            Keys.output: HapticOutputChoice.dualSense.rawValue, Keys.padIntensity: 1.0,
            Keys.padTriggers: true, Keys.padDirectional: true, Keys.padLight: true,
            Keys.surfaceTextures: true, Keys.ridges: true, Keys.grain: true, Keys.ridgeSensitivity: 0.6,
            Keys.cameraImage: true, Keys.speakSurfaces: false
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
        hapticStyle = HapticStyle(rawValue: defaults.string(forKey: Keys.style) ?? "") ?? .cane
        sweepTechnique = SweepTechnique(rawValue: defaults.string(forKey: Keys.technique) ?? "") ?? .constantContact
        caneLength = min(Double(CaneCalibration.lengthRange.upperBound),
                         max(Double(CaneCalibration.lengthRange.lowerBound), defaults.double(forKey: Keys.caneLength)))
        pointingAngle = min(CaneCalibration.angleRange.upperBound,
                            max(CaneCalibration.angleRange.lowerBound, defaults.double(forKey: Keys.pointingAngle)))
        matchPhoneTilt = defaults.bool(forKey: Keys.matchTilt)
        sensitivity = min(1, max(0.2, defaults.double(forKey: Keys.sensitivity)))
        textureStrength = min(1, max(0, defaults.double(forKey: Keys.texture)))
        if let data = defaults.data(forKey: Keys.calibration),
           let saved = try? JSONDecoder().decode(FloorCalibration.self, from: data),
           FloorCalibration.plausibleHeight.contains(saved.phoneHeight) {
            floorCalibration = saved
        } else {
            floorCalibration = nil
        }
        calibrateEachStart = defaults.bool(forKey: Keys.calibrateEachStart)
        hapticOutput = HapticOutputChoice(rawValue: defaults.string(forKey: Keys.output) ?? "") ?? .dualSense
        padIntensity = min(Double(PadPlanner.intensityRange.upperBound),
                           max(Double(PadPlanner.intensityRange.lowerBound), defaults.double(forKey: Keys.padIntensity)))
        padTriggers = defaults.bool(forKey: Keys.padTriggers)
        padDirectional = defaults.bool(forKey: Keys.padDirectional)
        padLightBar = defaults.bool(forKey: Keys.padLight)
        surfaceTextures = defaults.bool(forKey: Keys.surfaceTextures)
        ridgesEnabled = defaults.bool(forKey: Keys.ridges)
        grainEnabled = defaults.bool(forKey: Keys.grain)
        ridgeSensitivity = min(1, max(0.2, defaults.double(forKey: Keys.ridgeSensitivity)))
        useCameraImage = defaults.bool(forKey: Keys.cameraImage)
        speakSurfaces = defaults.bool(forKey: Keys.speakSurfaces)
    }

    var textureOptions: CaneTextureOptions {
        var o = CaneTextureOptions()
        o.textures = surfaceTextures
        o.ridges = ridgesEnabled
        o.grain = grainEnabled
        o.ridgeSensitivity = Float(ridgeSensitivity)
        return o
    }

    /// Spoken summary for Settings and VoiceOver.
    var calibrationSummary: String {
        guard let c = floorCalibration else { return "Not calibrated" }
        return "Phone height \(c.spokenHeight), tilt \(c.spokenTilt)"
    }

    var caneCalibration: CaneCalibration {
        CaneCalibration(length: Float(caneLength), pointingAngleDegrees: pointingAngle,
                        matchPhoneTilt: matchPhoneTilt, sensitivity: Float(sensitivity),
                        textureStrength: Float(textureStrength))
    }

    var scanSettings: ScanSettings {
        var s = ScanSettings()
        s.mode = mode
        s.range = Float(range)
        s.coneDegrees = coneDegrees
        s.headHeightEnabled = headHeightEnabled
        s.minimumConfidence = DepthConfidence(rawValue: UInt8(confidence)) ?? .medium
        s.cane = caneCalibration
        s.surfaceAnalysis = hapticStyle == .cane && (surfaceTextures || ridgesEnabled || grainEnabled || speakSurfaces)
        s.useCameraImage = useCameraImage
        return s
    }

    /// "2.5 metres"
    static func metres(_ value: Double) -> String {
        let text = String(format: "%g", (value * 100).rounded() / 100)
        return value == 1 ? "1 metre" : "\(text) metres"
    }

    /// "40 degrees"
    static func degrees(_ value: Double) -> String {
        let rounded = Int(value.rounded())
        return rounded == 1 ? "1 degree" : "\(rounded) degrees"
    }

    static func percent(_ value: Double) -> String {
        "\(Int((value * 100).rounded())) percent"
    }
}
