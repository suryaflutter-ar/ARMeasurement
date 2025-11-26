import Foundation

/// Utility helpers for working with the app's Documents directory and scan folders.
enum FileUtils {
    struct ScanPaths {
        let root: URL
        let meshFolder: URL
        let depthFolder: URL
        let photosFolder: URL
    }

    /// Returns the app's Documents directory URL.
    static func documentsDirectory() throws -> URL {
        let fm = FileManager.default
        guard let url = fm.urls(for: .documentDirectory, in: .userDomainMask).first else {
            throw NSError(domain: "ScanPipeline", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "Documents directory not available"
            ])
        }
        return url
    }

    /// Creates a new scan folder with sub‑directories for mesh, depth and photos.
    /// The folder is named `scan_<timestamp>`.
    static func createScanFolder() throws -> ScanPaths {
        let fm = FileManager.default
        let docs = try documentsDirectory()
        let timestamp = Int(Date().timeIntervalSince1970)
        let root = docs.appendingPathComponent("scan_\(timestamp)", isDirectory: true)
        let mesh = root.appendingPathComponent("mesh", isDirectory: true)
        let depth = root.appendingPathComponent("depth", isDirectory: true)
        let photos = root.appendingPathComponent("photos", isDirectory: true)

        try fm.createDirectory(at: mesh, withIntermediateDirectories: true)
        try fm.createDirectory(at: depth, withIntermediateDirectories: true)
        try fm.createDirectory(at: photos, withIntermediateDirectories: true)

        return ScanPaths(root: root, meshFolder: mesh, depthFolder: depth, photosFolder: photos)
    }

    /// Safely writes data to disk using atomic write semantics.
    static func safeWrite(_ data: Data, to url: URL) throws {
        try data.write(to: url, options: .atomic)
    }
}


