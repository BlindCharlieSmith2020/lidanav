import CoreHaptics
import GameController
import LidanavCore
import QuartzCore

/// Plays the cane's vibration language on a PS5 DualSense controller, using only Apple's GameController
/// and Core Haptics frameworks.
///
/// What this does and doesn't have access to (see README, "Using a DualSense"):
/// - Apple gives each handle's actuator as a Core Haptics engine (left handle, right handle, both). It plays
///   haptic events with intensity and sharpness. It does not give raw audio-waveform haptics like a PS5 game.
/// - The adaptive triggers have their own calls (feedback, weapon, vibration).
/// - All the decisions (which handle, how strong, which trigger effect) are made in LidanavCore's planners,
///   which are tested without hardware. This class only plays what they return.
final class DualSenseHaptics {
    struct Config: Equatable {
        var planner = PadPlanner()
        var triggersEnabled = true
        var lightBarEnabled = true
    }

    /// Called on the haptics queue when the controller's engines can't be brought back after an interruption.
    var onFailure: (() -> Void)?

    private enum Slot: Hashable { case left, right, both }

    private let queue = DispatchQueue(label: "nz.charlie.lidanav.dualsense", qos: .userInteractive)
    private var controller: GCController?
    private var config = Config()
    private var running = false
    private var engines: [Slot: CHHapticEngine] = [:]
    private var rumble: [Slot: CHHapticAdvancedPatternPlayer] = [:]
    private var rumbleOn: [Slot: Bool] = [:]
    private var lastSent: [Slot: PadLevel] = [:]
    private var lastSentTime: [Slot: Double] = [:]
    private var timer: DispatchSourceTimer?
    private var state = HapticController.State()
    private var restartFailures = 0

    private var tapScheduler = TapScheduler()
    private var tickScheduler = TapScheduler()
    private var tickIndex = 0
    private var lastCaneEventSeq: UInt64 = 0
    private var lastRidgeSeq: UInt64 = 0
    private var groove = GrooveClicker()
    private var lastTickTime: Double?
    private var lastPriority: Double = -1_000
    private var lastHead: Double = 0
    private var lastWarning: Double = 0
    private var lastDropOff: Double = 0

    private var triggerPlanner = TriggerPlanner()
    private var triggerThrottle = TriggerThrottle()
    private var lastLight: PadLightColor?
    private var lastLightTime: Double = 0
    private var originalLight: GCColor?

    private let headRepeat = 0.7
    private let warningRepeat = 2.0
    private let classicHeadRepeat = 0.6
    private let classicDropRepeat = 0.8
    /// Minimum seconds between two parameter updates to the same handle. About 60 per second is plenty,
    /// and fewer messages over Bluetooth means less delay for the events that matter.
    private let parameterInterval = 0.016

    // MARK: - Lifecycle

    /// Points at the DualSense to use, or nil when it's gone. Safe to call at any time.
    func attach(_ controller: GCController?) {
        queue.async {
            guard self.controller !== controller else { return }
            let wasRunning = self.running
            if wasRunning { self.teardown() }
            self.controller = controller
            if wasRunning, controller != nil { _ = self.bringUp() }
        }
    }

    func setConfig(_ new: Config) {
        queue.async {
            self.config = new
            self.triggerPlanner.enabled = new.triggersEnabled
            if !new.lightBarEnabled { self.restoreLight() }
        }
    }

    /// Creates the engines and starts the 100 Hz loop. Returns false if there's no controller or its haptics can't start.
    @discardableResult
    func start() -> Bool {
        queue.sync {
            guard !running else { return true }
            return bringUp()
        }
    }

    func stop() {
        queue.sync {
            guard running else { return }
            teardown()
        }
    }

    func update(_ newState: HapticController.State) {
        queue.async { self.state = newState }
    }

    func confirm() {
        queue.async { self.play(self.config.planner.confirm()) }
    }

    private func bringUp() -> Bool {
        guard let controller, let haptics = controller.haptics else { return false }
        let supported = haptics.supportedLocalities
        func make(_ locality: GCHapticsLocality) -> CHHapticEngine? {
            supported.contains(locality) ? haptics.createEngine(withLocality: locality) : nil
        }
        var made: [Slot: CHHapticEngine] = [:]
        made[.left] = make(.leftHandle)
        made[.right] = make(.rightHandle)
        made[.both] = make(.handles) ?? make(.default) ?? make(.all)
        // Without separate handles, left and right collapse into the combined engine and direction is lost.
        if made[.left] == nil || made[.right] == nil {
            made[.left] = nil
            made[.right] = nil
        }
        guard !made.isEmpty else { return false }

        for (slot, engine) in made {
            engine.playsHapticsOnly = true
            engine.isAutoShutdownEnabled = false
            engine.stoppedHandler = { [weak self] reason in
                self?.queue.async { self?.engineStopped(slot, reason: reason) }
            }
            engine.resetHandler = { [weak self] in
                self?.queue.async { self?.engineReset(slot) }
            }
            do {
                try engine.start()
            } catch {
                for (_, e) in made { e.stoppedHandler = { _ in }; e.resetHandler = {}; e.stop(completionHandler: nil) }
                return false
            }
        }
        engines = made
        for slot in rumbleSlots {
            rumble[slot] = try? makeRumblePlayer(slot)
            rumbleOn[slot] = false
        }
        running = true
        restartFailures = 0
        tapScheduler.reset()
        tickScheduler.reset()
        tickIndex = 0
        lastCaneEventSeq = 0
        triggerPlanner = TriggerPlanner(enabled: config.triggersEnabled)
        triggerThrottle.reset()
        lastLight = nil
        originalLight = controller.light?.color

        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: .milliseconds(10), leeway: .milliseconds(2))
        timer.setEventHandler { [weak self] in self?.tick() }
        timer.resume()
        self.timer = timer
        return true
    }

    private func teardown() {
        running = false
        timer?.cancel()
        timer = nil
        // Hand the triggers and the light back first, in case the engines are slow to stop.
        resetTriggers()
        restoreLight()
        for (_, player) in rumble { try? player.stop(atTime: CHHapticTimeImmediate) }
        for (_, engine) in engines {
            engine.stoppedHandler = { _ in }
            engine.resetHandler = {}
            engine.stop(completionHandler: nil)
        }
        engines = [:]
        rumble = [:]
        rumbleOn = [:]
        lastSent = [:]
        state = HapticController.State()
    }

    // MARK: - Interruptions

    private func engineStopped(_ slot: Slot, reason: CHHapticEngine.StoppedReason) {
        rumbleOn[slot] = false
        guard running else { return }
        // The controller disconnecting also stops its engines. The disconnect notification handles that,
        // so there's nothing to restart if it's no longer connected.
        guard isStillConnected else { return }
        if reason == .engineDestroyed { return }
        restart(slot)
    }

    private var isStillConnected: Bool {
        guard let controller else { return false }
        return GCController.controllers().contains { $0 === controller }
    }

    private func engineReset(_ slot: Slot) {
        guard running else { return }
        restart(slot)
    }

    private func restart(_ slot: Slot) {
        guard let engine = engines[slot] else { return }
        do {
            try engine.start()
            if rumbleSlots.contains(slot) {
                rumble[slot] = try makeRumblePlayer(slot)
                rumbleOn[slot] = false
                lastSent[slot] = nil
            }
            restartFailures = 0
        } catch {
            restartFailures += 1
            if !isStillConnected { return }
            if restartFailures >= 3 {
                running = false
                let report = onFailure
                DispatchQueue.main.async { report?() }
            } else {
                queue.asyncAfter(deadline: .now() + 0.2) { [weak self] in
                    guard let self, self.running else { return }
                    self.restart(slot)
                }
            }
        }
    }

    // MARK: - Slots

    /// The engines that hold a steady rumble: left and right, or the combined engine alone.
    private var rumbleSlots: [Slot] {
        engines[.left] != nil && engines[.right] != nil ? [.left, .right] : [.both]
    }

    private var hasSeparateHandles: Bool { engines[.left] != nil && engines[.right] != nil }

    private func targets(for locality: PadLocality) -> [Slot] {
        switch locality {
        case .leftHandle: return engines[.left] != nil ? [.left] : [.both]
        case .rightHandle: return engines[.right] != nil ? [.right] : [.both]
        case .bothHandles:
            if engines[.both] != nil { return [.both] }
            return [.left, .right].filter { engines[$0] != nil }
        }
    }

    // MARK: - Tick

    private func tick() {
        guard running else { return }
        let now = CACurrentMediaTime()
        let s = state
        updateTriggersAndLight(s, now: now)
        if s.style == .cane {
            tickCane(s, now: now)
        } else {
            tickClassic(s, now: now)
        }
    }

    private func tickCane(_ s: HapticController.State, now: Double) {
        let planner = config.planner
        let dt = lastTickTime.map { now - $0 } ?? 0.01
        lastTickTime = now
        if s.headAlert || s.warning || s.cane.contact == .obstacle || s.cane.contact == .falling {
            lastPriority = now
        }
        if s.headAlert, now - lastHead >= headRepeat {
            lastHead = now
            stopRumble()
            tickScheduler.reset()
            play(planner.headAlert())
            return
        }
        if s.headAlert, now - lastHead < 0.22 { return }

        if s.warning, s.cane.contact == .none {
            stopRumble()
            tickScheduler.reset()
            if now - lastWarning >= warningRepeat {
                lastWarning = now
                play(planner.warning())
            }
            return
        }

        if s.cane.event != .none, s.cane.eventSequence != lastCaneEventSeq {
            lastCaneEventSeq = s.cane.eventSequence
            play(planner.pulses(for: s.cane.event, hardness: s.cane.hardness, pan: s.pan))
            if s.cane.event != .sweepTap { lastPriority = now }
        }

        // 1.4 texture layer, quiet just after any warning.
        let tex = s.cane.texture
        let textureAllowed = now - lastPriority >= TexturePriority.quietAfterWarning && s.cane.contact == .sliding
        if tex.ridgeSequence != lastRidgeSeq {
            lastRidgeSeq = tex.ridgeSequence
            if textureAllowed, let kind = tex.ridge {
                play(planner.ridge(kind, strength: tex.ridgeStrength, pan: s.pan))
            }
        }
        if textureAllowed, groove.update(rate: tex.grooveRate, dt: dt) {
            play([planner.groove(intensity: tex.grooveIntensity, sharpness: tex.grooveSharpness, pan: s.pan)])
        } else if !textureAllowed {
            groove.reset()
        }

        let levels = planner.surface(s.cane.surface, roughness: s.cane.roughness, pan: s.pan, time: now,
                                     kind: tex.kind, alongBuzz: tex.alongBuzz)
        setRumble(levels, now: now)

        if case let .sliding(_, sharpness, interval?, tickIntensity) = s.cane.surface, tickIntensity > 0.04 {
            let texture = PadTexture.classify(roughness: s.cane.roughness)
            let gap = PadTexture.jitteredInterval(interval, texture: texture, index: tickIndex)
            if tickScheduler.shouldTap(now: now, interval: gap) {
                tickIndex &+= 1
                play([planner.tick(index: tickIndex, intensity: tickIntensity, sharpness: min(1, sharpness + 0.2),
                                   texture: texture, pan: s.pan)])
            }
        } else {
            tickScheduler.reset()
        }
    }

    private func tickClassic(_ s: HapticController.State, now: Double) {
        let planner = config.planner
        if s.warning {
            stopRumble()
            tapScheduler.reset()
            if now - lastWarning >= warningRepeat {
                lastWarning = now
                play(planner.warning())
            }
            return
        }
        if s.dropOff {
            stopRumble()
            tapScheduler.reset()
            if now - lastDropOff >= classicDropRepeat {
                lastDropOff = now
                play(planner.classicDoubleBuzz())
            }
            return
        }
        if s.headAlert, now - lastHead >= classicHeadRepeat {
            lastHead = now
            stopRumble()
            tapScheduler.reset()
            play(planner.classicHeadAlert())
            return
        }
        if s.headAlert, now - lastHead < 0.25 { return }

        if s.cue.continuous {
            tapScheduler.reset()
            setRumble(planner.classicContinuous(s.cue), now: now)
            return
        }
        stopRumble()
        if tapScheduler.shouldTap(now: now, interval: s.cue.interval) {
            play(planner.classicTap(s.cue))
        }
    }

    // MARK: - Steady rumble

    private struct EngineMissing: Error {}

    private func makeRumblePlayer(_ slot: Slot) throws -> CHHapticAdvancedPatternPlayer {
        guard let engine = engines[slot] else { throw EngineMissing() }
        // Apple's constant for "keep going until stopped". If a controller refuses it, fall back to a
        // 30 second event that loops, as the iPhone engine does.
        func pattern(duration: TimeInterval) throws -> CHHapticPattern {
            // The event sits at sharpness 0.5, because Core Haptics' sharpness control is additive (-1...1).
            let event = CHHapticEvent(eventType: .hapticContinuous, parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: 1.0),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.5)
            ], relativeTime: 0, duration: duration)
            return try CHHapticPattern(events: [event], parameters: [])
        }
        let player: CHHapticAdvancedPatternPlayer
        do {
            player = try engine.makeAdvancedPlayer(with: pattern(duration: TimeInterval(GCHapticDurationInfinite)))
        } catch {
            player = try engine.makeAdvancedPlayer(with: pattern(duration: 30))
        }
        player.loopEnabled = true
        return player
    }

    private func setRumble(_ levels: PadSurfaceLevels, now: Double) {
        if hasSeparateHandles {
            setRumble(.left, levels.left, now: now)
            setRumble(.right, levels.right, now: now)
        } else {
            // One combined engine: use the stronger of the two.
            let l = levels.left.intensity >= levels.right.intensity ? levels.left : levels.right
            setRumble(.both, l, now: now)
        }
    }

    private func setRumble(_ slot: Slot, _ level: PadLevel, now: Double) {
        guard let player = rumble[slot] else { return }
        if level.intensity <= 0.003 {
            stopRumble(slot)
            return
        }
        if rumbleOn[slot] != true {
            do {
                try player.start(atTime: CHHapticTimeImmediate)
                rumbleOn[slot] = true
            } catch {
                return
            }
            lastSent[slot] = nil
        }
        if let last = lastSent[slot], let t = lastSentTime[slot] {
            let small = abs(last.intensity - level.intensity) < 0.01 && abs(last.sharpness - level.sharpness) < 0.01
            if small || now - t < parameterInterval { return }
        }
        lastSent[slot] = level
        lastSentTime[slot] = now
        try? player.sendParameters([
            CHHapticDynamicParameter(parameterID: .hapticIntensityControl, value: max(0, min(1, level.intensity)), relativeTime: 0),
            CHHapticDynamicParameter(parameterID: .hapticSharpnessControl, value: max(-0.5, min(0.5, level.sharpness - 0.5)), relativeTime: 0)
        ], atTime: CHHapticTimeImmediate)
    }

    private func stopRumble() {
        for slot in rumbleSlots { stopRumble(slot) }
    }

    private func stopRumble(_ slot: Slot) {
        guard rumbleOn[slot] == true else { return }
        try? rumble[slot]?.stop(atTime: CHHapticTimeImmediate)
        rumbleOn[slot] = false
        lastSent[slot] = nil
    }

    // MARK: - One-shot patterns

    /// Plays pulses, one pattern per engine so everything for a handle starts together.
    private func play(_ pulses: [PadPulse]) {
        guard running, !pulses.isEmpty else { return }
        var grouped: [Slot: [PadPulse]] = [:]
        for pulse in pulses {
            for slot in targets(for: pulse.locality) {
                grouped[slot, default: []].append(pulse)
            }
        }
        for (slot, group) in grouped {
            guard let engine = engines[slot] else { continue }
            var events: [CHHapticEvent] = []
            var curves: [CHHapticParameterCurve] = []
            for p in group {
                let parameters = [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: p.intensity),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: p.sharpness)
                ]
                switch p.kind {
                case .transient:
                    events.append(CHHapticEvent(eventType: .hapticTransient, parameters: parameters, relativeTime: p.time))
                case .continuous:
                    events.append(CHHapticEvent(eventType: .hapticContinuous, parameters: parameters,
                                                relativeTime: p.time, duration: max(0.02, p.duration)))
                    if let endI = p.endIntensity, p.intensity > 0.001 {
                        curves.append(CHHapticParameterCurve(parameterID: .hapticIntensityControl, controlPoints: [
                            .init(relativeTime: 0, value: 1),
                            .init(relativeTime: max(0.02, p.duration), value: max(0, min(1, endI / p.intensity)))
                        ], relativeTime: p.time))
                    }
                    if let endS = p.endSharpness {
                        curves.append(CHHapticParameterCurve(parameterID: .hapticSharpnessControl, controlPoints: [
                            .init(relativeTime: 0, value: 0),
                            .init(relativeTime: max(0.02, p.duration), value: max(-1, min(1, endS - p.sharpness)))
                        ], relativeTime: p.time))
                    }
                }
            }
            do {
                let pattern = try CHHapticPattern(events: events, parameterCurves: curves)
                let player = try engine.makePlayer(with: pattern)
                try player.start(atTime: CHHapticTimeImmediate)
            } catch {
                // A dropped pattern isn't worth interrupting for; the stopped and reset handlers recover the engine.
            }
        }
    }

    // MARK: - Triggers and light bar

    private var dualSensePad: GCDualSenseGamepad? {
        controller?.extendedGamepad as? GCDualSenseGamepad
    }

    private func updateTriggersAndLight(_ s: HapticController.State, now: Double) {
        let planned = triggerPlanner.update(now: now, closeness: s.closeness, event: s.cane.event,
                                            eventSequence: s.cane.eventSequence)
        if let send = triggerThrottle.filter(planned, now: now) {
            applyTriggers(send)
        }
        guard config.lightBarEnabled, now - lastLightTime >= 0.2 else { return }
        lastLightTime = now
        let falling = s.cane.contact == .falling || s.dropOff
        let color = PadLightColor.forDistance(closeness: s.closeness, dropOff: falling, noDepth: s.warning)
        if color != lastLight {
            lastLight = color
            controller?.light?.color = GCColor(red: color.red, green: color.green, blue: color.blue)
        }
    }

    private func applyTriggers(_ triggers: PadTriggers) {
        guard let pad = dualSensePad else { return }
        apply(triggers.left, to: pad.leftTrigger)
        apply(triggers.right, to: pad.rightTrigger)
    }

    private func apply(_ plan: TriggerPlan, to trigger: GCDualSenseAdaptiveTrigger) {
        switch plan {
        case .off:
            trigger.setModeOff()
        case let .feedback(start, strength):
            trigger.setModeFeedbackWithStartPosition(start, resistiveStrength: strength)
        case let .weapon(start, end, strength):
            trigger.setModeWeaponWithStartPosition(start, endPosition: end, resistiveStrength: strength)
        case let .vibration(start, amplitude, frequency):
            trigger.setModeVibrationWithStartPosition(start, amplitude: amplitude, frequency: frequency)
        }
    }

    /// Always puts both triggers back to normal, whatever the throttle thinks it sent.
    private func resetTriggers() {
        if let pad = dualSensePad {
            pad.leftTrigger.setModeOff()
            pad.rightTrigger.setModeOff()
        }
        triggerThrottle.reset()
        triggerPlanner.reset()
    }

    private func restoreLight() {
        guard let light = controller?.light, lastLight != nil else { return }
        if let originalLight { light.color = originalLight }
        lastLight = nil
    }

    // MARK: - Haptic test screen

    /// Plays one named sensation, with the trigger effect that goes with it.
    func playDemo(_ demo: HapticDemo) {
        queue.async { [weak self] in
            guard let self, self.running else { return }
            let planner = self.config.planner
            self.stopRumble()
            self.state = HapticController.State()
            switch demo {
            case .smoothFloor:
                // Sweeps from the left handle across to the right, so the panning can be felt.
                self.sweepDemo(.sliding(intensity: 0.45, sharpness: 0.30, tickInterval: nil, tickIntensity: 0), roughness: 0)
            case .roughGround:
                self.sweepDemo(.sliding(intensity: 0.60, sharpness: 0.65, tickInterval: 0.07, tickIntensity: 0.70), roughness: 0.8)
            case .sweepTap:
                self.play(planner.pulses(for: .sweepTap, hardness: 0.6, pan: -0.9))
                self.queue.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                    guard let self else { return }
                    self.play(self.config.planner.pulses(for: .sweepTap, hardness: 0.6, pan: 0.9))
                }
            case .clack:
                self.play(planner.pulses(for: .clack, hardness: 0.9, pan: -0.9))
                self.pressDemo(seconds: 0.8, pan: -0.9)
            case .press:
                self.pressDemo(seconds: 1.2, pan: 0)
            case .dropOff:
                self.play([PadPulse(kind: .continuous, locality: .bothHandles, time: 0, duration: 0.35,
                                    intensity: min(1, 0.50 * planner.intensity), sharpness: 0.15, endIntensity: 0, endSharpness: 0.05)]
                          + planner.pulses(for: .thud, hardness: 0.5, pan: 0).map { var p = $0; p.time += 0.42; return p })
                self.showTrigger(.vibration(start: 0, amplitude: 0.7, frequency: 0.45), seconds: 0.9, after: 0.42)
            case .stepUp:
                self.play(planner.pulses(for: .bump, hardness: 0.5, pan: 0.9))
                self.showTrigger(.weapon(start: 0.15, end: 0.55, strength: 0.7), seconds: 0.5)
            case .headHeight:
                self.play(planner.headAlert())
            case .classicTaps:
                let cues = [(0.0, 0.6, 0.55), (0.35, 0.78, 0.7), (0.58, 0.95, 0.9)]
                self.play(cues.map { PadPulse(kind: .transient, locality: .bothHandles, time: $0.0,
                                              intensity: min(1, Float($0.1) * planner.intensity), sharpness: Float($0.2)) })
            case .noDepth:
                self.play(planner.warning())
            }
        }
    }

    /// Plays one texture preview (1.4), sweeping across the handles.
    func playTexturePreview(_ preview: TexturePreview, scale: Float) {
        queue.async { [weak self] in
            guard let self, self.running else { return }
            self.stopRumble()
            self.state = HapticController.State()
            let k = self.config.planner.intensity
            self.play(preview.pulses(scale: scale, directional: self.config.planner.directional).map {
                var p = $0
                p.intensity = min(1, p.intensity * k)
                p.endIntensity = p.endIntensity.map { min(1, $0 * k) }
                return p
            })
        }
    }

    /// A one-second sweep: left, across, right and back, with the matching texture.
    private func sweepDemo(_ surface: CaneHapticState.Surface, roughness: Float) {
        let start = CACurrentMediaTime()
        let total = 2.4
        func step() {
            queue.asyncAfter(deadline: .now() + 0.02) { [weak self] in
                guard let self, self.running else { return }
                let t = CACurrentMediaTime() - start
                if t >= total {
                    self.state = HapticController.State()
                    return
                }
                var s = HapticController.State()
                s.style = .cane
                s.pan = Float(-cos(t / total * 2 * Double.pi))
                s.cane = CaneHapticState(surface: surface, contact: .sliding, roughness: roughness)
                self.state = s
                step()
            }
        }
        state = HapticController.State()
        step()
    }

    private func pressDemo(seconds: Double, pan: Float) {
        var s = HapticController.State()
        s.style = .cane
        s.pan = pan
        s.closeness = 1
        s.cane = CaneHapticState(surface: .pressing(intensity: 0.85, sharpness: 0.65), contact: .obstacle, hardness: 0.9)
        queue.asyncAfter(deadline: .now() + 0.08) { [weak self] in
            guard let self, self.running else { return }
            self.state = s
            self.queue.asyncAfter(deadline: .now() + seconds) { [weak self] in
                self?.state = HapticController.State()
            }
        }
    }

    private func showTrigger(_ plan: TriggerPlan, seconds: Double, after delay: Double = 0) {
        guard config.triggersEnabled else { return }
        queue.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, self.running else { return }
            self.applyTriggers(PadTriggers(left: .off, right: plan))
            self.queue.asyncAfter(deadline: .now() + seconds) { [weak self] in
                guard let self, self.running else { return }
                self.applyTriggers(.off)
                self.triggerThrottle.reset()
            }
        }
    }
}
