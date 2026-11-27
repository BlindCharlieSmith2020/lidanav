import ARKit
import CoreVideo
import LidanavCore
import simd

/// Extra per-frame facts the controller uses for warnings.
struct FrameStatus: Sendable {
    var timestamp: TimeInterval
    /// Camera axis angle below the horizon, degrees (positive = pointing down).
    var tiltDegrees: Double
    /// ARKit ambient light estimate in lumens (about 1000 is a well-lit room), nil if unknown.
    var ambientIntensity: Double?
    var trackingNormal: Bool
    /// Yaw rate of the phone, degrees per second, positive when turning right. Used for two-point touch.
    var yawRateDegreesPerSecond: Double
    /// Optional scene-mesh or plane hit along the virtual cane.
    var meshHit: MeshHit?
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
    private var lastYawDegrees: Double?
    private var lastYawTime: TimeInterval = 0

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
        // Scene mesh improves tip hits and hardness guesses; depth is still the low-latency source.
        if ARWorldTrackingConfiguration.supportsSceneReconstruction(.meshWithClassification) {
            config.sceneReconstruction = .meshWithClassification
        } else if ARWorldTrackingConfiguration.supportsSceneReconstruction(.mesh) {
            config.sceneReconstruction = .mesh
        }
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
        lastYawDegrees = nil
        lastYawTime = 0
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
        let yawRate = yawRateDegreesPerSecond(camera: camera, timestamp: frame.timestamp)
        let caneHit = raycastCane(frame: frame, tiltDegrees: tilt, settings: settings)
        let status = FrameStatus(timestamp: frame.timestamp, tiltDegrees: tilt,
                                 ambientIntensity: frame.lightEstimate.map { Double($0.ambientIntensity) },
                                 trackingNormal: trackingNormal,
                                 yawRateDegreesPerSecond: yawRate,
                                 meshHit: caneHit)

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
        let result = analyzer.analyze(grid: grid, settings: settings, cameraTiltDegrees: tilt,
                                      viewToSensor: { x, y in
            let p = CGPoint(x: x, y: y).applying(viewToImage)
            return (Double(p.x), Double(p.y))
        }, meshHit: caneHit)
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


    // MARK: Motion and cane raycast

    private func yawRateDegreesPerSecond(camera: ARCamera, timestamp: TimeInterval) -> Double {
        // Look is along -Z. The heading in the ground plane is atan2(look.x, look.z).
        let lookX = Double(-camera.transform.columns.2.x)
        let lookZ = Double(-camera.transform.columns.2.z)
        let yaw = atan2(lookX, lookZ) * 180 / .pi
        defer {
            lastYawDegrees = yaw
            lastYawTime = timestamp
        }
        guard let last = lastYawDegrees, timestamp > lastYawTime else { return 0 }
        let dt = timestamp - lastYawTime
        guard dt > 0, dt < 0.5 else { return 0 }
        var dyaw = yaw - last
        if dyaw > 180 { dyaw -= 360 }
        if dyaw < -180 { dyaw += 360 }
        return dyaw / dt
    }

    /// Raycasts the virtual cane against detected planes and, when it is cheap enough, the scene mesh.
    private func raycastCane(frame: ARFrame, tiltDegrees: Double, settings: ScanSettings) -> MeshHit? {
        let angle = settings.cane.usedAngle(cameraTiltDegrees: tiltDegrees)
        let extra = angle - tiltDegrees
        let cam = frame.camera.transform
        let origin = SIMD3<Float>(cam.columns.3.x, cam.columns.3.y, cam.columns.3.z)
        let look = simd_normalize(SIMD3<Float>(-cam.columns.2.x, -cam.columns.2.y, -cam.columns.2.z))
        let right = simd_normalize(SIMD3<Float>(cam.columns.0.x, cam.columns.0.y, cam.columns.0.z))
        let pitched = simd_act(simd_quatf(angle: -Float(extra * .pi / 180), axis: right), look)
        let direction = simd_normalize(pitched)
        let maxDistance = max(settings.cane.length * 1.6, 2)

        let query = ARRaycastQuery(origin: origin, direction: direction,
                                    allowing: .estimatedPlane, alignment: .any)
        if let hit = session.raycast(query).first {
            let pos = SIMD3<Float>(hit.worldTransform.columns.3.x,
                                   hit.worldTransform.columns.3.y,
                                   hit.worldTransform.columns.3.z)
            let distance = simd_length(pos - origin)
            if distance.isFinite, distance > 0.15, distance < maxDistance {
                // For plane hits the Y axis of the result is the plane normal.
                let normal = simd_normalize(SIMD3<Float>(hit.worldTransform.columns.1.x,
                                                         hit.worldTransform.columns.1.y,
                                                         hit.worldTransform.columns.1.z))
                let facing = abs(simd_dot(normal, -direction))
                return MeshHit(distance: distance, facing: facing)
            }
        }
        return meshRaycast(frame: frame, origin: origin, direction: direction, maxDistance: maxDistance)
    }

    private func meshRaycast(frame: ARFrame, origin: SIMD3<Float>, direction: SIMD3<Float>,
                             maxDistance: Float) -> MeshHit? {
        var bestDistance = maxDistance
        var bestFacing: Float = 0
        var found = false
        var triangles = 0
        let budget = 24_000
        for anchor in frame.anchors {
            guard let mesh = anchor as? ARMeshAnchor else { continue }
            let transform = mesh.transform
            let geometry = mesh.geometry
            let vertices = geometry.vertices
            let faces = geometry.faces
            let vertexCount = vertices.count
            let faceCount = faces.count
            guard vertexCount > 0, faceCount > 0 else { continue }
            let stride = vertices.stride
            let buffer = vertices.buffer.contents()
            let indexCountPerFace = faces.indexCountPerPrimitive
            guard indexCountPerFace == 3 else { continue }

            let indexBytes = faces.bytesPerIndex
            let indexBase = faces.buffer.contents()

            func vertex(_ i: Int) -> SIMD3<Float> {
                let ptr = buffer.advanced(by: vertices.offset + i * stride).assumingMemoryBound(to: Float.self)
                let local = SIMD4<Float>(ptr[0], ptr[1], ptr[2], 1)
                let world = transform * local
                return SIMD3<Float>(world.x, world.y, world.z)
            }

            func faceIndex(_ face: Int, _ corner: Int) -> Int {
                let offset = (face * 3 + corner) * indexBytes
                if indexBytes == 2 {
                    return Int(indexBase.advanced(by: offset).assumingMemoryBound(to: UInt16.self).pointee)
                }
                return Int(indexBase.advanced(by: offset).assumingMemoryBound(to: UInt32.self).pointee)
            }

            for f in 0..<faceCount {
                triangles += 1
                if triangles > budget { break }
                let a = vertex(faceIndex(f, 0)), b = vertex(faceIndex(f, 1)), c = vertex(faceIndex(f, 2))
                if let (t, normal) = Self.rayTriangle(origin: origin, direction: direction, a: a, b: b, c: c),
                   t > 0.15, t < bestDistance {
                    bestDistance = t
                    bestFacing = abs(simd_dot(simd_normalize(normal), -direction))
                    found = true
                }
            }
            if triangles > budget { break }
        }
        guard found else { return nil }
        return MeshHit(distance: bestDistance, facing: bestFacing)
    }

    /// Möller–Trumbore. Returns distance along the ray and the triangle normal.
    private static func rayTriangle(origin: SIMD3<Float>, direction: SIMD3<Float>,
                                    a: SIMD3<Float>, b: SIMD3<Float>, c: SIMD3<Float>) -> (Float, SIMD3<Float>)? {
        let edge1 = b - a
        let edge2 = c - a
        let pvec = simd_cross(direction, edge2)
        let det = simd_dot(edge1, pvec)
        if abs(det) < 1e-6 { return nil }
        let inv = 1 / det
        let tvec = origin - a
        let u = simd_dot(tvec, pvec) * inv
        if u < 0 || u > 1 { return nil }
        let qvec = simd_cross(tvec, edge1)
        let v = simd_dot(direction, qvec) * inv
        if v < 0 || u + v > 1 { return nil }
        let t = simd_dot(edge2, qvec) * inv
        if t <= 0 { return nil }
        return (t, simd_cross(edge1, edge2))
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
