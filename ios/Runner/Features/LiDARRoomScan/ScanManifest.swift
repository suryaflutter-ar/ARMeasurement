import Foundation
import UIKit

/// Entry describing a single photo in the scan.
public struct PhotoEntry: Codable {
    public var file: String          // Relative path, e.g. "photos/photo_0001.jpg"
    public var timestamp: TimeInterval
    public var intrinsics: CameraIntrinsics
    public var transform: [Float]    // 16‑element column‑major matrix
}

/// Top‑level manifest describing the scan: mesh file, photos, and device info.
public struct ScanManifest: Codable {
    public var scanId: String
    public var mesh: String          // Relative path to mesh file, e.g. "mesh.obj"
    public var photos: [PhotoEntry]
    public var device: String
    public var iosVersion: String
    public var timestamp: TimeInterval

    public init(scanId: String,
                mesh: String,
                photos: [PhotoEntry],
                device: String,
                iosVersion: String,
                timestamp: TimeInterval = Date().timeIntervalSince1970) {
        self.scanId = scanId
        self.mesh = mesh
        self.photos = photos
        self.device = device
        self.iosVersion = iosVersion
        self.timestamp = timestamp
    }
}

/// Writes a scan_manifest.json file into the given folder.
public func writeManifest(to folder: URL,
                          meshFileName: String,
                          photoMetas: [PhotoMetadata]) throws {
    let scanId = folder.lastPathSegment
    var entries: [PhotoEntry] = []

    for meta in photoMetas {
        let t = meta.transform
        let arr: [Float] = [
            t.columns.0.x, t.columns.0.y, t.columns.0.z, t.columns.0.w,
            t.columns.1.x, t.columns.1.y, t.columns.1.z, t.columns.1.w,
            t.columns.2.x, t.columns.2.y, t.columns.2.z, t.columns.2.w,
            t.columns.3.x, t.columns.3.y, t.columns.3.z, t.columns.3.w
        ]
        let entry = PhotoEntry(
            file: "photos/\(meta.fileName)",
            timestamp: meta.timestamp,
            intrinsics: meta.intrinsics,
            transform: arr
        )
        entries.append(entry)
    }

    let manifest = ScanManifest(
        scanId: scanId,
        mesh: meshFileName,
        photos: entries,
        device: UIDevice.current.model,
        iosVersion: UIDevice.current.systemVersion
    )

    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    let data = try encoder.encode(manifest)
    let url = folder.appendingPathComponent("scan_manifest.json")
    try data.write(to: url, options: .atomic)
}

private extension URL {
    var lastPathSegment: String {
        return self.lastPathComponent
    }
}


