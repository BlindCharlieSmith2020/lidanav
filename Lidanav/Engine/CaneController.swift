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

    let settings: SettingsStore
    private let scanner = DepthScanner()
    private let haptics = HapticController()
    private let speech = SpeechController()
    private let power = PowerMonitor()
    private var cancellables: Set<AnyCancellable> = []

    private var smoother = DistanceSmoother()
    private var spoken = SpokenDistance()
    private var dropDebounce = DropOffDebouncer(window: 4, required: 2)
    private var headDebounce = DropOffDebouncer(window: 3, required: 2)
    private var noDepth = NoDepthMonitor(holdSeconds: 0.7)
    private var lastStatusUpdate: TimeInterval = 0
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
                    if granted { self?.start() } else { self?.cameraDenied() }
                }
            }
            return
        default:
            cameraDenied()
            return
        }

        resetFilters()
        scanner.settings = settings.scanSettings
        do {
            if HapticController.isSupported {
                try haptics.start(tones: settings.tonesEnabled)
            }
        } catch {
            status = "Vibration could not start: \(error.localizedDescription)"
        }
        power.start()
        scanner.start()
        UIApplication.shared.isIdleTimerDisabled = true   // keep the screen awake while scanning
        isRunning = true
        status = "Starting"
        haptics.confirm()
        speech.announce("Started. \(settings.mode.spokenName).")
    }

    func stop(announce: Bool = true) {
        guard isRunning else { return }
        scanner.stop()
        haptics.stop()
        power.stop()
        speech.stop()
        UIApplication.shared.isIdleTimerDisabled = false
        isRunning = false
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

    // MARK: - Settings and power

    private func settingsChanged() {
        // objectWillChange fires before the value changes; read it on the next run loop pass.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let newSettings = self.settings.scanSettings
            if newSettings.mode != self.scanner.settings.mode { self.resetFilters() }
            self.scanner.settings = newSettings
            self.spoken.minimumInterval = self.settings.speechInterval
            self.spoken.repeatInterval = max(self.settings.speechInterval * 3, 6)
            if self.isRunning, self.hapticsTonesMismatch() {
                self.haptics.stop()
                try? self.haptics.start(tones: self.settings.tonesEnabled)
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
        let now = frame.timestamp
        let mapper = HapticMapper(range: Float(settings.range), strength: Float(settings.hapticStrength))

        let warning = noDepth.update(noDepth: result.noDepth, now: now)
        let distance = smoother.update(result.mainDistance)
        let dropOff = settings.mode == .dropOff && dropDebounce.update(result.dropOff?.isDropOff ?? false)
        let head = settings.headHeightEnabled && headDebounce.update(result.headAlert)

        var state = HapticController.State()
        state.warning = warning
        state.dropOff = dropOff
        state.headAlert = head
        state.cue = mapper.cue(for: distance)
        haptics.update(state)

        // Speech: urgent things first, then distances if switched on.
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

        checkLowLight(frame, now: now)
        checkPointDown(result, now: now)

        // Update the on-screen status about 4 times a second.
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
