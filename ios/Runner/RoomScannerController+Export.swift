//
//  RoomScannerController+Export.swift
//  Runner
//
//  Optional export helpers for the RoomScanner controller.
//

import Foundation
import ARKit
import SceneKit
import ModelIO
import UIKit

@available(iOS 13.0, *)
extension RoomScannerController {

    // MARK: - Mesh Combination

    func combineMeshAnchors(_ anchors: [ARMeshAnchor]) throws -> CombinedMesh {
        guard !anchors.isEmpty else {
            throw RoomScannerError.noMeshData
        }
        let merged = MeshTextureBaker.mergeMeshAnchors(anchors)
        let uvCoords = generateUVCoordinates(vertices: merged.positions, normals: merged.normals)
        return CombinedMesh(vertices: merged.positions,
                             normals: merged.normals,
                             uvCoordinates: uvCoords,
                             faces: merged.indices,
                             classification: [])
    }

    private func generateUVCoordinates(vertices: [SIMD3<Float>],
                                       normals: [SIMD3<Float>]) -> [SIMD2<Float>] {
        guard let roomBounds else {
            return vertices.map { _ in SIMD2<Float>(0, 0) }
        }

        let size = roomBounds.max - roomBounds.min
        let maxDimension = max(size.x, max(size.y, size.z))

        return vertices.enumerated().map { index, vertex in
            let normal = normals[index]
            let absNormal = simd_abs(normal)

            let projected: SIMD2<Float>
            if absNormal.x > absNormal.y && absNormal.x > absNormal.z {
                projected = SIMD2<Float>((vertex.y - roomBounds.min.y) / maxDimension,
                                         (vertex.z - roomBounds.min.z) / maxDimension)
            } else if absNormal.y > absNormal.z {
                projected = SIMD2<Float>((vertex.x - roomBounds.min.x) / maxDimension,
                                         (vertex.z - roomBounds.min.z) / maxDimension)
            } else {
                projected = SIMD2<Float>((vertex.x - roomBounds.min.x) / maxDimension,
                                         (vertex.y - roomBounds.min.y) / maxDimension)
            }

            let clampedU = max(0.0, min(1.0, projected.x))
            let clampedV = max(0.0, min(1.0, projected.y))
            return SIMD2<Float>(clampedU, clampedV)
        }
    }

    // MARK: - Texture Generation (placeholder)

    func generateRoomTexture(mesh: CombinedMesh) throws -> UIImage {
        let textureSize = 2048
        let generator = TextureAtlasGenerator(size: textureSize, frames: textureFrames)
        guard let atlas = generator.generateAtlas() else {
            throw RoomScannerError.textureGenerationFailed
        }
        return atlas
    }

    // MARK: - USDZ Export

    func exportAsUSDZ(mesh: CombinedMesh, texture: UIImage?) throws -> String {
        let timestamp = Int(Date().timeIntervalSince1970)
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("room_scan_\(timestamp).usdz")

        let allocator = MDLMeshBufferDataAllocator()
        let asset = MDLAsset()

        let positionData = Data(bytes: mesh.vertices,
                                count: mesh.vertices.count * MemoryLayout<SIMD3<Float>>.stride)
        let positionBuffer = allocator.newBuffer(with: positionData, type: .vertex)

        let normalData = Data(bytes: mesh.normals,
                              count: mesh.normals.count * MemoryLayout<SIMD3<Float>>.stride)
        let normalBuffer = allocator.newBuffer(with: normalData, type: .vertex)

        let uvData = Data(bytes: mesh.uvCoordinates,
                          count: mesh.uvCoordinates.count * MemoryLayout<SIMD2<Float>>.stride)
        let uvBuffer = allocator.newBuffer(with: uvData, type: .vertex)

        let indexData = Data(bytes: mesh.faces,
                             count: mesh.faces.count * MemoryLayout<UInt32>.stride)
        let indexBuffer = allocator.newBuffer(with: indexData, type: .index)

        let submesh = MDLSubmesh(indexBuffer: indexBuffer,
                                 indexCount: mesh.faces.count,
                                 indexType: .uInt32,
                                 geometryType: .triangles,
                                 material: nil)

        let descriptor = createVertexDescriptor()

        let mdlMesh = MDLMesh(vertexBuffer: positionBuffer,
                              vertexCount: mesh.vertices.count,
                              descriptor: descriptor,
                              submeshes: [submesh])

        if let normalAttr = descriptor.attributeNamed(MDLVertexAttributeNormal) {
            mdlMesh.vertexBuffers[normalAttr.bufferIndex] = normalBuffer
        }
        if let uvAttr = descriptor.attributeNamed(MDLVertexAttributeTextureCoordinate) {
            mdlMesh.vertexBuffers[uvAttr.bufferIndex] = uvBuffer
        }

        if let texture, let pngData = texture.pngData() {
            let textureURL = fileURL.deletingPathExtension().appendingPathExtension("png")
            try? pngData.write(to: textureURL)
            let material = MDLMaterial(name: "RoomMaterial",
                                       scatteringFunction: MDLPhysicallyPlausibleScatteringFunction())
            let property = MDLMaterialProperty(name: "baseColor",
                                               semantic: .baseColor,
                                               url: textureURL)
            material.setProperty(property)
            submesh.material = material
        }

        asset.add(mdlMesh)

        try asset.export(to: fileURL)
        return fileURL.path
    }

    // MARK: - OBJ Export

    func exportAsOBJ(mesh: CombinedMesh, texture: UIImage?) throws -> String {
        let timestamp = Int(Date().timeIntervalSince1970)
        let baseURL = FileManager.default.temporaryDirectory
        let objURL = baseURL.appendingPathComponent("room_scan_\(timestamp).obj")
        let mtlURL = baseURL.appendingPathComponent("room_scan_\(timestamp).mtl")

        var obj = """
        # Room Scanner OBJ Export
        mtllib \(mtlURL.lastPathComponent)

        """

        for vertex in mesh.vertices {
            obj.append("v \(vertex.x) \(vertex.y) \(vertex.z)\n")
        }

        obj.append("\n")

        for normal in mesh.normals {
            obj.append("vn \(normal.x) \(normal.y) \(normal.z)\n")
        }

        obj.append("\n")

        for uv in mesh.uvCoordinates {
            obj.append("vt \(uv.x) \(uv.y)\n")
        }

        obj.append("\nusemtl RoomMaterial\n")

        for index in stride(from: 0, to: mesh.faces.count, by: 3) {
            let v1 = mesh.faces[index] + 1
            let v2 = mesh.faces[index + 1] + 1
            let v3 = mesh.faces[index + 2] + 1
            obj.append("f \(v1)/\(v1)/\(v1) \(v2)/\(v2)/\(v2) \(v3)/\(v3)/\(v3)\n")
        }

        try obj.write(to: objURL, atomically: true, encoding: .utf8)

        var mtl = """
        # Room Scanner MTL Export
        newmtl RoomMaterial
        Ka 1.0 1.0 1.0
        Kd 1.0 1.0 1.0
        Ks 0.0 0.0 0.0

        """

        if let texture,
           let data = texture.jpegData(compressionQuality: 0.9) {
            let textureURL = baseURL.appendingPathComponent("room_scan_\(timestamp)_texture.jpg")
            try data.write(to: textureURL)
            mtl.append("map_Kd \(textureURL.lastPathComponent)\n")
        }

        try mtl.write(to: mtlURL, atomically: true, encoding: .utf8)

        return objURL.path
    }

    // MARK: - PLY Export

    func exportAsPLY(mesh: CombinedMesh, includeColor: Bool) throws -> String {
        let timestamp = Int(Date().timeIntervalSince1970)
        let plyURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("room_scan_\(timestamp).ply")

        var ply = """
        ply
        format ascii 1.0
        element vertex \(mesh.vertices.count)
        property float x
        property float y
        property float z
        property float nx
        property float ny
        property float nz
        """

        if includeColor {
            ply.append("\nproperty uchar red\nproperty uchar green\nproperty uchar blue")
        }

        ply.append("\nelement face \(mesh.faces.count / 3)\nproperty list uchar int vertex_indices\nend_header\n")

        for index in 0..<mesh.vertices.count {
            let vertex = mesh.vertices[index]
            let normal = mesh.normals[index]
            ply.append("\(vertex.x) \(vertex.y) \(vertex.z) \(normal.x) \(normal.y) \(normal.z)")

            if includeColor {
                ply.append(" 255 255 255")
            }

            ply.append("\n")
        }

        for index in stride(from: 0, to: mesh.faces.count, by: 3) {
            ply.append("3 \(mesh.faces[index]) \(mesh.faces[index + 1]) \(mesh.faces[index + 2])\n")
        }

        try ply.write(to: plyURL, atomically: true, encoding: .utf8)
        return plyURL.path
    }

    // MARK: - Helpers

    func createVertexDescriptor() -> MDLVertexDescriptor {
        let descriptor = MDLVertexDescriptor()

        descriptor.attributes[0] = MDLVertexAttribute(name: MDLVertexAttributePosition,
                                                      format: .float3,
                                                      offset: 0,
                                                      bufferIndex: 0)
        descriptor.attributes[1] = MDLVertexAttribute(name: MDLVertexAttributeNormal,
                                                      format: .float3,
                                                      offset: 0,
                                                      bufferIndex: 1)
        descriptor.attributes[2] = MDLVertexAttribute(name: MDLVertexAttributeTextureCoordinate,
                                                      format: .float2,
                                                      offset: 0,
                                                      bufferIndex: 2)

        descriptor.layouts[0] = MDLVertexBufferLayout(stride: MemoryLayout<SIMD3<Float>>.stride)
        descriptor.layouts[1] = MDLVertexBufferLayout(stride: MemoryLayout<SIMD3<Float>>.stride)
        descriptor.layouts[2] = MDLVertexBufferLayout(stride: MemoryLayout<SIMD2<Float>>.stride)

        return descriptor
    }
}

// MARK: - Texture Atlas Generator

final class TextureAtlasGenerator {

    init(size: Int, frames: [CapturedFrame]) {
        self.size = size
        self.frames = frames
    }

    private let size: Int
    private let frames: [CapturedFrame]

    func generateAtlas() -> UIImage? {
        guard size > 0 else { return nil }
        UIGraphicsBeginImageContextWithOptions(CGSize(width: size, height: size), false, 1.0)
        defer { UIGraphicsEndImageContext() }

        guard let context = UIGraphicsGetCurrentContext() else {
            return nil
        }

        // Placeholder implementation: fill with neutral colour so callers always receive
        // a valid texture. The advanced multi-frame baking pipeline can be wired in later.
        context.setFillColor(UIColor.lightGray.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: size, height: size))

        return UIGraphicsGetImageFromCurrentImageContext()
    }
}


