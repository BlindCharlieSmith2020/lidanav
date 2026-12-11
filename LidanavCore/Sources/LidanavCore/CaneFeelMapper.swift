import Foundation

/// A one-shot sensation the haptic engine should play now.
public enum CaneEvent: Equatable, Sendable {
    case none
    /// The tip has just struck an obstacle.
    case clack
    /// The tip has just landed after falling, or dropped off a kerb.
    case thud
    /// The tip has just ridden up a step or kerb.
    case bump
    /// Two-point touch: the sweep has just reversed.
    case sweepTap
}

/// What the cane tip is doing, for status speech and tests.
public enum CaneContact: Equatable, Sendable {
    case none
    case sliding
    case obstacle
    case falling
}

/// The continuous and transient haptic state of the virtual cane.
public struct CaneHapticState: Equatable, Sendable {
    public enum Surface: Equatable, Sendable {
        /// No continuous vibration.
        case silence
        /// Low rolling rumble, with optional roughness ticks.
        case sliding(intensity: Float, sharpness: Float, tickInterval: Double?, tickIntensity: Float)
        /// A firm sustained press, like the cane resting on an obstacle.
        case pressing(intensity: Float, sharpness: Float)
        /// Near silence while the tip is falling.
        case falling
    }

    public var surface: Surface
    public var event: CaneEvent
    /// Increments each time a new event is emitted, so the player can fire it once.
    public var eventSequence: UInt64
    public var contact: CaneContact
    public var roughness: Float
    public var hardness: Float
    /// 1.4: surface kind, ridges, and plank or grout rhythm.
    public var texture: CaneTextureFeel

    public init(surface: Surface = .silence, event: CaneEvent = .none, eventSequence: UInt64 = 0,
                contact: CaneContact = .none, roughness: Float = 0, hardness: Float = 0.5,
                texture: CaneTextureFeel = CaneTextureFeel()) {
        self.texture = texture
        self.surface = surface
        self.event = event
        self.eventSequence = eventSequence
        self.contact = contact
        self.roughness = roughness
        self.hardness = hardness
    }

    public static let idle = CaneHapticState()
}

/// Maps tip samples and sweep motion into cane-like haptic state. Pure and clock-agnostic.
///
/// Obstacles (clack, then press) come from the tip hit compared with the cane geometry, as in 1.1 build 2.
/// Steps up and drop-offs are judged against a learned floor level instead: how far the floor is below
/// the phone, from high-confidence depth only, and only after the change has lasted several frames.
public struct CaneFeelMapper: Sendable {
    /// Surface cues must be clearly perceptible through a phone held in the hand. This gain is
    /// limited to the learnable texture layer; obstacle, step, drop-off and head-height events
    /// keep their established priority and strength.
    public static let textureOutputGain: Float = 1.65
    /// Additional body for continuous surface contact; transient safety events are not changed.
    public static let surfaceBodyGain: Float = 1.45
    public var calibration: CaneCalibration
    public var technique: SweepTechnique
    /// Overall vibration strength from settings, 0.2...1.
    public var strength: Float

    public var reversal = SweepReversalDetector()
    /// 1.4 texture features. Obstacles, drop-offs and steps are unaffected by these.
    public var textureOptions = CaneTextureOptions()
    public private(set) var tracker = SurfaceTracker()
    private var ridgeDetector = RidgeDetector()
    private var ridgeSequence: UInt64 = 0
    private var lastFloorDelta: Float?
    private var lastPriorityEvent: Double = -1_000

    /// Where the tip is relative to the learned floor.
    public enum Level: Equatable, Sendable { case floor, above, below }

    /// Frames of agreement needed to learn the floor at the start.
    public var seedFrames = 4
    /// Seconds without a trustworthy floor reading before going quiet. Never a drop-off on its own.
    public var holdSeconds: Double = 0.3
    /// Seconds at a new level before it silently becomes the new floor (you walked up or down).
    public var rebaseSeconds: Double = 1.5
    /// Minimum seconds between two step or drop-off events.
    public var eventCooldown: Double = 0.6
    /// The calibrated floor (how far below the phone the floor you stand on is). When set, the
    /// learned floor is anchored to it and can never drift more than `anchorTolerance` away.
    public var floorCalibration: FloorCalibration?
    public var anchorTolerance: Float = 0.12
    /// When calibrated, a level outside the anchor is only accepted as the new floor after this long.
    public var anchoredRebaseSeconds: Double = 4
    /// Above these turning speeds, depth lags the motion, so steps and drops are not judged.
    public var maximumYawRateForLevels: Double = 120
    public var maximumPitchRateForLevels: Double = 60
    /// Readings of a step or drop must agree with each other within this, metres.
    public var candidateConsistency: Float = 0.08

    private var contact: CaneContact = .none
    private var eventSequence: UInt64 = 0
    private var lastSurface: CaneHapticState.Surface = .silence

    private var baseline: Float?
    private var seed: [Float] = []
    public private(set) var level: Level = .floor
    private var candidate: Level?
    private var candidateCount = 0
    private var candidateSince: Double = 0
    private var levelSince: Double = 0
    private var lastGood: Double?
    private var fallingSince: Double?
    private var thudPlayed = false
    private var lastLevelEvent: Double = -1_000
    private var candidateMin: Float = 0
    private var candidateMax: Float = 0
    private var lastTilt: Double?
    private var lastTiltTime: Double?

    public init(calibration: CaneCalibration = CaneCalibration(),
                technique: SweepTechnique = .constantContact,
                strength: Float = 1) {
        self.calibration = calibration
        self.technique = technique
        self.strength = min(1, max(0.2, strength))
    }

    public mutating func reset() {
        contact = .none
        lastSurface = .silence
        baseline = nil
        seed.removeAll()
        level = .floor
        candidate = nil
        candidateCount = 0
        lastGood = nil
        fallingSince = nil
        thudPlayed = false
        lastLevelEvent = -1_000
        lastTilt = nil
        lastTiltTime = nil
        reversal.reset()
        tracker.reset()
        ridgeDetector.reset()
        lastFloorDelta = nil
        lastPriorityEvent = -1_000
    }

    /// The learned floor, metres below the phone, if known.
    public var floorBaseline: Float? { baseline }

    /// Metres of slack around the expected ground distance for obstacles. Unchanged from build 2.
    public func contactMargin() -> Float { mix(0.20, 0.07, calibration.sensitivity) }

    /// A drop-off must be at least this far below the learned floor, metres.
    public func dropMargin() -> Float { mix(0.16, 0.08, calibration.sensitivity) }

    /// LiDAR error grows with distance, so far tips need a bigger change.
    public func distanceAllowance(floorHit: Float?) -> Float {
        guard let d = floorHit, d.isFinite else { return 0 }
        return 0.03 * max(0, d - 1.5)
    }

    /// A step up must be at least this far above the learned floor, metres.
    public func stepMargin() -> Float { mix(0.14, 0.07, calibration.sensitivity) }

    /// Frames a step or drop must persist before it counts (about 60 to 120 ms at 50 frames a second).
    public func persistFrames() -> Int { Int(mix(6, 3, calibration.sensitivity).rounded()) }

    public func persistSeconds() -> Double { Double(mix(0.12, 0.06, calibration.sensitivity)) }

    /// Fraction of high-confidence depth pixels needed to trust the floor reading.
    public func minimumFloorConfidence() -> Float { mix(0.55, 0.35, calibration.sensitivity) }

    /// Seconds before a fall becomes a thud. A little longer for a bigger drop.
    public func fallDuration(heightDelta: Float?) -> Double {
        let drop = Double(abs(heightDelta ?? dropMargin()))
        return min(0.28, max(0.10, 0.10 + drop * 0.8))
    }

    public mutating func update(sample: CaneTipSample, yawRateDegreesPerSecond: Double,
                                now: Double, motion: TipMotion? = nil) -> CaneHapticState {
        lastFloorDelta = nil
        let eventFromSweep = reversal.update(rate: yawRateDegreesPerSecond, now: now,
                                             sensitivity: calibration.sensitivity)
        // Pitch rate from the ray angle, which follows the phone's tilt.
        var pitchRate = 0.0
        let tilt = sample.projection.rayDegreesBelowHorizon
        if let lt = lastTilt, let lt0 = lastTiltTime, now > lt0, now - lt0 < 0.5 {
            pitchRate = (tilt - lt) / (now - lt0)
        }
        lastTilt = tilt
        lastTiltTime = now
        let fastMotion = abs(yawRateDegreesPerSecond) > maximumYawRateForLevels
            || abs(pitchRate) > maximumPitchRateForLevels
        let classified = classify(sample: sample, now: now, fastMotion: fastMotion)
        var event = classified.event
        var surface = classified.surface
        let contact = classified.contact

        if technique == .twoPointTouch, contact == .sliding || contact == .falling,
           case .sliding = surface {
            surface = .silence
            if event == .none, eventFromSweep {
                event = .sweepTap
            }
        }

        if event != .none {
            eventSequence &+= 1
            if event != .sweepTap { lastPriorityEvent = now }
        }
        if contact != .sliding { lastPriorityEvent = max(lastPriorityEvent, contact == .none ? -1_000 : now) }
        self.contact = contact
        lastSurface = classified.surface

        // 1.4 texture layer. Only while the tip is sliding on the floor, never during a warning.
        tracker.update(sample.surface, headingDegrees: motion?.headingDegrees, now: now)
        var texture = CaneTextureFeel()
        let quiet = now - lastPriorityEvent < TexturePriority.quietAfterWarning
        let onFloor = contact == .sliding && level == .floor && technique == .constantContact
        if onFloor {
            texture.kind = tracker.kind
            if textureOptions.textures, case .sliding = surface {
                surface = textureSurface(kind: tracker.kind,
                                         roughness: tracker.kind == .unknown ? sample.roughness : tracker.roughness)
                texture.irregularity = SurfaceFeelProfile.profile(for: tracker.kind).irregularity
            }
            if textureOptions.grain, !quiet, let motion,
               let grain = tracker.currentGrain(headingDegrees: motion.headingDegrees),
               tracker.kind == .planks || tracker.kind == .grid || tracker.kind == .ridgedMatting {
                let feel = GrainFeel.compute(grain: grain, motion: motion)
                let t = min(1, calibration.textureStrength * strength * Self.textureOutputGain)
                texture.grooveRate = feel.clickRate
                texture.grooveIntensity = min(1, (0.25 + 0.45 * min(1, grain.score * 1.5)) * t)
                texture.grooveSharpness = tracker.kind == .grid ? 0.7 : (tracker.kind == .ridgedMatting ? 0.82 : 0.9)
                texture.alongBuzz = feel.alongBuzz
            }
        }
        ridgeDetector.sensitivity = textureOptions.ridgeSensitivity
        if textureOptions.ridges, onFloor, event == .none, !fastMotion {
            let moving = abs(yawRateDegreesPerSecond) >= 8 || (motion?.speed ?? 0) >= 0.05
            if let r = ridgeDetector.update(heightUp: lastFloorDelta.map { -$0 },
                                            signature: sample.surface?.edgeSignature,
                                            maxHeight: stepMargin(), now: now, moving: moving), !quiet {
                ridgeSequence &+= 1
                texture.ridge = r.kind
                texture.ridgeStrength = min(1, r.strength * max(0.4, calibration.textureStrength) * strength * Self.textureOutputGain)
            }
        } else {
            ridgeDetector.reset()
        }
        texture.ridgeSequence = ridgeSequence
        return CaneHapticState(surface: surface, event: event, eventSequence: eventSequence,
                               contact: contact, roughness: sample.roughness, hardness: sample.hardness,
                               texture: texture)
    }

    /// The sliding feel for a recognised surface, scaled by texture and vibration strength.
    public func textureSurface(kind: SurfaceKind, roughness: Float) -> CaneHapticState.Surface {
        guard kind != .unknown else { return sliding(roughness: roughness) }
        let p = SurfaceFeelProfile.profile(for: kind)
        let t = min(1, calibration.textureStrength * strength * Self.textureOutputGain)
        let r = min(1, max(0, roughness))
        let intensity = min(1, (p.intensity + 0.05 * r) * t * Self.surfaceBodyGain)
        var interval: Double? = nil
        var tick: Float = 0
        if let base = p.tickInterval, t > 0.05 {
            interval = base
            tick = min(1, p.tickIntensity * t)
        }
        return .sliding(intensity: intensity, sharpness: min(1, p.sharpness), tickInterval: interval, tickIntensity: tick)
    }

    private struct Classified {
        var surface: CaneHapticState.Surface
        var event: CaneEvent
        var contact: CaneContact
    }

    private mutating func classify(sample: CaneTipSample, now: Double, fastMotion: Bool = false) -> Classified {
        // Obstacles: exactly as in build 2, which worked well.
        if let hit = sample.hitDistance, hit.isFinite {
            let expected = sample.expectedDistance
            let contactM = contactMargin()
            let maxStepHeight: Float = 0.28
            let obstacle: Bool
            if let height = sample.heightDelta {
                obstacle = hit < expected - contactM && height > maxStepHeight
            } else {
                obstacle = hit < expected - contactM
            }
            if obstacle {
                let event: CaneEvent = contact == .obstacle ? .none : .clack
                contact = .obstacle
                return Classified(surface: pressing(hardness: sample.hardness), event: event, contact: .obstacle)
            }
        }

        // Floor: only trustworthy readings count.
        guard let below = sample.floorBelowPhone,
              sample.floorConfidence >= minimumFloorConfidence(),
              sample.projection.inFieldOfView else {
            return holdOrQuiet(now: now)
        }
        lastGood = now

        // Learn the floor first. The calibration (cane length and angle) gives the prior.
        guard let base = baseline else {
            let s = Float(sin(sample.projection.rayDegreesBelowHorizon * .pi / 180))
            let prior = floorCalibration?.phoneHeight ?? sample.expectedDistance * max(0.09, s)
            let tolerance: Float = floorCalibration == nil ? 0.45 : 0.25
            guard abs(below - prior) <= tolerance else {
                seed.removeAll()
                return Classified(surface: .silence, event: .none, contact: .none)
            }
            seed.append(below)
            if seed.count > seedFrames { seed.removeFirst(seed.count - seedFrames) }
            guard seed.count >= seedFrames, (seed.max()! - seed.min()!) <= 0.06 else {
                return Classified(surface: .silence, event: .none, contact: .none)
            }
            baseline = anchored(median(seed))
            seed.removeAll()
            level = .floor
            levelSince = now
            return Classified(surface: sliding(roughness: sample.roughness), event: .none, contact: .sliding)
        }

        // Positive delta means the surface is lower than the floor (a drop), negative is higher (a step).
        let delta = below - base
        lastFloorDelta = delta
        let extra = distanceAllowance(floorHit: sample.floorHit)
        let dropM = dropMargin() + extra
        let stepM = stepMargin() + extra
        let observed: Level?
        switch level {
        case .floor:
            if delta >= dropM { observed = .below }
            else if delta <= -stepM { observed = .above }
            else { observed = .floor }
        case .below:
            // Hysteresis: come back to the floor only when clearly back near it.
            if delta <= dropM * 0.5 { observed = delta <= -stepM ? .above : .floor }
            else { observed = .below }
        case .above:
            if delta >= -stepM * 0.5 { observed = delta >= dropM ? .below : .floor }
            else { observed = .above }
        }

        var event: CaneEvent = .none
        if fastMotion, observed != level {
            // Turning fast: depth lags the motion. Don't start or advance a step or drop.
            candidate = nil
            candidateCount = 0
        } else if let observed, observed != level {
            if candidate == observed {
                candidateCount += 1
                candidateMin = min(candidateMin, delta)
                candidateMax = max(candidateMax, delta)
                if candidateMax - candidateMin > candidateConsistency {
                    // The readings disagree with each other: start counting again from this one.
                    candidateCount = 1
                    candidateSince = now
                    candidateMin = delta
                    candidateMax = delta
                }
            } else {
                candidate = observed
                candidateCount = 1
                candidateSince = now
                candidateMin = delta
                candidateMax = delta
            }
            if candidateCount >= persistFrames(), now - candidateSince >= persistSeconds() {
                let from = level
                level = observed
                levelSince = now
                candidate = nil
                candidateCount = 0
                let cooled = now - lastLevelEvent >= eventCooldown
                switch (from, observed) {
                case (_, .below):
                    fallingSince = now
                    thudPlayed = !cooled   // still falls quietly, but no second thud inside the cooldown
                case (.floor, .above), (.below, .above):
                    if cooled { event = .bump; lastLevelEvent = now }
                default:
                    break
                }
            }
        } else {
            candidate = nil
            candidateCount = 0
        }

        if level == .floor {
            // Track slow changes (walking, holding the phone a little higher) only while on the floor.
            if abs(delta) < stepMargin() * 0.5 {
                baseline = anchored(base + (below - base) * 0.05)
            }
        } else if now - levelSince >= (isWithinAnchor(below) ? rebaseSeconds : anchoredRebaseSeconds) {
            // You have walked onto the new level, or are standing at it: it becomes the floor, silently.
            baseline = isWithinAnchor(below) ? anchored(below) : below
            level = .floor
            levelSince = now
            fallingSince = nil
            thudPlayed = false
        }

        switch level {
        case .below:
            let fallStart = fallingSince ?? now
            if !thudPlayed {
                if now - fallStart >= fallDuration(heightDelta: delta) {
                    thudPlayed = true
                    lastLevelEvent = now
                    event = .thud
                    contact = .falling
                    return Classified(surface: sliding(roughness: sample.roughness), event: event, contact: .falling)
                }
                contact = .falling
                return Classified(surface: .falling, event: event, contact: .falling)
            }
            contact = .falling
            return Classified(surface: sliding(roughness: sample.roughness), event: event, contact: .falling)
        case .floor, .above:
            contact = .sliding
            return Classified(surface: sliding(roughness: sample.roughness), event: event, contact: .sliding)
        }
    }

    /// No trustworthy floor reading: keep the last feel briefly, then go quiet. Never a step or drop-off.
    private mutating func holdOrQuiet(now: Double) -> Classified {
        candidate = nil
        candidateCount = 0
        if let last = lastGood, now - last <= holdSeconds, contact != .obstacle {
            return Classified(surface: lastSurface, event: .none, contact: contact)
        }
        contact = .none
        return Classified(surface: .silence, event: .none, contact: .none)
    }

    /// Keeps a floor estimate within the anchor tolerance of the calibrated phone height.
    private func anchored(_ value: Float) -> Float {
        guard let cal = floorCalibration else { return value }
        return min(cal.phoneHeight + anchorTolerance, max(cal.phoneHeight - anchorTolerance, value))
    }

    private func isWithinAnchor(_ value: Float) -> Bool {
        guard let cal = floorCalibration else { return true }
        return abs(value - cal.phoneHeight) <= anchorTolerance
    }

    private func median(_ values: [Float]) -> Float {
        let s = values.sorted()
        if s.count % 2 == 1 { return s[s.count / 2] }
        return (s[s.count / 2 - 1] + s[s.count / 2]) / 2
    }

    public func sliding(roughness: Float) -> CaneHapticState.Surface {
        let t = min(1, calibration.textureStrength * strength * Self.textureOutputGain)
        let r = min(1, max(0, roughness))
        let intensity = (0.12 + 0.20 * r) * t * Self.surfaceBodyGain
        let sharpness = 0.08 + 0.58 * r
        var tickInterval: Double? = nil
        var tickIntensity: Float = 0
        if r > 0.22, t > 0.05 {
            tickInterval = 0.15 - 0.09 * Double(r)
            tickIntensity = (0.18 + 0.50 * r) * t
        }
        return .sliding(intensity: min(1, intensity), sharpness: min(1, sharpness),
                        tickInterval: tickInterval, tickIntensity: min(1, tickIntensity))
    }

    public func pressing(hardness: Float) -> CaneHapticState.Surface {
        let h = min(1, max(0, hardness))
        let intensity = (0.48 + 0.42 * h) * strength
        let sharpness = 0.32 + 0.45 * h
        return .pressing(intensity: min(1, intensity), sharpness: min(1, sharpness))
    }
}

/// Detects a left-to-right or right-to-left sweep reversal from yaw rate, in degrees per second.
public struct SweepReversalDetector: Sendable {
    public enum Side: Equatable, Sendable {
        case left, right, still
    }

    /// Below this speed (deg/s) the phone is treated as still, so jitter does not count as a reversal.
    public var stillRate: Double = 8
    /// Seconds of stillness after which a leftover peak is forgotten.
    public var stillReset: Double = 0.6
    /// Minimum seconds between taps.
    public var minimumPause: Double = 0.20

    private var lastSide: Side = .still
    private var peak: Double = 0
    private var lastFire: Double = -1_000
    private var stillSince: Double?

    public init() {}

    public mutating func reset() {
        lastSide = .still
        peak = 0
        lastFire = -1_000
        stillSince = nil
    }

    /// Returns true when a two-point touch tap should fire.
    public mutating func update(rate: Double, now: Double, sensitivity: Float) -> Bool {
        let minPeak = Double(mix(30, 12, sensitivity))
        let side: Side
        if !rate.isFinite || abs(rate) < stillRate {
            side = .still
        } else {
            side = rate > 0 ? .right : .left
        }

        if side == .still {
            if stillSince == nil { stillSince = now }
            if let start = stillSince, now - start >= stillReset {
                peak = 0
                lastSide = .still
            }
            return false
        }

        stillSince = nil
        peak = max(peak, abs(rate))
        var fire = false
        if lastSide != .still, side != lastSide, peak >= minPeak, now - lastFire >= minimumPause {
            fire = true
            lastFire = now
            peak = abs(rate)
        }
        lastSide = side
        return fire
    }
}

@inline(__always)
func mix(_ a: Float, _ b: Float, _ t: Float) -> Float {
    let u = min(1, max(0, t))
    return a + (b - a) * u
}
