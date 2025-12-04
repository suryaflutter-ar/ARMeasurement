import Foundation
import ARKit
import RealityKit

/// Orchestrates the hybrid capture pipeline (Pipeline C) using a single ARSession.
final class ScanManager: NSObject, ARSessionDelegate {
    private let session: ARSession
    private weak var arView: ARView?

    private var scanPaths: FileUtils.ScanPaths?
    private var manifestBuilder: ManifestBuilder?

    private var meshManager: MeshCaptureManager?
    private var photoManager: PhotoFrameCaptureManager?
    private var depthManager: DepthCaptureManager?

    private var isRunning: Bool = false
    private var nextFrameIndex: Int = 0
    
    // Mesh visualization (Polycam-style: white triangles + blue triangles)
    private var meshAnchors: [UUID: ARMeshAnchor] = [:]
    private var meshEntities: [UUID: ModelEntity] = [:]
    private var anchorEntities: [UUID: AnchorEntity] = [:]
    private var roomBounds: (min: SIMD3<Float>, max: SIMD3<Float>)?
    // Track mesh anchor age for blue/white visualization and simple coverage.
    private var meshAnchorFirstSeen: [UUID: Date] = [:]
    private var meshAnchorUpdateCount: [UUID: Int] = [:]
    // Mesh coverage tracking: which anchors have been "seen" by captured frames.
    private var coveredMeshAnchors: Set<UUID> = []
    
    // ═══════════════════════════════════════════════════════════════════════
    // MESH PERSISTENCE: Backup mesh data to prevent export failure
    // ═══════════════════════════════════════════════════════════════════════
    // Problem: Plain surfaces (walls) or glass surfaces may cause ARKit to lose
    // tracking and clear mesh data. This backup ensures we always have valid
    // mesh data for export.
    private var backupMeshAnchors: [UUID: ARMeshAnchor] = [:]
    private var lastBackupTime: Date = Date()
    private let backupInterval: TimeInterval = 2.0
    private var backupVertexCount: Int = 0

    init(session: ARSession, arView: ARView) {
        self.session = session
        self.arView = arView
        super.init()
    }

    /// Starts a new hybrid scan: creates folders, configures ARSession, and begins capture.
    func start() throws {
        guard !isRunning else { return }

        let paths = try FileUtils.createScanFolder()
        self.scanPaths = paths

        let manifest = ManifestBuilder()
        self.manifestBuilder = manifest

        self.meshManager = MeshCaptureManager(meshFolder: paths.meshFolder, manifest: manifest)
        self.photoManager = PhotoFrameCaptureManager(photosFolder: paths.photosFolder, manifest: manifest)
        self.depthManager = DepthCaptureManager(depthFolder: paths.depthFolder)

        session.delegate = self

        let config = ARWorldTrackingConfiguration()
        config.sceneReconstruction = .meshWithClassification
        config.environmentTexturing = .automatic
        config.planeDetection = [.vertical, .horizontal]
        config.worldAlignment = .gravity
        config.isAutoFocusEnabled = true
        // Request both raw and smoothed scene depth when available.
        if #available(iOS 14.0, *) {
            if ARWorldTrackingConfiguration.supportsFrameSemantics(.sceneDepth) {
                config.frameSemantics.insert(.sceneDepth)
            }
            if ARWorldTrackingConfiguration.supportsFrameSemantics(.smoothedSceneDepth) {
                config.frameSemantics.insert(.smoothedSceneDepth)
            }
        }

        session.run(config, options: [.resetTracking, .removeExistingAnchors])
        // Disable ARKit's debug visualization (green/red/blue colors)
        // We use custom white mesh with blue coverage fill instead
        arView?.debugOptions.remove(.showSceneUnderstanding)
        
        // Reset visualization state
        meshAnchors.removeAll()
        meshEntities.removeAll()
        anchorEntities.removeAll()
        roomBounds = nil
        meshAnchorFirstSeen.removeAll()
        meshAnchorUpdateCount.removeAll()
        coveredMeshAnchors.removeAll()
        
        isRunning = true
        nextFrameIndex = 1
        print("🚀 ScanManager: Hybrid scan started at \(paths.root.path)")
    }

    /// Stops capture, keeps ARSession running (camera visible) and writes manifest.json.
    func stop() {
        guard isRunning else { return }
        
        // MESH PERSISTENCE: Force backup before stopping
        forceMeshBackup()
        
        isRunning = false
        // Don't pause session - keep camera running
        // session.pause()  // Commented out to keep camera visible
        arView?.debugOptions.remove(.showSceneUnderstanding)
        
        // Hide mesh visualization but keep data for export
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            // Remove visual entities but keep meshAnchors data
            for (_, anchorEntity) in self.anchorEntities {
                self.arView?.scene.removeAnchor(anchorEntity)
            }
            self.meshEntities.removeAll()
            self.anchorEntities.removeAll()
            self.meshAnchorFirstSeen.removeAll()
            self.meshAnchorUpdateCount.removeAll()
        }
        
        print("⏸️ ScanManager: Hybrid scan stopped - camera still running")
        if let root = scanPaths?.root, let manifest = manifestBuilder {
            do {
                try manifest.writeManifest(to: root)
                print("📄 ScanManager: wrote scan_manifest.json to \(root.path)")
            } catch {
                print("⚠️ ScanManager: failed to write manifest \(error)")
            }
        }
    }

    /// Zips the scan folder and returns the zip file path.
    func exportZip() async throws -> String {
        guard let root = scanPaths?.root else {
            throw NSError(domain: "ScanPipeline", code: 30, userInfo: [
                NSLocalizedDescriptionKey: "Scan folder not available"
            ])
        }
        print("📤 ScanManager: starting hybrid ZIP export from \(root.path)")
        let zipURL = try await ZipExporter.exportScan(at: root)
        print("🎉 ScanManager: hybrid ZIP export success at \(zipURL.path)")
        return zipURL.path
    }

    // MARK: - ARSessionDelegate

    func session(_ session: ARSession, didAdd anchors: [ARAnchor]) {
        guard isRunning else { return }
        for anchor in anchors {
            if let meshAnchor = anchor as? ARMeshAnchor {
                meshManager?.process(anchor: meshAnchor)
                processMeshAnchorForVisualization(meshAnchor, isNew: true)
            }
        }
    }

    func session(_ session: ARSession, didUpdate anchors: [ARAnchor]) {
        guard isRunning else { return }
        for anchor in anchors {
            if let meshAnchor = anchor as? ARMeshAnchor {
                meshManager?.process(anchor: meshAnchor)
                processMeshAnchorForVisualization(meshAnchor, isNew: false)
            }
        }
        // MESH PERSISTENCE: Backup mesh periodically during updates
        backupMeshDataIfBetter()
    }

    func session(_ session: ARSession, didUpdate frame: ARFrame) {
        guard isRunning else { return }
        // Ensure depth data is available for this frame; if not, skip entirely so
        // we never create a photo without a matching depth/confidence.
        if #available(iOS 14.0, *) {
            guard (frame.smoothedSceneDepth ?? frame.sceneDepth) != nil else {
                return
            }
        } else {
            // iOS 13 and below don't support scene depth
            return
        }
        guard let photoManager = photoManager,
              let depthManager = depthManager,
              let manifest = manifestBuilder else {
            return
        }

        // Only advance the shared frame index when we actually capture a keyframe.
        let currentIndex = nextFrameIndex
        if let photoInfo = photoManager.processFrame(frame, frameIndex: currentIndex) {
            // Capture matching depth for this RGB frame.
            if #available(iOS 14.0, *) {
                depthManager.processFrame(frame, frameIndex: currentIndex)
            }

            let photoPath = "photos/\(photoInfo.fileName)"
            let depthPath = String(format: "depth/frame_%05d.png", currentIndex)

            manifest.addFrame(
                timestamp: photoInfo.timestamp,
                photoPath: photoPath,
                depthPath: depthPath,
                intrinsics: photoInfo.intrinsics,
                transform: photoInfo.transform,
                width: photoInfo.width,
                height: photoInfo.height
            )

            nextFrameIndex += 1
            print("🧩 ScanManager: recorded hybrid frame \(currentIndex)")

            // Auto‑stop after 2000 captured frames to avoid unbounded scans.
            if nextFrameIndex >= 2000 {
                stop()
            }
        }
    }
    
    // MARK: - Mesh Visualization (Polycam-style)
    
    /// Processes mesh anchor for visualization (white triangles + blue triangles)
    private func processMeshAnchorForVisualization(_ meshAnchor: ARMeshAnchor, isNew: Bool) {
        guard isRunning else { return }
        
        // Store mesh anchor
            meshAnchors[meshAnchor.identifier] = meshAnchor
        
        // Track mesh anchor age for blue/white visualization
        if isNew {
            meshAnchorFirstSeen[meshAnchor.identifier] = Date()
            meshAnchorUpdateCount[meshAnchor.identifier] = 1
        } else {
            meshAnchorUpdateCount[meshAnchor.identifier] = (meshAnchorUpdateCount[meshAnchor.identifier] ?? 0) + 1
        }
        
        // Update room bounds and basic coverage info
        updateRoomBounds(meshAnchor: meshAnchor)
        
        // Create visual entities (iOS 15.0+)
        guard let arView = arView else { return }
        
        if #available(iOS 15.0, *) {
            // Check if we already have an anchor for this mesh
            var anchorEntity = anchorEntities[meshAnchor.identifier]
            
            if let existingEntity = meshEntities[meshAnchor.identifier] {
                // Remove old entity from anchor
                if let anchor = anchorEntity {
                    anchor.removeChild(existingEntity)
                }
            }
            
            // Determine color based on mesh stability: blue for new/uncertain, white for stable/detected
            let (isStable, _) = determineMeshStability(meshAnchor: meshAnchor)
            let entity = createMeshEntity(from: meshAnchor, isStable: isStable)
            meshEntities[meshAnchor.identifier] = entity

            let colorName = isStable ? "white" : "blue"
            print("✅ ScanManager: Created \(colorName) mesh entity for anchor \(meshAnchor.identifier.uuidString.prefix(8))")
            
            // Create or reuse anchor
            if anchorEntity == nil {
                anchorEntity = AnchorEntity()
                anchorEntities[meshAnchor.identifier] = anchorEntity
                arView.scene.addAnchor(anchorEntity!)
                print("✅ ScanManager: Added anchor entity to scene")
            }
            
            // Add entity to anchor
            anchorEntity!.addChild(entity)
            print("✅ ScanManager: Added \(colorName) mesh entity to anchor")
        } else {
            print("⚠️ ScanManager: Mesh visualization requires iOS 15.0+")
        }
    }
    
    /// Determines mesh stability with confidence score for gradient transitions
    /// Returns: (isStable: Bool, confidence: Float) where confidence is 0.0 (blue) to 1.0 (white)
    private func determineMeshStability(meshAnchor: ARMeshAnchor) -> (isStable: Bool, confidence: Float) {
        let anchorId = meshAnchor.identifier

        let updateCount = meshAnchorUpdateCount[anchorId] ?? 0
        let age = meshAnchorFirstSeen[anchorId].map { Date().timeIntervalSince($0) } ?? 0.0

        // Calculate confidence factors (0.0 to 1.0)
        let countFactor = min(Float(updateCount) / 5.0, 1.0)
        let ageFactor = min(Float(age) / 3.0, 1.0)

        // Combined confidence (weighted average)
        let confidence = (countFactor * 0.6) + (ageFactor * 0.4)

        // Consider stable if confidence >= 0.75
        let isStable = confidence >= 0.75

        return (isStable: isStable, confidence: confidence)
    }

    /// Interpolates between two colors based on a factor (0.0 to 1.0)
    private func interpolateColor(from: UIColor, to: UIColor, factor: Float) -> UIColor {
        var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 0
        var r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, a2: CGFloat = 0

        from.getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
        to.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)

        let f = CGFloat(factor)
        return UIColor(
            red: r1 + (r2 - r1) * f,
            green: g1 + (g2 - g1) * f,
            blue: b1 + (b2 - b1) * f,
            alpha: a1 + (a2 - a1) * f
        )
    }
    
    /// Creates mesh entity from ARMeshAnchor (white wireframe for stable, blue solid for uncertain)
    @available(iOS 15.0, *)
    private func createMeshEntity(from meshAnchor: ARMeshAnchor, isStable: Bool = false) -> ModelEntity {
        let meshGeometry = meshAnchor.geometry
        let vertices = meshGeometry.vertices
        let normals = meshGeometry.normals
        let faces = meshGeometry.faces

        // Create MeshDescriptor
        var descriptor = MeshDescriptor()

        // Positions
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

        // Normals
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
            let idx0 = UInt32(face[0])
            let idx1 = UInt32(face[1])
            let idx2 = UInt32(face[2])

            guard idx0 < positions.count && idx1 < positions.count && idx2 < positions.count else {
                continue
            }

            indices.append(contentsOf: [idx0, idx1, idx2])
        }

        // Validate mesh data
        guard !positions.isEmpty, !indices.isEmpty, indices.count % 3 == 0 else {
            print("⚠️ ScanManager: Invalid mesh data, creating placeholder")
            return createPlaceholderEntity(transform: meshAnchor.transform)
        }

        // Ensure normals match positions count
        if normalData.count != positions.count {
            normalData = Array(repeating: SIMD3<Float>(0, 1, 0), count: positions.count)
            descriptor.normals = MeshBuffer(normalData)
        }

        // Generate simple UV coordinates
        let uvCoordinates = Array(repeating: SIMD2<Float>(0, 0), count: positions.count)
        descriptor.textureCoordinates = MeshBuffer(uvCoordinates)
        descriptor.primitives = .triangles(indices)

        // Create mesh resource
        guard let meshResource = try? MeshResource.generate(from: [descriptor]) else {
            print("⚠️ ScanManager: Failed to generate mesh resource")
            return createPlaceholderEntity(transform: meshAnchor.transform)
        }

        // 🎨 POLYCAM-STYLE VISUALIZATION:
        // White = WIREFRAME/GRID (detected surfaces - hollow)
        // Blue = SOLID FILL (unseen/depth areas - opaque)

        // GRADIENT TRANSITION from blue to white
        let (stable, confidence) = determineMeshStability(meshAnchor: meshAnchor)

        // Define color endpoints
        let blueColor = UIColor(red: 0.3, green: 0.6, blue: 1.0, alpha: 1.0)
        let whiteColor = UIColor.white

        var material = SimpleMaterial()
        if stable && confidence >= 0.75 {
            // ✅ WHITE WIREFRAME: Fully detected surfaces (ONLY LINES, fully transparent background)
            if let wireframeTexture = createWireframeTexture() {
                // Use fully transparent tint so only the texture (grid lines) are visible
                material.color = .init(tint: .white.withAlphaComponent(0.0), texture: .init(wireframeTexture))
            } else {
                // Fallback to very transparent white if texture creation fails
                material.color = .init(tint: .white.withAlphaComponent(0.1), texture: nil)
            }
            material.metallic = 0.0
            material.roughness = 0.1
            print("✅ ScanManager: WHITE WIREFRAME (confidence: \(String(format: "%.2f", confidence)))")
        } else if confidence > 0.3 {
            // 🎨 GRADIENT TRANSITION: Interpolate between blue and white
            let interpolatedColor = interpolateColor(from: blueColor, to: whiteColor, factor: confidence)
            let alpha = CGFloat(0.2 + (confidence * 0.2))  // Low opacity: 0.2 to 0.4

            if confidence > 0.5, let wireframeTexture = createWireframeTexture() {
                // Transparent tint + wireframe texture for transitional state
                material.color = .init(tint: interpolatedColor.withAlphaComponent(alpha * 0.5), texture: .init(wireframeTexture))
            } else {
                // Low opacity fill for gradient areas
                material.color = .init(tint: interpolatedColor.withAlphaComponent(alpha), texture: nil)
            }
            material.metallic = 0.0
            material.roughness = MaterialScalarParameter(floatLiteral: Float(0.6 - (confidence * 0.5)))
            print("🎨 ScanManager: GRADIENT (confidence: \(String(format: "%.2f", confidence)))")
        } else {
            // 🔵 BLUE SOLID: Unseen/uncertain areas (LOW OPACITY filled)
            material.color = .init(tint: blueColor.withAlphaComponent(0.3), texture: nil)
            material.metallic = 0.0
            material.roughness = 0.6
            print("✅ ScanManager: BLUE SOLID (confidence: \(String(format: "%.2f", confidence)))")
        }

        // Create base entity with the material
        let entity = ModelEntity(mesh: meshResource, materials: [material])
        entity.transform = Transform(matrix: meshAnchor.transform)

        // Add wireframe overlay for meshes with confidence > 0.6
        if confidence > 0.6 {
            if let wireframeEntity = createWireframeOverlay(
                positions: positions,
                indices: indices,
                transform: meshAnchor.transform,
                opacity: CGFloat(confidence)  // Convert Float to CGFloat
            ) {
                entity.addChild(wireframeEntity)
                print("✅ ScanManager: Wireframe overlay (opacity: \(String(format: "%.2f", confidence)))")
            }
        }

        return entity
    }
    
    @available(iOS 15.0, *)
    private func createPlaceholderEntity(transform: simd_float4x4) -> ModelEntity {
        let box = MeshResource.generateBox(size: 0.1)
        var material = SimpleMaterial()
        material.color = .init(tint: .white.withAlphaComponent(1.0), texture: nil)
        let entity = ModelEntity(mesh: box, materials: [material])
        entity.transform = Transform(matrix: transform)
        return entity
    }
    
    /// Updates room bounds from mesh anchor
    private func updateRoomBounds(meshAnchor: ARMeshAnchor) {
        let vertices = meshAnchor.geometry.vertices
        let transform = meshAnchor.transform
        
        let buffer = vertices.buffer
        let bufferLength = buffer.length
        let baseOffset = vertices.offset
        let stride = vertices.stride
        
        let sampleStep = max(1, vertices.count / min(100, vertices.count))
        
        for i in Swift.stride(from: 0, to: vertices.count, by: sampleStep) {
            let byteOffset = baseOffset + (i * stride)
            guard byteOffset + MemoryLayout<SIMD3<Float>>.size <= bufferLength else {
                continue
            }
            
            let ptr = buffer.contents()
                .advanced(by: byteOffset)
                .assumingMemoryBound(to: SIMD3<Float>.self)
            let localVertex = ptr.pointee
            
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

    // MARK: - Mesh Coverage Feedback (for future UI / guidance)

    /// Marks anchors as covered based on visibility from the current camera pose.
    /// Call this from places where you know which anchors are in view when a
    /// keyframe is captured (for now this is a utility for future use).
    func updateMeshCoverage(visibleAnchors: [ARMeshAnchor]) {
        for anchor in visibleAnchors {
            coveredMeshAnchors.insert(anchor.identifier)
        }
    }

    /// Returns the percentage (0–100) of mesh anchors that have not yet been
    /// marked as covered by any captured keyframe.
    func uncoveredMeshPercentage() -> Float {
        let total = meshAnchors.count
        guard total > 0 else { return 0 }
        let uncovered = meshAnchors.values.filter { !coveredMeshAnchors.contains($0.identifier) }.count
        return Float(uncovered) / Float(total) * 100.0
    }
    
    // MARK: - Wireframe Texture Generation

    /// Creates a wireframe texture with grid lines (Polycam-style hollow mesh)
    @available(iOS 15.0, *)
    private func createWireframeTexture() -> TextureResource? {
        let size = 512  // Higher resolution for crisp lines
        let lineWidth: CGFloat = 3.0  // Thickness of wireframe lines
        let gridSpacing = 20  // Distance between grid lines

        UIGraphicsBeginImageContextWithOptions(CGSize(width: size, height: size), false, 1.0)
        guard let context = UIGraphicsGetCurrentContext() else {
            UIGraphicsEndImageContext()
            return nil
        }

        // Fill with mostly transparent background (hollow/see-through)
        context.setFillColor(UIColor.clear.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: size, height: size))

        // Draw crisp white grid lines for wireframe effect
        context.setStrokeColor(UIColor.white.withAlphaComponent(0.95).cgColor)
        context.setLineWidth(lineWidth)
        context.setLineCap(.round)
        context.setLineJoin(.round)

        // Vertical lines
        for x in stride(from: 0, through: size, by: gridSpacing) {
            context.move(to: CGPoint(x: x, y: 0))
            context.addLine(to: CGPoint(x: x, y: size))
        }
        context.strokePath()

        // Horizontal lines
        for y in stride(from: 0, through: size, by: gridSpacing) {
            context.move(to: CGPoint(x: 0, y: y))
            context.addLine(to: CGPoint(x: size, y: y))
        }
        context.strokePath()

        guard let image = UIGraphicsGetImageFromCurrentImageContext(),
              let cgImage = image.cgImage else {
            UIGraphicsEndImageContext()
            return nil
        }
        UIGraphicsEndImageContext()

        let options = TextureResource.CreateOptions(semantic: .color)
        return try? TextureResource.generate(from: cgImage, options: options)
    }

    /// Creates a wireframe overlay entity that shows triangle edges
    /// - Parameters:
    ///   - opacity: Controls the opacity of wireframe lines (0.0 to 1.0), defaults to 0.95
    @available(iOS 15.0, *)
    private func createWireframeOverlay(
        positions: [SIMD3<Float>],
        indices: [UInt32],
        transform: simd_float4x4,
        opacity: CGFloat = 0.95
    ) -> ModelEntity? {
        // Extract edges from triangles to create wireframe
        var edgeIndices: [UInt32] = []

        // Performance optimization: only process every Nth triangle for large meshes
        let stride = indices.count > 3000 ? 3 : 1

        for i in Swift.stride(from: 0, to: indices.count, by: 3 * stride) {
            guard i + 2 < indices.count else { break }

            let v0 = indices[i]
            let v1 = indices[i + 1]
            let v2 = indices[i + 2]

            // Add edges: v0-v1, v1-v2, v2-v0
            edgeIndices.append(contentsOf: [v0, v1, v1, v2, v2, v0])
        }

        guard !edgeIndices.isEmpty else {
            print("⚠️ ScanManager: No edges generated for wireframe overlay")
            return nil
        }

        // Create mesh descriptor for lines
        var descriptor = MeshDescriptor()
        descriptor.positions = MeshBuffer(positions)
        // Note: .lines is not available in older RealityKit, use triangles with line rendering
        descriptor.primitives = .triangles(indices)  // Fallback to triangles

        // Create mesh resource
        guard let meshResource = try? MeshResource.generate(from: [descriptor]) else {
            print("⚠️ ScanManager: Failed to generate wireframe mesh resource")
            return nil
        }

        // Create material for wireframe lines with configurable opacity
        var material = SimpleMaterial()
        let clampedOpacity = min(max(opacity, 0.0), 1.0)
        material.color = .init(tint: .white.withAlphaComponent(clampedOpacity), texture: nil)
        material.metallic = MaterialScalarParameter(floatLiteral: 0.0)
        material.roughness = MaterialScalarParameter(floatLiteral: 0.0)  // Very smooth for crisp lines

        // Create entity
        let entity = ModelEntity(mesh: meshResource, materials: [material])
        entity.transform = Transform(matrix: .init(diagonal: SIMD4<Float>(1, 1, 1, 1)))

        print("✅ ScanManager: Created wireframe overlay with \(edgeIndices.count / 2) edges")
        return entity
    }

    /// Creates a checkered texture (legacy - kept for compatibility)
    @available(iOS 15.0, *)
    private func createCheckeredTexture() -> TextureResource? {
        let size = 256
        let tileSize = 32

        UIGraphicsBeginImageContextWithOptions(CGSize(width: size, height: size), false, 1.0)
        guard let context = UIGraphicsGetCurrentContext() else {
            UIGraphicsEndImageContext()
            return nil
        }

        context.setFillColor(UIColor.white.withAlphaComponent(0.3).cgColor)
        context.fill(CGRect(x: 0, y: 0, width: size, height: size))

        context.setStrokeColor(UIColor.white.cgColor)
        context.setLineWidth(2.0)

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
    
    // ═══════════════════════════════════════════════════════════════════════
    // MARK: - Mesh Persistence & Backup
    // ═══════════════════════════════════════════════════════════════════════
    
    /// Calculates total vertex count from mesh anchors
    private func calculateTotalVertices() -> Int {
        var total = 0
        for anchor in meshAnchors.values {
            total += anchor.geometry.vertices.count
        }
        return total
    }
    
    /// Backs up current mesh data if it's better than existing backup
    private func backupMeshDataIfBetter() {
        let now = Date()
        guard now.timeIntervalSince(lastBackupTime) >= backupInterval else {
            return
        }
        
        let currentVertexCount = calculateTotalVertices()
        guard currentVertexCount > 100 else {
            return // Not enough data
        }
        
        // Only backup if current is better or similar to existing
        let threshold = Int(Double(backupVertexCount) * 0.8)
        if currentVertexCount >= threshold || backupVertexCount == 0 {
            backupMeshAnchors = meshAnchors
            backupVertexCount = currentVertexCount
            lastBackupTime = now
            print("💾 ScanManager: Mesh backup updated (\(currentVertexCount) vertices)")
        }
    }
    
    /// Forces an immediate mesh backup
    private func forceMeshBackup() {
        let currentVertexCount = calculateTotalVertices()
        if currentVertexCount > 100 {
            backupMeshAnchors = meshAnchors
            backupVertexCount = currentVertexCount
            print("💾 ScanManager: Forced mesh backup (\(currentVertexCount) vertices)")
        }
    }
    
    /// Returns valid mesh anchors for export (uses backup if current is empty)
    func getMeshAnchorsForExport() -> [UUID: ARMeshAnchor] {
        if meshAnchors.isEmpty && !backupMeshAnchors.isEmpty {
            print("⚠️ ScanManager: Using backup mesh for export (\(backupVertexCount) vertices)")
            return backupMeshAnchors
        }
        
        // Use backup if current is significantly degraded
        let currentCount = calculateTotalVertices()
        if backupVertexCount > currentCount * 2 && backupVertexCount > 1000 {
            print("⚠️ ScanManager: Current mesh degraded, using backup (\(backupVertexCount) vs \(currentCount) vertices)")
            return backupMeshAnchors
        }
        
        return meshAnchors
    }
    
    /// Returns mesh statistics
    func getMeshStats() -> (current: Int, backup: Int, anchors: Int) {
        return (calculateTotalVertices(), backupVertexCount, meshAnchors.count)
    }
}


