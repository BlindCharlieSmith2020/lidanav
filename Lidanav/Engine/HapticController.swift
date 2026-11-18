import AVFoundation
import CoreHaptics
import LidanavCore
import QuartzCore

/// Plays Lidanav's vibration language with Core Haptics:
/// - cane taps: a tap rhythm that gets faster and stronger as things get closer,
/// - a continuous buzz when something is very close,
/// - a double buzz for a drop-off (kerb or step down),
/// - a quick triple tap for a head-height obstacle,
/// - a long soft buzz every 2 seconds when there is no usable depth.
/// Optional audio tones follow the same patterns (higher pitch = closer).
final class HapticController {
    struct State: Equatable {
        var cue: HapticCue = .silent
        var dropOff = false
        var headAlert = false
        var warning = false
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
    private var lastDropOff: Double = 0
    private var lastHead: Double = 0
    private var lastWarning: Double = 0

    // Pattern timing (seconds).
    private let dropOffRepeat = 0.8
    private let headRepeat = 0.6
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
            self.play(events: [self.transient(at: 0, intensity: 0.8, sharpness: 0.5)])
        }
    }

    // MARK: - Tick

    private func tick() {
        guard engine != nil else { return }
        let now = CACurrentMediaTime()
        let s = state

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
                playDoubleBuzz()
            }
            return
        }
        if s.headAlert, now - lastHead >= headRepeat {
            lastHead = now
            stopContinuous()
            scheduler.reset()
            playHeadAlert()
            return
        }
        if s.headAlert, now - lastHead < 0.25 {
            return   // let the head pattern finish before taps resume
        }

        if s.cue.continuous {
            scheduler.reset()
            runContinuous(intensity: s.cue.intensity, closeness: s.cue.closeness)
            return
        }
        stopContinuous()
        if scheduler.shouldTap(now: now, interval: s.cue.interval) {
            playTap(s.cue)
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

    private func playDoubleBuzz() {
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

    private func playHeadAlert() {
        var events: [CHHapticEvent] = []
        for start in [0.0, 0.07, 0.14] {
            events.append(transient(at: start, intensity: 1.0, sharpness: 1.0))
            if tonesEnabled { events.append(tone(at: start, duration: 0.04, pitch: 0.9, volume: 0.5)) }
        }
        play(events: events)
    }

    private func playWarning() {
        var events = [CHHapticEvent(eventType: .hapticContinuous, parameters: [
            CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.7),
            CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.0)
        ], relativeTime: 0, duration: 0.5)]
        if tonesEnabled { events.append(tone(at: 0, duration: 0.5, pitch: -1.0, volume: 0.4)) }
        // Fade out so it feels like a soft "wobble", unlike any tap or buzz.
        let fade = CHHapticParameterCurve(parameterID: .hapticIntensityControl, controlPoints: [
            .init(relativeTime: 0, value: 1.0),
            .init(relativeTime: 0.5, value: 0.2)
        ], relativeTime: 0)
        play(events: events, curves: [fade])
    }

    // MARK: - Continuous (very close)

    private func makeContinuousPlayer(_ engine: CHHapticEngine) throws -> CHHapticAdvancedPatternPlayer {
        var events = [CHHapticEvent(eventType: .hapticContinuous, parameters: [
            CHHapticEventParameter(parameterID: .hapticIntensity, value: 1.0),
            CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.5)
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

    private func runContinuous(intensity: Float, closeness: Float) {
        guard let player = continuousPlayer else { return }
        if !continuousRunning {
            do {
                try player.start(atTime: CHHapticTimeImmediate)
                continuousRunning = true
            } catch {
                return
            }
        }
        try? player.sendParameters([
            CHHapticDynamicParameter(parameterID: .hapticIntensityControl, value: intensity, relativeTime: 0)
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
