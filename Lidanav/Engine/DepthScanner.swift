import ARKit
import CoreVideo
import LidanavCore

/// Extra per-frame facts the controller uses for warnings.
struct FrameStatus: Sendable {
    var timestamp: TimeInterval
    /// Camera axis angle below the horizon, degrees (positive = pointing down).
    var tiltDegrees: Double
    /// ARKit ambient light estimate in lumens (about 1000 is a well-lit room), nil if unknown.
    var ambientIntensity: Double?
    var trackingNormal: Bool
}

/// Runs the ARKit session (LiDAR scene depth) and turns frames into ScanResults.
/// No camera preview is shown: Lidanav only needs the depth data.
final class DepthScanner: NSObject, ARSessionDelegate {
    let session = ARSession()

    /// Called on the scanner's background queue.
    var onResult: ((ScanResult, FrameStatus) -> Void)?
    /// Called on the scanner's background queue when the session fails or is interrupted.
    var onProblem: ((String) -> Void)?

    private let queue = DispatchQueue(label: "nz.charlie.lidanav.depth", qos: .userInteractive)
    private let lock = NSLock()
    private var _settings = ScanSettings()
    private var _analysisInterval: TimeInterval = 1.0 / PowerPolicy.normalRate
    private var lastAnalysis: TimeInterval = 0
    private var analyzer = ScanAnalyzer()
    private var geometryResolved = false

    /// True on iPhones and iPads with a LiDAR Scanner.
    static var isSupported: Bool {
        ARWorldTrackingConfiguration.isSupported
            && ARWorldTrackingConfiguration.supportsFrameSemantics(.sceneDepth)
    }

    var settings: ScanSettings {
        get { lock.withLock { _settings } }
        set { lock.withLock { _settings = newValue } }
    }

    /// Frames analysed per second (battery and heat throttling).
    var analysisRate: Double {
        get { lock.withLock { 1.0 / _analysisInterval } }
        set { lock.withLock { _analysisInterval = 1.0 / max(1, newValue) } }
    }

    func start() {
        let config = ARWorldTrackingConfiguration()
        var semantics: ARConfiguration.FrameSemantics = [.sceneDepth]
        if ARWorldTrackingConfiguration.supportsFrameSemantics(.smoothedSceneDepth) {
            semantics.insert(.smoothedSceneDepth)
        }
        config.frameSemantics = semantics
        config.worldAlignment = .gravity
        config.isLightEstimationEnabled = true
        config.planeDetection = []
        // The smallest 4:3 video format uses the least power. Depth (256 x 192) is 4:3, so
        // staying 4:3 keeps the depth map and the camera image lined up.
        let fourByThree = ARWorldTrackingConfiguration.supportedVideoFormats.filter {
            let r = $0.imageResolution
            return r.height > 0 && abs(r.width / r.height - 4.0 / 3.0) < 0.01
        }
        if let smallest = fourByThree.min(by: {
            $0.imageResolution.width * $0.imageResolution.height < $1.imageResolution.width * $1.imageResolution.height
        }) {
            config.videoFormat = smallest
        }
        session.delegateQueue = queue
        session.delegate = self
        geometryResolved = false
        lastAnalysis = 0
        session.run(config, options: [.resetTracking, .removeExistingAnchors])
    }

    func stop() {
        session.pause()
    }

    // MARK: ARSessionDelegate

    func session(_ session: ARSession, didUpdate frame: ARFrame) {
        let (settings, interval) = lock.withLock { (_settings, _analysisInterval) }
        guard frame.timestamp - lastAnalysis >= interval else { return }
        lastAnalysis = frame.timestamp

        let camera = frame.camera
        if !geometryResolved {
            let k = camera.intrinsics
            analyzer.geometry = ScanGeometry.fromSensorIntrinsics(
                fx: Double(k[0][0]), fy: Double(k[1][1]),
                imageWidth: Double(camera.imageResolution.width), imageHeight: Double(camera.imageResolution.height))
            geometryResolved = true
        }

        // Camera looks down its -Z axis. With gravity alignment, world +Y is up, so the
        // camera axis is below the horizon by asin(column2.y).
        let zAxisY = Double(camera.transform.columns.2.y)
        let tilt = asin(min(1, max(-1, zAxisY))) * 180 / .pi

        var trackingNormal = false
        if case .normal = camera.trackingState { trackingNormal = true }
        let status = FrameStatus(timestamp: frame.timestamp, tiltDegrees: tilt,
                                 ambientIntensity: frame.lightEstimate.map { Double($0.ambientIntensity) },
                                 trackingNormal: trackingNormal)

        // Raw depth reacts fastest for the swept cane beam; smoothed depth is steadier for
        // wide scans and ground profiles.
        let depthData: ARDepthData?
        switch settings.mode {
        case .cane: depthData = frame.sceneDepth ?? frame.smoothedSceneDepth
        case .wide, .dropOff: depthData = frame.smoothedSceneDepth ?? frame.sceneDepth
        }
        guard let depthData, let grid = Self.makeGrid(depthData) else {
            onResult?(ScanResult(mainDistance: nil, validFraction: 0, headAlert: false, headDistance: nil,
                                 dropOff: nil, noDepth: true), status)
            return
        }

        // Map portrait view coordinates to sensor-image coordinates. The viewport has the
        // image's aspect ratio (rotated), so nothing is cropped.
        let res = camera.imageResolution
        let viewport = CGSize(width: res.height, height: res.width)
        let viewToImage = frame.displayTransform(for: .portrait, viewportSize: viewport).inverted()
        let result = analyzer.analyze(grid: grid, settings: settings, cameraTiltDegrees: tilt) { x, y in
            let p = CGPoint(x: x, y: y).applying(viewToImage)
            return (Double(p.x), Double(p.y))
        }
        onResult?(result, status)
    }

    func session(_ session: ARSession, didFailWithError error: Error) {
        onProblem?("Depth sensor stopped: \(error.localizedDescription)")
    }

    func sessionWasInterrupted(_ session: ARSession) {
        onProblem?("Depth sensor interrupted.")
    }

    func sessionInterruptionEnded(_ session: ARSession) {
        onProblem?("Depth sensor resumed.")
    }

    // MARK: Pixel buffer copy

    /// Copies ARKit's depth (Float32 metres) and confidence (UInt8) maps into a DepthGrid.
    static func makeGrid(_ data: ARDepthData) -> DepthGrid? {
        let depthMap = data.depthMap
        guard CVPixelBufferGetPixelFormatType(depthMap) == kCVPixelFormatType_DepthFloat32 else { return nil }
        CVPixelBufferLockBaseAddress(depthMap, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(depthMap, .readOnly) }
        let width = CVPixelBufferGetWidth(depthMap)
        let height = CVPixelBufferGetHeight(depthMap)
        guard width > 0, height > 0, let base = CVPixelBufferGetBaseAddress(depthMap) else { return nil }
        let rowBytes = CVPixelBufferGetBytesPerRow(depthMap)

        var depth = [Float](repeating: 0, count: width * height)
        depth.withUnsafeMutableBufferPointer { dst in
            for y in 0..<height {
                let row = base.advanced(by: y * rowBytes).assumingMemoryBound(to: Float32.self)
                (dst.baseAddress! + y * width).update(from: row, count: width)
            }
        }

        var confidence: [UInt8]?
        if let confMap = data.confidenceMap,
           CVPixelBufferGetPixelFormatType(confMap) == kCVPixelFormatType_OneComponent8,
           CVPixelBufferGetWidth(confMap) == width, CVPixelBufferGetHeight(confMap) == height {
            CVPixelBufferLockBaseAddress(confMap, .readOnly)
            defer { CVPixelBufferUnlockBaseAddress(confMap, .readOnly) }
            if let cBase = CVPixelBufferGetBaseAddress(confMap) {
                let cRowBytes = CVPixelBufferGetBytesPerRow(confMap)
                var c = [UInt8](repeating: 0, count: width * height)
                c.withUnsafeMutableBufferPointer { dst in
                    for y in 0..<height {
                        let row = cBase.advanced(by: y * cRowBytes).assumingMemoryBound(to: UInt8.self)
                        (dst.baseAddress! + y * width).update(from: row, count: width)
                    }
                }
                confidence = c
            }
        }
        return DepthGrid(width: width, height: height, depth: depth, confidence: confidence)
    }
}
