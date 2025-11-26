import Foundation
import ZIPFoundation

/// Compresses a scan folder into `scan_<id>.zip` on a background thread.
enum ZipExporter {
    static func exportScan(at rootFolder: URL) async throws -> URL {
        let fm = FileManager.default
        let docs = try FileUtils.documentsDirectory()
        let zipURL = docs.appendingPathComponent("\(rootFolder.lastPathComponent).zip")

        return try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    print("📦 ZipExporter: starting ZIP export from \(rootFolder.path) to \(zipURL.path)")
                    if fm.fileExists(atPath: zipURL.path) {
                        try fm.removeItem(at: zipURL)
                    }
                    try fm.zipItem(at: rootFolder, to: zipURL, shouldKeepParent: true)
                    print("✅ ZipExporter: ZIP created at \(zipURL.path)")
                    continuation.resume(returning: zipURL)
                } catch {
                    print("⚠️ ZipExporter: failed to export ZIP \(error)")
                    continuation.resume(throwing: error)
                }
            }
        }
    }
}


