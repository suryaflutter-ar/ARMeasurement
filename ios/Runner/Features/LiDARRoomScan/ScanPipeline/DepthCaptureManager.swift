import Foundation
import ARKit
import CoreImage
import UIKit

/// Captures scene depth and confidence maps from ARKit frames and writes
/// 16‑bit depth PNG (millimetres), 8‑bit confidence PNG, and JSON metadata.
final class DepthCaptureManager {
    private let depthFolder: URL
    private let ciContext = CIContext()

    init(depthFolder: URL) {
        self.depthFolder = depthFolder
    }

    /// Writes depth/metadata using a provided frame index so that filenames
    /// match the associated RGB frame (frame_00001.*).
    func processFrame(_ frame: ARFrame, frameIndex: Int) {
        // Prefer smoothedSceneDepth when available, fall back to raw sceneDepth.
        // This method requires iOS 14.0+ and should only be called from iOS 14.0+ contexts
        if #available(iOS 14.0, *) {
            processFrameiOS14(frame: frame, frameIndex: frameIndex)
        }
    }
    
    @available(iOS 14.0, *)
    private func processFrameiOS14(frame: ARFrame, frameIndex: Int) {
        // Access scene depth APIs - these are only available in iOS 14.0+
        // The @available annotation on the function should be sufficient,
        // but we add an explicit check here to satisfy the compiler
        guard #available(iOS 14.0, *) else {
            return
        }
        
        let depthData = frame.smoothedSceneDepth ?? frame.sceneDepth
        guard let sceneDepth = depthData else {
            print("⚠️ DepthCaptureManager: sceneDepth (raw+smoothed) is nil for frameIndex \(frameIndex)")
            return
        }

        let depthMap = sceneDepth.depthMap
        guard let confidenceMap = sceneDepth.confidenceMap else {
            print("⚠️ DepthCaptureManager: confidenceMap is nil for frameIndex \(frameIndex)")
            return
        }
        
        let depthName = String(format: "frame_%05d.png", frameIndex)
        let confName = String(format: "frame_%05d_conf.png", frameIndex)
        let jsonName = String(format: "frame_%05d.json", frameIndex)

        let depthURL = depthFolder.appendingPathComponent(depthName)
        let confURL = depthFolder.appendingPathComponent(confName)
        let jsonURL = depthFolder.appendingPathComponent(jsonName)

        do {
            try writeDepthPNG(depthMap, to: depthURL)
            try writeConfidencePNG(confidenceMap, to: confURL)
            try writeMetadata(for: frame,
                              depthMap: depthMap,
                              depthURL: depthURL,
                              confidenceURL: confURL,
                              to: jsonURL)
            print("💾 DepthCaptureManager: wrote depth frame \(frameIndex) to \(depthURL.lastPathComponent)")
        } catch {
            print("⚠️ DepthCaptureManager: failed to save depth frame \(error)")
        }
    }

    /// Writes depth as a 16‑bit grayscale PNG where each pixel encodes
    /// depth in millimetres (UInt16). On macOS, divide by 1000 to recover metres.
    private func writeDepthPNG(_ depthMap: CVPixelBuffer, to url: URL) throws {
        CVPixelBufferLockBaseAddress(depthMap, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(depthMap, .readOnly) }

        let width = CVPixelBufferGetWidth(depthMap)
        let height = CVPixelBufferGetHeight(depthMap)
        let srcBase = CVPixelBufferGetBaseAddress(depthMap)!.assumingMemoryBound(to: Float32.self)
        let count = width * height
        
        let bytesPerPixel = 2
        let bytesPerRow = width * bytesPerPixel
        let totalBytes = bytesPerRow * height
        let destData = UnsafeMutablePointer<UInt8>.allocate(capacity: totalBytes)
        defer { destData.deallocate() }
        
        for i in 0..<count {
            let dMetres = srcBase[i]
            let clamped = dMetres.isFinite && dMetres > 0 ? dMetres : 0.0
            let millimetres = UInt16(max(0.0, min(Double(clamped) * 1000.0, Double(UInt16.max))))
            let offset = i * 2
            destData[offset + 0] = UInt8(truncatingIfNeeded: millimetres & 0xFF)
            destData[offset + 1] = UInt8(truncatingIfNeeded: (millimetres >> 8) & 0xFF)
        }
        
        let colorSpace = CGColorSpaceCreateDeviceGray()
        guard let dataProvider = CGDataProvider(dataInfo: nil,
                                                data: destData,
                                                size: totalBytes,
                                                releaseData: { _, _, _ in }) else {
            throw NSError(domain: "ScanPipeline", code: 20, userInfo: [
                NSLocalizedDescriptionKey: "Failed to create CGDataProvider for depth"
            ])
        }
        
        guard let cgImage = CGImage(
            width: width,
            height: height,
            bitsPerComponent: 16,
            bitsPerPixel: 16,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
            provider: dataProvider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
        ) else {
            throw NSError(domain: "ScanPipeline", code: 21, userInfo: [
                NSLocalizedDescriptionKey: "Failed to create CGImage for depth"
            ])
        }
        
        let uiImage = UIImage(cgImage: cgImage)
        guard let pngData = uiImage.pngData() else {
            throw NSError(domain: "ScanPipeline", code: 22, userInfo: [
                NSLocalizedDescriptionKey: "Failed to encode depth PNG"
            ])
        }
        try FileUtils.safeWrite(pngData, to: url)
    }

    private func writeConfidencePNG(_ confidenceMap: CVPixelBuffer, to url: URL) throws {
        let ciImage = CIImage(cvPixelBuffer: confidenceMap)
        guard let cgImage = ciContext.createCGImage(ciImage, from: ciImage.extent) else {
            throw NSError(domain: "ScanPipeline", code: 23, userInfo: [
                NSLocalizedDescriptionKey: "Failed to create CGImage for confidence map"
            ])
        }
        let uiImage = UIImage(cgImage: cgImage)
        guard let pngData = uiImage.pngData() else {
            throw NSError(domain: "ScanPipeline", code: 24, userInfo: [
                NSLocalizedDescriptionKey: "Failed to encode confidence PNG"
            ])
        }
        try FileUtils.safeWrite(pngData, to: url)
    }

    private func writeMetadata(for frame: ARFrame,
                               depthMap: CVPixelBuffer,
                               depthURL: URL,
                               confidenceURL: URL,
                               to url: URL) throws {
        let intr = frame.camera.intrinsics
        let t = frame.camera.transform
        let width = CVPixelBufferGetWidth(depthMap)
        let height = CVPixelBufferGetHeight(depthMap)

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

        let json: [String: Any] = [
            "timestamp": frame.timestamp,
            "intrinsics": intrArr,
            "transform": transformArr,
            "width": width,
            "height": height,
            "depthPath": depthURL.lastPathComponent,
            "confidencePath": confidenceURL.lastPathComponent
        ]

        let data = try JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted])
        try FileUtils.safeWrite(data, to: url)
    }
}


