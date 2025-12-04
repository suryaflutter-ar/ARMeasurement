import Foundation
import ARKit
import RealityKit
import Metal
import MetalKit
import simd
import Flutter
import CoreImage
import UIKit
import ZIPFoundation

class RoomScannerController: NSObject {

    // MARK: - Properties
    private var arView: ARView?
    private var flutterChannel: FlutterMethodChannel?
    private var eventSink: FlutterEventSink?
    
    // Computed property to access ARView's session
    private var arSession: ARSession? {
        return arView?.session
    }

    // Mesh tracking
    private var meshAnchors: [UUID: ARMeshAnchor] = [:]
    private var meshEntities: [UUID: ModelEntity] = [:]
    private var anchorEntities: [UUID: AnchorEntity] = [:]
    // Track mesh anchor age for blue/white visualization
    private var meshAnchorFirstSeen: [UUID: Date] = [:]
    private var meshAnchorUpdateCount: [UUID: Int] = [:]
    
    // ═══════════════════════════════════════════════════════════════════════
    // MESH PERSISTENCE: Backup mesh data to prevent export failure
    // ═══════════════════════════════════════════════════════════════════════
    // Problem: Plain surfaces (walls) or glass surfaces may cause ARKit to lose
    // tracking and clear mesh data. This backup ensures we always have valid
    // mesh data for export.
    private var backupMeshAnchors: [UUID: ARMeshAnchor] = [:]
    private var lastBackupTime: Date = Date()
    private let backupInterval: TimeInterval = 2.0  // Backup every 2 seconds
    private var backupVertexCount: Int = 0
    private var backupFaceCount: Int = 0

    // Floor outline (AR overlay) – derived from LiDAR mesh, Polycam‑style
    private var floorYEstimate: Float?
    private var floorOutlineAnchor: AnchorEntity?
    private var floorOutlineEntity: ModelEntity?
    private var lastFloorOutlineUpdateTime: TimeInterval = 0
    private let floorOutlineUpdateInterval: TimeInterval = 0.5 // seconds

    // Scan state
    private var isScanning = false
    private var scanStartTime: Date?
    private var totalVertices: Int = 0
    private var totalFaces: Int = 0
    internal var roomBounds: (min: SIMD3<Float>, max: SIMD3<Float>)?

    // High‑resolution photo capture for production photogrammetry pipeline.
    // Photos are written directly from ARKit frames (no separate AVCaptureSession,
    // to avoid camera conflicts / ARError 102).
    private var photoMetadata: [PhotoMetadata] = []
    private var currentScanFolderURL: URL?

    // Texture capture - Enhanced for better coverage
    internal var textureFrames: [CapturedFrame] = []
    private let maxTextureFrames = 100  // Upper bound to prevent excessive memory use
    private var lastCaptureTime: TimeInterval = 0
    private var lastCaptureTransform: simd_float4x4?
    private var captureCoverageKeys: Set<String> = []
    private var pendingCoverageKey: String?
    private var cameraPositions: Set<String> = []  // Track camera positions for coverage / replacement
    
    // Capture heuristics
    private let minCaptureInterval: TimeInterval = 0.35   // Minimum time between captures (seconds)
    private let minCaptureTranslation: Float = 0.07       // Minimum translation (meters) ~7 cm
    private let minCaptureRotationDegrees: Float = 12.0   // Minimum rotation change to qualify (degrees)
    private let minCameraDistance: Float = 0.05           // 5cm minimum movement for frame replacement logic
    private let positionQuantization: Float = 0.15        // Quantize positions to 15 cm grid for coverage tracking
    private let angleQuantizationDegrees: Float = 15.0    // Quantize orientation to 15° increments for coverage tracking
    
    // Texture generation
    private var currentTexture: TextureResource?
    private var lastTextureUpdateTime = Date()
    private let textureUpdateInterval: TimeInterval = 2.0 // Update texture every 2 seconds

    // Performance tracking
    private var lastMeshUpdateTime = Date()
    private let meshUpdateThrottle: TimeInterval = 0.1 // 10 FPS mesh updates to Flutter

    // MARK: - Initialization

    init(channel: FlutterMethodChannel, arView: ARView) {
        self.flutterChannel = channel
        self.arView = arView
        super.init()

        // Set delegate on ARView's session
        arView.session.delegate = self
    }
    
    // MARK: - Event Sink Management
    
    func setEventSink(_ sink: FlutterEventSink?) {
        self.eventSink = sink
        print("📡 Event sink \(sink != nil ? "connected" : "disconnected")")
    }

    // MARK: - Public Methods

    func startRoomScan() {
        // Check if running on simulator
        #if targetEnvironment(simulator)
        sendError("AR scanning requires a physical device with LiDAR. Simulator not supported.")
        return
        #endif
        
        guard ARWorldTrackingConfiguration.supportsSceneReconstruction(.meshWithClassification) else {
            sendError("LiDAR not available on this device")
            return
        }
        
        guard arView?.session != nil else {
            sendError("ARView session not available")
            return
        }

        let config = ARWorldTrackingConfiguration()

        // Enable scene reconstruction with classification
        config.sceneReconstruction = .meshWithClassification

        // Enable scene depth for texture mapping (optional - may not be available on all devices)
        if #available(iOS 14.0, *) {
            if ARWorldTrackingConfiguration.supportsFrameSemantics(.sceneDepth) {
                config.frameSemantics = [.sceneDepth, .smoothedSceneDepth]
            }
        }

        // Use highest quality video format for texture capture
        if let highResFormat = ARWorldTrackingConfiguration.supportedVideoFormats
            .filter({ $0.imageResolution.width >= 1920 })
            .sorted(by: { $0.imageResolution.width > $1.imageResolution.width })
            .first {
            config.videoFormat = highResFormat
            print("✅ Using video format: \(highResFormat.imageResolution)")
        }

        // Enable plane detection for better room understanding
        config.planeDetection = [.horizontal, .vertical]

        // Reset tracking for new scan - use ARView's session
        guard let session = arView?.session else {
            sendError("ARView session not available")
            return
        }
        session.run(config, options: [.resetTracking, .removeExistingAnchors])

        // Reset state
        meshAnchors.removeAll()
        meshEntities.removeAll()
        textureFrames.removeAll()
        totalVertices = 0
        totalFaces = 0
        roomBounds = nil
        meshAnchorFirstSeen.removeAll()
        meshAnchorUpdateCount.removeAll()
        isScanning = true
        scanStartTime = Date()

        // Prepare disk folder for this scan and reset high‑res photo capture
        createScanFolder()
        photoMetadata.removeAll()
        
        // Reset texture capture state for new scan
        lastCaptureTime = 0
        lastCaptureTransform = nil
        captureCoverageKeys.removeAll()
        pendingCoverageKey = nil
        cameraPositions.removeAll()

        sendEvent([
            "type": "scanStarted",
            "timestamp": Date().timeIntervalSince1970
        ])

        print("🚀 Room scan started")
    }

    func stopRoomScan() {
        // MESH PERSISTENCE: Force backup before stopping to preserve current mesh
        // This ensures we have the most recent valid mesh data for export
        forceMeshBackup()
        
        isScanning = false
        pendingCoverageKey = nil
        captureCoverageKeys.removeAll()
        lastCaptureTransform = nil
        
        // Hide mesh visualization but keep camera running
        // Remove all mesh entities from scene to hide mesh
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            
            // Remove all mesh entities from the scene to hide visualization
            for (_, anchorEntity) in self.anchorEntities {
                self.arView?.scene.removeAnchor(anchorEntity)
            }
            // Clear visual entities but keep meshAnchors data for export
            self.meshEntities.removeAll()
            self.anchorEntities.removeAll()
            self.meshAnchorFirstSeen.removeAll()
            self.meshAnchorUpdateCount.removeAll()
            
            // Keep AR session running - don't pause it
            // This allows camera to continue showing
            print("⏸️ Room scan stopped - mesh hidden, camera still running")
        }

        // Send event immediately so UI updates
        sendEvent([
            "type": "scanStopped",
            "timestamp": Date().timeIntervalSince1970,
            "totalVertices": totalVertices,
            "totalFaces": totalFaces,
            "duration": scanStartTime.map { Date().timeIntervalSince($0) } ?? 0,
            // Show number of high‑res photos in UI instead of preview frames
            "capturedFrames": photoMetadata.count,
            "meshCount": meshAnchors.count
        ])
        
        // Send a mesh update event to refresh statistics
        sendEvent([
            "type": "meshUpdate",
            "totalVertices": totalVertices,
            "totalFaces": totalFaces,
            "meshCount": meshAnchors.count,
            "capturedFrames": photoMetadata.count
        ])

        print("📊 Final stats: \(meshAnchors.count) anchors, \(totalVertices) vertices, \(totalFaces) faces, \(textureFrames.count) frames")
        print("💾 Mesh data preserved for export (meshAnchors count: \(meshAnchors.count))")
        
        // Generate and apply textures AFTER scanning stops
        print("📊 Scan stopped: \(textureFrames.count) texture frames captured, \(meshAnchors.count) mesh anchors")
        
        if textureFrames.count >= 3 {
            print("🎨 Generating preview texture from \(textureFrames.count) captured frames...")
            updateTextureFromFrames()
        } else {
            print("⚠️ Not enough frames captured (\(textureFrames.count)) for texture generation (need at least 3)")
            print("💡 Try moving the device more slowly to capture more frames")
        }
    }

    func pauseRoomScan() {
        arView?.session.pause()
        sendEvent(["type": "scanPaused"])
    }

    func resumeRoomScan() {
        guard let arView = arView else {
            sendError("ARView not available")
            return
        }
        
        // Recreate the configuration if needed
        let config = ARWorldTrackingConfiguration()
        config.sceneReconstruction = .meshWithClassification
        
        if #available(iOS 14.0, *) {
            if ARWorldTrackingConfiguration.supportsFrameSemantics(.sceneDepth) {
                config.frameSemantics = [.sceneDepth, .smoothedSceneDepth]
            }
        }
        
        if let highResFormat = ARWorldTrackingConfiguration.supportedVideoFormats
            .filter({ $0.imageResolution.width >= 1920 })
            .sorted(by: { $0.imageResolution.width > $1.imageResolution.width })
            .first {
            config.videoFormat = highResFormat
        }
        
        config.planeDetection = [.horizontal, .vertical]
        
        arView.session.run(config, options: [])
        isScanning = true
        sendEvent(["type": "scanResumed"])
    }

    func clearRoomScan() {
        // Remove all mesh anchors
        guard let session = arView?.session else { return }
        for anchor in meshAnchors.values {
            session.remove(anchor: anchor)
        }
        
        // Remove all anchor entities from scene
        if let arView = arView {
            for anchorEntity in anchorEntities.values {
                arView.scene.removeAnchor(anchorEntity)
            }
        }

        meshAnchors.removeAll()
        meshEntities.removeAll()
        anchorEntities.removeAll()
        textureFrames.removeAll()
        currentTexture = nil
        totalVertices = 0
        totalFaces = 0
        roomBounds = nil
        meshAnchorFirstSeen.removeAll()
        meshAnchorUpdateCount.removeAll()
        
        // Clear backup mesh data
        backupMeshAnchors.removeAll()
        backupVertexCount = 0
        backupFaceCount = 0

        // Clear floor outline overlay
        if let floorAnchor = floorOutlineAnchor {
            arView?.scene.removeAnchor(floorAnchor)
        }
        floorOutlineAnchor = nil
        floorOutlineEntity = nil
        floorYEstimate = nil

        sendEvent(["type": "scanCleared"])

        print("🗑️ Room scan cleared")
    }

    func exportRoomMesh(format: String, includeTexture: Bool) async throws -> String {
        // ═══════════════════════════════════════════════════════════════════════
        // MESH PERSISTENCE: Use backup mesh if current mesh is empty or degraded
        // ═══════════════════════════════════════════════════════════════════════
        // This handles cases where plain surfaces (walls) or glass surfaces
        // cause ARKit to lose tracking and clear mesh data.
        
        var anchorsToExport = meshAnchors
        var usingBackup = false
        
        // Check if current mesh is empty or significantly degraded
        if meshAnchors.isEmpty {
            print("⚠️ Current mesh is EMPTY - checking backup...")
            if !backupMeshAnchors.isEmpty {
                print("✅ Using BACKUP mesh data (\(backupMeshAnchors.count) anchors, \(backupVertexCount) vertices)")
                anchorsToExport = backupMeshAnchors
                usingBackup = true
            } else {
                throw NSError(domain: "RoomScanner", code: 1, userInfo: [
                    NSLocalizedDescriptionKey: "No mesh data available. Try scanning more surfaces with texture (avoid plain walls and glass)."
                ])
            }
        } else {
            // Check if current mesh has significantly fewer data than backup
            let currentVertexCount = calculateTotalVertices(from: meshAnchors)
            if backupVertexCount > currentVertexCount * 2 && backupVertexCount > 1000 {
                print("⚠️ Current mesh degraded (\(currentVertexCount) vertices) - using backup (\(backupVertexCount) vertices)")
                anchorsToExport = backupMeshAnchors
                usingBackup = true
            }
        }
        
        guard !anchorsToExport.isEmpty else {
            throw NSError(domain: "RoomScanner", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "No mesh data available. Please scan some surfaces first."
            ])
        }

        print("📤 Starting export: format=\(format), includeTexture=\(includeTexture)")
        print("📊 Mesh data: \(anchorsToExport.count) anchors\(usingBackup ? " (from backup)" : "")")
        print("📸 Preview frames: \(textureFrames.count), high‑res photos: \(photoMetadata.count)")

        sendEvent(["type": "exportStarted", "format": format, "usingBackup": usingBackup])

        // Combine all mesh anchors into single mesh
        print("🔄 Combining \(anchorsToExport.count) mesh anchors...")
        sendEvent(["type": "exportProgress", "stage": "Combining meshes", "progress": 0.1])
        
        // Run on background thread to avoid blocking UI
        let anchorsArray = Array(anchorsToExport.values)
        let combinedMesh = try await Task.detached(priority: .userInitiated) { [weak self] in
            guard let self = self else {
                throw NSError(domain: "RoomScanner", code: 3, userInfo: [
                    NSLocalizedDescriptionKey: "Controller deallocated"
                ])
            }
            return try await self.combineMeshAnchors(anchorsArray)
        }.value
        
        print("✅ Combined mesh: \(combinedMesh.vertices.count) vertices, \(combinedMesh.faces.count / 3) faces")

        // Generate texture / UV unwrap if requested
        var meshForExport = combinedMesh
        var textureImage: UIImage?
        if includeTexture && format.lowercased() != "photogrammetry" {
            print("🎨 Generating texture from \(textureFrames.count) captured frames...")
            sendEvent(["type": "exportProgress", "stage": "Generating texture", "progress": 0.3])
            
            let textureResult = try await Task.detached(priority: .userInitiated) { [weak self] in
                guard let self = self else {
                    throw NSError(domain: "RoomScanner", code: 3, userInfo: [
                        NSLocalizedDescriptionKey: "Controller deallocated"
                    ])
                }
                return try await self.generateRoomTexture(mesh: combinedMesh)
            }.value
            
            textureImage = textureResult.texture
            meshForExport = textureResult.mesh
            
            print("✅ Texture generated: \(textureImage?.size ?? CGSize.zero)")
        } else {
            print("⏭️ Skipping texture generation")
        }

        print("💾 Writing \(format.uppercased()) file...")
        sendEvent(["type": "exportProgress", "stage": "Writing file", "progress": 0.7])

        // Export based on format - run on background thread
        let outputPath: String
        switch format.lowercased() {
        case "photogrammetry":
            // Special format: export a bundle for offline photogrammetry / server processing.
            // Writes mesh + photo metadata to a scan folder, zips it, deletes the folder,
            // and returns the zip file path.
            outputPath = try await exportPhotogrammetryZip(mesh: combinedMesh)
        case "usdz":
            outputPath = try await Task.detached(priority: .userInitiated) { [weak self] in
                guard let self = self else {
                    throw NSError(domain: "RoomScanner", code: 3, userInfo: [
                        NSLocalizedDescriptionKey: "Controller deallocated"
                    ])
                }
                return try await self.exportAsUSDZ(mesh: meshForExport, texture: textureImage)
            }.value
        case "obj":
            outputPath = try await Task.detached(priority: .userInitiated) { [weak self] in
                guard let self = self else {
                    throw NSError(domain: "RoomScanner", code: 3, userInfo: [
                        NSLocalizedDescriptionKey: "Controller deallocated"
                    ])
                }
                return try await self.exportAsOBJ(mesh: meshForExport, texture: textureImage)
            }.value
        case "ply":
            outputPath = try await Task.detached(priority: .userInitiated) { [weak self] in
                guard let self = self else {
                    throw NSError(domain: "RoomScanner", code: 3, userInfo: [
                        NSLocalizedDescriptionKey: "Controller deallocated"
                    ])
                }
                return try await self.exportAsPLY(mesh: meshForExport, includeColor: includeTexture)
            }.value
        default:
            throw NSError(domain: "RoomScanner", code: 2, userInfo: [
                NSLocalizedDescriptionKey: "Unsupported format: \(format)"
            ])
        }

        sendEvent([
            "type": "exportCompleted",
            "path": outputPath,
            "format": format,
            "vertices": totalVertices,
            "faces": totalFaces
        ])

        print("✅ Export completed successfully!")
        print("📁 File saved to: \(outputPath)")
        print("📊 Final stats: \(totalVertices) vertices, \(totalFaces) faces, \(textureFrames.count) texture frames")
        return outputPath
    }

    func getRoomStatistics() -> [String: Any] {
        var bounds: [String: Any] = [:]
        if let roomBounds = roomBounds {
            bounds = [
                "min": [roomBounds.min.x, roomBounds.min.y, roomBounds.min.z],
                "max": [roomBounds.max.x, roomBounds.max.y, roomBounds.max.z]
            ]
        }

        return [
            "isScanning": isScanning,
            "totalVertices": totalVertices,
            "totalFaces": totalFaces,
            "meshCount": meshAnchors.count,
            // Report number of high‑res photos used for photogrammetry
            "capturedFrames": photoMetadata.count,
            "scanDuration": scanStartTime.map { Date().timeIntervalSince($0) } ?? 0,
            "roomBounds": bounds.isEmpty ? NSNull() : bounds
        ]
    }

    // MARK: - Private Methods

    // MARK: - High‑res photo keyframe selection

    private var lastCapturedPose: simd_float4x4?
    private var lastCapturedTime: TimeInterval = 0

    /// Decide whether the current ARFrame should trigger a high‑resolution
    /// photo capture for photogrammetry.
    ///
    /// We do **not** delete any previously captured photos; this only controls
    /// how often we add a *new* photo. A dense but throttled stream avoids
    /// freezing the app while still giving the server many images.
    private func shouldCaptureKeyframe(for frame: ARFrame) -> Bool {
        let now = frame.timestamp
        let minInterval: TimeInterval = 0.25 // ≈ 4 photos / second
        
        // Time‑based throttle
        guard now - lastCapturedTime >= minInterval else {
            return false
        }
        
        // If we don't have a previous pose yet, always capture the first frame
        guard let lastPose = lastCapturedPose else {
            return true
        }
        
        // Also require some motion so we don't spam nearly‑identical views
        let t0 = lastPose.columns.3
        let t1 = frame.camera.transform.columns.3
        let p0 = SIMD3<Float>(t0.x, t0.y, t0.z)
        let p1 = SIMD3<Float>(t1.x, t1.y, t1.z)
        let translation = simd_distance(p0, p1)
        let rotation = rotationDeltaDegrees(from: lastPose, to: frame.camera.transform)
        
        // Roughly: move at least ~5 cm OR rotate ~5° before taking next keyframe
        if translation < 0.05 && rotation < 5.0 {
            return false
        }
        
        return true
    }

    private func requestPhotoCapture(from frame: ARFrame) {
        guard let folder = currentScanFolderURL else { return }

        lastCapturedTime = frame.timestamp
        lastCapturedPose = frame.camera.transform

        let intr = frame.camera.intrinsics
        let transform = frame.camera.transform

        // Derive a deterministic file name from timestamp (milliseconds)
        let tsMillis = Int(frame.timestamp * 1000.0)
        let fileName = String(format: "photo_%013d.jpg", tsMillis)

        let intrinsics = CameraIntrinsics(
            fx: Double(intr.columns.0.x),
            fy: Double(intr.columns.1.y),
            cx: Double(intr.columns.2.x),
            cy: Double(intr.columns.2.y)
        )

        let meta = PhotoMetadata(
            timestamp: frame.timestamp,
            fileName: fileName,
            intrinsics: intrinsics,
            transform: transform
        )

        savePhotogrammetryFrame(from: frame, metadata: meta, in: folder)
        photoMetadata.append(meta)
        print("📸 Captured photogrammetry keyframe #\(photoMetadata.count) -> \(fileName)")
    }

    /// Create a new folder under the app's Documents directory to hold all
    /// artifacts for the current scan (mesh, photos, manifest).
    private func createScanFolder() {
        let fileManager = FileManager.default
        guard let documentsURL = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first else {
            print("⚠️ Unable to locate Documents directory for scan folder")
            return
        }
        let timestamp = Int(Date().timeIntervalSince1970)
        let folderURL = documentsURL.appendingPathComponent("scan_\(timestamp)", isDirectory: true)
        do {
            try fileManager.createDirectory(at: folderURL, withIntermediateDirectories: true)
            currentScanFolderURL = folderURL
            print("📁 Created scan folder at: \(folderURL.path)")
        } catch {
            print("⚠️ Failed to create scan folder: \(error)")
        }
    }

    /// Save a JPEG derived from the ARKit frame's capturedImage into the scan
    /// folder under photos/, without starting a second camera session.
    private func savePhotogrammetryFrame(from frame: ARFrame,
                                         metadata: PhotoMetadata,
                                         in folder: URL) {
        let pixelBuffer = frame.capturedImage
        let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
        let context = CIContext()

        guard let cgImage = context.createCGImage(ciImage, from: ciImage.extent) else {
            print("⚠️ Failed to create CGImage from ARFrame pixel buffer")
            return
        }

        let uiImage = UIImage(cgImage: cgImage, scale: 1.0, orientation: .right)
        // SERVER-OPTIMIZED: Good quality, faster upload/processing
        guard let jpegData = uiImage.jpegData(compressionQuality: 0.88) else {
            print("⚠️ Failed to create JPEG data from ARFrame image")
            return
        }

        let fileManager = FileManager.default
        let photosFolder = folder.appendingPathComponent("photos", isDirectory: true)
        do {
            try fileManager.createDirectory(at: photosFolder, withIntermediateDirectories: true)
            let fileURL = photosFolder.appendingPathComponent(metadata.fileName)
            try jpegData.write(to: fileURL)
            print("📸 Saved ARKit frame for photogrammetry: \(fileURL.lastPathComponent)")
        } catch {
            print("⚠️ Failed to save photogrammetry frame: \(error)")
        }
    }

    // MARK: - Legacy texture frame capture (kept for compatibility, but not used for production pipeline)

    private func shouldCaptureTextureFrame(frame: ARFrame) -> Bool {
        guard isScanning else { return false }
        
        // Skip if tracking is not reliable yet
        switch frame.camera.trackingState {
        case .normal:
            break
        case .limited, .notAvailable:
            return false
        }
        
        // Wait until we have some geometry before capturing textures
        if textureFrames.isEmpty && (meshAnchors.isEmpty || totalVertices == 0) {
            pendingCoverageKey = nil
            return false
        }
        
        let currentTime = frame.timestamp
        let cameraTransform = frame.camera.transform
        let cameraPosition = SIMD3<Float>(
            cameraTransform.columns.3.x,
            cameraTransform.columns.3.y,
            cameraTransform.columns.3.z
        )
        
        let coverageKey = makeCoverageKey(for: cameraTransform)
        pendingCoverageKey = coverageKey
        
        // Always capture the very first valid frame after we have geometry
        guard let lastTransform = lastCaptureTransform, lastCaptureTime > 0 else {
            return true
        }
        
        let timeSinceLastCapture = currentTime - lastCaptureTime
        if timeSinceLastCapture < minCaptureInterval {
            pendingCoverageKey = nil
            return false
        }
        
        let lastPosition = SIMD3<Float>(
            lastTransform.columns.3.x,
            lastTransform.columns.3.y,
            lastTransform.columns.3.z
        )
        let translationDelta = simd_distance(cameraPosition, lastPosition)
        let rotationDelta = rotationDeltaDegrees(from: lastTransform, to: cameraTransform)
        
        let movedEnough = translationDelta >= minCaptureTranslation
        let rotatedEnough = rotationDelta >= minCaptureRotationDegrees
        
        if !movedEnough && !rotatedEnough {
            pendingCoverageKey = nil
            return false
        }
        
        // If this view has already been captured, require a more substantial change
        if captureCoverageKeys.contains(coverageKey) {
            let translationThreshold = minCaptureTranslation * 1.5
            let rotationThreshold = minCaptureRotationDegrees * 1.5
            if translationDelta < translationThreshold && rotationDelta < rotationThreshold {
                pendingCoverageKey = nil
                return false
            }
        }
        
        return true
    }
    
    private func makeCoverageKey(for transform: simd_float4x4) -> String {
        let position = SIMD3<Float>(
            transform.columns.3.x,
            transform.columns.3.y,
            transform.columns.3.z
        )
        let positionPrecision = max(positionQuantization, 0.01)
        let px = Int(round(position.x / positionPrecision))
        let py = Int(round(position.y / positionPrecision))
        let pz = Int(round(position.z / positionPrecision))
        
        // Camera looks down negative Z axis
        let forward = -SIMD3<Float>(transform.columns.2.x,
                                    transform.columns.2.y,
                                    transform.columns.2.z)
        let normalizedForward = simd_normalize(forward)
        let yaw = atan2(normalizedForward.x, normalizedForward.z)
        let clampedY = max(-1.0, min(1.0, normalizedForward.y))
        let pitch = asin(clampedY)
        
        let angleStep = max(angleQuantizationDegrees, 1.0) * .pi / 180.0
        let yawIndex = Int(round(yaw / angleStep))
        let pitchIndex = Int(round(pitch / angleStep))
        
        return "\(px)_\(py)_\(pz)|\(yawIndex)_\(pitchIndex)"
    }
    
    private func rotationDeltaDegrees(from oldTransform: simd_float4x4, to newTransform: simd_float4x4) -> Float {
        let fromQuat = simd_quatf(oldTransform)
        let toQuat = simd_quatf(newTransform)
        let delta = toQuat * simd_inverse(fromQuat)
        let angleRadians = abs(delta.angle)
        return angleRadians * 180.0 / .pi
    }

    private func captureTextureFrame(_ frame: ARFrame) {
        // Copy the pixel buffer immediately to avoid retaining ARFrame
        // This prevents the "delegate is retaining ARFrames" warning
        let pixelBuffer = frame.capturedImage
        let copiedPixelBuffer = copyPixelBuffer(pixelBuffer)
        
        guard let copiedBuffer = copiedPixelBuffer else {
            print("⚠️ Failed to copy pixel buffer")
            return
        }
        
        let cameraTransform = frame.camera.transform
        let cameraPosition = SIMD3<Float>(
            cameraTransform.columns.3.x,
            cameraTransform.columns.3.y,
            cameraTransform.columns.3.z
        )
        
        // Scale intrinsics to match downsampled image (half resolution)
        // fx, fy, cx, cy all need to be scaled by 0.5
        let originalIntrinsics = frame.camera.intrinsics
        var scaledIntrinsics = originalIntrinsics
        scaledIntrinsics.columns.0.x *= 0.5  // fx
        scaledIntrinsics.columns.1.y *= 0.5  // fy
        scaledIntrinsics.columns.2.x *= 0.5  // cx
        scaledIntrinsics.columns.2.y *= 0.5  // cy
        
        // Create position key for tracking
        let positionKey = String(format: "%.2f,%.2f,%.2f", cameraPosition.x, cameraPosition.y, cameraPosition.z)

        let capturedFrame = CapturedFrame(
            image: copiedBuffer,
            cameraTransform: cameraTransform,
            cameraIntrinsics: scaledIntrinsics,
            cameraPosition: cameraPosition,
            timestamp: frame.timestamp
        )
        
        // Smart frame management: replace old frames from similar positions
        if textureFrames.count >= maxTextureFrames {
            // Try to find and replace a frame from a similar position
            var replaced = false
            for (index, existingFrame) in textureFrames.enumerated() {
                let existingPosition = existingFrame.cameraPosition
                let distance = simd_distance(cameraPosition, existingPosition)
                
                // If this new frame is from a similar position, replace the old one
                if distance < minCameraDistance * 2 {
                    textureFrames[index] = capturedFrame
                    replaced = true
                    print("🔄 Replaced frame \(index) from similar position")
                    break
                }
            }
            
            // If no similar position found, remove oldest
            if !replaced {
                textureFrames.removeFirst()
                textureFrames.append(capturedFrame)
                print("🔄 Removed oldest frame, added new")
            }
        } else {
            textureFrames.append(capturedFrame)
        }
        
        if let coverageKey = pendingCoverageKey {
            captureCoverageKeys.insert(coverageKey)
            pendingCoverageKey = nil
        }
        
        cameraPositions.insert(positionKey)
        lastCaptureTransform = cameraTransform
        lastCaptureTime = frame.timestamp
        
        print("📸 Captured texture frame \(textureFrames.count)/\(maxTextureFrames) at position (\(String(format: "%.2f", cameraPosition.x)), \(String(format: "%.2f", cameraPosition.y)), \(String(format: "%.2f", cameraPosition.z)))")
    }
    
    private func copyPixelBuffer(_ pixelBuffer: CVPixelBuffer) -> CVPixelBuffer? {
        // Downsample to reduce memory usage: 3840x2160 -> 1920x1080 (4x less memory)
        // This reduces memory from ~25MB per frame to ~6MB per frame
        let originalWidth = CVPixelBufferGetWidth(pixelBuffer)
        let originalHeight = CVPixelBufferGetHeight(pixelBuffer)
        
        // Target resolution: half the original (1920x1080 for 4K input)
        let targetWidth = originalWidth / 2
        let targetHeight = originalHeight / 2
        
        // Create downsampled pixel buffer
        var downsampledBuffer: CVPixelBuffer?
        let status = CVPixelBufferCreate(
            kCFAllocatorDefault,
            targetWidth,
            targetHeight,
            CVPixelBufferGetPixelFormatType(pixelBuffer),
            nil,
            &downsampledBuffer
        )
        
        guard status == kCVReturnSuccess, let outputBuffer = downsampledBuffer else {
            return nil
        }
        
        // Use CoreImage to downsample efficiently
        let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
        let context = CIContext(options: [.useSoftwareRenderer: false])
        
        // Scale transform
        let scaleTransform = CGAffineTransform(scaleX: CGFloat(targetWidth) / CGFloat(originalWidth),
                                                y: CGFloat(targetHeight) / CGFloat(originalHeight))
        let scaledImage = ciImage.transformed(by: scaleTransform)
        
        // Render to downsampled buffer
        context.render(scaledImage, to: outputBuffer)
        
        return outputBuffer
    }

    private func updateRoomBounds(meshAnchor: ARMeshAnchor) {
        let vertices = meshAnchor.geometry.vertices
        let transform = meshAnchor.transform

        // Use safer buffer access with bounds checking
        let buffer = vertices.buffer
        let bufferLength = buffer.length
        let baseOffset = vertices.offset
        let stride = vertices.stride
        
        // Sample vertices to avoid processing all (performance optimization)
        // Process every Nth vertex for bounds calculation
        let sampleStep = max(1, vertices.count / min(100, vertices.count))
        
        for i in Swift.stride(from: 0, to: vertices.count, by: sampleStep) {
            let byteOffset = baseOffset + (i * stride)
            
            // Bounds check to prevent crash
            guard byteOffset + MemoryLayout<SIMD3<Float>>.size <= bufferLength else {
                continue
            }
            
            let vertexPtr = buffer.contents()
                .advanced(by: byteOffset)
                .assumingMemoryBound(to: SIMD3<Float>.self)
            let localVertex = vertexPtr.pointee
            let worldVertex = transform * SIMD4<Float>(localVertex.x, localVertex.y, localVertex.z, 1.0)
            let position = SIMD3<Float>(worldVertex.x, worldVertex.y, worldVertex.z)

            if let bounds = roomBounds {
                roomBounds = (
                    min: SIMD3<Float>(
                        min(bounds.min.x, position.x),
                        min(bounds.min.y, position.y),
                        min(bounds.min.z, position.z)
                    ),
                    max: SIMD3<Float>(
                        max(bounds.max.x, position.x),
                        max(bounds.max.y, position.y),
                        max(bounds.max.z, position.z)
                    )
                )
            } else {
                roomBounds = (min: position, max: position)
            }
        }
    }

    // MARK: - Floor plane & outline (AR overlay)

    private func handlePlaneAnchor(_ plane: ARPlaneAnchor) {
        // Prefer classified floor plane when available (iOS 16.0+)
        if #available(iOS 16.0, *) {
            // Use switch to avoid == operator requirement
            switch plane.classification {
            case .floor:
                floorYEstimate = plane.transform.columns.3.y
                return
            default:
                break
            }
        }

        // Fallback: track the lowest horizontal plane as floor
        let y = plane.transform.columns.3.y
        if let current = floorYEstimate {
            if y < current {
                floorYEstimate = y
            }
        } else {
            floorYEstimate = y
        }
    }

    /// Periodically recompute a simple floor footprint from LiDAR mesh and
    /// render it as a translucent polygon in AR, Polycam‑style.
    private func updateFloorOutlineIfNeeded() {
        guard let floorY = floorYEstimate else { return }
        guard let arView = arView else { return }

        let now = CACurrentMediaTime()
        guard now - lastFloorOutlineUpdateTime >= floorOutlineUpdateInterval else { return }
        lastFloorOutlineUpdateTime = now

        // Collect candidate floor points from all mesh anchors
        var floorPointsWorld: [SIMD3<Float>] = []
        floorPointsWorld.reserveCapacity(256)

        let tolerance: Float = 0.05 // ±5 cm around estimated floor

        for anchor in meshAnchors.values {
            let geometry = anchor.geometry
            let vertices = geometry.vertices

            let buffer = vertices.buffer
            let bufferLength = buffer.length
            let baseOffset = vertices.offset
            let stride = vertices.stride

            // Sample vertices to limit cost
            let vertexCount = Int(vertices.count)
            let sampleStep = max(1, vertexCount / min(400, vertexCount))

            for i in Swift.stride(from: 0, to: vertexCount, by: sampleStep) {
                let byteOffset = baseOffset + i * stride
                guard byteOffset + MemoryLayout<SIMD3<Float>>.size <= bufferLength else { continue }

                let ptr = buffer.contents()
                    .advanced(by: byteOffset)
                    .assumingMemoryBound(to: SIMD3<Float>.self)
                let local = ptr.pointee
                let world4 = anchor.transform * SIMD4<Float>(local.x, local.y, local.z, 1.0)
                let world = SIMD3<Float>(world4.x, world4.y, world4.z)

                if abs(world.y - floorY) < tolerance {
                    floorPointsWorld.append(world)
                }
            }
        }

        guard floorPointsWorld.count >= 8 else { return }

        // Project to XZ for footprint and compute convex hull
        let hull2D = convexHullXZ(points: floorPointsWorld.map { SIMD2<Float>($0.x, $0.z) })
        guard hull2D.count >= 3 else { return }

        // Rebuild full 3D hull points at floorY
        let hull3D: [SIMD3<Float>] = hull2D.map { p in
            SIMD3<Float>(p.x, floorY, p.y)
        }

        updateFloorOutlineEntity(with: hull3D, in: arView)
    }

    /// Convex hull in XZ plane using Andrew's monotone chain.
    private func convexHullXZ(points: [SIMD2<Float>]) -> [SIMD2<Float>] {
        guard points.count > 2 else { return points }

        let sorted = points.sorted { (a, b) in
            if a.x == b.x { return a.y < b.y }
            return a.x < b.x
        }

        func cross(_ o: SIMD2<Float>, _ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Float {
            (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x)
        }

        var lower: [SIMD2<Float>] = []
        for p in sorted {
            while lower.count >= 2 && cross(lower[lower.count - 2], lower[lower.count - 1], p) <= 0 {
                lower.removeLast()
            }
            lower.append(p)
        }

        var upper: [SIMD2<Float>] = []
        for p in sorted.reversed() {
            while upper.count >= 2 && cross(upper[upper.count - 2], upper[upper.count - 1], p) <= 0 {
                upper.removeLast()
            }
            upper.append(p)
        }

        lower.removeLast()
        upper.removeLast()
        return lower + upper
    }

    /// Build / update a translucent floor polygon entity from the hull points.
    private func updateFloorOutlineEntity(with hullWorld: [SIMD3<Float>], in arView: ARView) {
        guard hullWorld.count >= 3 else { return }

        // Centre of hull for anchor position
        let sum = hullWorld.reduce(SIMD3<Float>(repeating: 0)) { $0 + $1 }
        let center = sum / Float(hullWorld.count)

        // Local positions: first vertex is centre (fan), then hull points relative to centre
        var positions: [SIMD3<Float>] = [SIMD3<Float>(repeating: 0)]
        positions.append(contentsOf: hullWorld.map { $0 - center })

        // Triangulate as fan from centre
        var indices: [UInt32] = []
        if positions.count >= 4 {
            for i in 1..<(positions.count - 1) {
                indices.append(0)
                indices.append(UInt32(i))
                indices.append(UInt32(i + 1))
            }
        }

        guard !indices.isEmpty else { return }

        if #available(iOS 15.0, *) {
            var descriptor = MeshDescriptor()
            descriptor.positions = MeshBuffer(positions)
            descriptor.primitives = .triangles(indices)

            guard let mesh = try? MeshResource.generate(from: [descriptor]) else {
                return
            }

            var material = SimpleMaterial()
            // Subtle white translucent fill over the floor
            material.color = .init(tint: UIColor.white.withAlphaComponent(0.18), texture: nil)
            material.metallic = 0.0
            material.roughness = 0.2

            let entity = ModelEntity(mesh: mesh, materials: [material])

            // Create / update anchor at centre
            let anchor: AnchorEntity
            if let existing = floorOutlineAnchor {
                anchor = existing
                anchor.position = center
            } else {
                anchor = AnchorEntity(world: center)
                floorOutlineAnchor = anchor
                arView.scene.addAnchor(anchor)
            }

            // Replace previous outline entity
            if let old = floorOutlineEntity {
                old.removeFromParent()
            }
            floorOutlineEntity = entity
            anchor.addChild(entity)
        }
    }

    private func sendEvent(_ data: [String: Any]) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            if let sink = self.eventSink {
                sink(data)
            } else {
                print("⚠️ Event sink not available, cannot send event: \(data["type"] ?? "unknown")")
            }
        }
    }

    private func sendError(_ message: String) {
        sendEvent([
            "type": "error",
            "message": message
        ])
    }
}

// MARK: - ARSessionDelegate

extension RoomScannerController: ARSessionDelegate {
    
    func session(_ session: ARSession, didFailWithError error: Error) {
        print("❌ AR Session failed: \(error.localizedDescription)")
        
        if let arError = error as? ARError {
            print("   Error code: \(arError.code)")
            print("   Error info: \(arError.errorUserInfo)")
            
            switch arError.code {
            case .cameraUnauthorized:
                sendError("Camera permission denied. Please enable camera access in Settings.")
            case .unsupportedConfiguration:
                sendError("AR configuration not supported on this device.")
            case .sensorUnavailable:
                sendError("Camera sensor unavailable. Please try again.")
            case .sensorFailed:
                sendError("Camera sensor failed. Please restart the app.")
            case .worldTrackingFailed:
                sendError("World tracking failed. Please try again.")
            default:
                sendError("AR error: \(error.localizedDescription)")
            }
        } else {
            sendError("AR error: \(error.localizedDescription)")
        }
    }
    
    func sessionWasInterrupted(_ session: ARSession) {
        print("⏸️ AR Session interrupted")
        sendEvent(["type": "sessionInterrupted"])
    }
    
    func sessionInterruptionEnded(_ session: ARSession) {
        print("▶️ AR Session interruption ended")
        sendEvent(["type": "sessionResumed"])
    }

    func session(_ session: ARSession, didAdd anchors: [ARAnchor]) {
        // Only process anchors when actively scanning
        guard isScanning else { return }
        for anchor in anchors {
            if let meshAnchor = anchor as? ARMeshAnchor {
                processMeshAnchor(meshAnchor, isNew: true)
            } else if let plane = anchor as? ARPlaneAnchor {
                handlePlaneAnchor(plane)
            }
        }
    }

    func session(_ session: ARSession, didUpdate anchors: [ARAnchor]) {
        // Only process anchors when actively scanning
        guard isScanning else { return }
        for anchor in anchors {
            if let meshAnchor = anchor as? ARMeshAnchor {
                processMeshAnchor(meshAnchor, isNew: false)
            } else if let plane = anchor as? ARPlaneAnchor {
                handlePlaneAnchor(plane)
            }
        }
    }

    func session(_ session: ARSession, didRemove anchors: [ARAnchor]) {
        for anchor in anchors {
            if let meshAnchor = anchor as? ARMeshAnchor {
                meshAnchors.removeValue(forKey: meshAnchor.identifier)
                meshEntities.removeValue(forKey: meshAnchor.identifier)
                
                // Remove anchor entity from scene
                if let anchorEntity = anchorEntities[meshAnchor.identifier] {
                    arView?.scene.removeAnchor(anchorEntity)
                    anchorEntities.removeValue(forKey: meshAnchor.identifier)
                }
            }
        }
    }

    func session(_ session: ARSession, didUpdate frame: ARFrame) {
        guard isScanning else { return }

        // Decide if this frame should become a high‑res photogrammetry keyframe
        if shouldCaptureKeyframe(for: frame) {
            requestPhotoCapture(from: frame)
        }

        // (Optional) Capture low‑res texture frames for on‑device preview only.
        // These are *not* used for the production photogrammetry pipeline.
        if shouldCaptureTextureFrame(frame: frame) {
            captureTextureFrame(frame)
        }

        // Throttle mesh updates to Flutter
        let now = Date()
        guard now.timeIntervalSince(lastMeshUpdateTime) >= meshUpdateThrottle else { return }
        lastMeshUpdateTime = now

        // Send statistics update
        sendEvent([
            "type": "meshUpdate",
            "totalVertices": totalVertices,
            "totalFaces": totalFaces,
            "meshCount": meshAnchors.count,
            // Report number of high‑res photos (photogrammetry data), not
            // preview texture frames which are capped at 100.
            "capturedFrames": photoMetadata.count,
            "timestamp": frame.timestamp
        ])
    }

    private func processMeshAnchor(_ meshAnchor: ARMeshAnchor, isNew: Bool) {
        // Store mesh anchor
        meshAnchors[meshAnchor.identifier] = meshAnchor
        
        // Track mesh anchor age for blue/white visualization
        if isNew {
            meshAnchorFirstSeen[meshAnchor.identifier] = Date()
            meshAnchorUpdateCount[meshAnchor.identifier] = 1
        } else {
            meshAnchorUpdateCount[meshAnchor.identifier] = (meshAnchorUpdateCount[meshAnchor.identifier] ?? 0) + 1
        }

        // Update statistics
        let geometry = meshAnchor.geometry
        print("📦 Processing mesh anchor \(meshAnchor.identifier): vertices=\(geometry.vertices.count), faces=\(geometry.faces.count), isNew=\(isNew)")
        if isNew {
            totalVertices += geometry.vertices.count
            totalFaces += geometry.faces.count
        } else {
            // Recalculate totals
            totalVertices = meshAnchors.values.reduce(0) { $0 + $1.geometry.vertices.count }
            totalFaces = meshAnchors.values.reduce(0) { $0 + $1.geometry.faces.count }
        }
        
        // MESH PERSISTENCE: Backup mesh data periodically to prevent data loss
        // on plain/glass surfaces that may cause tracking issues
        backupMeshDataIfBetter()

        // Update room bounds
        updateRoomBounds(meshAnchor: meshAnchor)

        // Update floor outline overlay (derived from LiDAR mesh)
        updateFloorOutlineIfNeeded()

        // Only create visual entities when actively scanning
        // After stopping, we keep meshAnchors data but don't show visuals
        guard isScanning else { return }

        // Create or update visual entity (for ARView display)
        if let arView = arView {
            if #available(iOS 15.0, *) {
                // Check if we already have an anchor for this mesh
                var anchorEntity = anchorEntities[meshAnchor.identifier]
                
                if let existingEntity = meshEntities[meshAnchor.identifier] {
                    // Remove old entity from anchor
                    if let anchor = anchorEntity {
                        anchor.removeChild(existingEntity)
                    }
                }
                
                // Create new mesh entity with updated geometry
                // Determine color based on mesh age: blue for new/uncertain, white for stable/detected
                let isStable = determineMeshStability(meshAnchor: meshAnchor)
                let entity = createMeshEntity(from: meshAnchor, isStable: isStable)
                meshEntities[meshAnchor.identifier] = entity

                // Create or reuse anchor
                if anchorEntity == nil {
                    anchorEntity = AnchorEntity()
                    anchorEntities[meshAnchor.identifier] = anchorEntity
                    arView.scene.addAnchor(anchorEntity!)
                }
                
                // Add entity to anchor
                anchorEntity!.addChild(entity)
                
                // If texture becomes available later, update this entity
                // This is handled by updateAllMeshEntitiesWithTexture()
            }
        }
    }

    /// Determines if a mesh anchor is stable (well-detected) or uncertain (new/unseen)
    private func determineMeshStability(meshAnchor: ARMeshAnchor) -> Bool {
        let anchorId = meshAnchor.identifier
        
        // Check update count - stable meshes are updated multiple times
        let updateCount = meshAnchorUpdateCount[anchorId] ?? 0
        if updateCount >= 3 {
            return true // Stable - well-detected
        }
        
        // Check age - meshes older than 2 seconds are considered stable
        if let firstSeen = meshAnchorFirstSeen[anchorId] {
            let age = Date().timeIntervalSince(firstSeen)
            if age >= 2.0 {
                return true // Stable - been around for a while
            }
        }
        
        return false // Uncertain - new or recently added
    }
    
    @available(iOS 15.0, *)
    private func createMeshEntity(from meshAnchor: ARMeshAnchor, isStable: Bool = false) -> ModelEntity {
        let meshGeometry = meshAnchor.geometry
        let vertices = meshGeometry.vertices
        let normals = meshGeometry.normals
        let faces = meshGeometry.faces

        // Create MeshDescriptor
        var descriptor = MeshDescriptor()

        // Positions - use safer buffer access
        let vertexBuffer = vertices.buffer
        let vertexBufferLength = vertexBuffer.length
        let vertexBaseOffset = vertices.offset
        let vertexStride = vertices.stride
        var positions: [SIMD3<Float>] = []
        for i in 0..<vertices.count {
            let byteOffset = vertexBaseOffset + (i * vertexStride)
            guard byteOffset + MemoryLayout<SIMD3<Float>>.size <= vertexBufferLength else {
                continue
            }
            let vertexPtr = vertexBuffer.contents()
                .advanced(by: byteOffset)
                .assumingMemoryBound(to: SIMD3<Float>.self)
            let vertex = vertexPtr.pointee
            positions.append(SIMD3<Float>(vertex.x, vertex.y, vertex.z))
        }
        descriptor.positions = MeshBuffer(positions)

        // Normals - use safer buffer access
        let normalBuffer = normals.buffer
        let normalBufferLength = normalBuffer.length
        let normalBaseOffset = normals.offset
        let normalStride = normals.stride
        var normalData: [SIMD3<Float>] = []
        for i in 0..<normals.count {
            let byteOffset = normalBaseOffset + (i * normalStride)
            guard byteOffset + MemoryLayout<SIMD3<Float>>.size <= normalBufferLength else {
                continue
            }
            let normalPtr = normalBuffer.contents()
                .advanced(by: byteOffset)
                .assumingMemoryBound(to: SIMD3<Float>.self)
            let normal = normalPtr.pointee
            normalData.append(SIMD3<Float>(normal.x, normal.y, normal.z))
        }
        descriptor.normals = MeshBuffer(normalData)

        // Faces
        var indices: [UInt32] = []
        for i in 0..<faces.count {
            let face = faces[i]
            // face indices are Int32, convert to UInt32
            // Validate indices are within bounds
            let idx0 = UInt32(face[0])
            let idx1 = UInt32(face[1])
            let idx2 = UInt32(face[2])
            
            // Ensure indices are valid
            guard idx0 < positions.count && idx1 < positions.count && idx2 < positions.count else {
                continue // Skip invalid face
            }
            
            indices.append(contentsOf: [idx0, idx1, idx2])
        }
        
        // Validate mesh data before creating resource
        guard !positions.isEmpty, !indices.isEmpty, indices.count % 3 == 0 else {
            print("⚠️ Invalid mesh data for anchor \(meshAnchor.identifier): positions=\(positions.count), indices=\(indices.count), vertices.count=\(vertices.count), faces.count=\(faces.count)")
            // Return a simple placeholder entity
            return createPlaceholderEntity(transform: meshAnchor.transform)
        }
        
        // Ensure normals match positions count
        if normalData.count != positions.count {
            // Generate normals if count doesn't match
            normalData = Array(repeating: SIMD3<Float>(0, 1, 0), count: positions.count)
            descriptor.normals = MeshBuffer(normalData)
        }
        
        // Generate UV coordinates for texture mapping
        let uvCoordinates = generateUVCoordinatesForAnchor(
            vertices: positions,
            normals: normalData,
            transform: meshAnchor.transform
        )
        descriptor.textureCoordinates = MeshBuffer(uvCoordinates)
        
        descriptor.primitives = .triangles(indices)

        // Create mesh resource with error handling
        guard let meshResource = try? MeshResource.generate(from: [descriptor]) else {
            print("⚠️ Failed to generate mesh resource")
            return createPlaceholderEntity(transform: meshAnchor.transform)
        }
        
        // Note: Mesh smoothness is improved by using the normals from ARKit
        // Additional smoothing would require post-processing algorithms

        // Create material WITHOUT texture during scanning
        // Textures will only be applied after scanning stops
        var material = SimpleMaterial()
        
        // Polycam-style: White solid for detected surfaces, Blue solid for unseen/uncertain areas
        // Note: This method is iOS 15.0+ only, so we can use color API directly
        if let texture = currentTexture {
            // If texture exists (after scanning), use it
            material.color = .init(tint: .white.withAlphaComponent(1.0), texture: .init(texture))
            material.metallic = 0.0
            material.roughness = 0.3
        } else {
            // During scanning: color based on mesh stability
            if isStable {
                // White solid for scanned areas (reduced opacity)
                material.color = .init(tint: .white.withAlphaComponent(0.7), texture: nil)
                material.metallic = 0.0
                material.roughness = 0.3  // Lower roughness for smoother white surfaces
            } else {
                // Blue solid for unseen/uncertain areas (reduced opacity)
                material.color = .init(tint: UIColor(red: 0.2, green: 0.5, blue: 1.0, alpha: 0.6), texture: nil)
                material.metallic = 0.0
                material.roughness = 0.6  // Medium roughness
            }
        }

        // Create entity
        let entity = ModelEntity(mesh: meshResource, materials: [material])
        entity.transform = Transform(matrix: meshAnchor.transform)

        return entity
    }

    private func updateMeshEntity(_ entity: ModelEntity, with meshAnchor: ARMeshAnchor) {
        // Update transform
        entity.transform = Transform(matrix: meshAnchor.transform)

        // In production, you might want to update the mesh geometry too
        // For performance, we'll just update the transform
    }
    
    @available(iOS 15.0, *)
    private func createPlaceholderEntity(transform: simd_float4x4) -> ModelEntity {
        // Create a simple placeholder entity when mesh generation fails
        // This prevents crashes and allows the app to continue
        let box = MeshResource.generateBox(size: 0.1)
        var material = SimpleMaterial()
        material.color = .init(tint: .red.withAlphaComponent(0.5), texture: nil)
        let entity = ModelEntity(mesh: box, materials: [material])
        entity.transform = Transform(matrix: transform)
        return entity
    }
    
    // MARK: - Texture Generation
    
    private func generateUVCoordinatesForAnchor(
        vertices: [SIMD3<Float>],
        normals: [SIMD3<Float>],
        transform: simd_float4x4
    ) -> [SIMD2<Float>] {
        // Transform vertices to world space for bounds calculation
        var worldVertices: [SIMD3<Float>] = []
        for vertex in vertices {
            let worldVertex = transform * SIMD4<Float>(vertex.x, vertex.y, vertex.z, 1.0)
            worldVertices.append(SIMD3<Float>(worldVertex.x, worldVertex.y, worldVertex.z))
        }
        
        // Calculate bounds
        guard let minX = worldVertices.map({ $0.x }).min(),
              let maxX = worldVertices.map({ $0.x }).max(),
              let minY = worldVertices.map({ $0.y }).min(),
              let maxY = worldVertices.map({ $0.y }).max(),
              let minZ = worldVertices.map({ $0.z }).min(),
              let maxZ = worldVertices.map({ $0.z }).max() else {
            return vertices.map { _ in SIMD2<Float>(0, 0) }
        }
        
        let size = SIMD3<Float>(maxX - minX, maxY - minY, maxZ - minZ)
        // Use actual dimensions instead of maxDimension to reduce stretching
        // This gives better aspect ratio preservation
        let sizeX = size.x
        let sizeY = size.y
        let sizeZ = size.z
        
        // Generate UV coordinates based on dominant normal direction
        return zip(worldVertices, normals).map { vertex, normal in
            let absNormal = abs(normal)
            var u: Float
            var v: Float
            
            if absNormal.x > absNormal.y && absNormal.x > absNormal.z {
                // YZ plane (wall facing X)
                // Use actual Y and Z dimensions to preserve aspect ratio
                u = (vertex.y - minY) / max(sizeY, 0.001)
                v = (vertex.z - minZ) / max(sizeZ, 0.001)
            } else if absNormal.y > absNormal.z {
                // XZ plane (floor/ceiling)
                // Use actual X and Z dimensions
                u = (vertex.x - minX) / max(sizeX, 0.001)
                v = (vertex.z - minZ) / max(sizeZ, 0.001)
            } else {
                // XY plane (wall facing Z)
                // Use actual X and Y dimensions
                u = (vertex.x - minX) / max(sizeX, 0.001)
                v = (vertex.y - minY) / max(sizeY, 0.001)
            }
            
            // Clamp to [0, 1] range
            u = max(0, min(1, u))
            v = max(0, min(1, v))
            
            // Flip V coordinate: image coordinates are top-down (0 at top), 
            // but UV coordinates are bottom-up (0 at bottom)
            v = 1.0 - v
            
            // Also flip U coordinate to fix horizontal reversal
            // ARKit camera images may be mirrored
            u = 1.0 - u
            
            return SIMD2<Float>(u, v)
        }
    }
    
    private func updateTextureFromFrames() {
        guard !textureFrames.isEmpty else {
            print("⚠️ No frames available for texture generation")
            return
        }
        
        // Use more frames for better texture quality (up to 50 frames for performance)
        let framesToUse = Array(textureFrames.suffix(min(50, textureFrames.count)))
        
        print("📸 Processing \(framesToUse.count) frames for texture generation...")
        print("   Frame timestamps: \(framesToUse.map { String(format: "%.2f", $0.timestamp) }.joined(separator: ", "))")
        
        // Move entire texture generation to background thread to avoid blocking UI
        Task.detached(priority: .userInitiated) { [weak self] in
            guard let self = self else { return }
            
            // Create a texture atlas by blending multiple frames
            let textureSize = 4096  // Increased from 2048 for better quality
            print("🖼️ Creating texture atlas: \(textureSize)x\(textureSize) (on background thread)")
            
            UIGraphicsBeginImageContextWithOptions(
                CGSize(width: textureSize, height: textureSize),
                false,
                1.0
            )
            
            guard let context = UIGraphicsGetCurrentContext() else {
                print("❌ Failed to create graphics context")
                UIGraphicsEndImageContext()
                return
            }
            
            // Fill with light gray background (better than white for visibility)
            context.setFillColor(UIColor(white: 0.85, alpha: 1.0).cgColor)
            context.fill(CGRect(x: 0, y: 0, width: textureSize, height: textureSize))
            
            // Use the most recent frame as primary, then blend others
            var drawnCount = 0
            
            // First, draw the most recent frame at higher opacity
            if let latestFrame = framesToUse.last {
                print("📷 Processing latest frame (timestamp: \(latestFrame.timestamp))...")
                if let uiImage = self.pixelBufferToUIImage(latestFrame.image),
                   let cgImage = uiImage.cgImage {
                    print("   ✅ Converted to UIImage: \(uiImage.size), CGImage: \(cgImage.width)x\(cgImage.height)")
                    context.setBlendMode(.normal)
                    context.setAlpha(0.9)
                    let imageRect = CGRect(x: 0, y: 0, width: textureSize, height: textureSize)
                    context.draw(cgImage, in: imageRect)
                    drawnCount += 1
                    print("   ✅ Drew latest frame to texture")
                } else {
                    print("   ❌ Failed to convert latest frame to UIImage")
                }
            }
            
            // Then blend in other frames with lower opacity
            context.setBlendMode(.normal)
            context.setAlpha(0.3)
            
            print("📷 Blending \(framesToUse.count - 1) additional frames...")
            for (index, frame) in framesToUse.dropLast().enumerated() {
                guard let uiImage = self.pixelBufferToUIImage(frame.image),
                      let cgImage = uiImage.cgImage else {
                    print("   ⚠️ Failed to convert frame \(index) to UIImage")
                    continue
                }
                
                // Draw the image scaled to fit the texture
                let imageRect = CGRect(x: 0, y: 0, width: textureSize, height: textureSize)
                context.draw(cgImage, in: imageRect)
                drawnCount += 1
            }
            
            print("✅ Blended \(drawnCount) frames into texture")
            
            // Skip expensive gap filling and smoothing for now (they cause 80+ second hangs)
            // These can be re-enabled later with optimizations
            // fillGapsWithInterpolation(context: context, size: textureSize)
            // applySmoothing(context: context, size: textureSize)
            
            guard let textureImage = UIGraphicsGetImageFromCurrentImageContext() else {
                UIGraphicsEndImageContext()
                return
            }
            
            UIGraphicsEndImageContext()
            
            // Convert UIImage to TextureResource
            guard let cgImage = textureImage.cgImage else {
                print("❌ Failed to get CGImage from texture image")
                return
            }
            
            print("✅ Texture image created: \(textureImage.size), CGImage: \(cgImage.width)x\(cgImage.height)")
            
            // Create texture resource
            if #available(iOS 15.0, *) {
                do {
                    let options = TextureResource.CreateOptions(semantic: .color)
                    print("🔄 Creating TextureResource from CGImage...")
                    let textureResource = try TextureResource.generate(from: cgImage, options: options)
                    
                    print("✅ Texture resource created successfully")
                    
                    await MainActor.run { [weak self] in
                        guard let self = self else { return }
                        self.currentTexture = textureResource
                        print("📦 Stored texture resource, updating \(self.meshEntities.count) entities...")
                        self.updateAllMeshEntitiesWithTexture()
                        print("✅ Texture updated from \(drawnCount) frames and applied to \(self.meshEntities.count) entities")
                    }
                } catch {
                    print("❌ Failed to create texture resource: \(error)")
                    print("   Error details: \((error as NSError).localizedDescription)")
                    print("   Error domain: \((error as NSError).domain)")
                    print("   Error code: \((error as NSError).code)")
                    // Fallback: try alternative method
                    await MainActor.run { [weak self] in
                        guard let self = self else { return }
                        // Create a simple colored texture as fallback
                        if let fallbackTexture = self.createFallbackTexture() {
                            print("🔄 Using fallback texture")
                            self.currentTexture = fallbackTexture
                            self.updateAllMeshEntitiesWithTexture()
                        } else {
                            print("❌ Failed to create fallback texture")
                        }
                    }
                }
            } else {
                print("⚠️ iOS 15+ required for texture support")
            }
        }
    }
    
    private func pixelBufferToUIImage(_ pixelBuffer: CVPixelBuffer) -> UIImage? {
        let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
        let context = CIContext()
        guard let cgImage = context.createCGImage(ciImage, from: ciImage.extent) else {
            return nil
        }
        // ARKit frames are rotated, so we need to rotate them
        return UIImage(cgImage: cgImage, scale: 1.0, orientation: .right)
    }

    // MARK: - Photogrammetry ZIP export

    /// Export a production‑ready scan bundle:
    ///  - Writes combined mesh OBJ/MTL into the scan folder
    ///  - Writes scan_manifest.json with photo metadata
    ///  - Zips the folder to Documents/scan_xxx.zip
    ///  - Deletes the original scan folder
    ///  - Returns the zip file path
    func exportPhotogrammetryZip(mesh: CombinedMesh) async throws -> String {
        let fileManager = FileManager.default
        guard let folder = currentScanFolderURL else {
            throw NSError(domain: "RoomScanner", code: 11, userInfo: [
                NSLocalizedDescriptionKey: "Scan folder not available"
            ])
        }

        // 1) Write mesh OBJ/MTL into scan folder
        let meshFileName = "mesh_combined.obj"
        let objURL = folder.appendingPathComponent(meshFileName)
        let mtlURL = folder.appendingPathComponent("mesh_combined.mtl")

        var objContent = "# Combined mesh OBJ export\n"
        objContent += "# Vertices: \(mesh.vertices.count)\n"
        objContent += "# Faces: \(mesh.faces.count / 3)\n"
        objContent += "mtllib mesh_combined.mtl\n"
        objContent += "usemtl default\n\n"

        for v in mesh.vertices {
            objContent += "v \(v.x) \(v.y) \(v.z)\n"
        }
        objContent += "\n"

        for n in mesh.normals {
            objContent += "vn \(n.x) \(n.y) \(n.z)\n"
        }
        objContent += "\n"

        let maxVertexIndex = mesh.vertices.count
        for i in stride(from: 0, to: mesh.faces.count, by: 3) {
            let i0 = Int(mesh.faces[i])
            let i1 = Int(mesh.faces[i + 1])
            let i2 = Int(mesh.faces[i + 2])
            guard i0 < maxVertexIndex, i1 < maxVertexIndex, i2 < maxVertexIndex else { continue }
            let v1 = i0 + 1
            let v2 = i1 + 1
            let v3 = i2 + 1
            objContent += "f \(v1)//\(v1) \(v2)//\(v2) \(v3)//\(v3)\n"
        }

        try objContent.write(to: objURL, atomically: true, encoding: .utf8)

        let mtlContent = """
        newmtl default
        Kd 0.8 0.8 0.8

        """
        try mtlContent.write(to: mtlURL, atomically: true, encoding: .utf8)

        // 2) Write manifest JSON
        try writeManifest(to: folder, meshFileName: meshFileName, photoMetas: photoMetadata)

        // 3) Zip the scan folder and delete it
        let documentsURL = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first!
        let zipURL = documentsURL.appendingPathComponent("\(folder.lastPathComponent).zip")

        if fileManager.fileExists(atPath: zipURL.path) {
            try fileManager.removeItem(at: zipURL)
        }

        do {
            try fileManager.zipItem(at: folder, to: zipURL, shouldKeepParent: true)
            print("📦 Photogrammetry ZIP created at: \(zipURL.path)")
        } catch {
            print("⚠️ Failed to create photogrammetry ZIP: \(error)")
            throw error
        }

        // Delete original folder to reclaim space
        do {
            try fileManager.removeItem(at: folder)
            print("🧹 Deleted scan folder: \(folder.path)")
        } catch {
            print("⚠️ Failed to delete scan folder: \(error)")
        }

        return zipURL.path
    }

    // MARK: - Photogrammetry Bundle Export

    /// Export data for offline photogrammetry:
    ///  - Combined mesh as OBJ/MTL
    ///  - All captured camera frames as JPEGs
    ///  - A simple JSON manifest with camera poses per frame
    ///
    /// This does NOT change the in‑app mesh rendering; it only writes files
    /// to the app's Documents directory that you can pull off the device and
    /// feed into Object Capture or other tools.
    func exportPhotogrammetryBundle(mesh: CombinedMesh) async throws -> String {
        let fileManager = FileManager.default
        guard let documentsURL = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first else {
            throw NSError(domain: "RoomScanner", code: 10, userInfo: [
                NSLocalizedDescriptionKey: "Documents directory not available"
            ])
        }

        let timestamp = Int(Date().timeIntervalSince1970)
        let bundleDir = documentsURL.appendingPathComponent("room_scan_photogrammetry_\(timestamp)", isDirectory: true)

        // Create / clean bundle directory
        if fileManager.fileExists(atPath: bundleDir.path) {
            try fileManager.removeItem(at: bundleDir)
        }
        try fileManager.createDirectory(at: bundleDir, withIntermediateDirectories: true)

        // 1) Export mesh as OBJ/MTL (no baked texture)
        // Reuse existing OBJ exporter, then move files into bundle directory.
        let tempObjPath = try await exportAsOBJ(mesh: mesh, texture: nil)
        let tempObjURL = URL(fileURLWithPath: tempObjPath)
        let tempDir = tempObjURL.deletingLastPathComponent()
        let baseName = tempObjURL.deletingPathExtension().lastPathComponent
        let tempMtlURL = tempDir.appendingPathComponent("\(baseName).mtl")

        let finalObjURL = bundleDir.appendingPathComponent("mesh.obj")
        let finalMtlURL = bundleDir.appendingPathComponent("mesh.mtl")

        // Move or copy OBJ
        if fileManager.fileExists(atPath: finalObjURL.path) {
            try fileManager.removeItem(at: finalObjURL)
        }
        try fileManager.moveItem(at: tempObjURL, to: finalObjURL)

        // Move MTL if it exists
        if fileManager.fileExists(atPath: tempMtlURL.path) {
            if fileManager.fileExists(atPath: finalMtlURL.path) {
                try fileManager.removeItem(at: finalMtlURL)
            }
            try fileManager.moveItem(at: tempMtlURL, to: finalMtlURL)
        }

        // 2) Export captured frames as JPEGs
        var manifestFrames: [[String: Any]] = []

        for (index, frame) in textureFrames.enumerated() {
            guard let image = pixelBufferToUIImage(frame.image),
                  // SERVER-OPTIMIZED: Good quality, faster processing
                  let jpegData = image.jpegData(compressionQuality: 0.88) else {
                continue
            }

            let fileName = String(format: "frame_%04d.jpg", index + 1)
            let frameURL = bundleDir.appendingPathComponent(fileName)
            try jpegData.write(to: frameURL)

            // Serialize camera transform as 4x4 column‑major array for JSON
            let t = frame.cameraTransform
            let transformArray: [[Float]] = [
                [t.columns.0.x, t.columns.0.y, t.columns.0.z, t.columns.0.w],
                [t.columns.1.x, t.columns.1.y, t.columns.1.z, t.columns.1.w],
                [t.columns.2.x, t.columns.2.y, t.columns.2.z, t.columns.2.w],
                [t.columns.3.x, t.columns.3.y, t.columns.3.z, t.columns.3.w],
            ]

            let entry: [String: Any] = [
                "file": fileName,
                "timestamp": frame.timestamp,
                "cameraTransform": transformArray
            ]
            manifestFrames.append(entry)
        }

        // 3) Write simple JSON manifest
        let manifestURL = bundleDir.appendingPathComponent("frames_manifest.json")
        let manifestObject: [String: Any] = [
            "version": 1,
            "frameCount": manifestFrames.count,
            "frames": manifestFrames
        ]
        let jsonData = try JSONSerialization.data(withJSONObject: manifestObject, options: [.prettyPrinted])
        try jsonData.write(to: manifestURL)

        print("📁 Photogrammetry bundle exported to: \(bundleDir.path)")
        print("   Mesh: \(finalObjURL.lastPathComponent)")
        print("   Frames: \(manifestFrames.count) JPEGs")

        return bundleDir.path
    }
    
    private func updateAllMeshEntitiesWithTexture() {
        guard let texture = currentTexture else {
            print("⚠️ No texture available to update entities")
            return
        }
        
        print("🎨 Updating \(meshEntities.count) mesh entities with texture")
        print("   Mesh entity IDs: \(Array(meshEntities.keys).map { $0.uuidString.prefix(8) })")
        
        // Update all mesh entities with the new texture
        if #available(iOS 15.0, *) {
            var updatedCount = 0
            for (id, entity) in meshEntities {
                // Create new material with texture
                var material = SimpleMaterial()
                material.color = .init(tint: .white.withAlphaComponent(1.0), texture: .init(texture))
                material.metallic = 0.0
                material.roughness = 0.5
                
                // Update materials directly on the entity
                // ModelEntity.components[ModelComponent.self] gives us access to the model component
                if var modelComponent = entity.components[ModelComponent.self] {
                    modelComponent.materials = [material]
                    entity.components[ModelComponent.self] = modelComponent
                    updatedCount += 1
                    print("   ✅ Updated entity \(id.uuidString.prefix(8)) with texture")
                } else {
                    print("⚠️ Entity \(id.uuidString.prefix(8)) has no ModelComponent")
                }
            }
            print("✅ Updated \(updatedCount)/\(meshEntities.count) entities with texture")
        }
    }
    
    @available(iOS 15.0, *)
    private func createFallbackTexture() -> TextureResource? {
        // Create a simple 1x1 white texture as fallback
        let size = 256
        UIGraphicsBeginImageContextWithOptions(CGSize(width: size, height: size), false, 1.0)
        guard let context = UIGraphicsGetCurrentContext() else {
            UIGraphicsEndImageContext()
            return nil
        }
        context.setFillColor(UIColor.white.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: size, height: size))
        guard let image = UIGraphicsGetImageFromCurrentImageContext(),
              let cgImage = image.cgImage else {
            UIGraphicsEndImageContext()
            return nil
        }
        UIGraphicsEndImageContext()
        
        let options = TextureResource.CreateOptions(semantic: .color)
        return try? TextureResource.generate(from: cgImage, options: options)
    }
    
    /// Creates a checkered texture with white borders and 0.3 transparent white fill
    @available(iOS 15.0, *)
    private func createCheckeredTexture() -> TextureResource? {
        let size = 256
        let tileSize = 32  // Size of each checkered tile
        
        UIGraphicsBeginImageContextWithOptions(CGSize(width: size, height: size), false, 1.0)
        guard let context = UIGraphicsGetCurrentContext() else {
            UIGraphicsEndImageContext()
            return nil
        }
        
        // Fill with transparent white (0.3 alpha)
        context.setFillColor(UIColor.white.withAlphaComponent(0.3).cgColor)
        context.fill(CGRect(x: 0, y: 0, width: size, height: size))
        
        // Draw white borders in a checkered pattern
        context.setStrokeColor(UIColor.white.cgColor)
        context.setLineWidth(2.0)
        
        // Draw grid lines to create checkered boxes
        for x in stride(from: 0, through: size, by: tileSize) {
            context.move(to: CGPoint(x: x, y: 0))
            context.addLine(to: CGPoint(x: x, y: size))
            context.strokePath()
        }
        
        for y in stride(from: 0, through: size, by: tileSize) {
            context.move(to: CGPoint(x: 0, y: y))
            context.addLine(to: CGPoint(x: size, y: y))
            context.strokePath()
        }
        
        guard let image = UIGraphicsGetImageFromCurrentImageContext(),
              let cgImage = image.cgImage else {
            UIGraphicsEndImageContext()
            return nil
        }
        UIGraphicsEndImageContext()
        
        let options = TextureResource.CreateOptions(semantic: .color)
        return try? TextureResource.generate(from: cgImage, options: options)
    }
    
    // MARK: - Enhanced Texture Processing
    
    private func fillGapsWithInterpolation(context: CGContext, size: Int) {
        // Get current image data
        guard let currentImage = UIGraphicsGetImageFromCurrentImageContext() else {
            print("⚠️ Could not get current image for gap filling")
            return
        }
        guard let inputCGImage = currentImage.cgImage else {
            print("⚠️ Could not get CGImage for gap filling")
            return
        }
        
        // Create bitmap context for pixel manipulation
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let bitmapContext = CGContext(
            data: nil,
            width: size,
            height: size,
            bitsPerComponent: 8,
            bytesPerRow: size * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            print("⚠️ Could not create bitmap context for gap filling")
            return
        }
        
        bitmapContext.draw(inputCGImage, in: CGRect(x: 0, y: 0, width: size, height: size))
        
        // Get pixel data
        guard let pixelData = bitmapContext.data else {
            print("⚠️ Could not get pixel data for gap filling")
            return
        }
        let pixels = pixelData.bindMemory(to: UInt8.self, capacity: size * size * 4)
        
        // Interpolate missing/dark areas
        let threshold: UInt8 = 100  // Pixels darker than this need interpolation
        let radius = 5
        var filledPixels = 0
        
        for y in radius..<(size - radius) {
            for x in radius..<(size - radius) {
                let index = (y * size + x) * 4
                let r = Int(pixels[index])
                let g = Int(pixels[index + 1])
                let b = Int(pixels[index + 2])
                let currentBrightness = (r + g + b) / 3
                
                // Check if this pixel is too dark (likely a gap)
                if currentBrightness < Int(threshold) {
                    // Collect nearby bright pixels
                    var sumR = 0, sumG = 0, sumB = 0
                    var count = 0
                    
                    for dy in -radius...radius {
                        for dx in -radius...radius {
                            let nx = x + dx
                            let ny = y + dy
                            let nIndex = (ny * size + nx) * 4
                            
                            let nR = Int(pixels[nIndex])
                            let nG = Int(pixels[nIndex + 1])
                            let nB = Int(pixels[nIndex + 2])
                            let brightness = (nR + nG + nB) / 3
                            
                            if brightness > Int(threshold) {
                                let distance = sqrt(Float(dx * dx + dy * dy))
                                let weight = 1.0 / (1.0 + distance)  // Weight by distance
                                sumR += Int(Float(nR) * weight)
                                sumG += Int(Float(nG) * weight)
                                sumB += Int(Float(nB) * weight)
                                count += 1
                            }
                        }
                    }
                    
                    // Apply interpolated color if we found nearby pixels
                    if count > 0 {
                        pixels[index] = UInt8(sumR / count)
                        pixels[index + 1] = UInt8(sumG / count)
                        pixels[index + 2] = UInt8(sumB / count)
                        filledPixels += 1
                    }
                }
            }
        }
        
        if filledPixels > 0 {
            print("   ✅ Filled \(filledPixels) gap pixels with interpolation")
        }
        
        // Draw interpolated image back to context
        if let interpolatedImage = bitmapContext.makeImage() {
            context.draw(interpolatedImage, in: CGRect(x: 0, y: 0, width: size, height: size))
        }
    }
    
    private func applySmoothing(context: CGContext, size: Int) {
        // Get current image
        guard let currentImage = UIGraphicsGetImageFromCurrentImageContext() else {
            print("⚠️ Could not get current image for smoothing")
            return
        }
        guard let ciImage = CIImage(image: currentImage) else {
            print("⚠️ Could not create CIImage for smoothing")
            return
        }
        
        // Apply a subtle Gaussian blur for smoother appearance
        guard let filter = CIFilter(name: "CIGaussianBlur") else {
            print("⚠️ Could not create blur filter")
            return
        }
        filter.setValue(ciImage, forKey: kCIInputImageKey)
        filter.setValue(1.5, forKey: kCIInputRadiusKey)  // Subtle blur radius
        
        guard let outputImage = filter.outputImage else {
            print("⚠️ Blur filter produced no output")
            return
        }
        
        let ciContext = CIContext()
        guard let cgImage = ciContext.createCGImage(outputImage, from: outputImage.extent) else {
            print("⚠️ Could not create CGImage from blurred image")
            return
        }
        
        // Draw smoothed image back
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: size, height: size))
        print("   ✅ Applied smoothing filter")
    }
    
    // ═══════════════════════════════════════════════════════════════════════
    // MARK: - Mesh Persistence & Backup
    // ═══════════════════════════════════════════════════════════════════════
    
    /// Calculates total vertex count from mesh anchors
    private func calculateTotalVertices(from anchors: [UUID: ARMeshAnchor]) -> Int {
        var total = 0
        for anchor in anchors.values {
            total += anchor.geometry.vertices.count
        }
        return total
    }
    
    /// Calculates total face count from mesh anchors
    private func calculateTotalFaces(from anchors: [UUID: ARMeshAnchor]) -> Int {
        var total = 0
        for anchor in anchors.values {
            total += anchor.geometry.faces.count
        }
        return total
    }
    
    /// Backs up current mesh data if it's better than existing backup
    /// Called periodically during scanning to preserve valid mesh data
    private func backupMeshDataIfBetter() {
        let now = Date()
        guard now.timeIntervalSince(lastBackupTime) >= backupInterval else {
            return // Too soon since last backup
        }
        
        let currentVertexCount = calculateTotalVertices(from: meshAnchors)
        let currentFaceCount = calculateTotalFaces(from: meshAnchors)
        
        // Only backup if current mesh has meaningful data
        guard currentVertexCount > 100 && currentFaceCount > 50 else {
            return // Not enough data to backup
        }
        
        // Only backup if current mesh is better than or similar to existing backup
        // This prevents overwriting good backup with degraded mesh
        let vertexThreshold = Int(Double(backupVertexCount) * 0.8) // Allow 20% degradation
        if currentVertexCount >= vertexThreshold || backupVertexCount == 0 {
            backupMeshAnchors = meshAnchors
            backupVertexCount = currentVertexCount
            backupFaceCount = currentFaceCount
            lastBackupTime = now
            print("💾 Mesh backup updated: \(currentVertexCount) vertices, \(currentFaceCount) faces")
        }
    }
    
    /// Validates mesh quality before export
    /// Returns: (isValid, warningMessage)
    private func validateMeshQuality() -> (isValid: Bool, warning: String?) {
        let vertexCount = calculateTotalVertices(from: meshAnchors)
        let faceCount = calculateTotalFaces(from: meshAnchors)
        
        if vertexCount < 100 || faceCount < 50 {
            // Check backup
            if backupVertexCount > 100 && backupFaceCount > 50 {
                return (true, "Current mesh degraded. Backup mesh will be used.")
            }
            return (false, "Insufficient mesh data. Try scanning more textured surfaces.")
        }
        
        if vertexCount < 500 {
            return (true, "Mesh quality is low. Consider scanning more surfaces.")
        }
        
        return (true, nil)
    }
    
    /// Forces an immediate mesh backup (call before stopping scan)
    func forceMeshBackup() {
        let currentVertexCount = calculateTotalVertices(from: meshAnchors)
        let currentFaceCount = calculateTotalFaces(from: meshAnchors)
        
        if currentVertexCount > 100 {
            backupMeshAnchors = meshAnchors
            backupVertexCount = currentVertexCount
            backupFaceCount = currentFaceCount
            print("💾 Forced mesh backup: \(currentVertexCount) vertices, \(currentFaceCount) faces")
        }
    }
    
    /// Returns mesh statistics for debugging
    func getMeshStats() -> [String: Any] {
        return [
            "currentAnchors": meshAnchors.count,
            "currentVertices": calculateTotalVertices(from: meshAnchors),
            "currentFaces": calculateTotalFaces(from: meshAnchors),
            "backupAnchors": backupMeshAnchors.count,
            "backupVertices": backupVertexCount,
            "backupFaces": backupFaceCount,
            "hasValidBackup": backupVertexCount > 100
        ]
    }
}

// MARK: - Data Structures

struct CapturedFrame {
    let image: CVPixelBuffer
    let cameraTransform: simd_float4x4
    let cameraIntrinsics: simd_float3x3
    let cameraPosition: SIMD3<Float>
    let timestamp: TimeInterval
}

struct CombinedMesh {
    var vertices: [SIMD3<Float>]
    var normals: [SIMD3<Float>]
    var uvCoordinates: [SIMD2<Float>]
    var faces: [UInt32]
    var classification: [ARMeshClassification]
}
