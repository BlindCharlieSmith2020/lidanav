import AVFoundation
import CoreHaptics
import LidanavCore
import QuartzCore

/// Demo sensations on the haptic test screen. Each one has a spoken name.
enum HapticDemo: String, CaseIterable, Identifiable {
    case smoothFloor, roughGround, sweepTap, clack, press, dropOff, stepUp, headHeight, classicTaps, noDepth

    var id: String { rawValue }

    var spokenName: String {
        switch self {
        case .smoothFloor: return "Smooth floor"
        case .roughGround: return "Rough ground, grass or gravel"
        case .sweepTap: return "Two-point touch tap"
        case .clack: return "Obstacle clack"
        case .press: return "Resting on an obstacle"
        case .dropOff: return "Drop-off, a fall then a thud"
        case .stepUp: return "Step up"
        case .headHeight: return "Head-height warning"
        case .classicTaps: return "Classic cane taps"
        case .noDepth: return "No depth"
        }
    }

    var detail: String {
        switch self {
        case .smoothFloor:
            return "A clear, fine rumble, like the tip sliding on a smooth floor."
        case .roughGround:
            return "A grainier rumble with little ticks, like grass or gravel."
        case .sweepTap:
            return "A crisp tap, like the cane tapping the ground at the end of a sweep."
        case .clack:
            return "A sharp, strong clack, like the tip hitting a hard object, then a short press."
        case .press:
            return "A firm, steady press, like the cane resting against something."
        case .dropOff:
            return "The rumble fades to almost nothing, then a firm thud, like the tip dropping off a kerb."
        case .stepUp:
            return "A bump, like the tip riding up a step."
        case .headHeight:
            return "A distinct double pulse. A cane cannot feel overhangs, so this warning stays separate."
        case .classicTaps:
            return "The original Lidanav 1.0 feel: three taps that get a little faster."
        case .noDepth:
            return "A long, clear buzz that fades. Lidanav cannot see any depth."
        }
    }
}

/// Plays Lidanav's vibration language with Core Haptics.
///
/// Classic style (1.0):
/// - cane taps that get faster and stronger as things get closer,
/// - a continuous buzz when something is very close,
/// - a double buzz for a drop-off,
/// - a quick triple tap for a head-height obstacle,
/// - a long, clear buzz every 2 seconds when there is no usable depth.
///
/// Cane style (1.1):
/// - a strong rolling rumble that changes with the surface,
/// - a clack then a press on an obstacle,
/// - a fall to silence then a firm thud for a drop-off,
/// - a bump for a step up,
/// - a crisp tap at each sweep end in two-point touch,
/// - a distinct double pulse for head-height or overhangs.
/// Optional audio tones follow the same patterns in Classic style.
final class HapticController {
    struct State: Equatable {
        var style: HapticStyle = .classic
        var cue: HapticCue = .silent
        var dropOff = false
        var headAlert = false
        var warning = false
        var cane = CaneHapticState.idle
        /// Where the cane is in its sweep, -1 (left) ... 1 (right). Only the DualSense uses it, for direction.
        var pan: Float = 0
        /// 0 (nothing in range) ... 1 (against it). Only the DualSense uses it, for the triggers and light bar.
        var closeness: Float = 0
    }

    static var isSupported: Bool { CHHapticEngine.capabilitiesForHardware().supportsHaptics }

    private let queue = DispatchQueue(label: "nz.charlie.lidanav.haptics", qos: .userInteractive)
    private var engine: CHHapticEngine?
    private var continuousPlayer: CHHapticAdvancedPatternPlayer?
    private var continuousRunning = false
    private var timer: DispatchSourceTimer?
    private var state = State()
    private var tonesEnabled = false
    private var scheduler = TapScheduler()
    private var textureScheduler = TapScheduler()
    private var lastDropOff: Double = 0
    private var lastHead: Double = 0
    private var lastWarning: Double = 0
    private var lastCaneEventSeq: UInt64 = 0
    // 1.4 texture layer.
    private var lastRidgeSeq: UInt64 = 0
    private var groove = GrooveClicker()
    private var lastTickTime: Double?
    private var lastPriority: Double = -1_000
    private var textureTickIndex = 0

    private let dropOffRepeat = 0.8
    private let classicHeadRepeat = 0.6
    private let caneHeadRepeat = 0.7
    private let warningRepeat = 2.0

    func start(tones: Bool) throws {
        try queue.sync {
            tonesEnabled = tones
            try configureAudioSession()
            let engine = try CHHapticEngine()
            engine.playsHapticsOnly = !tones
            engine.isAutoShutdownEnabled = false
            engine.stoppedHandler = { [weak self] _ in
                self?.queue.async { self?.continuousRunning = false }
            }
            engine.resetHandler = { [weak self] in
                // The haptic server restarted (for example after an audio interruption).
                self?.queue.async {
                    guard let self, let engine = self.engine else { return }
                    try? engine.start()
                    self.continuousPlayer = try? self.makeContinuousPlayer(engine)
                    self.continuousRunning = false
                }
            }
            try engine.start()
            self.engine = engine
            continuousPlayer = try makeContinuousPlayer(engine)
            scheduler.reset()
            textureScheduler.reset()
            lastCaneEventSeq = 0
            lastRidgeSeq = 0
            groove.reset()
            lastTickTime = nil

            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.schedule(deadline: .now(), repeating: .milliseconds(10), leeway: .milliseconds(2))
            timer.setEventHandler { [weak self] in self?.tick() }
            timer.resume()
            self.timer = timer
        }
    }

    func stop() {
        queue.sync {
            timer?.cancel()
            timer = nil
            try? continuousPlayer?.stop(atTime: CHHapticTimeImmediate)
            continuousRunning = false
            engine?.stop(completionHandler: nil)
            engine = nil
            continuousPlayer = nil
            state = State()
        }
    }

    func update(_ newState: State) {
        queue.async { self.state = newState }
    }

    /// A single confirmation tap (used for start/stop and mode changes).
    func confirm() {
        queue.async { [weak self] in
            guard let self else { return }
            self.play(events: [self.transient(at: 0, intensity: 0.9, sharpness: 0.5)])
        }
    }

    /// Plays one named sensation for the haptic test screen, and stops any continuous rumble first.
    func playDemo(_ demo: HapticDemo) {
        queue.async { [weak self] in
            guard let self else { return }
            self.stopContinuous()
            self.playDemoPattern(demo)
        }
    }

    /// Plays one texture preview (1.4). `scale` is texture strength times vibration strength.
    func playTexturePreview(_ preview: TexturePreview, scale: Float) {
        queue.async { [weak self] in
            guard let self else { return }
            self.stopContinuous()
            self.playPulses(preview.pulses(scale: scale, directional: false))
        }
    }

    /// Plays planner pulses on the phone (handles are ignored), with intensity and sharpness curves.
    private func playPulses(_ pulses: [PadPulse]) {
        var events: [CHHapticEvent] = []
        var curves: [CHHapticParameterCurve] = []
        for p in pulses {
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
            }
        }
        play(events: events, curves: curves)
    }

    // MARK: - Tick

    private func tick() {
        guard engine != nil else { return }
        let now = CACurrentMediaTime()
        let s = state
        if s.style == .cane {
            tickCane(s, now: now)
        } else {
            tickClassic(s, now: now)
        }
    }

    private func tickClassic(_ s: State, now: Double) {
        if s.warning {
            stopContinuous()
            scheduler.reset()
            if now - lastWarning >= warningRepeat {
                lastWarning = now
                playWarning()
            }
            return
        }
        if s.dropOff {
            stopContinuous()
            scheduler.reset()
            if now - lastDropOff >= dropOffRepeat {
                lastDropOff = now
                playClassicDoubleBuzz()
            }
            return
        }
        if s.headAlert, now - lastHead >= classicHeadRepeat {
            lastHead = now
            stopContinuous()
            scheduler.reset()
            playClassicHeadAlert()
            return
        }
        if s.headAlert, now - lastHead < 0.25 {
            return
        }

        if s.cue.continuous {
            scheduler.reset()
            runContinuous(intensity: s.cue.intensity, sharpness: s.cue.sharpness)
            return
        }
        stopContinuous()
        if scheduler.shouldTap(now: now, interval: s.cue.interval) {
            playTap(s.cue)
        }
    }

    private func tickCane(_ s: State, now: Double) {
        let dt = lastTickTime.map { now - $0 } ?? 0.01
        lastTickTime = now
        if s.headAlert || s.warning || s.cane.contact == .obstacle || s.cane.contact == .falling {
            lastPriority = now
        }
        // Head-height stays a separate double pulse, because a cane cannot feel overhangs.
        if s.headAlert, now - lastHead >= caneHeadRepeat {
            lastHead = now
            stopContinuous()
            textureScheduler.reset()
            playHeadDoublePulse()
            return
        }
        if s.headAlert, now - lastHead < 0.22 {
            return
        }

        if s.warning, s.cane.contact == .none {
            stopContinuous()
            textureScheduler.reset()
            if now - lastWarning >= warningRepeat {
                lastWarning = now
                playWarning()
            }
            return
        }

        if s.cane.event != .none, s.cane.eventSequence != lastCaneEventSeq {
            lastCaneEventSeq = s.cane.eventSequence
            playCaneEvent(s.cane.event, hardness: s.cane.hardness)
            if s.cane.event != .sweepTap { lastPriority = now }
        }

        // Texture layer: never within a moment of a warning, an obstacle, a step or a drop-off.
        let tex = s.cane.texture
        let textureAllowed = now - lastPriority >= TexturePriority.quietAfterWarning && s.cane.contact == .sliding
        if tex.ridgeSequence != lastRidgeSeq {
            lastRidgeSeq = tex.ridgeSequence
            if textureAllowed, let kind = tex.ridge {
                playPulses(TexturePulses.ridge(kind, strength: tex.ridgeStrength))
            }
        }
        if textureAllowed, groove.update(rate: tex.grooveRate, dt: dt) {
            play(events: [transient(at: 0, intensity: tex.grooveIntensity, sharpness: tex.grooveSharpness)])
        } else if !textureAllowed {
            groove.reset()
        }

        switch s.cane.surface {
        case .silence:
            stopContinuous()
            textureScheduler.reset()
        case .falling:
            // Near silence while the tip drops, so the thud afterwards is clear.
            runContinuous(intensity: 0.03, sharpness: 0.05)
            textureScheduler.reset()
        case .sliding(let intensity, let sharpness, let tickInterval, let tickIntensity):
            let profile = SurfaceFeelProfile.profile(for: tex.kind)
            let mod = tex.kind == .unknown ? (intensity: Float(1), sharpness: Float(0))
                : PadTexture.modulation(profile.pad, time: now)
            runContinuous(intensity: intensity * (1 + 0.6 * tex.alongBuzz) * mod.intensity,
                          sharpness: sharpness + 0.15 * tex.alongBuzz + mod.sharpness)
            let gap = tickInterval.map { base -> Double in
                tex.irregularity > 0 ? (profile.tickGap(index: textureTickIndex) ?? base) : base
            }
            if let gap, tickIntensity > 0.04,
               textureScheduler.shouldTap(now: now, interval: gap) {
                textureTickIndex &+= 1
                play(events: [transient(at: 0, intensity: tickIntensity, sharpness: min(1, sharpness + 0.2))])
            }
        case .pressing(let intensity, let sharpness):
            runContinuous(intensity: intensity, sharpness: sharpness)
            textureScheduler.reset()
        }
    }

    // MARK: - Patterns

    private func playTap(_ cue: HapticCue) {
        var events = [transient(at: 0, intensity: cue.intensity, sharpness: cue.sharpness)]
        if tonesEnabled {
            events.append(tone(at: 0, duration: 0.035, pitch: -0.6 + 1.4 * cue.closeness, volume: 0.5))
        }
        play(events: events)
    }

    private func playClassicDoubleBuzz() {
        var events: [CHHapticEvent] = []
        for start in [0.0, 0.18] {
            events.append(CHHapticEvent(eventType: .hapticContinuous, parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: 1.0),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.15)
            ], relativeTime: start, duration: 0.1))
            if tonesEnabled { events.append(tone(at: start, duration: 0.1, pitch: -0.9, volume: 0.6)) }
        }
        play(events: events)
    }

    private func playClassicHeadAlert() {
        var events: [CHHapticEvent] = []
        for start in [0.0, 0.07, 0.14] {
            events.append(transient(at: start, intensity: 1.0, sharpness: 1.0))
            if tonesEnabled { events.append(tone(at: start, duration: 0.04, pitch: 0.9, volume: 0.5)) }
        }
        play(events: events)
    }

    private func playHeadDoublePulse() {
        var events: [CHHapticEvent] = []
        for start in [0.0, 0.10] {
            events.append(transient(at: start, intensity: 1.0, sharpness: 1.0))
            if tonesEnabled { events.append(tone(at: start, duration: 0.04, pitch: 0.95, volume: 0.55)) }
        }
        play(events: events)
    }

    private func playWarning() {
        var events = [CHHapticEvent(eventType: .hapticContinuous, parameters: [
            CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.85),
            CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.0)
        ], relativeTime: 0, duration: 0.5)]
        if tonesEnabled { events.append(tone(at: 0, duration: 0.5, pitch: -1.0, volume: 0.4)) }
        let fade = CHHapticParameterCurve(parameterID: .hapticIntensityControl, controlPoints: [
            .init(relativeTime: 0, value: 1.0),
            .init(relativeTime: 0.5, value: 0.2)
        ], relativeTime: 0)
        play(events: events, curves: [fade])
    }

    private func playCaneEvent(_ event: CaneEvent, hardness: Float) {
        let h = min(1, max(0, hardness))
        switch event {
        case .none:
            break
        case .clack:
            let intensity = 0.85 + 0.15 * h
            let sharpness = 0.85 + 0.15 * h
            var events = [transient(at: 0, intensity: intensity, sharpness: sharpness)]
            events.append(CHHapticEvent(eventType: .hapticContinuous, parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity * 0.7),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.4 + 0.3 * h)
            ], relativeTime: 0.02, duration: 0.06))
            play(events: events)
        case .thud:
            let events = [CHHapticEvent(eventType: .hapticContinuous, parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.75),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.22)
            ], relativeTime: 0, duration: 0.08)]
            let fade = CHHapticParameterCurve(parameterID: .hapticIntensityControl, controlPoints: [
                .init(relativeTime: 0, value: 1.0),
                .init(relativeTime: 0.08, value: 0.15)
            ], relativeTime: 0)
            play(events: events, curves: [fade])
        case .bump:
            play(events: [
                transient(at: 0, intensity: 0.85, sharpness: 0.55),
                transient(at: 0.04, intensity: 0.55, sharpness: 0.4)
            ])
        case .sweepTap:
            play(events: [transient(at: 0, intensity: 0.90, sharpness: 0.80)])
        }
    }

    private func playDemoPattern(_ demo: HapticDemo) {
        switch demo {
        case .smoothFloor:
            playSlidingPreview(intensity: 0.45, sharpness: 0.30, duration: 1.4, ticks: nil)
        case .roughGround:
            playSlidingPreview(intensity: 0.60, sharpness: 0.65, duration: 1.4,
                               ticks: (interval: 0.07, intensity: 0.70, sharpness: 0.80))
        case .sweepTap:
            playCaneEvent(.sweepTap, hardness: 0.6)
        case .clack:
            playCaneEvent(.clack, hardness: 0.9)
            // A short press after the clack, so it matches a real contact.
            let press = [CHHapticEvent(eventType: .hapticContinuous, parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.85),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.65)
            ], relativeTime: 0.08, duration: 0.7)]
            play(events: press)
        case .press:
            play(events: [CHHapticEvent(eventType: .hapticContinuous, parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.85),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.65)
            ], relativeTime: 0, duration: 1.2)])
        case .dropOff:
            let rumble = CHHapticEvent(eventType: .hapticContinuous, parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.50),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.15)
            ], relativeTime: 0, duration: 0.35)
            let fade = CHHapticParameterCurve(parameterID: .hapticIntensityControl, controlPoints: [
                .init(relativeTime: 0, value: 1.0),
                .init(relativeTime: 0.25, value: 0.0)
            ], relativeTime: 0)
            play(events: [rumble], curves: [fade])
            let thud = CHHapticEvent(eventType: .hapticContinuous, parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.75),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.22)
            ], relativeTime: 0.42, duration: 0.08)
            let thudFade = CHHapticParameterCurve(parameterID: .hapticIntensityControl, controlPoints: [
                .init(relativeTime: 0, value: 1.0),
                .init(relativeTime: 0.08, value: 0.15)
            ], relativeTime: 0.42)
            play(events: [thud], curves: [thudFade])
        case .stepUp:
            playCaneEvent(.bump, hardness: 0.5)
        case .headHeight:
            playHeadDoublePulse()
        case .classicTaps:
            play(events: [
                transient(at: 0, intensity: 0.60, sharpness: 0.55),
                transient(at: 0.35, intensity: 0.78, sharpness: 0.70),
                transient(at: 0.58, intensity: 0.95, sharpness: 0.90)
            ])
        case .noDepth:
            playWarning()
        }
    }

    private func playSlidingPreview(intensity: Float, sharpness: Float, duration: TimeInterval,
                                    ticks: (interval: Double, intensity: Float, sharpness: Float)?) {
        let rumble = CHHapticEvent(eventType: .hapticContinuous, parameters: [
            CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
            CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness)
        ], relativeTime: 0, duration: duration)
        var events = [rumble]
        if let ticks {
            var t = 0.08
            while t < duration {
                events.append(transient(at: t, intensity: ticks.intensity, sharpness: ticks.sharpness))
                t += ticks.interval
            }
        }
        play(events: events)
    }

    // MARK: - Continuous

    private func makeContinuousPlayer(_ engine: CHHapticEngine) throws -> CHHapticAdvancedPatternPlayer {
        var events = [CHHapticEvent(eventType: .hapticContinuous, parameters: [
            CHHapticEventParameter(parameterID: .hapticIntensity, value: 1.0),
            CHHapticEventParameter(parameterID: .hapticSharpness, value: 1.0)
        ], relativeTime: 0, duration: 30)]
        if tonesEnabled {
            events.append(CHHapticEvent(eventType: .audioContinuous, parameters: [
                CHHapticEventParameter(parameterID: .audioVolume, value: 0.35),
                CHHapticEventParameter(parameterID: .audioPitch, value: 0.8)
            ], relativeTime: 0, duration: 30))
        }
        let pattern = try CHHapticPattern(events: events, parameters: [])
        let player = try engine.makeAdvancedPlayer(with: pattern)
        player.loopEnabled = true
        return player
    }

    private func runContinuous(intensity: Float, sharpness: Float) {
        guard let player = continuousPlayer else { return }
        if !continuousRunning {
            do {
                try player.start(atTime: CHHapticTimeImmediate)
                continuousRunning = true
            } catch {
                return
            }
        }
        let i = max(0, min(1, intensity))
        let s = max(0, min(1, sharpness))
        try? player.sendParameters([
            CHHapticDynamicParameter(parameterID: .hapticIntensityControl, value: i, relativeTime: 0),
            CHHapticDynamicParameter(parameterID: .hapticSharpnessControl, value: s, relativeTime: 0)
        ], atTime: CHHapticTimeImmediate)
    }

    private func stopContinuous() {
        guard continuousRunning else { return }
        try? continuousPlayer?.stop(atTime: CHHapticTimeImmediate)
        continuousRunning = false
    }

    // MARK: - Helpers

    private func transient(at time: TimeInterval, intensity: Float, sharpness: Float) -> CHHapticEvent {
        CHHapticEvent(eventType: .hapticTransient, parameters: [
            CHHapticEventParameter(parameterID: .hapticIntensity, value: max(0, min(1, intensity))),
            CHHapticEventParameter(parameterID: .hapticSharpness, value: max(0, min(1, sharpness)))
        ], relativeTime: time)
    }

    /// A short tone. `pitch` is Core Haptics' audio pitch, -1 (low) ... 1 (high).
    private func tone(at time: TimeInterval, duration: TimeInterval, pitch: Float, volume: Float) -> CHHapticEvent {
        CHHapticEvent(eventType: .audioContinuous, parameters: [
            CHHapticEventParameter(parameterID: .audioVolume, value: volume),
            CHHapticEventParameter(parameterID: .audioPitch, value: max(-1, min(1, pitch))),
            CHHapticEventParameter(parameterID: .decayTime, value: 0.02),
            CHHapticEventParameter(parameterID: .sustained, value: 0)
        ], relativeTime: time, duration: duration)
    }

    private func play(events: [CHHapticEvent], curves: [CHHapticParameterCurve] = []) {
        guard let engine else { return }
        do {
            let pattern = try CHHapticPattern(events: events, parameterCurves: curves)
            let player = try engine.makePlayer(with: pattern)
            try player.start(atTime: CHHapticTimeImmediate)
        } catch {
            // A dropped pattern is not worth interrupting the user for; the next tick retries.
        }
    }

    private func configureAudioSession() throws {
        // Mix with VoiceOver and other audio rather than interrupting it.
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
        try session.setActive(true, options: [])
    }
}
