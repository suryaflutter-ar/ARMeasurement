import Foundation
import ARKit
import CoreImage
import UIKit

/// Captures RGB frames from ARKit (no separate AVCaptureSession) and writes
/// full‑resolution photos + per‑frame JSON metadata.
final class PhotoFrameCaptureManager {
    private let photosFolder: URL
    private let manifest: ManifestBuilder
    private let ciContext = CIContext()

    private var lastCapturedPose: simd_float4x4?
    private var lastCapturedTime: TimeInterval = 0
    private(set) var capturedFrameCount: Int = 0

    init(photosFolder: URL, manifest: ManifestBuilder) {
        self.photosFolder = photosFolder
        self.manifest = manifest
    }

    struct CapturedPhotoInfo {
        let fileName: String
        let timestamp: Double
        let intrinsics: simd_float3x3
        let transform: simd_float4x4
        let width: Int
        let height: Int
    }

    /// Processes an ARFrame and, if it qualifies as a keyframe, saves a JPEG and
    /// returns the capture metadata. The caller supplies the logical frame index
    /// used for naming (frame_00001.*).
    @discardableResult
    func processFrame(_ frame: ARFrame, frameIndex: Int) -> CapturedPhotoInfo? {
        guard shouldCaptureKeyframe(frame) else { return nil }

        let pixelBuffer = frame.capturedImage
        let ciImage = CIImage(cvPixelBuffer: pixelBuffer)

        guard let cgImage = ciContext.createCGImage(ciImage, from: ciImage.extent) else {
            print("⚠️ PhotoFrameCaptureManager: failed to create CGImage")
            return nil
        }

        let uiImage = UIImage(cgImage: cgImage, scale: 1.0, orientation: .right)
        guard let data = uiImage.jpegData(compressionQuality: 0.92) else {
            print("⚠️ PhotoFrameCaptureManager: failed to encode JPEG")
            return nil
        }

        let fileName = String(format: "frame_%05d.jpg", frameIndex)
        let imgURL = photosFolder.appendingPathComponent(fileName)

        do {
            try FileUtils.safeWrite(data, to: imgURL)
        } catch {
            print("⚠️ PhotoFrameCaptureManager: failed to write image \(error)")
            return nil
        }

        // Write sidecar JSON metadata
        let intr = frame.camera.intrinsics
        let t = frame.camera.transform
        let width = Int(ciImage.extent.width)
        let height = Int(ciImage.extent.height)

        let intrArr: [Float] = [
            intr.columns.0.x, intr.columns.0.y, intr.columns.0.z,
            intr.columns.1.x, intr.columns.1.y, intr.columns.1.z,
            intr.columns.2.x, intr.columns.2.y, intr.columns.2.z
        ]

        let transformArr: [Float] = [
            t.columns.0.x, t.columns.0.y, t.columns.0.z, t.columns.0.w,
            t.columns.1.x, t.columns.1.y, t.columns.1.z, t.columns.1.w,
            t.columns.2.x, t.columns.2.y, t.columns.2.z, t.columns.2.w,
            t.columns.3.x, t.columns.3.y, t.columns.3.z, t.columns.3.w
        ]

        // ARCamera.exposureDuration is already a TimeInterval (seconds).
        let exposure = frame.camera.exposureDuration
        let json: [String: Any] = [
            "timestamp": frame.timestamp,
            "intrinsics": intrArr,
            "transform": transformArr,
            "width": width,
            "height": height,
            "exposure": exposure
        ]

        let metaURL = photosFolder.appendingPathComponent(fileName.replacingOccurrences(of: ".jpg", with: ".json"))
        do {
            let metaData = try JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted])
            try FileUtils.safeWrite(metaData, to: metaURL)
        } catch {
            print("⚠️ PhotoFrameCaptureManager: failed to write JSON \(error)")
        }

        capturedFrameCount += 1
        print("📸 PhotoFrameCaptureManager: captured keyframe \(fileName)")

        return CapturedPhotoInfo(
            fileName: fileName,
            timestamp: frame.timestamp,
            intrinsics: intr,
            transform: t,
            width: width,
            height: height
        )
    }

    private func shouldCaptureKeyframe(_ frame: ARFrame) -> Bool {
        let now = frame.timestamp
        let minInterval: TimeInterval = 0.25 // ~4 fps

        guard now - lastCapturedTime >= minInterval else {
            return false
        }

        guard let lastPose = lastCapturedPose else {
            lastCapturedTime = now
            lastCapturedPose = frame.camera.transform
            return true
        }

        let t0 = lastPose.columns.3
        let t1 = frame.camera.transform.columns.3
        let p0 = SIMD3<Float>(t0.x, t0.y, t0.z)
        let p1 = SIMD3<Float>(t1.x, t1.y, t1.z)
        let translation = simd_distance(p0, p1)

        let rotation = rotationDeltaDegrees(from: lastPose, to: frame.camera.transform)

        // Only capture if we moved enough or rotated enough
        if translation < 0.05 && rotation < 5.0 {
            return false
        }

        lastCapturedTime = now
        lastCapturedPose = frame.camera.transform
        return true
    }

    private func rotationDeltaDegrees(from oldTransform: simd_float4x4, to newTransform: simd_float4x4) -> Float {
        let fromQuat = simd_quatf(oldTransform)
        let toQuat = simd_quatf(newTransform)
        let delta = toQuat * simd_inverse(fromQuat)
        let angleRadians = abs(delta.angle)
        return angleRadians * 180.0 / .pi
    }
}


