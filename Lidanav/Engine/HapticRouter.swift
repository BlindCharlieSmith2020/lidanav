import GameController
import LidanavCore

/// Sends the cane's haptic state to the iPhone, the DualSense, or both, and can switch between them while scanning.
/// It has the same calls as HapticController, so the rest of the app doesn't need to know which is in use.
final class HapticRouter {
    let phone = HapticController()
    let pad = DualSenseHaptics()

    private let lock = NSLock()
    private var route = HapticRoute.phoneOnly
    private var running = false
    private var tones = false
    private var phoneRunning = false
    private var padRunning = false
    private var lastState = HapticController.State()
    /// Set when the phone engine couldn't start, so the caller can say so.
    private(set) var phoneError: Error?

    /// Called on the main queue if the DualSense can't be recovered after an interruption.
    var onPadFailure: (() -> Void)? {
        didSet { pad.onFailure = onPadFailure }
    }

    /// Chooses the outputs. Starts or stops them straight away if scanning is already running.
    func configure(route newRoute: HapticRoute, controller: GCController?, config: DualSenseHaptics.Config) {
        lock.lock()
        route = newRoute
        pad.attach(controller)
        pad.setConfig(config)
        applyRoute()
        lock.unlock()
    }

    func start(tones: Bool) throws {
        lock.lock()
        defer { lock.unlock() }
        self.tones = tones
        running = true
        phoneError = nil
        applyRoute()
        if let phoneError, route.phone, !route.controller { throw phoneError }
    }

    func stop() {
        lock.lock()
        defer { lock.unlock() }
        running = false
        if phoneRunning { phone.stop() }
        if padRunning { pad.stop() }
        phoneRunning = false
        padRunning = false
        lastState = HapticController.State()
    }

    /// Restarts the phone engine when the Audio tones setting changes.
    func restartPhone(tones: Bool) {
        lock.lock()
        defer { lock.unlock() }
        self.tones = tones
        guard running, phoneRunning else { return }
        phone.stop()
        phoneRunning = false
        applyRoute()
    }

    func update(_ state: HapticController.State) {
        lock.lock()
        lastState = state
        let phoneOn = phoneRunning
        let padOn = padRunning
        lock.unlock()
        if phoneOn { phone.update(state) }
        if padOn { pad.update(state) }
    }

    func confirm() {
        lock.lock()
        let phoneOn = phoneRunning
        let padOn = padRunning
        lock.unlock()
        if phoneOn { phone.confirm() }
        if padOn { pad.confirm() }
    }

    func playDemo(_ demo: HapticDemo) {
        lock.lock()
        let phoneOn = phoneRunning
        let padOn = padRunning
        lock.unlock()
        if phoneOn { phone.playDemo(demo) }
        if padOn { pad.playDemo(demo) }
    }

    func playTexturePreview(_ preview: TexturePreview, scale: Float) {
        lock.lock()
        let phoneOn = phoneRunning
        let padOn = padRunning
        lock.unlock()
        if phoneOn { phone.playTexturePreview(preview, scale: scale) }
        if padOn { pad.playTexturePreview(preview, scale: scale) }
    }

    /// Must be called with the lock held.
    private func applyRoute() {
        guard running else { return }
        if route.phone, !phoneRunning {
            if HapticController.isSupported {
                do {
                    try phone.start(tones: tones)
                    phoneRunning = true
                    phone.update(lastState)
                } catch {
                    phoneError = error
                }
            }
        } else if !route.phone, phoneRunning {
            phone.stop()
            phoneRunning = false
        }
        if route.controller, !padRunning {
            if pad.start() {
                padRunning = true
                pad.update(lastState)
            }
        } else if !route.controller, padRunning {
            pad.stop()
            padRunning = false
        }
    }
}
