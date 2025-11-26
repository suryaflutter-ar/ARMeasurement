import Foundation
import simd
import UIKit

/// Builds and writes the `scan_manifest.json` for a hybrid scan.
final class ManifestBuilder {
    private let device: String
    private var frames: [HybridFrameEntry] = []
    private var meshes: [HybridMeshAnchorEntry] = []

    init(device: String = UIDevice.current.model) {
        self.device = device
    }

    /// Adds a frame entry following the Hybrid manifest spec.
    ///
    /// - Parameters:
    ///   - timestamp: ARFrame timestamp.
    ///   - photoPath: Relative path to the photo, e.g. "photos/frame_00001.jpg".
    ///   - depthPath: Relative path to the depth image, e.g. "depth/frame_00001.png".
    ///   - intrinsics: Full 3x3 intrinsics matrix.
    ///   - transform: 4x4 camera → world transform.
    ///   - width: Photo width in pixels.
    ///   - height: Photo height in pixels.
    func addFrame(timestamp: Double,
                  photoPath: String,
                  depthPath: String?,
                  intrinsics: simd_float3x3,
                  transform: simd_float4x4,
                  width: Int,
                  height: Int) {
        // Extract fx, fy, cx, cy from intrinsics.
        let fx = intrinsics.columns.0.x
        let fy = intrinsics.columns.1.y
        let cx = intrinsics.columns.2.x
        let cy = intrinsics.columns.2.y
        let intrArr: [Float] = [fx, fy, cx, cy]

        // Row‑major 4x4 pose (camera → world).
        let t = transform
        let transformArr: [Float] = [
            // row 0
            t.columns.0.x, t.columns.1.x, t.columns.2.x, t.columns.3.x,
            // row 1
            t.columns.0.y, t.columns.1.y, t.columns.2.y, t.columns.3.y,
            // row 2
            t.columns.0.z, t.columns.1.z, t.columns.2.z, t.columns.3.z,
            // row 3
            t.columns.0.w, t.columns.1.w, t.columns.2.w, t.columns.3.w
        ]

        let frame = HybridFrameEntry(
            timestamp: timestamp,
            photo: photoPath,
            depth: depthPath,
            pose: transformArr,
            intrinsics: intrArr,
            resolution: [width, height]
        )
        frames.append(frame)
    }

    func addMesh(anchorId: String,
                 verticesPath: String,
                 indicesPath: String,
                 normalsPath: String,
                 transform: simd_float4x4) {
        let t = transform
        let transformArr: [Float] = [
            // row 0
            t.columns.0.x, t.columns.1.x, t.columns.2.x, t.columns.3.x,
            // row 1
            t.columns.0.y, t.columns.1.y, t.columns.2.y, t.columns.3.y,
            // row 2
            t.columns.0.z, t.columns.1.z, t.columns.2.z, t.columns.3.z,
            // row 3
            t.columns.0.w, t.columns.1.w, t.columns.2.w, t.columns.3.w
        ]

        let meshEntry = HybridMeshAnchorEntry(
            anchorId: anchorId,
            transform: transformArr,
            vertices: verticesPath,
            indices: indicesPath,
            normals: normalsPath
        )
        meshes.append(meshEntry)
    }

    func writeManifest(to rootFolder: URL) throws {
        let manifest = HybridScanManifest(
            version: 1.0,
            device: device,
            frames: frames,
            meshAnchors: meshes
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(manifest)
        let url = rootFolder.appendingPathComponent("scan_manifest.json")
        try FileUtils.safeWrite(data, to: url)
    }
}


