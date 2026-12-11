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
    /// Heading, degrees, clockwise (right) positive. 1.4: keeps plank lines fixed to the world.
    var headingDegrees: Double = 0
    /// Walking speed in your own frame, metres per second (right and forward), smoothed.
    var walkingLateral: Float = 0
    var walkingForward: Float = 0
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
    private var lastPosition: SIMD3<Float>?
    private var lastPositionTime: TimeInterval = 0
    private var walkVX: Double = 0
    private var walkVZ: Double = 0
    private var frameCounter = 0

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
        lastPosition = nil
        walkVX = 0
        walkVZ = 0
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
        let heading = CaneHeading.headingDegrees(lookX: Double(-camera.transform.columns.2.x),
                                                 lookZ: Double(-camera.transform.columns.2.z))
        let yawRate = yawRateDegreesPerSecond(heading: heading, timestamp: frame.timestamp)
        let walking = walkingVelocity(camera: camera, timestamp: frame.timestamp, heading: heading)
        let caneHit = raycastCane(frame: frame, tiltDegrees: tilt, settings: settings)
        let status = FrameStatus(timestamp: frame.timestamp, tiltDegrees: tilt,
                                 ambientIntensity: frame.lightEstimate.map { Double($0.ambientIntensity) },
                                 trackingNormal: trackingNormal,
                                 yawRateDegreesPerSecond: yawRate,
                                 meshHit: caneHit,
                                 headingDegrees: heading,
                                 walkingLateral: walking.lateral,
                                 walkingForward: walking.forward)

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
        // 1.4 surface analysis: roughness every frame, plank and grout lines about 10 times a second.
        frameCounter &+= 1
        let detail: SurfaceDetail
        if !settings.surfaceAnalysis {
            detail = .off
        } else {
            let every = max(1, Int((1 / max(interval, 0.001)) / 10))
            detail = frameCounter % every == 0 ? .full : .roughness
        }
        let image = frame.capturedImage
        let useImage = detail != .off && settings.useCameraImage
            && CVPixelBufferGetPlaneCount(image) >= 2
        if useImage { CVPixelBufferLockBaseAddress(image, .readOnly) }
        defer { if useImage { CVPixelBufferUnlockBaseAddress(image, .readOnly) } }
        let luma: LumaSampler? = useImage ? Self.lumaSampler(image) : nil
        let result = analyzer.analyze(grid: grid, settings: settings, cameraTiltDegrees: tilt,
                                      viewToSensor: { x, y in
            let p = CGPoint(x: x, y: y).applying(viewToImage)
            return (Double(p.x), Double(p.y))
        }, meshHit: caneHit, luma: luma, surfaceDetail: detail)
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

    /// Turning rate, degrees per second, positive when turning right.
    /// 1.4 fix: 1.3 used atan2(look.x, look.z) directly, which grows when turning LEFT, so the
    /// DualSense left and right handles were swapped. CaneHeading is unit-tested for the sign.
    private func yawRateDegreesPerSecond(heading: Double, timestamp: TimeInterval) -> Double {
        defer {
            lastYawDegrees = heading
            lastYawTime = timestamp
        }
        guard let last = lastYawDegrees, timestamp > lastYawTime else { return 0 }
        let dt = timestamp - lastYawTime
        guard dt > 0, dt < 0.5 else { return 0 }
        return CaneHeading.delta(from: last, to: heading) / dt
    }

    /// Smoothed walking velocity in your own frame, from ARKit's camera position.
    private func walkingVelocity(camera: ARCamera, timestamp: TimeInterval, heading: Double) -> (lateral: Float, forward: Float) {
        let p = SIMD3<Float>(camera.transform.columns.3.x, camera.transform.columns.3.y, camera.transform.columns.3.z)
        defer { lastPosition = p; lastPositionTime = timestamp }
        guard let last = lastPosition, timestamp > lastPositionTime, timestamp - lastPositionTime < 0.5 else {
            walkVX = 0; walkVZ = 0
            return (0, 0)
        }
        let dt = timestamp - lastPositionTime
        let a = 1 - exp(-dt / 0.15)
        walkVX += (Double(p.x - last.x) / dt - walkVX) * a
        walkVZ += (Double(p.z - last.z) / dt - walkVZ) * a
        return CaneHeading.walkingFrame(vx: walkVX, vz: walkVZ, headingDegrees: heading)
    }

    /// Reads the camera's luminance plane in small 4 x 4 pixel blocks. The buffer must be locked.
    static func lumaSampler(_ image: CVPixelBuffer) -> LumaSampler? {
        guard let base = CVPixelBufferGetBaseAddressOfPlane(image, 0) else { return nil }
        let width = CVPixelBufferGetWidthOfPlane(image, 0)
        let height = CVPixelBufferGetHeightOfPlane(image, 0)
        let rowBytes = CVPixelBufferGetBytesPerRowOfPlane(image, 0)
        guard width > 8, height > 8 else { return nil }
        let bytes = base.assumingMemoryBound(to: UInt8.self)
        return { x, y in
            let cx = min(width - 3, max(1, Int(x * Double(width))))
            let cy = min(height - 3, max(1, Int(y * Double(height))))
            var sum = 0, detail = 0, n = 0, d = 0
            for yy in (cy - 1)...(cy + 2) {
                let row = bytes + yy * rowBytes
                for xx in (cx - 1)...(cx + 2) {
                    let v = Int(row[xx])
                    sum += v
                    n += 1
                    if xx < cx + 2 { detail += abs(Int(row[xx + 1]) - v); d += 1 }
                }
            }
            return LumaSample(mean: Float(sum) / Float(n) / 255, detail: Float(detail) / Float(max(1, d)) / 255)
        }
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
        var bestClass: UInt8?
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
            let classes = geometry.classification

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
                    if let classes, f < classes.count {
                        bestClass = classes.buffer.contents()
                            .advanced(by: classes.offset + f * classes.stride)
                            .load(as: UInt8.self)
                    } else {
                        bestClass = nil
                    }
                }
            }
            if triangles > budget { break }
        }
        guard found else { return nil }
        return MeshHit(distance: bestDistance, facing: bestFacing, classification: bestClass)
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
