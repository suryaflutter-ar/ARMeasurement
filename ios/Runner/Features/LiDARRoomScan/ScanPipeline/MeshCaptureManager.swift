import Foundation
import ARKit

/// Captures ARMeshAnchors as binary vertex/index/normal buffers + manifest entries.
final class MeshCaptureManager {
    private let meshFolder: URL
    private let manifest: ManifestBuilder

    init(meshFolder: URL, manifest: ManifestBuilder) {
        self.meshFolder = meshFolder
        self.manifest = manifest
    }

    func process(anchor: ARMeshAnchor) {
        let id = anchor.identifier.uuidString
        let verticesURL = meshFolder.appendingPathComponent("mesh_\(id)_vertices.bin")
        let indicesURL = meshFolder.appendingPathComponent("mesh_\(id)_indices.bin")
        let normalsURL = meshFolder.appendingPathComponent("mesh_\(id)_normals.bin")

        do {
            try writeVertices(for: anchor, to: verticesURL)
            try writeIndices(for: anchor, to: indicesURL)
            try writeNormals(for: anchor, to: normalsURL)
            
            manifest.addMesh(
                anchorId: id,
                verticesPath: "mesh/\(verticesURL.lastPathComponent)",
                indicesPath: "mesh/\(indicesURL.lastPathComponent)",
                normalsPath: "mesh/\(normalsURL.lastPathComponent)",
                transform: anchor.transform
            )
        } catch {
            print("⚠️ MeshCaptureManager failed for anchor \(id): \(error)")
        }
    }
    
    private func writeVertices(for anchor: ARMeshAnchor, to url: URL) throws {
        let geometry = anchor.geometry
        let vertices = geometry.vertices
        
        let vertexBuffer = vertices.buffer
        let vertexOffset = vertices.offset
        let vertexStride = vertices.stride
        let vertexLength = vertexBuffer.length
        
        var data = Data()
        data.reserveCapacity(vertices.count * 3 * MemoryLayout<Float>.size)
        
        for i in 0..<vertices.count {
            let byteOffset = vertexOffset + i * vertexStride
            guard byteOffset + MemoryLayout<SIMD3<Float>>.size <= vertexLength else { continue }
            let ptr = vertexBuffer
                .contents()
                .advanced(by: byteOffset)
                .assumingMemoryBound(to: SIMD3<Float>.self)
            let v = ptr.pointee
            var x = v.x
            var y = v.y
            var z = v.z
            withUnsafeBytes(of: &x) { data.append(contentsOf: $0) }
            withUnsafeBytes(of: &y) { data.append(contentsOf: $0) }
            withUnsafeBytes(of: &z) { data.append(contentsOf: $0) }
        }
        
        try FileUtils.safeWrite(data, to: url)
    }
    
    private func writeIndices(for anchor: ARMeshAnchor, to url: URL) throws {
        // ARGeometryElement subscript access requires iOS 14.0+
        guard #available(iOS 14.0, *) else {
            throw NSError(domain: "MeshCaptureManager", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "Face indexing requires iOS 14.0+"
            ])
        }
        
        try writeIndicesiOS14(anchor: anchor, url: url)
    }
    
    @available(iOS 14.0, *)
    private func writeIndicesiOS14(anchor: ARMeshAnchor, url: URL) throws {
        let geometry = anchor.geometry
        let faces = geometry.faces
        
        // ARGeometryElement allows subscript access: faces[i] returns SIMD3<Int32> per triangle
        var data = Data()
        data.reserveCapacity(faces.count * 3 * MemoryLayout<UInt32>.size)
        
        for i in 0..<faces.count {
            let face = faces[i]  // Returns SIMD3<Int32>
            var i0 = UInt32(face[0])
            var i1 = UInt32(face[1])
            var i2 = UInt32(face[2])
            withUnsafeBytes(of: &i0) { data.append(contentsOf: $0) }
            withUnsafeBytes(of: &i1) { data.append(contentsOf: $0) }
            withUnsafeBytes(of: &i2) { data.append(contentsOf: $0) }
        }
        
        try FileUtils.safeWrite(data, to: url)
    }
    
    private func writeNormals(for anchor: ARMeshAnchor, to url: URL) throws {
        let geometry = anchor.geometry
        let normals = geometry.normals
        
        let normalBuffer = normals.buffer
        let normalOffset = normals.offset
        let normalStride = normals.stride
        let normalLength = normalBuffer.length
        
        var data = Data()
        data.reserveCapacity(normals.count * 3 * MemoryLayout<Float>.size)
        
        for i in 0..<normals.count {
            let byteOffset = normalOffset + i * normalStride
            guard byteOffset + MemoryLayout<SIMD3<Float>>.size <= normalLength else { continue }
            let ptr = normalBuffer
                .contents()
                .advanced(by: byteOffset)
                .assumingMemoryBound(to: SIMD3<Float>.self)
            let n = ptr.pointee
            var x = n.x
            var y = n.y
            var z = n.z
            withUnsafeBytes(of: &x) { data.append(contentsOf: $0) }
            withUnsafeBytes(of: &y) { data.append(contentsOf: $0) }
            withUnsafeBytes(of: &z) { data.append(contentsOf: $0) }
        }
        
        try FileUtils.safeWrite(data, to: url)
    }
}


