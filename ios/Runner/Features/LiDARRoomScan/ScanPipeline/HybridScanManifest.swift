import Foundation

/// Per‑frame entry for the hybrid scan manifest (Pipeline C).
///
/// Matches the spec:
/// {
///   "timestamp": Double,
///   "photo": "frame_00001.jpg",
///   "depth": "frame_00001.png",
///   "pose": [16 floats row‑major],
///   "intrinsics": [fx, fy, cx, cy],
///   "resolution": [w, h]
/// }
struct HybridFrameEntry: Codable {
    let timestamp: Double
    let photo: String
    let depth: String?
    let pose: [Float]        // 16 floats, row‑major 4x4
    let intrinsics: [Float]  // [fx, fy, cx, cy]
    let resolution: [Int]    // [w, h]
}

/// Per‑mesh entry for the hybrid scan manifest.
///
/// {
///   "anchorId": "uuid",
///   "transform": [16 floats row‑major],
///   "vertices": "mesh_x_vertices.bin",
///   "indices": "mesh_x_indices.bin",
///   "normals": "mesh_x_normals.bin"
/// }
struct HybridMeshAnchorEntry: Codable {
    let anchorId: String
    let transform: [Float]   // 16 floats, row‑major 4x4
    let vertices: String
    let indices: String
    let normals: String
}

/// Top‑level manifest for Pipeline C (Hybrid Photogrammetry + TSDF).
///
/// {
///   "version": 1.0,
///   "device": "iPad Pro 2021",
///   "frames": [...],
///   "meshAnchors": [...]
/// }
struct HybridScanManifest: Codable {
    let version: Double
    let device: String
    let frames: [HybridFrameEntry]
    let meshAnchors: [HybridMeshAnchorEntry]
}

