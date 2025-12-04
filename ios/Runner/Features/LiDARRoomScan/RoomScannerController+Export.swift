import Foundation
import ARKit
import ModelIO
import SceneKit
import UIKit
import Metal
import MetalKit
import CoreImage
import ZIPFoundation

private struct UVAccumulation {
    var color: SIMD3<Float>
    var weight: Float
}

struct TextureGenerationResult {
    let texture: UIImage
    let mesh: CombinedMesh
}

extension RoomScannerController {

    // MARK: - Mesh Combination

    func combineMeshAnchors(_ anchors: [ARMeshAnchor]) async throws -> CombinedMesh {
        var combinedVertices: [SIMD3<Float>] = []
        var combinedNormals: [SIMD3<Float>] = []
        var combinedFaces: [UInt32] = []
        var combinedClassification: [ARMeshClassification] = []

        var vertexOffset: UInt32 = 0

        for anchor in anchors {
            let geometry = anchor.geometry
            let transform = anchor.transform
            let vertices = geometry.vertices
            let normals = geometry.normals
            let faces = geometry.faces
            let classification = geometry.classification

            // Transform vertices and normals to world space
            // Use safer buffer access with bounds checking
            let vertexBufferObj = vertices.buffer
            let vertexBufferLength = vertexBufferObj.length
            let vertexBaseOffset = vertices.offset
            let vertexStride = vertices.stride
            
            let normalBufferObj = normals.buffer
            let normalBufferLength = normalBufferObj.length
            let normalBaseOffset = normals.offset
            let normalStride = normals.stride
            
            // Create a mapping from original vertex index to new combined index
            // This handles cases where vertices are skipped due to bounds checking
            var vertexIndexMap: [Int: UInt32] = [:]
            var verticesAdded: UInt32 = 0
            
            for i in 0..<vertices.count {
                // Calculate offset for this vertex with bounds check
                let vertexByteOffset = vertexBaseOffset + (i * vertexStride)
                guard vertexByteOffset + MemoryLayout<SIMD3<Float>>.size <= vertexBufferLength else {
                    continue
                }
                let vertexPtr = vertexBufferObj.contents()
                    .advanced(by: vertexByteOffset)
                    .assumingMemoryBound(to: SIMD3<Float>.self)
                let localVertex = vertexPtr.pointee
                let worldVertex = transform * SIMD4<Float>(localVertex.x, localVertex.y, localVertex.z, 1.0)
                combinedVertices.append(SIMD3<Float>(worldVertex.x, worldVertex.y, worldVertex.z))

                // Calculate offset for this normal with bounds check
                if i < normals.count {
                    let normalByteOffset = normalBaseOffset + (i * normalStride)
                    if normalByteOffset + MemoryLayout<SIMD3<Float>>.size <= normalBufferLength {
                        let normalPtr = normalBufferObj.contents()
                            .advanced(by: normalByteOffset)
                            .assumingMemoryBound(to: SIMD3<Float>.self)
                        let localNormal = normalPtr.pointee
                        let worldNormal = transform * SIMD4<Float>(localNormal.x, localNormal.y, localNormal.z, 0.0)
                        let normalized = normalize(SIMD3<Float>(worldNormal.x, worldNormal.y, worldNormal.z))
                        combinedNormals.append(normalized)
                    } else {
                        // Add default normal if bounds check fails
                        combinedNormals.append(SIMD3<Float>(0, 1, 0))
                    }
                } else {
                    // Add default normal if index out of range
                    combinedNormals.append(SIMD3<Float>(0, 1, 0))
                }
                
                // Map original index to new combined index
                vertexIndexMap[i] = vertexOffset + verticesAdded
                verticesAdded += 1
            }

            // Add faces with remapped indices
            if #available(iOS 14.0, *) {
                for i in 0..<faces.count {
                    let face = faces[i]  // Returns SIMD3<Int32> on iOS 14.0+
                    let origIdx0 = Int(face[0])
                    let origIdx1 = Int(face[1])
                    let origIdx2 = Int(face[2])
                    
                    // Only add face if all vertices were successfully added
                    if let newIdx0 = vertexIndexMap[origIdx0],
                       let newIdx1 = vertexIndexMap[origIdx1],
                       let newIdx2 = vertexIndexMap[origIdx2] {
                        combinedFaces.append(contentsOf: [newIdx0, newIdx1, newIdx2])
                    }
                }
            }

            // Add classification
            if let classification = classification {
                // Classification is per-vertex, map to faces
                // For simplicity, use the first vertex's classification for each face
                if #available(iOS 14.0, *) {
                    for i in 0..<faces.count {
                        let face = faces[i]  // Returns SIMD3<Int32> on iOS 14.0+
                        let vertexIndex = Int(face[0])
                        if vertexIndex < classification.count {
                        // ARGeometrySource for classification returns UInt8
                        // Use buffer access to get the classification value
                        let buffer = classification.buffer
                        let offset = classification.offset + (vertexIndex * classification.stride)
                        let classValue = buffer.contents().load(fromByteOffset: offset, as: UInt8.self)
                        // ARMeshClassification rawValue is Int, convert UInt8 to Int
                        if let meshClass = ARMeshClassification(rawValue: Int(classValue)) {
                            combinedClassification.append(meshClass)
                        } else {
                            combinedClassification.append(.none)
                        }
                    } else {
                        combinedClassification.append(.none)
                    }
                    }
                }
            }

            // Update vertex offset based on actual vertices added (not original count)
            vertexOffset += verticesAdded
        }

        var smoothedVertices = combinedVertices
        var smoothedNormals = combinedNormals
        
        // ═══════════════════════════════════════════════════════════════════════
        // POLYCAM-LIKE MESH SMOOTHING: Taubin Smoothing Algorithm
        // ═══════════════════════════════════════════════════════════════════════
        // Taubin smoothing alternates between positive (smoothing) and negative 
        // (inflation) lambda values to prevent mesh shrinkage that occurs with 
        // simple Laplacian smoothing. This produces smoother results while 
        // preserving the overall mesh volume and shape.
        //
        // Reference: "A Signal Processing Approach to Fair Surface Design" - Taubin 1995
        smoothedVertices = taubinSmoothMesh(
            vertices: combinedVertices,
            faces: combinedFaces,
            iterations: 10,     // More iterations for smoother result
            lambda: 0.5,        // Positive smoothing factor
            mu: -0.53           // Negative inflation factor (prevents shrinkage)
        )
        
        // Recalculate normals after smoothing so lighting and shading
        // match the new, smoothed surface.
        smoothedNormals = recalculateNormals(
            vertices: smoothedVertices,
            faces: combinedFaces
        )

        // Placeholder UVs - will be replaced by ModelIO unwrap
        let placeholderUVs = Array(repeating: SIMD2<Float>(repeating: 0), count: smoothedVertices.count)

        return CombinedMesh(
            vertices: smoothedVertices,
            normals: smoothedNormals,
            uvCoordinates: placeholderUVs,
            faces: combinedFaces,
            classification: combinedClassification
        )
    }
    
    // MARK: - Mesh Smoothing (Polycam-like Quality)
    
    /// Taubin smoothing algorithm - prevents mesh shrinkage (Polycam-like quality)
    /// 
    /// Unlike simple Laplacian smoothing which causes the mesh to shrink over iterations,
    /// Taubin smoothing alternates between positive (smoothing) and negative (inflation)
    /// factors to maintain the overall mesh volume while still smoothing surface noise.
    ///
    /// Reference: "A Signal Processing Approach to Fair Surface Design" - Gabriel Taubin, 1995
    ///
    /// - Parameters:
    ///   - vertices: Array of vertex positions
    ///   - faces: Array of face indices (triangles, 3 indices per face)
    ///   - iterations: Number of smoothing iterations (each iteration = 1 smooth + 1 inflate)
    ///   - lambda: Positive smoothing factor (typically 0.3-0.7)
    ///   - mu: Negative inflation factor (typically -0.5 to -0.55, satisfies mu < -lambda)
    /// - Returns: Smoothed vertex positions
    private func taubinSmoothMesh(
        vertices: [SIMD3<Float>],
        faces: [UInt32],
        iterations: Int = 10,
        lambda: Float = 0.5,
        mu: Float = -0.53
    ) -> [SIMD3<Float>] {
        guard !vertices.isEmpty && !faces.isEmpty else {
            return vertices
        }
        
        print("🔧 Taubin smoothing: \(vertices.count) vertices, \(iterations) iterations, λ=\(lambda), μ=\(mu)")
        
        var smoothed = vertices
        
        // Build vertex adjacency list (shared across all iterations)
        var adjacency: [Int: Set<Int>] = [:]
        adjacency.reserveCapacity(vertices.count)
        
        for i in stride(from: 0, to: faces.count, by: 3) {
            guard i + 2 < faces.count else { continue }
            let v0 = Int(faces[i])
            let v1 = Int(faces[i + 1])
            let v2 = Int(faces[i + 2])
            
            guard v0 < vertices.count && v1 < vertices.count && v2 < vertices.count else {
                continue
            }
            
            adjacency[v0, default: []].formUnion([v1, v2])
            adjacency[v1, default: []].formUnion([v0, v2])
            adjacency[v2, default: []].formUnion([v0, v1])
        }
        
        // Taubin smoothing: alternate between λ (smooth) and μ (inflate)
        for iter in 0..<iterations {
            // Each "iteration" consists of two passes:
            // Pass 1: Smooth with λ (positive) - shrinks the mesh slightly
            // Pass 2: Inflate with μ (negative) - expands it back
            
            // Pass 1: Smooth (λ > 0)
            smoothed = applyLaplacianStep(
                vertices: smoothed,
                adjacency: adjacency,
                factor: lambda
            )
            
            // Pass 2: Inflate (μ < 0) - counteracts shrinkage
            smoothed = applyLaplacianStep(
                vertices: smoothed,
                adjacency: adjacency,
                factor: mu
            )
            
            if (iter + 1) % 5 == 0 {
                print("   ✅ Taubin iteration \(iter + 1)/\(iterations) complete")
            }
        }
        
        print("✅ Taubin smoothing complete")
        return smoothed
    }
    
    /// Applies a single Laplacian smoothing step with the given factor
    private func applyLaplacianStep(
        vertices: [SIMD3<Float>],
        adjacency: [Int: Set<Int>],
        factor: Float
    ) -> [SIMD3<Float>] {
        var newVertices = vertices
        
        for i in 0..<vertices.count {
            guard let neighbors = adjacency[i], !neighbors.isEmpty else {
                continue
            }
            
            // Calculate average of neighboring vertices (Laplacian)
            var sum = SIMD3<Float>(0, 0, 0)
            var count: Float = 0
            
            for neighborIndex in neighbors {
                if neighborIndex < vertices.count {
                    sum += vertices[neighborIndex]
                    count += 1
                }
            }
            
            if count > 0 {
                let average = sum / count
                // Move vertex toward (λ > 0) or away from (μ < 0) the average
                newVertices[i] = vertices[i] + factor * (average - vertices[i])
            }
        }
        
        return newVertices
    }
    
    /// Legacy Laplacian smoothing (kept for compatibility)
    /// Note: Use taubinSmoothMesh for better quality without shrinkage
    private func smoothMesh(
        vertices: [SIMD3<Float>],
        faces: [UInt32],
        iterations: Int,
        lambda: Float
    ) -> [SIMD3<Float>] {
        guard !vertices.isEmpty && !faces.isEmpty else {
            return vertices
        }
        
        var smoothed = vertices
        
        // Build vertex adjacency list
        var adjacency: [Int: Set<Int>] = [:]
        for i in stride(from: 0, to: faces.count, by: 3) {
            guard i + 2 < faces.count else { continue }
            let v0 = Int(faces[i])
            let v1 = Int(faces[i + 1])
            let v2 = Int(faces[i + 2])
            
            guard v0 < vertices.count && v1 < vertices.count && v2 < vertices.count else {
                continue
            }
            
            adjacency[v0, default: []].insert(v1)
            adjacency[v0, default: []].insert(v2)
            adjacency[v1, default: []].insert(v0)
            adjacency[v1, default: []].insert(v2)
            adjacency[v2, default: []].insert(v0)
            adjacency[v2, default: []].insert(v1)
        }
        
        // Apply smoothing iterations
        for _ in 0..<iterations {
            var newVertices = smoothed
            
            for i in 0..<smoothed.count {
                guard let neighbors = adjacency[i], !neighbors.isEmpty else {
                    continue
                }
                
                // Calculate average of neighboring vertices
                var sum = SIMD3<Float>(0, 0, 0)
                var count: Float = 0
                
                for neighborIndex in neighbors {
                    if neighborIndex < smoothed.count {
                        sum += smoothed[neighborIndex]
                        count += 1
                    }
                }
                
                if count > 0 {
                    let average = sum / count
                    // Blend original position with average (Laplacian smoothing)
                    newVertices[i] = smoothed[i] + lambda * (average - smoothed[i])
                }
            }
            
            smoothed = newVertices
        }
        
        return smoothed
    }
    
    /// Recalculate normals after smoothing
    private func recalculateNormals(
        vertices: [SIMD3<Float>],
        faces: [UInt32]
    ) -> [SIMD3<Float>] {
        guard !vertices.isEmpty && !faces.isEmpty else {
            return vertices.map { _ in SIMD3<Float>(0, 1, 0) }
        }
        
        var normals = Array(repeating: SIMD3<Float>(0, 0, 0), count: vertices.count)
        
        // Calculate face normals and accumulate to vertex normals
        for i in stride(from: 0, to: faces.count, by: 3) {
            guard i + 2 < faces.count else { continue }
            
            let idx0 = Int(faces[i])
            let idx1 = Int(faces[i + 1])
            let idx2 = Int(faces[i + 2])
            
            guard idx0 < vertices.count && idx1 < vertices.count && idx2 < vertices.count else {
                continue
            }
            
            let v0 = vertices[idx0]
            let v1 = vertices[idx1]
            let v2 = vertices[idx2]
            
            // Calculate face normal
            let edge1 = v1 - v0
            let edge2 = v2 - v0
            let faceNormal = normalize(cross(edge1, edge2))
            
            // Accumulate to vertex normals
            normals[idx0] += faceNormal
            normals[idx1] += faceNormal
            normals[idx2] += faceNormal
        }
        
        // Normalize all vertex normals
        return normals.map { normalize($0) }
    }
    
    /// Generate an MDLMesh and unwrap UV coordinates using ModelIO.
    private func generateMDLMeshAndUVs(
        from mesh: CombinedMesh,
        textureSize: Int
    ) throws -> (MDLMesh, [SIMD2<Float>]) {
        guard let device = MTLCreateSystemDefaultDevice() else {
            throw NSError(domain: "RoomScanner", code: -1, userInfo: [
                NSLocalizedDescriptionKey: "Unable to access Metal device for UV unwrapping"
            ])
        }
        
        let allocator = MTKMeshBufferAllocator(device: device)
        
        // Convert geometry arrays to Data buffers
        let vertexData = mesh.vertices.withUnsafeBytes { Data($0) }
        let indexData = mesh.faces.withUnsafeBytes { Data($0) }
        
        let vertexBuffer = allocator.newBuffer(with: vertexData, type: .vertex)
        let indexBuffer = allocator.newBuffer(with: indexData, type: .index)
        
        // Start with a descriptor that only includes positions (buffer index 0)
        let initialDescriptor = MDLVertexDescriptor()
        initialDescriptor.attributes[0] = MDLVertexAttribute(
            name: MDLVertexAttributePosition,
            format: .float3,
            offset: 0,
            bufferIndex: 0
        )
        initialDescriptor.layouts[0] = MDLVertexBufferLayout(stride: MemoryLayout<SIMD3<Float>>.stride)
        
        let mdlMesh = MDLMesh(
            vertexBuffer: vertexBuffer,
            vertexCount: mesh.vertices.count,
            descriptor: initialDescriptor,
            submeshes: []
        )
        
        let submesh = MDLSubmesh(
            indexBuffer: indexBuffer,
            indexCount: mesh.faces.count,
            indexType: .uInt32,
            geometryType: .triangles,
            material: nil
        )
        mdlMesh.submeshes = [submesh]
        
        mdlMesh.addUnwrappedTextureCoordinates(
            forAttributeNamed: MDLVertexAttributeTextureCoordinate
        )
        
        var uvCoordinates = Array(repeating: SIMD2<Float>(0, 0), count: mesh.vertices.count)
        if let uvData = mdlMesh.vertexAttributeData(
            forAttributeNamed: MDLVertexAttributeTextureCoordinate,
            as: MDLVertexFormat.float2
        ) {
            let elementStride = uvData.stride == 0
                ? MemoryLayout<SIMD2<Float>>.stride
                : uvData.stride
            let count = min(mesh.vertices.count, uvCoordinates.count)
            for i in 0..<count {
                let pointer = uvData.dataStart
                    .advanced(by: i * elementStride)
                    .assumingMemoryBound(to: Float.self)
                let u = pointer[0]
                let v = pointer[1]
                uvCoordinates[i] = SIMD2<Float>(u, v)
            }
        } else {
            print("⚠️ Failed to read unwrapped UV attribute data; leaving placeholders.")
        }
        
        return (mdlMesh, uvCoordinates)
    }

    // MARK: - Texture Generation

    func generateRoomTexture(mesh: CombinedMesh) async throws -> TextureGenerationResult {
        // SERVER-OPTIMIZED: 2048x2048 balances quality with fast server processing
        // 4096 is 4x more pixels = 4x slower to process on server
        // 2048 is sufficient for most room-scale scans and processes much faster
        let textureSize = 2048
        let (_, uvCoordinates) = try generateMDLMeshAndUVs(from: mesh, textureSize: textureSize)
        
        var meshWithUV = mesh
        if uvCoordinates.count == mesh.vertices.count {
            meshWithUV.uvCoordinates = uvCoordinates
        } else {
            print("⚠️ UV count mismatch: \(uvCoordinates.count) vs \(mesh.vertices.count). Using existing UVs.")
        }
        
        let atlasGenerator = TextureAtlasGenerator(size: textureSize, frames: textureFrames)
        let texture = try await atlasGenerator.generateAtlas(
            vertices: meshWithUV.vertices,
            uvCoordinates: meshWithUV.uvCoordinates,
            normals: meshWithUV.normals,
            faces: meshWithUV.faces
        )
        
        return TextureGenerationResult(texture: texture, mesh: meshWithUV)
    }

    // MARK: - USDZ Export

    func exportAsUSDZ(mesh: CombinedMesh, texture: UIImage?) async throws -> String {
        let fileName = "room_scan_\(Int(Date().timeIntervalSince1970)).usdz"
        // Save to Documents directory for easier access
        let documentsURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        let outputURL = documentsURL.appendingPathComponent(fileName)

        // Create MDLAsset with MTKMeshBufferAllocator (as shown in gist reference)
        // This is more compatible with USDZ export
        guard let device = MTLCreateSystemDefaultDevice() else {
            throw NSError(domain: "RoomScanner", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "Failed to get Metal device"
            ])
        }
        
        let allocator = MTKMeshBufferAllocator(device: device)
        let asset = MDLAsset(bufferAllocator: allocator)

        // Create MDLMesh buffers using withUnsafeBytes for proper memory handling
        // For MTKMeshBufferAllocator, we need to use Data(bytesNoCopy:) for better performance
        let vertexData = mesh.vertices.withUnsafeBytes { Data($0) }
        let vertexBuffer = allocator.newBuffer(
            with: vertexData,
            type: .vertex
        )

        let normalData = mesh.normals.withUnsafeBytes { Data($0) }
        let normalBuffer = allocator.newBuffer(
            with: normalData,
            type: .vertex
        )

        let uvData = mesh.uvCoordinates.withUnsafeBytes { Data($0) }
        let uvBuffer = allocator.newBuffer(
            with: uvData,
            type: .vertex
        )

        let indexData = mesh.faces.withUnsafeBytes { Data($0) }
        let indexBuffer = allocator.newBuffer(
            with: indexData,
            type: .index
        )

        // Create submesh
        let submesh = MDLSubmesh(
            indexBuffer: indexBuffer,
            indexCount: mesh.faces.count,
            indexType: .uInt32,
            geometryType: .triangles,
            material: nil
        )

        // Create initial descriptor with only position (buffer 0)
        // This avoids "buffer index out of range" error during initialization
        let initialDescriptor = MDLVertexDescriptor()
        initialDescriptor.attributes[0] = MDLVertexAttribute(
            name: MDLVertexAttributePosition,
            format: .float3,
            offset: 0,
            bufferIndex: 0
        )
        initialDescriptor.layouts[0] = MDLVertexBufferLayout(stride: MemoryLayout<SIMD3<Float>>.stride)
        
        // Create mesh with position buffer and simple descriptor
        let mdlMesh = MDLMesh(
            vertexBuffer: vertexBuffer,
            vertexCount: mesh.vertices.count,
            descriptor: initialDescriptor,
            submeshes: [submesh]
        )
        
        // Now update to full descriptor with all attributes
        let fullDescriptor = createVertexDescriptor()
        mdlMesh.vertexDescriptor = fullDescriptor
        
        // Ensure vertexBuffers array has enough capacity for all buffers
        // The full descriptor references buffers 0, 1, 2
        while mdlMesh.vertexBuffers.count < 3 {
            // Create placeholder buffer if needed
            let placeholderBuffer = allocator.newBuffer(
                with: Data(),
                type: .vertex
            )
            mdlMesh.vertexBuffers.append(placeholderBuffer)
        }

        // Set all buffers at correct indices
        mdlMesh.vertexBuffers[0] = vertexBuffer  // Position
        mdlMesh.vertexBuffers[1] = normalBuffer  // Normal
        mdlMesh.vertexBuffers[2] = uvBuffer      // Texture coordinates

        // Add texture if available
        if let texture = texture {
            let material = MDLMaterial(name: "RoomMaterial", scatteringFunction: MDLPhysicallyPlausibleScatteringFunction())
            
            // Convert UIImage to raw pixel data for MDLTexture
            let width = Int(texture.size.width)
            let height = Int(texture.size.height)
            let bytesPerPixel = 4 // RGBA
            let bytesPerRow = width * bytesPerPixel
            let imageDataSize = width * height * bytesPerPixel
            
            if let cgImage = texture.cgImage {
                // Create raw pixel data buffer
                var pixelData = Data(count: imageDataSize)
                
                let colorSpace = CGColorSpaceCreateDeviceRGB()
                if let context = CGContext(
                    data: pixelData.withUnsafeMutableBytes { $0.baseAddress },
                    width: width,
                    height: height,
                    bitsPerComponent: 8,
                    bytesPerRow: bytesPerRow,
                    space: colorSpace,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                ) {
                    context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
                    
                    // Create MDLTexture from raw pixel data
                    let textureObject = MDLTexture(
                        data: pixelData,
                        topLeftOrigin: false,
                        name: "RoomTexture",
                        dimensions: SIMD2<Int32>(Int32(width), Int32(height)),
                        rowStride: bytesPerRow,
                        channelCount: 4,
                        channelEncoding: .uInt8,
                        isCube: false
                    )
                    
                    let textureSampler = MDLTextureSampler()
                    textureSampler.texture = textureObject
                    
                    // Set base color property with texture
                    let baseColorProperty = MDLMaterialProperty(name: "baseColor", semantic: .baseColor)
                    baseColorProperty.textureSamplerValue = textureSampler
                    material.setProperty(baseColorProperty)
                } else {
                    print("⚠️ Failed to create CGContext for texture")
                }
            } else {
                print("⚠️ Failed to get CGImage from texture")
            }
            submesh.material = material
        }

        asset.add(mdlMesh)

        // Delete existing file if it exists
        if FileManager.default.fileExists(atPath: outputURL.path) {
            try? FileManager.default.removeItem(at: outputURL)
        }
        
        // Export as USDZ
        // MDLAsset.export(to:) should work with MTKMeshBufferAllocator
        do {
            try asset.export(to: outputURL)
            print("✅ USDZ export successful: \(outputURL.path)")
        } catch {
            print("❌ USDZ export failed: \(error)")
            print("   Error domain: \((error as NSError).domain)")
            print("   Error code: \((error as NSError).code)")
            print("   Error description: \((error as NSError).localizedDescription)")
            print("   Error userInfo: \((error as NSError).userInfo)")
            
            // Check if file was actually created despite the error
            if FileManager.default.fileExists(atPath: outputURL.path) {
                print("⚠️ File exists despite error - export may have succeeded")
                return outputURL.path
            }
            
            throw error
        }

        return outputURL.path
    }

    // MARK: - OBJ Export

    func exportAsOBJ(mesh: CombinedMesh, texture: UIImage?) async throws -> String {
        let fileName = "room_scan_\(Int(Date().timeIntervalSince1970))"
        // Save to Documents directory for easier access
        let documentsURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!

        // Create a dedicated folder per scan and keep all related files together:
        //  - OBJ / MTL
        //  - baked texture (if any)
        //  - captured camera frames for offline photogrammetry
        let folderURL = documentsURL.appendingPathComponent(fileName, isDirectory: true)
        let fileManager = FileManager.default
        if !fileManager.fileExists(atPath: folderURL.path) {
            try fileManager.createDirectory(at: folderURL, withIntermediateDirectories: true)
        }

        let objURL = folderURL.appendingPathComponent("\(fileName).obj")
        let mtlURL = folderURL.appendingPathComponent("\(fileName).mtl")

        var objContent = "# Room Scan OBJ Export\n"
        objContent += "# Vertices: \(mesh.vertices.count)\n"
        objContent += "# Faces: \(mesh.faces.count / 3)\n"
        objContent += "mtllib \(fileName).mtl\n\n"

        // Write vertices
        for vertex in mesh.vertices {
            objContent += "v \(vertex.x) \(vertex.y) \(vertex.z)\n"
        }

        objContent += "\n"

        // Write normals
        for normal in mesh.normals {
            objContent += "vn \(normal.x) \(normal.y) \(normal.z)\n"
        }

        objContent += "\n"

        // Write UV coordinates
        for uv in mesh.uvCoordinates {
            objContent += "vt \(uv.x) \(uv.y)\n"
        }

        objContent += "\n"
        objContent += "usemtl RoomMaterial\n"

        // Write faces
        // OBJ format: f v/vt/vn (vertex/texture/normal indices, 1-based)
        // Ensure all indices are valid
        let maxVertexIndex = mesh.vertices.count
        let maxNormalIndex = mesh.normals.count
        let maxUVIndex = mesh.uvCoordinates.count
        
        for i in stride(from: 0, to: mesh.faces.count, by: 3) {
            let idx0 = Int(mesh.faces[i])
            let idx1 = Int(mesh.faces[i + 1])
            let idx2 = Int(mesh.faces[i + 2])
            
            // Validate indices are within bounds
            guard idx0 < maxVertexIndex && idx1 < maxVertexIndex && idx2 < maxVertexIndex else {
                print("⚠️ Skipping invalid face: indices [\(idx0), \(idx1), \(idx2)] out of bounds (max: \(maxVertexIndex))")
                continue
            }
            
            // OBJ uses 1-based indexing
            let v1 = idx0 + 1
            let v2 = idx1 + 1
            let v3 = idx2 + 1
            
            // Use vertex indices for texture and normal if they exist, otherwise omit
            if maxUVIndex > 0 && maxNormalIndex > 0 {
                // All three indices available
                let vt1 = min(v1, maxUVIndex)
                let vt2 = min(v2, maxUVIndex)
                let vt3 = min(v3, maxUVIndex)
                let vn1 = min(v1, maxNormalIndex)
                let vn2 = min(v2, maxNormalIndex)
                let vn3 = min(v3, maxNormalIndex)
                objContent += "f \(v1)/\(vt1)/\(vn1) \(v2)/\(vt2)/\(vn2) \(v3)/\(vt3)/\(vn3)\n"
            } else if maxNormalIndex > 0 {
                // Only normals available
                let vn1 = min(v1, maxNormalIndex)
                let vn2 = min(v2, maxNormalIndex)
                let vn3 = min(v3, maxNormalIndex)
                objContent += "f \(v1)//\(vn1) \(v2)//\(vn2) \(v3)//\(vn3)\n"
            } else {
                // Only vertices
                objContent += "f \(v1) \(v2) \(v3)\n"
            }
        }

        try objContent.write(to: objURL, atomically: true, encoding: .utf8)

        // Write MTL file
        var mtlContent = "# Room Scan MTL Export\n"
        mtlContent += "newmtl RoomMaterial\n"
        mtlContent += "Ka 1.0 1.0 1.0\n"
        mtlContent += "Kd 1.0 1.0 1.0\n"
        mtlContent += "Ks 0.0 0.0 0.0\n"

        if let texture = texture {
            let textureURL = folderURL.appendingPathComponent("\(fileName)_texture.jpg")

            // SERVER-OPTIMIZED: Good quality, faster upload
            if let jpegData = texture.jpegData(compressionQuality: 0.88) {
                try jpegData.write(to: textureURL)
                mtlContent += "map_Kd \(fileName)_texture.jpg\n"
            }
        }

        try mtlContent.write(to: mtlURL, atomically: true, encoding: .utf8)

        // Also export all captured frames as individual JPEGs into the same folder
        // so you can run external photogrammetry / texture tools on them.
        if !textureFrames.isEmpty {
            var exportedCount = 0
            for (index, frame) in textureFrames.enumerated() {
                let fileName = String(format: "frame_%04d.jpg", index + 1)
                let frameURL = folderURL.appendingPathComponent(fileName)

                let ciImage = CIImage(cvPixelBuffer: frame.image)
                let context = CIContext()
                if let cgImage = context.createCGImage(ciImage, from: ciImage.extent) {
                    let uiImage = UIImage(cgImage: cgImage, scale: 1.0, orientation: .right)
                    // SERVER-OPTIMIZED: Good quality, faster upload
                    if let data = uiImage.jpegData(compressionQuality: 0.88) {
                        try? data.write(to: frameURL)
                        exportedCount += 1
                    }
                }
            }
            print("📸 Exported \(exportedCount) captured frames to \(folderURL.lastPathComponent)")
        }

        // Create a ZIP archive of the entire scan folder (OBJ, MTL, baked texture,
        // and captured frames) to make copying the scan off the device easier.
        let zipURL = documentsURL.appendingPathComponent("\(fileName).zip")
        do {
            if fileManager.fileExists(atPath: zipURL.path) {
                try fileManager.removeItem(at: zipURL)
            }
            try fileManager.zipItem(at: folderURL, to: zipURL, shouldKeepParent: true)
            print("📦 Created scan ZIP at: \(zipURL.path)")
        } catch {
            print("⚠️ Failed to create ZIP archive: \(error)")
        }

        return objURL.path
    }

    // MARK: - PLY Export

    func exportAsPLY(mesh: CombinedMesh, includeColor: Bool) async throws -> String {
        let fileName = "room_scan_\(Int(Date().timeIntervalSince1970)).ply"
        // Save to Documents directory for easier access
        let documentsURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        let outputURL = documentsURL.appendingPathComponent(fileName)

        var plyContent = "ply\n"
        plyContent += "format ascii 1.0\n"
        plyContent += "element vertex \(mesh.vertices.count)\n"
        plyContent += "property float x\n"
        plyContent += "property float y\n"
        plyContent += "property float z\n"
        plyContent += "property float nx\n"
        plyContent += "property float ny\n"
        plyContent += "property float nz\n"

        if includeColor {
            plyContent += "property uchar red\n"
            plyContent += "property uchar green\n"
            plyContent += "property uchar blue\n"
        }

        plyContent += "element face \(mesh.faces.count / 3)\n"
        plyContent += "property list uchar int vertex_indices\n"
        plyContent += "end_header\n"

        // Write vertices
        for i in 0..<mesh.vertices.count {
            let vertex = mesh.vertices[i]
            let normal = mesh.normals[i]

            plyContent += "\(vertex.x) \(vertex.y) \(vertex.z) "
            plyContent += "\(normal.x) \(normal.y) \(normal.z)"

            if includeColor {
                // Default white color if no texture
                plyContent += " 255 255 255"
            }

            plyContent += "\n"
        }

        // Write faces
        for i in stride(from: 0, to: mesh.faces.count, by: 3) {
            let v1 = mesh.faces[i]
            let v2 = mesh.faces[i + 1]
            let v3 = mesh.faces[i + 2]
            plyContent += "3 \(v1) \(v2) \(v3)\n"
        }

        try plyContent.write(to: outputURL, atomically: true, encoding: .utf8)

        return outputURL.path
    }

    // MARK: - Helpers

    private func createVertexDescriptor() -> MDLVertexDescriptor {
        let descriptor = MDLVertexDescriptor()

        // Position
        descriptor.attributes[0] = MDLVertexAttribute(
            name: MDLVertexAttributePosition,
            format: .float3,
            offset: 0,
            bufferIndex: 0
        )

        // Normal
        descriptor.attributes[1] = MDLVertexAttribute(
            name: MDLVertexAttributeNormal,
            format: .float3,
            offset: 0,
            bufferIndex: 1
        )

        // Texture coordinate
        descriptor.attributes[2] = MDLVertexAttribute(
            name: MDLVertexAttributeTextureCoordinate,
            format: .float2,
            offset: 0,
            bufferIndex: 2
        )

        descriptor.layouts[0] = MDLVertexBufferLayout(stride: MemoryLayout<SIMD3<Float>>.stride)
        descriptor.layouts[1] = MDLVertexBufferLayout(stride: MemoryLayout<SIMD3<Float>>.stride)
        descriptor.layouts[2] = MDLVertexBufferLayout(stride: MemoryLayout<SIMD2<Float>>.stride)

        return descriptor
    }
}

// MARK: - Texture Atlas Generator

class TextureAtlasGenerator {
    let size: Int
    let frames: [CapturedFrame]

    init(size: Int, frames: [CapturedFrame]) {
        self.size = size
        self.frames = frames
    }

    func generateAtlas(
        vertices: [SIMD3<Float>],
        uvCoordinates: [SIMD2<Float>],
        normals: [SIMD3<Float>],
        faces: [UInt32]? = nil
    ) async throws -> UIImage {
        // Create texture atlas
        UIGraphicsBeginImageContextWithOptions(
            CGSize(width: size, height: size),
            false,
            1.0
        )

        guard let context = UIGraphicsGetCurrentContext() else {
            throw NSError(domain: "TextureAtlas", code: 1, userInfo: nil)
        }

        // Fill with white instead of gray for better texture visibility
        context.setFillColor(UIColor.white.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: size, height: size))

        // Project textures onto atlas from captured frames
        guard !frames.isEmpty else {
            print("⚠️ No frames captured for texture generation")
            // No frames captured, return base texture
            let image = UIGraphicsGetImageFromCurrentImageContext()
            UIGraphicsEndImageContext()
            return image ?? UIImage()
        }

        // Use proper 3D projection - this maps camera pixels to mesh vertices correctly
        // Use more frames for better coverage (increased from 20 to 50 for better quality)
        let framesToUse = Array(frames.suffix(min(50, frames.count)).reversed())
        print("📐 Projecting \(framesToUse.count) frames with 3D mapping (out of \(frames.count) total)...")
        
        var projectedCount = 0
        var totalProjectedPixels = 0
        
        // Process frames with decreasing alpha for better blending
        // Earlier frames (better views) get higher alpha, later frames blend in
        let baseAlpha: CGFloat = 0.9
        let alphaStep: CGFloat = 0.05
        
        for (index, frame) in framesToUse.enumerated() {
            guard let uiImage = pixelBufferToUIImage(frame.image) else {
                print("   ⚠️ Failed to convert frame \(index) to UIImage")
                continue
            }
            
            // Use decreasing alpha for each subsequent frame to blend smoothly
            // First frame gets highest alpha, subsequent frames blend in with lower alpha
            let frameAlpha = baseAlpha - CGFloat(index) * alphaStep
            context.setAlpha(max(0.3, frameAlpha))  // Minimum 0.3 to ensure some contribution
            
            // Project this frame onto the texture atlas based on camera position and mesh vertices
            let projected = projectFrameOntoAtlas(
                context: context,
                frame: frame,
                image: uiImage,
                vertices: vertices,
                uvCoordinates: uvCoordinates,
                normals: normals,
                faces: faces
            )
            
            totalProjectedPixels += projected
            if projected > 0 {
                projectedCount += 1
            }
        }
        
        // Reset alpha after processing all frames
        context.setAlpha(1.0)
        
        print("✅ Projected \(projectedCount)/\(framesToUse.count) frames with \(totalProjectedPixels) total pixels")
        
        // If projection failed completely, use simple blending as fallback
        if projectedCount == 0 {
            print("⚠️ 3D projection failed, using simple blending as fallback...")
            context.setBlendMode(.normal)
            context.setAlpha(0.5)
            
            if let latestFrame = frames.last,
               let uiImage = pixelBufferToUIImage(latestFrame.image),
               let cgImage = uiImage.cgImage {
                let imageRect = CGRect(x: 0, y: 0, width: size, height: size)
                context.draw(cgImage, in: imageRect)
                print("   ✅ Applied fallback blended texture")
            }
        }

        let image = UIGraphicsGetImageFromCurrentImageContext()
        UIGraphicsEndImageContext()

        return image ?? UIImage()
    }
    
    private func pixelBufferToUIImage(_ pixelBuffer: CVPixelBuffer) -> UIImage? {
        let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
        let context = CIContext()
        guard let cgImage = context.createCGImage(ciImage, from: ciImage.extent) else {
            return nil
        }
        return UIImage(cgImage: cgImage, scale: 1.0, orientation: .right) // ARKit frames are rotated
    }
    
    private func projectFrameOntoAtlasLegacy(
        context: CGContext,
        frame: CapturedFrame,
        image: UIImage,
        vertices: [SIMD3<Float>],
        uvCoordinates: [SIMD2<Float>],
        normals: [SIMD3<Float>],
        faces: [UInt32]?
    ) -> Int {
        // Project camera image onto mesh using perspective projection
        // Based on: https://stackoverflow.com/questions/63733708/texture-armeshgeometry-from-arkit-camera-frame/71257170#71257170
        // ARKit's cameraTransform is camera-to-world, so we need to invert it to get world-to-camera
        let cameraToWorld = frame.cameraTransform
        let worldToCamera = cameraToWorld.inverse
        let intrinsics = frame.cameraIntrinsics
        
        // Get image dimensions
        guard let cgImage = image.cgImage else { return 0 }
        let imageWidth = CGFloat(cgImage.width)
        let imageHeight = CGFloat(cgImage.height)
        let atlasSize = size // Use the texture atlas size
        
        print("🔍 Projecting frame: imageSize=(\(imageWidth), \(imageHeight)), vertices=\(vertices.count), faces=\(faces?.count ?? 0)")
        print("   Camera position: (\(frame.cameraPosition.x), \(frame.cameraPosition.y), \(frame.cameraPosition.z))")
        print("   Intrinsics: fx=\(intrinsics.columns.0.x), fy=\(intrinsics.columns.1.y), cx=\(intrinsics.columns.2.x), cy=\(intrinsics.columns.2.y)")
        
        // Create a dictionary to map UV coordinates to image pixels
        // This allows us to blend multiple frames at the same UV location
        var uvToPixelMap: [SIMD2<Int>: (pixel: SIMD2<Int>, weight: Float, count: Int)] = [:]
        
        // Debug counters
        var depthRejected = 0
        var boundsRejected = 0
        var normalRejected = 0
        var uvRejected = 0
        var projected = 0
        
        // Sample vertices intelligently for performance
        // Increased to 15000 sampled vertices for much better texture coverage
        // This provides dense coverage while still being reasonably fast
        // Sample **all** vertices for projection. This is still cheap for the
        // meshes we're exporting (tens of thousands of vertices) and avoids
        // the sparse "dot" coverage you were seeing with sub‑sampling.
        let sampleStep = 1
        
        // Debug: Check first few vertices to understand coordinate system
        var debugSamples = 0
        var minDepth: Float = Float.greatestFiniteMagnitude
        var maxDepth: Float = -Float.greatestFiniteMagnitude
        var positiveZCount = 0
        var negativeZCount = 0
        
        // First pass: detect coordinate system by sampling first 100 vertices
        var sampleVertices: [(vertex: SIMD3<Float>, normal: SIMD3<Float>, uv: SIMD2<Float>, camera: SIMD3<Float>)] = []
        for index in stride(from: 0, to: min(100, vertices.count), by: 1) {
            let vertex = vertices[index]
            let vertexWorld = SIMD4<Float>(vertex.x, vertex.y, vertex.z, 1.0)
            let vertexCamera = worldToCamera * vertexWorld
            let depth = vertexCamera.z
            
            minDepth = min(minDepth, depth)
            maxDepth = max(maxDepth, depth)
            if depth > 0 {
                positiveZCount += 1
            } else {
                negativeZCount += 1
            }
            
            if debugSamples < 5 {
                print("   Sample \(debugSamples): world=(\(vertex.x), \(vertex.y), \(vertex.z)), camera=(\(vertexCamera.x), \(vertexCamera.y), \(vertexCamera.z)), depth=\(depth)")
                debugSamples += 1
            }
            
            sampleVertices.append((vertex: vertex, normal: normals[index], uv: uvCoordinates[index], camera: SIMD3<Float>(vertexCamera.x, vertexCamera.y, vertexCamera.z)))
        }
        
        // Determine if we need to invert Z coordinate system
        let useInvertedZ = (positiveZCount == 0 && negativeZCount > 0)
        if useInvertedZ {
            print("   🔄 Detected inverted Z coordinate system (all vertices behind camera), using -Z forward")
        }
        
        // Process individual vertices (more reliable than face centers)
        for index in stride(from: 0, to: vertices.count, by: sampleStep) {
            let vertex = vertices[index]
            let normal = normals[index]
            let uv = uvCoordinates[index]
            
            // Transform vertex to camera space
            let vertexWorld = SIMD4<Float>(vertex.x, vertex.y, vertex.z, 1.0)
            let vertexCamera = worldToCamera * vertexWorld
            
            // Use inverted Z if detected
            let depth = useInvertedZ ? -vertexCamera.z : vertexCamera.z
            
            guard depth > 0.01 && depth < 50.0 else {
                depthRejected += 1
                continue
            }
            
            // Project using intrinsics
            let projectionDepth = depth
            // ARKit uses right-handed coordinate system: +X right, +Y up, +Z forward (toward camera)
            // Camera space: +X right, +Y up, +Z forward
            // Image space: +X right, +Y down (flipped)
                let fx = intrinsics.columns.0.x
                let fy = intrinsics.columns.1.y
                let cx = intrinsics.columns.2.x
                let cy = intrinsics.columns.2.y
                
            // Normalized device coordinates (perspective divide)
            let x = vertexCamera.x / projectionDepth
            let y = vertexCamera.y / projectionDepth
            
            // Project to pixel coordinates
            let pixelX = x * fx + cx
            let pixelY = y * fy + cy
            
            // Check bounds
            guard pixelX >= 0 && pixelX < Float(imageWidth) &&
                  pixelY >= 0 && pixelY < Float(imageHeight) else {
                boundsRejected += 1
                    continue
                }
                
            // Check if vertex normal faces camera
            // Adjust toCamera direction based on coordinate system
            let cameraDir = useInvertedZ ? 
                SIMD3<Float>(vertexCamera.x, vertexCamera.y, -vertexCamera.z) :
                SIMD3<Float>(vertexCamera.x, vertexCamera.y, vertexCamera.z)
            let toCamera = normalize(-cameraDir)
                let dotProduct = dot(normal, toCamera)
                
            // Very relaxed threshold to accept more vertices (was -0.7, now -0.9)
            // This allows vertices that are almost perpendicular to camera view
            guard dotProduct > -0.9 else {
                normalRejected += 1
                continue
            }
                
                // Map UV to atlas
            let atlasX = Int(uv.x * Float(atlasSize))
            let atlasY = Int(uv.y * Float(atlasSize))
                
            guard atlasX >= 0 && atlasX < atlasSize && atlasY >= 0 && atlasY < atlasSize else {
                uvRejected += 1
                    continue
                }
                
                let uvKey = SIMD2<Int>(atlasX, atlasY)
            let weight = (dotProduct + 1.0) / 2.0
                
            // Store or blend
                if let existing = uvToPixelMap[uvKey] {
                    if weight > existing.weight {
                    uvToPixelMap[uvKey] = (pixel: SIMD2<Int>(Int(pixelX), Int(pixelY)), weight: weight, count: existing.count + 1)
                    projected += 1
                    }
                } else {
                uvToPixelMap[uvKey] = (pixel: SIMD2<Int>(Int(pixelX), Int(pixelY)), weight: weight, count: 1)
                projected += 1
            }
        }
        
        print("   Projection stats: projected=\(projected), depthRejected=\(depthRejected), boundsRejected=\(boundsRejected), normalRejected=\(normalRejected), uvRejected=\(uvRejected)")
        print("   Depth range: min=\(minDepth), max=\(maxDepth), positiveZ=\(positiveZCount), negativeZ=\(negativeZCount)")
        
        // If all vertices are behind camera, ARKit might be using -Z forward
        // Process ALL vertices with inverted Z coordinate system
        if positiveZCount == 0 && negativeZCount > 0 && projected == 0 {
            print("   ⚠️ All vertices behind camera! Using inverted Z coordinate system for all vertices...")
            // Clear the map and reprocess with inverted Z
            uvToPixelMap.removeAll()
            projected = 0
            depthRejected = 0
            boundsRejected = 0
            normalRejected = 0
            uvRejected = 0
            
            // Process all sampled vertices with inverted Z
            for index in stride(from: 0, to: vertices.count, by: sampleStep) {
                let vertex = vertices[index]
                let normal = normals[index]
                let uv = uvCoordinates[index]
                
            let vertexWorld = SIMD4<Float>(vertex.x, vertex.y, vertex.z, 1.0)
                let vertexCamera = worldToCamera * vertexWorld
                
                // Use inverted Z (ARKit might use -Z forward)
                let depth = -vertexCamera.z
                
                guard depth > 0.01 && depth < 50.0 else {
                    depthRejected += 1
                    continue
                }
                
                // Project with inverted Z
                let x = vertexCamera.x / depth
                let y = vertexCamera.y / depth
                
            let fx = intrinsics.columns.0.x
            let fy = intrinsics.columns.1.y
            let cx = intrinsics.columns.2.x
            let cy = intrinsics.columns.2.y
            
                let pixelX = x * fx + cx
                let pixelY = y * fy + cy
                
                guard pixelX >= 0 && pixelX < Float(imageWidth) &&
                      pixelY >= 0 && pixelY < Float(imageHeight) else {
                    boundsRejected += 1
                continue
            }
            
                let toCamera = normalize(-SIMD3<Float>(vertexCamera.x, vertexCamera.y, -vertexCamera.z))
            let dotProduct = dot(normal, toCamera)
                guard dotProduct > -0.7 else {
                    normalRejected += 1
                    continue
                }
                
                let atlasX = Int(uv.x * Float(atlasSize))
                let atlasY = Int(uv.y * Float(atlasSize))
                guard atlasX >= 0 && atlasX < atlasSize && atlasY >= 0 && atlasY < atlasSize else {
                    uvRejected += 1
                continue
            }
            
            let uvKey = SIMD2<Int>(atlasX, atlasY)
                let weight = (dotProduct + 1.0) / 2.0
            
            if let existing = uvToPixelMap[uvKey] {
                if weight > existing.weight {
                        uvToPixelMap[uvKey] = (pixel: SIMD2<Int>(Int(pixelX), Int(pixelY)), weight: weight, count: existing.count + 1)
                        projected += 1
                }
            } else {
                    uvToPixelMap[uvKey] = (pixel: SIMD2<Int>(Int(pixelX), Int(pixelY)), weight: weight, count: 1)
                    projected += 1
                }
            }
            print("   ✅ After inversion: projected=\(projected), depthRejected=\(depthRejected), boundsRejected=\(boundsRejected), normalRejected=\(normalRejected), uvRejected=\(uvRejected)")
        }
        
        // Also process faces for better coverage - always process for dense texture
        if let faces = faces, !faces.isEmpty {
            print("   Processing faces for additional coverage (current mappings: \(uvToPixelMap.count))...")
            var faceProjected = 0
            // Process more faces for better coverage (increased from 10000 to 30000)
            for i in stride(from: 0, to: min(faces.count, 30000), by: 3) {
                guard i + 2 < faces.count else { continue }
                
                let idx0 = Int(faces[i])
                let idx1 = Int(faces[i + 1])
                let idx2 = Int(faces[i + 2])
                
                guard idx0 < vertices.count && idx1 < vertices.count && idx2 < vertices.count else {
                    continue
                }
                
                let v0 = vertices[idx0]
                let v1 = vertices[idx1]
                let v2 = vertices[idx2]
                
                let uv0 = uvCoordinates[idx0]
                let uv1 = uvCoordinates[idx1]
                let uv2 = uvCoordinates[idx2]
                
                // Project triangle center
                let center = (v0 + v1 + v2) / 3.0
                let uvCenter = (uv0 + uv1 + uv2) / 3.0
                
                // Transform to camera space
                let vertexWorld = SIMD4<Float>(center.x, center.y, center.z, 1.0)
                let vertexCamera = worldToCamera * vertexWorld
                
                // Use same coordinate system as vertex projection
                let depth = useInvertedZ ? -vertexCamera.z : vertexCamera.z
                guard depth > 0.05 && depth < 20.0 else { continue }
                
                // Project using same coordinate system
                let fx = intrinsics.columns.0.x
                let fy = intrinsics.columns.1.y
                let cx = intrinsics.columns.2.x
                let cy = intrinsics.columns.2.y
                
                let x = vertexCamera.x / depth
                let y = vertexCamera.y / depth
                
                let pixelX = x * fx + cx
                let pixelY = y * fy + cy
                
                guard pixelX >= 0 && pixelX < Float(imageWidth) &&
                      pixelY >= 0 && pixelY < Float(imageHeight) else {
                    continue
                }
                
                // Check face normal
                let normal = normalize(cross(v1 - v0, v2 - v0))
                let cameraDir = useInvertedZ ? 
                    SIMD3<Float>(vertexCamera.x, vertexCamera.y, -vertexCamera.z) :
                    SIMD3<Float>(vertexCamera.x, vertexCamera.y, vertexCamera.z)
                let toCamera = normalize(-cameraDir)
                let dotProduct = dot(normal, toCamera)
                
                // Use same relaxed threshold as vertices (-0.9) for consistency
                guard dotProduct > -0.9 else { continue }
                
                // Map UV to atlas
                let atlasX = Int(uvCenter.x * Float(atlasSize))
                let atlasY = Int(uvCenter.y * Float(atlasSize))
                
                guard atlasX >= 0 && atlasX < atlasSize && atlasY >= 0 && atlasY < atlasSize else {
                    continue
                }
                
                let uvKey = SIMD2<Int>(atlasX, atlasY)
                let weight = (dotProduct + 1.0) / 2.0
                
                // Only add if not already mapped
                if uvToPixelMap[uvKey] == nil {
                    uvToPixelMap[uvKey] = (pixel: SIMD2<Int>(Int(pixelX), Int(pixelY)), weight: weight, count: 1)
                    faceProjected += 1
                }
            }
            print("   Face projection added \(faceProjected) mappings")
        }
        
        
        // Draw pixels from camera image to atlas with continuous, smooth blending
        // Use overlapping patches with smooth edges to eliminate fragmentation
        context.saveGState()
        context.interpolationQuality = .high
        context.setShouldAntialias(true)
        
        var drawnPixels = 0
        print("📊 UV to pixel map contains \(uvToPixelMap.count) mappings")
        
        // Create a continuous texture by drawing large, overlapping patches
        // Large patch size ensures smooth coverage without visible boundaries
        context.setBlendMode(.normal)
        context.setAlpha(0.6)  // Lower alpha for better multi-frame blending
        
        // Use large overlapping patches for smooth, continuous texture
        // Patch size is large enough to overlap significantly, eliminating gaps
        let patchSize: CGFloat = 32.0  // Large patches (32x32) with significant overlap for smooth coverage
        
        // Draw each UV mapping with a large overlapping patch
        // Large patches with overlap create seamless, continuous texture without visible boundaries
        for (uvKey, mapping) in uvToPixelMap {
            
            let atlasX = CGFloat(uvKey.x)
            let atlasY = CGFloat(uvKey.y)
            let sourceX = CGFloat(mapping.pixel.x)
            let sourceY = CGFloat(mapping.pixel.y)
            
            // Draw a large patch centered at the UV coordinate
            // Large patches with overlap create smooth, continuous coverage
            let sourceRect = CGRect(
                x: sourceX - patchSize / 2,
                y: sourceY - patchSize / 2,
                width: patchSize,
                height: patchSize
            )
            let destRect = CGRect(
                x: atlasX - patchSize / 2,
                y: atlasY - patchSize / 2,
                width: patchSize,
                height: patchSize
            )
            
            // Clamp source rect to image bounds
            let clampedSource = sourceRect.intersection(CGRect(x: 0, y: 0, width: imageWidth, height: imageHeight))
            guard !clampedSource.isEmpty && clampedSource.width > 0 && clampedSource.height > 0 else { continue }
            
            // Draw with smooth interpolation
            if let sourceImage = cgImage.cropping(to: clampedSource) {
                context.draw(sourceImage, in: destRect)
                drawnPixels += 1
            }
        }
        
        // Second pass: fill remaining gaps using spatial hash for efficient nearest neighbor search
        var filledGaps = 0
        let gapFillStep = 8  // Check every 8 pixels for gaps (larger step for performance)
        let maxGapDistance: Float = 48.0  // Maximum distance to search for nearest pixel
        
        // Build spatial hash for faster nearest neighbor lookup
        var spatialHash: [Int: [(key: SIMD2<Int>, pixel: SIMD2<Int>)]] = [:]
        let hashCellSize = 32
        for (mappedKey, mapping) in uvToPixelMap {
            let hashX = mappedKey.x / hashCellSize
            let hashY = mappedKey.y / hashCellSize
            let hashKey = hashX + hashY * 10000  // Simple hash function
            if spatialHash[hashKey] == nil {
                spatialHash[hashKey] = []
            }
            spatialHash[hashKey]?.append((key: mappedKey, pixel: mapping.pixel))
        }
        
        // Fill gaps using spatial hash for efficient lookup
        for y in stride(from: 0, to: atlasSize, by: gapFillStep) {
            for x in stride(from: 0, to: atlasSize, by: gapFillStep) {
                let checkKey = SIMD2<Int>(x, y)
                
                // If this pixel has no mapping, find nearest mapped pixel
                if uvToPixelMap[checkKey] == nil {
                    var nearestPixel: (pixel: SIMD2<Int>, distance: Float)? = nil
                    var minDistance: Float = Float.greatestFiniteMagnitude
                    
                    // Search nearby hash cells for nearest pixel
                    let searchRadius = Int(maxGapDistance) / hashCellSize + 1
                    let centerHashX = checkKey.x / hashCellSize
                    let centerHashY = checkKey.y / hashCellSize
                    
                    for dy in -searchRadius...searchRadius {
                        for dx in -searchRadius...searchRadius {
                            let hashKey = (centerHashX + dx) + (centerHashY + dy) * 10000
                            if let candidates = spatialHash[hashKey] {
                                for candidate in candidates {
                                    let dx2 = Float(candidate.key.x - checkKey.x)
                                    let dy2 = Float(candidate.key.y - checkKey.y)
                                    let distance = sqrt(dx2 * dx2 + dy2 * dy2)
                                    
                                    if distance < minDistance && distance < maxGapDistance {
                                        minDistance = distance
                                        nearestPixel = (pixel: candidate.pixel, distance: distance)
                                    }
                                }
                            }
                        }
                    }
                    
                    // If we found a nearby pixel, use it to fill the gap
                    if let nearest = nearestPixel {
                        let sourceX = CGFloat(nearest.pixel.x)
                        let sourceY = CGFloat(nearest.pixel.y)
                        let fadeAlpha = 1.0 - (CGFloat(nearest.distance) / CGFloat(maxGapDistance))  // Fade with distance
                        
                        let sourceRect = CGRect(
                            x: sourceX - patchSize / 2,
                            y: sourceY - patchSize / 2,
                            width: patchSize,
                            height: patchSize
                        )
                        let destRect = CGRect(
                            x: CGFloat(checkKey.x) - patchSize / 2,
                            y: CGFloat(checkKey.y) - patchSize / 2,
                            width: patchSize,
                            height: patchSize
                        )
                        
                        let clampedSource = sourceRect.intersection(CGRect(x: 0, y: 0, width: imageWidth, height: imageHeight))
                        if !clampedSource.isEmpty && clampedSource.width > 0 && clampedSource.height > 0 {
            if let sourceImage = cgImage.cropping(to: clampedSource) {
                                context.setAlpha(0.4 * fadeAlpha)  // Lower alpha for gap filling
                context.draw(sourceImage, in: destRect)
                                context.setAlpha(0.6)  // Restore alpha
                                filledGaps += 1
                            }
                        }
                    }
                }
            }
        }
        
        if filledGaps > 0 {
            print("   ✅ Filled \(filledGaps) gap pixels with interpolated texture")
        }
        
        context.restoreGState()
        print("✅ Drawn \(drawnPixels) texture patches to atlas (continuous, smooth coverage)")
        return drawnPixels
    }

    private func projectFrameOntoAtlas(
        context: CGContext,
        frame: CapturedFrame,
        image: UIImage,
        vertices: [SIMD3<Float>],
        uvCoordinates: [SIMD2<Float>],
        normals: [SIMD3<Float>],
        faces: [UInt32]?
    ) -> Int {
        guard let cgImage = image.cgImage,
              let dataProvider = cgImage.dataProvider,
              let data = dataProvider.data,
              let pixelPointer = CFDataGetBytePtr(data) else {
            print("   ❌ Unable to access pixel data for texture projection")
            return 0
        }
        
        let cameraToWorld = frame.cameraTransform
        let worldToCamera = cameraToWorld.inverse
        let intrinsics = frame.cameraIntrinsics
        
        let imageWidth = cgImage.width
        let imageHeight = cgImage.height
        let atlasSize = size
        
        print("🔍 Projecting frame: imageSize=(\(imageWidth), \(imageHeight)), vertices=\(vertices.count), faces=\(faces?.count ?? 0)")
        print("   Camera position: (\(frame.cameraPosition.x), \(frame.cameraPosition.y), \(frame.cameraPosition.z))")
        print("   Intrinsics: fx=\(intrinsics.columns.0.x), fy=\(intrinsics.columns.1.y), cx=\(intrinsics.columns.2.x), cy=\(intrinsics.columns.2.y)")
        
        let bytesPerRow = cgImage.bytesPerRow
        let bitsPerPixel = cgImage.bitsPerPixel
        guard bitsPerPixel % 8 == 0 else {
            print("   ❌ Unsupported pixel format (bitsPerPixel=\(bitsPerPixel))")
            return 0
        }
        let bytesPerPixel = bitsPerPixel / 8
        let bitmapInfo = cgImage.bitmapInfo
        let isLittleEndian = bitmapInfo.contains(.byteOrder32Little)
        let alphaInfo = cgImage.alphaInfo
        let isAlphaFirst = alphaInfo == .premultipliedFirst || alphaInfo == .first || alphaInfo == .noneSkipFirst
        let isBGRA = isLittleEndian && isAlphaFirst
        
        func sampleColor(x: Int, y: Int) -> SIMD3<Float>? {
            guard x >= 0, x < imageWidth, y >= 0, y < imageHeight else {
                return nil
            }
            let offset = y * bytesPerRow + x * bytesPerPixel
            if isBGRA {
                let b = Float(pixelPointer[offset]) / 255.0
                let g = Float(pixelPointer[offset + 1]) / 255.0
                let r = Float(pixelPointer[offset + 2]) / 255.0
                return SIMD3<Float>(r, g, b)
            } else {
                let r = Float(pixelPointer[offset]) / 255.0
                let g = Float(pixelPointer[offset + 1]) / 255.0
                let b = Float(pixelPointer[offset + 2]) / 255.0
                return SIMD3<Float>(r, g, b)
            }
        }
        
        var depthRejected = 0
        var boundsRejected = 0
        var normalRejected = 0
        var uvRejected = 0
        var projected = 0
        
        // Use a denser sampling of vertices for texture projection.
        // The previous adaptive step could still leave large gaps in UV space,
        // producing a very "speckled" atlas. Here we aim for up to ~50k samples,
        // which is still reasonable but gives much better coverage.
        let targetSampleCount = min(50000, vertices.count)
        let sampleStep = max(1, vertices.count / max(1, targetSampleCount))
        
        var minDepth: Float = Float.greatestFiniteMagnitude
        var maxDepth: Float = -Float.greatestFiniteMagnitude
        var positiveZCount = 0
        var negativeZCount = 0
        
        for index in stride(from: 0, to: min(100, vertices.count), by: 1) {
            let vertexCamera = worldToCamera * SIMD4<Float>(vertices[index].x, vertices[index].y, vertices[index].z, 1.0)
            let depth = vertexCamera.z
            minDepth = min(minDepth, depth)
            maxDepth = max(maxDepth, depth)
            if depth > 0 { positiveZCount += 1 } else { negativeZCount += 1 }
        }
        
        let useInvertedZ = (positiveZCount == 0 && negativeZCount > 0)
        if useInvertedZ {
            print("   🔄 Detected inverted Z coordinate system (all vertices behind camera), using -Z forward")
        }
        
        var uvAccumulation: [SIMD2<Int>: UVAccumulation] = [:]
        let cameraPosition = frame.cameraPosition
        
        func accumulate(vertex: SIMD3<Float>, normal: SIMD3<Float>, uv: SIMD2<Float>, invertedZ: Bool) {
            let vertexCamera = worldToCamera * SIMD4<Float>(vertex.x, vertex.y, vertex.z, 1.0)
            let depth = invertedZ ? -vertexCamera.z : vertexCamera.z
            guard depth > 0.03 && depth < 50.0 else {
                depthRejected += 1
                return
            }
            
            let fx = intrinsics.columns.0.x
            let fy = intrinsics.columns.1.y
            let cx = intrinsics.columns.2.x
            let cy = intrinsics.columns.2.y
            
            let ndcX = vertexCamera.x / depth
            let ndcY = vertexCamera.y / depth
            
            let pixelX = ndcX * fx + cx
            let pixelY = ndcY * fy + cy
            
            let pixelXi = Int(lroundf(pixelX))
            let pixelYi = Int(lroundf(pixelY))
            guard pixelXi >= 0, pixelXi < imageWidth, pixelYi >= 0, pixelYi < imageHeight else {
                boundsRejected += 1
                return
            }
            
            let cameraDir = invertedZ ? SIMD3<Float>(vertexCamera.x, vertexCamera.y, -vertexCamera.z)
                                      : SIMD3<Float>(vertexCamera.x, vertexCamera.y, vertexCamera.z)
            let toCamera = normalize(-cameraDir)
            let facing = dot(normal, toCamera)
            // Very relaxed facing constraint – accept almost all directions so we
            // maximise texture coverage, even if ARKit normals are a bit noisy.
            guard facing > -0.5 else {
                normalRejected += 1
                return
            }
            
            guard let color = sampleColor(x: pixelXi, y: pixelYi) else {
                boundsRejected += 1
                return
            }
            
            let clampedU = max(0.0, min(1.0, uv.x))
            let clampedV = max(0.0, min(1.0, uv.y))
            let atlasXF = clampedU * Float(atlasSize - 1)
            let atlasYF = clampedV * Float(atlasSize - 1)
            let x0 = Int(floor(atlasXF))
            let y0 = Int(floor(atlasYF))
            let x1 = min(x0 + 1, atlasSize - 1)
            let y1 = min(y0 + 1, atlasSize - 1)
            let wx = atlasXF - Float(x0)
            let wy = atlasYF - Float(y0)
            
            let distance = simd_distance(cameraPosition, vertex)
            let baseWeight = max(0.001, facing) * (1.0 / max(distance, 0.25))
            
            let one: Float = 1.0
            let bilateralWeights: [(Int, Int, Float)] = [
                (x0, y0, (one - wx) * (one - wy)),
                (x1, y0, wx * (one - wy)),
                (x0, y1, (one - wx) * wy),
                (x1, y1, wx * wy)
            ]
            
            for (ax, ay, blendFactor) in bilateralWeights where blendFactor > 0.0001 {
                let key = SIMD2<Int>(ax, ay)
                var accum = uvAccumulation[key] ?? UVAccumulation(color: .zero, weight: 0)
                let totalWeight = baseWeight * blendFactor
                accum.color += color * totalWeight
                accum.weight += totalWeight
                uvAccumulation[key] = accum
            }
            projected += 1
        }
        
        for index in stride(from: 0, to: vertices.count, by: sampleStep) {
            accumulate(vertex: vertices[index],
                       normal: normals[index],
                       uv: uvCoordinates[index],
                       invertedZ: useInvertedZ)
        }
        
        if projected == 0 && !useInvertedZ {
            for index in stride(from: 0, to: vertices.count, by: sampleStep) {
                accumulate(vertex: vertices[index],
                           normal: normals[index],
                           uv: uvCoordinates[index],
                           invertedZ: true)
            }
        }
        
        if let faces = faces, !faces.isEmpty {
            let faceLimit = min(faces.count, 30000)
            for i in stride(from: 0, to: faceLimit, by: 3) {
                guard i + 2 < faces.count else { continue }
                let idx0 = Int(faces[i])
                let idx1 = Int(faces[i + 1])
                let idx2 = Int(faces[i + 2])
                guard idx0 < vertices.count, idx1 < vertices.count, idx2 < vertices.count else { continue }
                
                let v0 = vertices[idx0]
                let v1 = vertices[idx1]
                let v2 = vertices[idx2]
                let uv0 = uvCoordinates[idx0]
                let uv1 = uvCoordinates[idx1]
                let uv2 = uvCoordinates[idx2]
                
                let centroid = (v0 + v1 + v2) / 3.0
                let uvCentroid = (uv0 + uv1 + uv2) / 3.0
                let faceNormal = normalize(cross(v1 - v0, v2 - v0))
                
                accumulate(vertex: centroid,
                           normal: faceNormal,
                           uv: uvCentroid,
                           invertedZ: useInvertedZ)
            }
        }
        
        print("   Projection stats: projected=\(projected), depthRejected=\(depthRejected), boundsRejected=\(boundsRejected), normalRejected=\(normalRejected), uvRejected=\(uvRejected)")
        print("   Depth range: min=\(minDepth), max=\(maxDepth), positiveZ=\(positiveZCount), negativeZ=\(negativeZCount)")
        
        guard !uvAccumulation.isEmpty else {
            print("   ⚠️ No valid samples for this frame")
            return 0
        }
        
        context.saveGState()
        context.interpolationQuality = .none
        context.setShouldAntialias(false)
        context.setBlendMode(.normal)
        
        var drawnPixels = 0
        var finalizedSamples: [SIMD2<Int>: (color: SIMD3<Float>, weight: Float)] = [:]
        // Use a significantly larger splat radius so each sample covers more of the
        // local UV neighbourhood. Small kernels were leaving lots of visible "dots".
        // We now scale with atlas resolution so higher‑res textures still get strong
        // coverage, and we bias toward fairly large values on typical sizes.
        //
        // For example:
        //  - 2048x2048 atlas -> splatRadius ≈ 32
        //  - 4096x4096 atlas -> splatRadius ≈ 64
        //
        // This will deliberately blur/smooth the baked texture a bit, but eliminates
        // the sparse dotted look.
        let splatRadius = max(16, atlasSize / 64)
        
        func drawSplat(at key: SIMD2<Int>, color: SIMD3<Float>, alpha: CGFloat) {
            let minX = max(0, key.x - splatRadius)
            let minY = max(0, key.y - splatRadius)
            let maxX = min(atlasSize - 1, key.x + splatRadius)
            let maxY = min(atlasSize - 1, key.y + splatRadius)
            let width = maxX - minX + 1
            let height = maxY - minY + 1
            guard width > 0, height > 0 else { return }
            
            context.setFillColor(
                red: CGFloat(color.x),
                green: CGFloat(color.y),
                blue: CGFloat(color.z),
                alpha: alpha
            )
            context.fill(
                CGRect(
                    x: CGFloat(minX),
                    y: CGFloat(minY),
                    width: CGFloat(width),
                    height: CGFloat(height)
                )
            )
            drawnPixels += width * height
        }
        
        for (key, accum) in uvAccumulation {
            guard accum.weight > 0 else { continue }
            let color = accum.color / accum.weight
            finalizedSamples[key] = (color, accum.weight)
            drawSplat(at: key, color: color, alpha: 0.95)
        }
        
        var neighborAccum: [SIMD2<Int>: UVAccumulation] = [:]
        for (key, sample) in finalizedSamples {
            for dx in -1...1 {
                for dy in -1...1 {
                    if dx == 0 && dy == 0 { continue }
                    let neighbor = SIMD2<Int>(key.x + dx, key.y + dy)
                    guard neighbor.x >= 0, neighbor.x < atlasSize, neighbor.y >= 0, neighbor.y < atlasSize else { continue }
                    if finalizedSamples[neighbor] != nil { continue }
                    var accum = neighborAccum[neighbor] ?? UVAccumulation(color: .zero, weight: 0)
                    let influence = sample.weight * 0.25
                    accum.color += sample.color * influence
                    accum.weight += influence
                    neighborAccum[neighbor] = accum
                }
            }
        }
        
        for (key, accum) in neighborAccum where finalizedSamples[key] == nil && accum.weight > 0 {
            let color = accum.color / accum.weight
            drawSplat(at: key, color: color, alpha: 0.55)
        }
        
        context.restoreGState()
        print("✅ Drawn \(drawnPixels) pixels for this frame (including neighbor fill)")
        return drawnPixels
    }
}
