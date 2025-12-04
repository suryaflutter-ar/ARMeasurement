import Foundation
import ARKit
import CoreImage
import UIKit

/// Captures RGB frames from ARKit (no separate AVCaptureSession) and writes
/// full‑resolution photos + per‑frame JSON metadata.
/// 
/// POLYCAM-LIKE QUALITY: Uses strict blur detection, motion blur rejection,
/// and smart keyframe selection to capture fewer but higher quality images.
final class PhotoFrameCaptureManager {
    private let photosFolder: URL
    private let manifest: ManifestBuilder
    private let ciContext = CIContext()

    // ═══════════════════════════════════════════════════════════════════════
    // MARK: - Smart Capture Parameters (Polycam-like: Fewer images, better output)
    // ═══════════════════════════════════════════════════════════════════════
    
    // GOAL: Capture 50-150 high-quality, well-distributed images for optimal
    // photogrammetry. More images ≠ better results. Smart selection matters!
    //
    // Polycam approach: Wide spacing + strict quality = fewer, better images
    
    private let minCaptureInterval: TimeInterval = 1.0    // 1 fps max (quality over quantity)
    private let minCaptureTranslation: Float = 0.20       // 20 cm spacing (wider = fewer images)
    private let minCaptureRotationDegrees: Float = 20.0   // 20° rotation (significant change needed)
    private let duplicateTranslationMultiplier: Float = 2.0
    private let duplicateRotationMultiplier: Float = 2.0

    // Intrinsics sanity check – skip frames captured with a different zoom /
    // camera configuration than the first accepted keyframe.
    private let intrinsicsToleranceRatio: Float = 0.1     // 10% variance allowed

    // Pose-based coverage map (coarser grid = avoid similar viewpoints)
    private let positionQuantization: Float = 0.30        // 30 cm grid (larger = fewer duplicates)
    private let angleQuantizationDegrees: Float = 25.0    // 25° angle bins (larger = fewer duplicates)
    private var coverageKeys: Set<String> = []
    private var coverageHitCounts: [String: Int] = [:]

    // SAFETY LIMIT ONLY: 2000 max, but algorithm aims for ~100-200 images
    private let maxFrameCount: Int = 2000                 // Safety cap (won't normally reach this)
    private let targetFrameCount: Int = 150               // After 150, be more selective

    // STRICT MOTION BLUR DETECTION: Reject fast camera movements
    // Lower thresholds = more rejections = sharper images only
    private let maxCameraVelocity: Float = 0.3            // m/s - slower movement required
    private let maxAngularVelocity: Float = 35.0          // °/s - slower rotation required
    
    // STRICT SHARPNESS: Only capture truly sharp images (Polycam-like)
    // Higher thresholds = reject more blurry images = fewer but sharper captures
    private let gradientThreshold: Double = 15.0          // High gradient required
    private let laplacianVarianceThreshold: Double = 120.0 // High variance = sharp focus
    
    private var lastCapturedPose: simd_float4x4?
    private var lastCapturedTime: TimeInterval = 0
    private var lastFramePose: simd_float4x4?
    private var lastFrameTime: TimeInterval = 0
    private var referenceIntrinsics: simd_float3x3?
    private(set) var capturedFrameCount: Int = 0
    private(set) var discardedBlurryCount: Int = 0
    private(set) var discardedMotionBlurCount: Int = 0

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
        // Update frame tracking for motion blur detection
        defer {
            lastFramePose = frame.camera.transform
            lastFrameTime = frame.timestamp
        }
        
        guard shouldCaptureKeyframe(frame) else { return nil }

        let pixelBuffer = frame.capturedImage
        let ciImage = CIImage(cvPixelBuffer: pixelBuffer)

        // Enhanced blur / sharpness check using Laplacian variance (Polycam-like).
        // Only run this after we already know the pose is interesting.
        let sharpnessResult = checkImageSharpness(ciImage)
        if !sharpnessResult.isSharp {
            discardedBlurryCount += 1
            print("⚠️ PhotoFrameCaptureManager: skipped blurry frame #\(discardedBlurryCount) " +
                  "(gradient=\(String(format: "%.1f", sharpnessResult.gradient)), " +
                  "variance=\(String(format: "%.1f", sharpnessResult.laplacianVariance)))")
            return nil
        }

        guard let cgImage = ciContext.createCGImage(ciImage, from: ciImage.extent) else {
            print("⚠️ PhotoFrameCaptureManager: failed to create CGImage")
            return nil
        }

        let uiImage = UIImage(cgImage: cgImage, scale: 1.0, orientation: .right)
        // SERVER-OPTIMIZED JPEG - Balance quality vs file size for faster upload/processing
        // 0.88 provides excellent quality while being ~40% smaller than 0.95
        guard let data = uiImage.jpegData(compressionQuality: 0.88) else {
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
            "exposure": exposure,
            "sharpness": [
                "gradient": sharpnessResult.gradient,
                "laplacianVariance": sharpnessResult.laplacianVariance
            ]
        ]

        let metaURL = photosFolder.appendingPathComponent(fileName.replacingOccurrences(of: ".jpg", with: ".json"))
        do {
            let metaData = try JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted])
            try FileUtils.safeWrite(metaData, to: metaURL)
        } catch {
            print("⚠️ PhotoFrameCaptureManager: failed to write JSON \(error)")
        }

        capturedFrameCount += 1
        print("📸 PhotoFrameCaptureManager: captured keyframe \(fileName) " +
              "(sharpness: gradient=\(String(format: "%.1f", sharpnessResult.gradient)), " +
              "variance=\(String(format: "%.1f", sharpnessResult.laplacianVariance)))")

        return CapturedPhotoInfo(
            fileName: fileName,
            timestamp: frame.timestamp,
            intrinsics: intr,
            transform: t,
            width: width,
            height: height
        )
    }

    // ═══════════════════════════════════════════════════════════════════════
    // MARK: - Keyframe Selection (Polycam-like)
    // ═══════════════════════════════════════════════════════════════════════

    private func shouldCaptureKeyframe(_ frame: ARFrame) -> Bool {
        // SERVER OPTIMIZATION: Hard limit on total frames
        if capturedFrameCount >= maxFrameCount {
            return false
        }
        
        // Only capture when tracking quality is good; skip frames taken while
        // ARKit is relocalizing or has limited tracking.
        switch frame.camera.trackingState {
        case .normal:
            break
        case .limited, .notAvailable:
            return false
        @unknown default:
            return false
        }

        // Check for motion blur risk (camera moving too fast)
        if isMotionBlurRisk(frame) {
            return false
        }

        // Ensure intrinsics are consistent with the first accepted keyframe so
        // we don't accidentally mix in frames from a different zoom/camera.
        let currentIntrinsics = frame.camera.intrinsics
        if let reference = referenceIntrinsics {
            guard intrinsicsAreCompatible(reference, currentIntrinsics) else {
                return false
            }
        } else {
            referenceIntrinsics = currentIntrinsics
        }

        let now = frame.timestamp
        // Time-based throttle
        guard now - lastCapturedTime >= minCaptureInterval else {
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

        // Compute coverage key for this viewpoint (quantized position + orientation).
        let coverageKey = makeCoverageKey(for: frame.camera.transform)

        // Adapt the translation threshold slightly based on how far the camera
        // is from the scene. Closer scenes need smaller physical steps to
        // achieve similar parallax; farther scenes can tolerate larger steps.
        var baseTranslationThreshold = adaptiveTranslationThreshold(for: frame)
        var baseRotationThreshold = minCaptureRotationDegrees
        
        // SMART SELECTIVITY: After target, only capture truly NEW viewpoints
        // This ensures we don't waste frames on redundant views
        if capturedFrameCount >= targetFrameCount {
            // Progressively increase thresholds to only accept very different viewpoints
            let overTarget = Float(capturedFrameCount - targetFrameCount)
            let scaleFactor = min(overTarget / 100.0, 2.0)  // Cap at 3x baseline
            let selectivityMultiplier = 1.0 + scaleFactor
            baseTranslationThreshold *= selectivityMultiplier
            baseRotationThreshold *= selectivityMultiplier
            
            if capturedFrameCount == targetFrameCount {
                print("📊 PhotoFrameCaptureManager: reached \(targetFrameCount) frames - now only capturing unique viewpoints")
            }
        }

        // Only capture if we moved enough or rotated enough.
        if translation < baseTranslationThreshold && rotation < baseRotationThreshold {
            return false
        }

        // STRICT DUPLICATE REJECTION: Avoid similar viewpoints entirely
        // This is key to getting fewer, better-distributed images
        if coverageKeys.contains(coverageKey) {
            let hitCount = coverageHitCounts[coverageKey] ?? 1
            
            // After first visit: require 2.5x movement
            // After second visit: require 3.5x movement (very strict)
            // After third+ visit: reject entirely (we have enough from this angle)
            if hitCount >= 3 {
                return false  // Already captured enough from this viewpoint
            }
            
            let multiplier: Float = hitCount >= 2 ? 3.5 : 2.5
            let translationThreshold = baseTranslationThreshold * multiplier
            let rotationThreshold = baseRotationThreshold * multiplier
            
            if translation < translationThreshold && rotation < rotationThreshold {
                return false
            }
        }

        // Accept this frame as a new keyframe and record its pose / coverage key.
        lastCapturedTime = now
        lastCapturedPose = frame.camera.transform
        coverageKeys.insert(coverageKey)
        coverageHitCounts[coverageKey] = (coverageHitCounts[coverageKey] ?? 0) + 1
        return true
    }

    // ═══════════════════════════════════════════════════════════════════════
    // MARK: - Motion Blur Detection (NEW - Polycam-like)
    // ═══════════════════════════════════════════════════════════════════════
    
    /// Detects if the camera is moving too fast, which would cause motion blur.
    /// Polycam rejects frames captured during rapid movement.
    private func isMotionBlurRisk(_ frame: ARFrame) -> Bool {
        guard let lastPose = lastFramePose else { return false }
        
        let timeDelta = frame.timestamp - lastFrameTime
        guard timeDelta > 0.001 else { return false }  // Avoid division by zero
        
        // Calculate linear velocity
        let t0 = lastPose.columns.3
        let t1 = frame.camera.transform.columns.3
        let translation = simd_distance(
            SIMD3<Float>(t0.x, t0.y, t0.z),
            SIMD3<Float>(t1.x, t1.y, t1.z)
        )
        let linearVelocity = translation / Float(timeDelta)
        
        // Calculate angular velocity
        let rotationDelta = rotationDeltaDegrees(from: lastPose, to: frame.camera.transform)
        let angularVelocity = rotationDelta / Float(timeDelta)
        
        // Reject if moving too fast (motion blur risk)
        if linearVelocity > maxCameraVelocity {
            discardedMotionBlurCount += 1
            print("⚠️ Motion blur risk: velocity=\(String(format: "%.2f", linearVelocity)) m/s " +
                  "(max: \(maxCameraVelocity) m/s) - frame skipped")
            return true
        }
        
        if angularVelocity > maxAngularVelocity {
            discardedMotionBlurCount += 1
            print("⚠️ Motion blur risk: angular velocity=\(String(format: "%.1f", angularVelocity))°/s " +
                  "(max: \(maxAngularVelocity)°/s) - frame skipped")
            return true
        }
        
        return false
    }

    // ═══════════════════════════════════════════════════════════════════════
    // MARK: - Coverage Key Generation
    // ═══════════════════════════════════════════════════════════════════════

    /// Builds a coarse coverage key from camera position + forward direction.
    /// This helps avoid saving many photos from effectively the same viewpoint.
    private func makeCoverageKey(for transform: simd_float4x4) -> String {
        let position = SIMD3<Float>(
            transform.columns.3.x,
            transform.columns.3.y,
            transform.columns.3.z
        )

        let positionStep = max(positionQuantization, 0.01)
        let px = Int(round(position.x / positionStep))
        let py = Int(round(position.y / positionStep))
        let pz = Int(round(position.z / positionStep))

        // Camera looks down -Z in ARKit.
        let forward = -SIMD3<Float>(transform.columns.2.x,
                                    transform.columns.2.y,
                                    transform.columns.2.z)
        let normalizedForward = simd_normalize(forward)
        let yaw = atan2(normalizedForward.x, normalizedForward.z)
        let clampedY = max(-1.0, min(1.0, normalizedForward.y))
        let pitch = asin(clampedY)

        let angleStep = max(angleQuantizationDegrees, 1.0) * .pi / 180.0
        let yawIndex = Int(round(yaw / angleStep))
        let pitchIndex = Int(round(pitch / angleStep))

        return "\(px)_\(py)_\(pz)|\(yawIndex)_\(pitchIndex)"
    }

    /// Computes a modestly adaptive translation threshold based on estimated
    /// camera distance to the scene. This keeps the effective parallax roughly
    /// similar across close and far scenes.
    private func adaptiveTranslationThreshold(for frame: ARFrame) -> Float {
        let base = minCaptureTranslation
        let t = frame.camera.transform.columns.3
        let cameraPos = SIMD3<Float>(t.x, t.y, t.z)
        let distance = max(0.2, simd_length(cameraPos)) // avoid divide-by-zero
        // Normalise around ~0.6 m working distance.
        let distanceScale = max(0.5, min(2.0, distance / 0.6))
        return base * distanceScale
    }

    /// Checks whether the current intrinsics are compatible with the reference
    /// intrinsics captured for this scan. Large deviations typically mean a
    /// different zoom level or camera configuration.
    private func intrinsicsAreCompatible(
        _ reference: simd_float3x3,
        _ current: simd_float3x3
    ) -> Bool {
        // Extract fx, fy, cx, cy
        let refFx = reference.columns.0.x
        let refFy = reference.columns.1.y
        let refCx = reference.columns.2.x
        let refCy = reference.columns.2.y

        let curFx = current.columns.0.x
        let curFy = current.columns.1.y
        let curCx = current.columns.2.x
        let curCy = current.columns.2.y

        func withinTolerance(_ ref: Float, _ cur: Float) -> Bool {
            guard ref != 0 else { return true }
            let ratio = abs((cur - ref) / ref)
            return ratio <= intrinsicsToleranceRatio
        }

        return withinTolerance(refFx, curFx)
            && withinTolerance(refFy, curFy)
            && withinTolerance(refCx, curCx)
            && withinTolerance(refCy, curCy)
    }

    // ═══════════════════════════════════════════════════════════════════════
    // MARK: - Enhanced Sharpness Detection (Polycam-like)
    // ═══════════════════════════════════════════════════════════════════════
    
    struct SharpnessResult {
        let isSharp: Bool
        let gradient: Double
        let laplacianVariance: Double
    }

    /// Enhanced sharpness detection using both Sobel gradient AND Laplacian variance.
    /// This is the industry-standard approach used by Polycam and other photogrammetry apps.
    /// 
    /// - Sobel gradient: Measures edge strength (low = soft/blurry)
    /// - Laplacian variance: Measures focus quality (low = out of focus)
    private func checkImageSharpness(_ ciImage: CIImage) -> SharpnessResult {
        // Use higher resolution for more accurate sharpness detection
        let targetWidth: CGFloat = 128.0  // Increased from 80 for better accuracy
        let scale = targetWidth / ciImage.extent.width
        let scaledImage = ciImage.transformed(by: CGAffineTransform(scaleX: scale, y: scale))

        guard let cgImage = ciContext.createCGImage(scaledImage, from: scaledImage.extent),
              let data = cgImage.dataProvider?.data,
              let ptr = CFDataGetBytePtr(data) else {
            // If we can't compute sharpness, assume sharp to avoid blocking capture
            return SharpnessResult(isSharp: true, gradient: 999, laplacianVariance: 999)
        }

        let bytesPerPixel = cgImage.bitsPerPixel / 8
        if bytesPerPixel == 0 {
            return SharpnessResult(isSharp: true, gradient: 999, laplacianVariance: 999)
        }

        let width = cgImage.width
        let height = cgImage.height
        if width < 5 || height < 5 {
            return SharpnessResult(isSharp: true, gradient: 999, laplacianVariance: 999)
        }

        var sumGradient: Double = 0
        var gradientCount: Int = 0
        var laplacianValues: [Double] = []
        laplacianValues.reserveCapacity((width - 4) * (height - 4))

        // Process pixels with 2-pixel border for Laplacian
        for y in 2..<(height - 2) {
            for x in 2..<(width - 2) {
                let centerIndex = (y * width + x) * bytesPerPixel
                
                // Get neighboring pixel values (using first channel - typically luminance)
                let center = Double(ptr[centerIndex])
                let left = Double(ptr[centerIndex - bytesPerPixel])
                let right = Double(ptr[centerIndex + bytesPerPixel])
                let up = Double(ptr[centerIndex - width * bytesPerPixel])
                let down = Double(ptr[centerIndex + width * bytesPerPixel])
                
                // 1. Sobel gradient magnitude (edge detection)
                let gx = right - left
                let gy = down - up
                let gradientMagnitude = sqrt(gx * gx + gy * gy)
                sumGradient += gradientMagnitude
                gradientCount += 1
                
                // 2. Laplacian (second derivative - focus detection)
                // Using 4-connected Laplacian kernel: [0,1,0; 1,-4,1; 0,1,0]
                let laplacian = -4.0 * center + left + right + up + down
                laplacianValues.append(laplacian)
            }
        }

        guard gradientCount > 0, !laplacianValues.isEmpty else {
            return SharpnessResult(isSharp: true, gradient: 999, laplacianVariance: 999)
        }

        // Calculate mean gradient
        let meanGradient = sumGradient / Double(gradientCount)
        
        // Calculate Laplacian variance (key metric for blur detection)
        // High variance = sharp edges = in focus
        // Low variance = smooth/blurry = out of focus
        let laplacianMean = laplacianValues.reduce(0, +) / Double(laplacianValues.count)
        let laplacianVariance = laplacianValues.reduce(0) { accumulator, value in
            let diff = value - laplacianMean
            return accumulator + (diff * diff)
        } / Double(laplacianValues.count)
        
        // Determine if image is sharp based on BOTH metrics
        // Both must pass their respective thresholds
        let gradientPass = meanGradient >= gradientThreshold
        let variancePass = laplacianVariance >= laplacianVarianceThreshold
        let isSharp = gradientPass && variancePass
        
        return SharpnessResult(
            isSharp: isSharp,
            gradient: meanGradient,
            laplacianVariance: laplacianVariance
        )
    }
    
    /// Legacy simple sharpness check (kept for compatibility)
    private func isImageSharp(_ ciImage: CIImage) -> Bool {
        return checkImageSharpness(ciImage).isSharp
    }

    private func rotationDeltaDegrees(from oldTransform: simd_float4x4, to newTransform: simd_float4x4) -> Float {
        let fromQuat = simd_quatf(oldTransform)
        let toQuat = simd_quatf(newTransform)
        let delta = toQuat * simd_inverse(fromQuat)
        let angleRadians = abs(delta.angle)
        return angleRadians * 180.0 / .pi
    }
    
    // ═══════════════════════════════════════════════════════════════════════
    // MARK: - Statistics
    // ═══════════════════════════════════════════════════════════════════════
    
    /// Returns capture statistics for debugging
    func getStatistics() -> [String: Any] {
        return [
            "capturedFrames": capturedFrameCount,
            "discardedBlurry": discardedBlurryCount,
            "discardedMotionBlur": discardedMotionBlurCount,
            "coverageKeys": coverageKeys.count,
            "parameters": [
                "minCaptureInterval": minCaptureInterval,
                "minCaptureTranslation": minCaptureTranslation,
                "minCaptureRotationDegrees": minCaptureRotationDegrees,
                "gradientThreshold": gradientThreshold,
                "laplacianVarianceThreshold": laplacianVarianceThreshold,
                "maxCameraVelocity": maxCameraVelocity,
                "maxAngularVelocity": maxAngularVelocity
            ]
        ]
    }
}
