import AVFoundation
import Combine
import LidanavCore
import UIKit

/// Ties depth scanning, haptics, speech and power management together.
@MainActor
final class CaneController: ObservableObject {
    @Published private(set) var isRunning = false
    /// Short status for the screen, e.g. "1.5 metres", "Clear", "Drop-off ahead".
    @Published private(set) var status = "Stopped"

    enum Phase: Equatable { case idle, calibrating, scanning }
    /// Calibrating runs before scanning: the scanner is on, but no cane vibrations play.
    @Published private(set) var phase: Phase = .idle

    let settings: SettingsStore
    private let scanner = DepthScanner()
    let haptics = HapticRouter()
    private let monitor = ControllerMonitor()
    private var sweep = SweepTracker()
    private var currentPan: Float = 0
    private var padFailed = false
    private var lastOutputChoice: HapticOutputChoice?
    /// True while a DualSense is connected. Settings shows the controller's status from this.
    @Published private(set) var padConnected = false
    private(set) var currentRoute = HapticRoute.phoneOnly
    private let speech = SpeechController()
    private let power = PowerMonitor()
    private var cancellables: Set<AnyCancellable> = []

    private var smoother = DistanceSmoother()
    private var caneMapper = CaneFeelMapper()
    private var spoken = SpokenDistance()
    private var dropDebounce = DropOffDebouncer(window: 4, required: 2)
    private var headDebounce = DropOffDebouncer(window: 3, required: 2)
    private var noDepth = NoDepthMonitor(holdSeconds: 0.7)
    private var lastStatusUpdate: TimeInterval = 0
    private var calibrator = CalibrationRecorder()
    private var calibrationSpeech = CalibrationSpeechThrottle()
    private var calibrationStarted: TimeInterval?
    private let calibrationTimeout: TimeInterval = 40
    private var lastDropSpoken: TimeInterval = -100
    private var lastStepSpoken: TimeInterval = -100
    private var surfaceSpeech = SurfaceNameSpeech()
    private var wasDropOff = false
    private var wasHead = false
    private var wasWarning = false
    private var lowLightSince: TimeInterval?
    private var saidLowLight = false
    private var notPointedDownSince: TimeInterval?
    private var saidPointDown = false
    private var pausedForHeat = false
    private var lastPowerNotice: String?

    init(settings: SettingsStore) {
        self.settings = settings
        scanner.onResult = { [weak self] result, frame in
            Task { @MainActor in self?.handle(result, frame) }
        }
        scanner.onProblem = { [weak self] text in
            Task { @MainActor in self?.status = text }
        }
        power.onChange = { [weak self] decision in self?.apply(decision) }
        padConnected = monitor.isConnected
        lastOutputChoice = settings.hapticOutput
        monitor.onEvent = { [weak self] event in self?.controllerEvent(event) }
        haptics.onPadFailure = { [weak self] in
            Task { @MainActor in self?.padHapticsFailed() }
        }
        updateRoute()
        settings.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                Task { @MainActor in self?.settingsChanged() }
            }
            .store(in: &cancellables)
    }

    // MARK: - Start / stop

    func toggle() {
        isRunning ? stop() : start()
    }

    func start() {
        start(forceCalibration: false)
    }

    /// Runs the calibration phase again. Starts scanning first if needed.
    func recalibrate() {
        if isRunning {
            beginCalibration()
        } else {
            start(forceCalibration: true)
        }
    }

    func start(forceCalibration: Bool) {
        guard !isRunning else { return }
        guard DepthScanner.isSupported else {
            status = "This device has no LiDAR Scanner, so Lidanav cannot measure depth."
            speech.announce(status)
            return
        }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            break
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { granted in
                Task { @MainActor [weak self] in
                    if granted { self?.start(forceCalibration: forceCalibration) } else { self?.cameraDenied() }
                }
            }
            return
        default:
            cameraDenied()
            return
        }

        resetFilters()
        power.hapticStyle = settings.hapticStyle
        scanner.settings = settings.scanSettings
        padFailed = false
        updateRoute()
        do {
            try haptics.start(tones: settings.tonesEnabled)
        } catch {
            status = "Vibration could not start: \(error.localizedDescription)"
        }
        power.start()
        scanner.start()
        UIApplication.shared.isIdleTimerDisabled = true   // keep the screen awake while scanning
        isRunning = true
        status = "Starting"
        haptics.confirm()
        if forceCalibration || settings.floorCalibration == nil || settings.calibrateEachStart {
            beginCalibration()
        } else {
            phase = .scanning
            speech.announce("Started. \(settings.mode.spokenName).\(padStartNote)")
        }
    }

    // MARK: - Calibration

    private func beginCalibration() {
        phase = .calibrating
        calibrator.reset()
        calibrationSpeech.reset()
        calibrationStarted = nil
        haptics.update(HapticController.State())
        var s = settings.scanSettings
        s.cane.matchPhoneTilt = true   // sample the floor straight along the camera while calibrating
        scanner.settings = s
        status = "Calibrating"
        speech.notice("Calibrating. Hold the phone the way you usually do when walking, at your usual height and tilt, pointing at the floor a metre or two ahead. Stand still.")
    }

    private func finishCalibration(_ result: FloorCalibration?) {
        if let result {
            settings.floorCalibration = result
        }
        scanner.settings = settings.scanSettings
        resetFilters()
        phase = .scanning
        haptics.confirm()
        if result == nil {
            speech.notice("Calibration didn't finish, so Lidanav will find the floor by itself. You can recalibrate from Settings or the Recalibrate button.")
        }
    }

    private func handleCalibration(_ result: ScanResult, _ frame: FrameStatus) {
        let now = frame.timestamp
        if calibrationStarted == nil { calibrationStarted = now }
        let tip = result.tip
        let feedback = calibrator.update(tiltDegrees: frame.tiltDegrees,
                                         yawRateDegreesPerSecond: frame.yawRateDegreesPerSecond,
                                         floorBelowPhone: tip?.floorBelowPhone,
                                         floorConfidence: tip?.floorConfidence ?? 0,
                                         now: now)
        // Give the first instructions a moment before any correction is spoken.
        if now - (calibrationStarted ?? now) >= 2.5 || feedback.kind >= 4,
           let phrase = calibrationSpeech.phrase(for: feedback, now: now, requiredSeconds: calibrator.requiredSeconds) {
            if case .done = feedback {
                speech.notice(phrase + " Scanning.")
            } else {
                speech.notice(phrase)
            }
        }
        if now - lastStatusUpdate >= 0.25 {
            lastStatusUpdate = now
            if case let .holdStill(progress) = feedback {
                status = "Calibrating, \(Int((progress * 100).rounded())) percent. Hold still."
            } else {
                status = "Calibrating. " + feedback.prompt
            }
        }
        if case let .done(cal) = feedback {
            finishCalibration(cal)
            status = "Calibrated, phone height \(cal.spokenHeight)"
        } else if now - (calibrationStarted ?? now) >= calibrationTimeout {
            finishCalibration(nil)
        }
    }

    func stop(announce: Bool = true) {
        guard isRunning else { return }
        scanner.stop()
        haptics.stop()
        power.stop()
        speech.stop()
        UIApplication.shared.isIdleTimerDisabled = false
        isRunning = false
        phase = .idle
        pausedForHeat = false
        status = "Stopped"
        if announce { speech.announce("Stopped.") }
    }

    func cycleMode() {
        settings.mode = settings.mode.next
        haptics.confirm()
        speech.announce(settings.mode.spokenName)
    }

    private func cameraDenied() {
        status = "Camera access is off. Turn it on in the Settings app, Lidanav, Camera."
        speech.announce(status)
    }

    // MARK: - DualSense

    /// The controller settings as the haptics engine wants them.
    var padConfig: DualSenseHaptics.Config {
        var config = DualSenseHaptics.Config()
        config.planner = PadPlanner(directional: settings.padDirectional, intensity: Float(settings.padIntensity))
        config.triggersEnabled = settings.padTriggers
        config.lightBarEnabled = settings.padLightBar
        return config
    }

    private func updateRoute() {
        let available = monitor.isConnected && !padFailed
        currentRoute = HapticRouting.route(choice: settings.hapticOutput, controllerAvailable: available)
        if padConnected != monitor.isConnected { padConnected = monitor.isConnected }
        haptics.configure(route: currentRoute, controller: monitor.controller, config: padConfig)
    }

    private func controllerEvent(_ event: ControllerMonitor.Event) {
        switch event {
        case .connected:
            padFailed = false
            updateRoute()
            speech.announce(PadSpeech.connected(choice: settings.hapticOutput, level: monitor.batteryLevel,
                                                state: monitor.batteryState))
            haptics.confirm()
        case .disconnected:
            updateRoute()
            speech.announce(PadSpeech.disconnected(choice: settings.hapticOutput))
        }
    }

    private func padHapticsFailed() {
        guard !padFailed else { return }
        padFailed = true
        updateRoute()
        speech.announce(PadSpeech.hapticsStopped)
    }

    /// When the output is changed to DualSense but none is connected, say the phone is being used.
    private func announceOutputChoiceIfNeeded() {
        let choice = settings.hapticOutput
        defer { lastOutputChoice = choice }
        guard lastOutputChoice != nil, lastOutputChoice != choice else { return }
        if HapticRouting.isFallback(choice: choice, controllerAvailable: monitor.isConnected && !padFailed) {
            speech.announce("No DualSense connected. Using iPhone vibration until it connects.")
        } else if choice == .iPhone {
            speech.announce("Haptics from the iPhone.")
        } else if choice == .dualSense {
            speech.announce("Haptics from the DualSense.")
        } else {
            speech.announce("Haptics from the iPhone and the DualSense.")
        }
    }

    private var padStartNote: String {
        guard currentRoute.controller else { return "" }
        var text = " Using the DualSense."
        if let battery = monitor.batterySpeech, battery.hasPrefix("Battery low") {
            text += " \(battery)."
        }
        return text
    }

    /// One line for Settings, for example "DualSense connected. Battery 80 percent".
    func padSummary() -> String {
        guard monitor.isConnected else { return "No DualSense connected" }
        var text = "DualSense connected"
        if let battery = monitor.batterySpeech { text += ". \(battery)" }
        if padFailed { text += ". Its vibration stopped, so the iPhone is being used" }
        return text
    }

    func speakPadBattery() {
        if !monitor.isConnected {
            speech.announce("No DualSense connected.")
        } else if let battery = monitor.batterySpeech {
            speech.announce("DualSense. \(battery).")
        } else {
            speech.announce("The DualSense didn't report its battery.")
        }
    }

    /// A separate output for the haptic test screen, set up like the live one.
    func makeTestRouter() -> HapticRouter {
        let router = HapticRouter()
        let available = monitor.isConnected && !padFailed
        router.configure(route: HapticRouting.route(choice: settings.hapticOutput, controllerAvailable: available),
                         controller: monitor.controller, config: padConfig)
        return router
    }

    // MARK: - Settings and power

    private func settingsChanged() {
        // objectWillChange fires before the value changes; read it on the next run loop pass.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let newSettings = self.settings.scanSettings
            if newSettings.mode != self.scanner.settings.mode { self.resetFilters() }
            self.power.hapticStyle = self.settings.hapticStyle
            if self.phase != .calibrating { self.scanner.settings = newSettings }
            self.spoken.minimumInterval = self.settings.speechInterval
            self.spoken.repeatInterval = max(self.settings.speechInterval * 3, 6)
            self.updateRoute()
            self.announceOutputChoiceIfNeeded()
            if self.isRunning, self.hapticsTonesMismatch() {
                self.haptics.restartPhone(tones: self.settings.tonesEnabled)
            }
        }
    }

    private var hapticsTones: Bool?
    private func hapticsTonesMismatch() -> Bool {
        defer { hapticsTones = settings.tonesEnabled }
        return hapticsTones != nil && hapticsTones != settings.tonesEnabled
    }

    private func apply(_ decision: PowerDecision) {
        scanner.analysisRate = max(1, decision.analysisRate)
        if let notice = decision.notice, notice != lastPowerNotice {
            speech.notice(notice)
        }
        lastPowerNotice = decision.notice
        if decision.mustPause, isRunning {
            pausedForHeat = true
            scanner.stop()
            haptics.update(HapticController.State())
            status = "Paused, phone too hot"
        } else if pausedForHeat, !decision.mustPause, isRunning {
            pausedForHeat = false
            scanner.start()
            speech.notice("Phone has cooled down. Scanning again.")
        }
    }

    private func resetFilters() {
        smoother.reset()
        spoken.reset()
        dropDebounce.reset()
        headDebounce.reset()
        noDepth.reset()
        caneMapper.reset()
        sweep.reset()
        currentPan = 0
        caneMapper.floorCalibration = settings.floorCalibration
        caneMapper.calibration = settings.caneCalibration
        caneMapper.technique = settings.sweepTechnique
        caneMapper.strength = Float(settings.hapticStrength)
        caneMapper.textureOptions = settings.textureOptions
        surfaceSpeech.reset()
        wasDropOff = false
        wasHead = false
        wasWarning = false
        lowLightSince = nil
        saidLowLight = false
        notPointedDownSince = nil
        saidPointDown = false
        hapticsTones = settings.tonesEnabled
    }

    // MARK: - Per frame

    private func handle(_ result: ScanResult, _ frame: FrameStatus) {
        guard isRunning, !pausedForHeat else { return }
        if phase == .calibrating {
            handleCalibration(result, frame)
            return
        }
        let now = frame.timestamp
        currentPan = sweep.update(yawRate: frame.yawRateDegreesPerSecond, now: now)
        caneMapper.floorCalibration = settings.floorCalibration
        caneMapper.calibration = settings.caneCalibration
        caneMapper.technique = settings.sweepTechnique
        caneMapper.strength = Float(settings.hapticStrength)
        caneMapper.textureOptions = settings.textureOptions
        let mapper = HapticMapper(range: Float(settings.range), strength: Float(settings.hapticStrength))

        let warning = noDepth.update(noDepth: result.noDepth, now: now)
        let distance = smoother.update(result.mainDistance)
        let dropOff = settings.mode == .dropOff && dropDebounce.update(result.dropOff?.isDropOff ?? false)
        let head = settings.headHeightEnabled && headDebounce.update(result.headAlert)

        if settings.hapticStyle == .cane {
            handleCane(result: result, frame: frame, now: now, warning: warning, distance: distance,
                       dropOff: dropOff, head: head, mapper: mapper)
        } else {
            handleClassic(result: result, now: now, warning: warning, distance: distance,
                          dropOff: dropOff, head: head, mapper: mapper)
        }

        checkLowLight(frame, now: now)
        checkPointDown(result, now: now)
    }

    private func handleClassic(result: ScanResult, now: TimeInterval, warning: Bool, distance: Float?,
                               dropOff: Bool, head: Bool, mapper: HapticMapper) {
        var state = HapticController.State()
        state.style = .classic
        state.warning = warning
        state.dropOff = dropOff
        state.headAlert = head
        state.cue = mapper.cue(for: distance)
        state.closeness = state.cue.closeness
        haptics.update(state)

        if dropOff && !wasDropOff {
            if case let .dropOff(d, _) = result.dropOff {
                speech.notice("Drop-off, \(SpokenDistance.phrase(for: Float(d)))")
            } else {
                speech.notice("Drop-off")
            }
        } else if head && !wasHead {
            speech.notice("Head height")
        } else if warning && !wasWarning {
            speech.notice("No depth")
        } else if settings.speechEnabled, !warning, !dropOff, !head {
            if let phrase = spoken.phraseIfDue(distance: distance.flatMap { $0 < mapper.range ? $0 : nil }, now: now) {
                speech.sayDistance(phrase)
            }
        }
        wasDropOff = dropOff
        wasHead = head
        wasWarning = warning

        if now - lastStatusUpdate >= 0.25 {
            lastStatusUpdate = now
            if warning {
                status = "No depth. Point at nearby surfaces, or move out of bright sun."
            } else if dropOff {
                status = "Drop-off ahead"
            } else if head {
                status = "Head-height obstacle"
            } else if settings.mode == .dropOff, result.dropOff == .notPointedDown {
                status = "Tilt the phone down towards the ground"
            } else if let d = distance, d < mapper.range {
                status = SpokenDistance.phrase(for: d)
            } else {
                status = "Clear"
            }
        }
    }

    private func handleCane(result: ScanResult, frame: FrameStatus, now: TimeInterval, warning: Bool,
                            distance: Float?, dropOff: Bool, head: Bool, mapper: HapticMapper) {
        let sample = result.tip ?? CaneTipSample.empty(
            length: settings.caneCalibration.length,
            expected: settings.caneCalibration.length,
            projection: TipProjection(viewX: 0.5, viewY: 0.5, inFieldOfView: false,
                                      rayDegreesBelowHorizon: frame.tiltDegrees, extraPitchDegrees: 0))
        let cal = settings.caneCalibration
        let reach = cal.length * Float(cos(cal.usedAngle(cameraTiltDegrees: frame.tiltDegrees) * .pi / 180))
        let motion = TipMotion.estimate(headingDegrees: frame.headingDegrees,
                                        yawRateDegreesPerSecond: frame.yawRateDegreesPerSecond, reach: reach,
                                        walkingLateral: frame.walkingLateral, walkingForward: frame.walkingForward)
        let feel = caneMapper.update(sample: sample, yawRateDegreesPerSecond: frame.yawRateDegreesPerSecond,
                                     now: now, motion: motion)

        var state = HapticController.State()
        state.style = .cane
        state.warning = warning && feel.contact == .none
        state.headAlert = head
        state.cane = feel
        state.pan = currentPan
        state.closeness = PadProximity.caneCloseness(hitDistance: sample.hitDistance,
                                                     expectedDistance: sample.expectedDistance,
                                                     range: mapper.range, contact: feel.contact)
        // In drop-off scan mode, a confirmed kerb still uses the cane fall-and-thud language,
        // which the mapper already produces from the tip sample. The classic double buzz is not used.
        haptics.update(state)

        if feel.event == .clack {
            speech.notice("Obstacle")
        } else if feel.event == .thud, now - lastDropSpoken >= 3 {
            lastDropSpoken = now
            speech.notice("Drop-off")
        } else if feel.event == .bump, now - lastStepSpoken >= 3 {
            lastStepSpoken = now
            speech.notice("Step up")
        } else if feel.event == .thud || feel.event == .bump {
            // Felt, but spoken recently: don't repeat the word.
        } else if head && !wasHead {
            speech.notice("Head height")
        } else if warning && feel.contact == .none && !wasWarning {
            speech.notice("No depth")
        } else if settings.speakSurfaces, feel.event == .none, !head, feel.contact == .sliding,
                  let phrase = surfaceSpeech.phraseIfDue(kind: feel.texture.kind, now: now) {
            speech.sayDistance(phrase)
        } else if settings.speechEnabled, feel.event == .none, !head, feel.contact == .sliding || feel.contact == .none {
            if let phrase = spoken.phraseIfDue(distance: sample.hitDistance.flatMap { $0 < mapper.range ? $0 : nil }, now: now) {
                speech.sayDistance(phrase)
            }
        }
        wasDropOff = feel.contact == .falling
        wasHead = head
        wasWarning = warning && feel.contact == .none

        if now - lastStatusUpdate >= 0.25 {
            lastStatusUpdate = now
            if head {
                status = "Head-height obstacle"
            } else if warning, feel.contact == .none {
                status = "No depth. Point at nearby surfaces, or move out of bright sun."
            } else if settings.mode == .dropOff, result.dropOff == .notPointedDown, feel.contact == .none {
                status = "Tilt the phone down towards the ground"
            } else if !sample.projection.inFieldOfView, feel.contact == .none, frame.tiltDegrees < 15 {
                status = "Tilt the phone down so the cane tip is in view"
            } else {
                switch feel.contact {
                case .falling:
                    status = "Drop-off"
                case .obstacle:
                    status = "Against an obstacle"
                case .sliding:
                    if feel.texture.kind != .unknown, settings.surfaceTextures || settings.speakSurfaces {
                        status = "On: \(feel.texture.kind.spokenName)"
                    } else {
                        status = feel.roughness >= 0.4 ? "Sliding on a rough surface" : "Sliding on a smooth surface"
                    }
                case .none:
                    if let d = sample.hitDistance, d < mapper.range {
                        status = SpokenDistance.phrase(for: d)
                    } else {
                        status = "Clear"
                    }
                }
            }
        }
    }

    private func checkLowLight(_ frame: FrameStatus, now: TimeInterval) {
        // LiDAR works in the dark, but motion tracking and some depth confidence get worse.
        guard let lux = frame.ambientIntensity else { return }
        if lux < 40 {
            if lowLightSince == nil { lowLightSince = now }
            if !saidLowLight, now - (lowLightSince ?? now) > 3 {
                saidLowLight = true
                speech.notice("Low light. Depth may be less reliable.")
            }
        } else {
            lowLightSince = nil
            if lux > 120 { saidLowLight = false }
        }
    }

    private func checkPointDown(_ result: ScanResult, now: TimeInterval) {
        guard settings.mode == .dropOff else { return }
        if result.dropOff == .notPointedDown {
            if notPointedDownSince == nil { notPointedDownSince = now }
            if !saidPointDown, now - (notPointedDownSince ?? now) > 2 {
                saidPointDown = true
                speech.notice("Tilt the phone down towards the ground ahead.")
            }
        } else {
            notPointedDownSince = nil
            saidPointDown = false
        }
    }
}
