// MeshTextureBaker.swift v2.1 - FIXED COLOR CORRECTION
// PHOTOREALISTIC TEXTURE MAPPING FOR LIDAR SCANS
// ✅ INTEGRATED COLOR CORRECTION TO FIX GRAY TEXTURE ISSUE

import Foundation
import ARKit
import SceneKit
import CoreGraphics
import UIKit
import Accelerate
import ModelIO
#if canImport(USDKit)
import USDKit
#else
import Darwin
#endif
import MetalKit
import CoreVideo
import CoreImage

public enum MeshBakerError: Error {
    case noAnchors
    case noFrames
    case exportFailed
    case invalidGeometry
    case colorCorrectionFailed
}

public struct CapturedFrameSample {
    public let transform: simd_float4x4
    public let intrinsics: simd_float3x3
    public let capturedImage: CVPixelBuffer  // ✅ NOW WITH COLOR CORRECTION APPLIED
    public let sceneDepthMap: CVPixelBuffer?
    public let timestamp: TimeInterval
    
    public init(
        transform: simd_float4x4,
        intrinsics: simd_float3x3,
        capturedImage: CVPixelBuffer,
        sceneDepthMap: CVPixelBuffer?,
        timestamp: TimeInterval
    ) {
        self.transform = transform
        self.intrinsics = intrinsics
        self.capturedImage = capturedImage
        self.sceneDepthMap = sceneDepthMap
        self.timestamp = timestamp
    }
    
    public var imageSize: CGSize {
        CGSize(width: CVPixelBufferGetWidth(capturedImage), height: CVPixelBufferGetHeight(capturedImage))
    }
}

// MARK: - ✅ NEW: Color Correction Helper
public class ColorCorrectionHelper {
    private static let ciContext = CIContext(options: [.useSoftwareRenderer: false])
    
    /// Apply comprehensive color correction to fix gray texture issue
    public static func applyColorCorrection(to pixelBuffer: CVPixelBuffer) -> CVPixelBuffer? {
        let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
        
        guard let correctedImage = applyCorrectionFilters(to: ciImage) else {
            print("⚠️ Color correction failed, using original buffer")
            return pixelBuffer
        }
        
        // Convert back to CVPixelBuffer
        return createCorrectedPixelBuffer(from: correctedImage, template: pixelBuffer)
    }
    
    private static func applyCorrectionFilters(to image: CIImage) -> CIImage? {
        var corrected = image
        
        // 1. ✅ FIX: Adjust exposure (+0.7 EV to compensate for LiDAR low-light capture)
        if let exposureFilter = CIFilter(name: "CIExposureAdjust") {
            exposureFilter.setValue(corrected, forKey: kCIInputImageKey)
            exposureFilter.setValue(0.7, forKey: kCIInputEVKey)  // Increase brightness
            corrected = exposureFilter.outputImage ?? corrected
        }
        
        // 2. ✅ FIX: Enhance color vibrance (0.6 boost to restore natural colors)
        if let vibranceFilter = CIFilter(name: "CIVibrance") {
            vibranceFilter.setValue(corrected, forKey: kCIInputImageKey)
            vibranceFilter.setValue(0.6, forKey: "inputAmount")
            corrected = vibranceFilter.outputImage ?? corrected
        }
        
        // 3. ✅ FIX: Increase saturation (1.3x to restore color depth)
        if let saturationFilter = CIFilter(name: "CIColorControls") {
            saturationFilter.setValue(corrected, forKey: kCIInputImageKey)
            saturationFilter.setValue(1.3, forKey: kCIInputSaturationKey)
            saturationFilter.setValue(1.0, forKey: kCIInputBrightnessKey)
            saturationFilter.setValue(1.05, forKey: kCIInputContrastKey)
            corrected = saturationFilter.outputImage ?? corrected
        }
        
        // 4. ✅ FIX: Convert to sRGB color space for proper rendering
        if let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) {
            corrected = corrected.matchedToWorkingSpace(from: colorSpace) ?? corrected
        }
        
        // 5. ✅ FIX: Slight sharpening for clarity
        if let sharpenFilter = CIFilter(name: "CISharpenLuminance") {
            sharpenFilter.setValue(corrected, forKey: kCIInputImageKey)
            sharpenFilter.setValue(0.5, forKey: kCIInputSharpnessKey)
            corrected = sharpenFilter.outputImage ?? corrected
        }
        
        return corrected
    }
    
    private static func createCorrectedPixelBuffer(
        from ciImage: CIImage,
        template: CVPixelBuffer
    ) -> CVPixelBuffer? {
        let width = CVPixelBufferGetWidth(template)
        let height = CVPixelBufferGetHeight(template)
        let format = CVPixelBufferGetPixelFormatType(template)
        
        var pixelBuffer: CVPixelBuffer?
        let status = CVPixelBufferCreate(
            kCFAllocatorDefault,
            width,
            height,
            format,
            nil,
            &pixelBuffer
        )
        
        guard status == kCVReturnSuccess, let buffer = pixelBuffer else {
            return nil
        }
        
        ciContext.render(ciImage, to: buffer)
        return buffer
    }
}

// MARK: - ✅ NEW: Frame Capture with Auto Color Correction
public class FrameCaptureManager {
    private var capturedFrames: [CapturedFrameSample] = []
    private let maxFrames: Int
    private let captureInterval: Int
    private var frameCount: Int = 0
    
    public init(maxFrames: Int = 50, captureInterval: Int = 5) {
        self.maxFrames = maxFrames
        self.captureInterval = captureInterval
    }
    
    /// ✅ FIXED: Capture frame WITH automatic color correction
    public func captureFrame(from arFrame: ARFrame) -> Bool {
        frameCount += 1
        
        // Capture every Nth frame
        guard frameCount % captureInterval == 0 else { return false }
        guard capturedFrames.count < maxFrames else { return false }

        // ✅ Skip frames when tracking is not stable
        switch arFrame.camera.trackingState {
        case .normal:
            // OK to capture
            break
        case .notAvailable:
            print("⚠️ Skipping frame — AR tracking not available")
            return false
        case .limited(let reason):
            // You can inspect 'reason' if you want to allow some limited cases
            print("⚠️ Skipping frame — AR tracking limited (\(reason))")
            return false
        @unknown default:
            print("⚠️ Skipping frame — AR tracking unknown state")
            return false
        }


        let originalBuffer = arFrame.capturedImage

        // ✅ Depth handling for iOS 14+ / iOS 15+
        let sceneDepth: CVPixelBuffer?
        if #available(iOS 15.0, *) {
            sceneDepth = arFrame.smoothedSceneDepth?.depthMap ?? arFrame.sceneDepth?.depthMap
        } else if #available(iOS 14.0, *) {
            sceneDepth = arFrame.sceneDepth?.depthMap
        } else {
            sceneDepth = nil
        }

        // ✅ Apply color correction
        guard let correctedBuffer = ColorCorrectionHelper.applyColorCorrection(to: originalBuffer) else {
            print("⚠️ Color correction failed — using original frame")
            let sample = CapturedFrameSample(
                transform: arFrame.camera.transform,
                intrinsics: arFrame.camera.intrinsics,
                capturedImage: originalBuffer,
                sceneDepthMap: sceneDepth,
                timestamp: arFrame.timestamp
            )
            capturedFrames.append(sample)
            return true
        }

        // ✅ Save corrected sample with depth
        let sample = CapturedFrameSample(
            transform: arFrame.camera.transform,
            intrinsics: arFrame.camera.intrinsics,
            capturedImage: correctedBuffer,
            sceneDepthMap: sceneDepth,
            timestamp: arFrame.timestamp
        )

        capturedFrames.append(sample)
        print("📸 Captured frame \(capturedFrames.count)/\(maxFrames) (color-corrected, depth available: \(sceneDepth != nil))")
        return true
    }

    
    public func getCapturedFrames() -> [CapturedFrameSample] {
        return capturedFrames
    }
    
    public func reset() {
        capturedFrames.removeAll()
        frameCount = 0
    }
}

// MARK: - USDZ Support Loader
private enum USDZSupport {
    private static var didAttemptLoad = false

    static func ensureUSDKitLoaded() {
        guard !didAttemptLoad else { return }
        didAttemptLoad = true

        #if canImport(USDKit)
        print("ℹ️ USDKit framework available via Swift import")
        #else
        let candidatePaths = [
            "/System/Library/PrivateFrameworks/USDKit.framework",
            "/System/Library/SystemPrivateFrameworks/USDKit.framework",
            "/System/Library/CoreServices/USDKit.framework"
        ]

        let fileManager = FileManager.default
        for frameworkPath in candidatePaths {
            let exists = fileManager.fileExists(atPath: frameworkPath)
            guard exists else { continue }

            if let bundle = Bundle(path: frameworkPath) {
                if bundle.isLoaded {
                    print("ℹ️ USDKit.framework already loaded from \(frameworkPath)")
                    return
                }

                if bundle.load() {
                    print("✅ USDKit.framework loaded from \(frameworkPath)")
                    return
                }
            }

            let dylibPath = frameworkPath + "/USDKit"
            if dlopen(dylibPath, RTLD_NOW | RTLD_GLOBAL) != nil {
                print("✅ USDKit framework loaded via dlopen: \(dylibPath)")
                return
            }
        }

        print("⚠️ Unable to locate or load USDKit.framework")
        #endif
    }
}

// MARK: - Projection + Sampling Helpers
fileprivate func worldToCameraSpace(_ world: simd_float3, camTransform: simd_float4x4) -> simd_float3 {
    let inv = camTransform.inverse
    let wp = simd_float4(world.x, world.y, world.z, 1)
    let cam = inv * wp
    return simd_float3(cam.x, cam.y, cam.z)
}

fileprivate func projectWorldToPixel(
    _ world: simd_float3,
    camTransform: simd_float4x4,
    intrinsics: simd_float3x3,
    width: Int,
    height: Int
) -> (px: Int, py: Int, depth: Float)? {
    let c = worldToCameraSpace(world, camTransform: camTransform)
    guard c.z > 0 else { return nil }
    let fx = intrinsics[0,0], fy = intrinsics[1,1]
    let cx = intrinsics[0,2], cy = intrinsics[1,2]
    let x = fx * (c.x / c.z) + cx
    let y = fy * (c.y / c.z) + cy
    let ix = Int(round(x))
    let iy = Int(round(y))
    guard ix >= 0, iy >= 0, ix < width, iy < height else { return nil }
    return (ix, iy, c.z)
}

fileprivate func scaledIntrinsics(
    _ intrinsics: simd_float3x3,
    forPixelBuffer buffer: CVPixelBuffer,
    referenceSize: CGSize
) -> simd_float3x3 {
    let pixelWidth = Float(CVPixelBufferGetWidth(buffer))
    let pixelHeight = Float(CVPixelBufferGetHeight(buffer))
    let refWidth = max(Float(referenceSize.width), 1.0)
    let refHeight = max(Float(referenceSize.height), 1.0)
    let scaleX = pixelWidth / refWidth
    let scaleY = pixelHeight / refHeight
    var scaled = intrinsics
    scaled[0,0] *= scaleX
    scaled[1,1] *= scaleY
    scaled[0,2] *= scaleX
    scaled[1,2] *= scaleY
    return scaled
}

fileprivate func depthFromDepthMap(_ buf: CVPixelBuffer, x: Int, y: Int) -> Float? {
    CVPixelBufferLockBaseAddress(buf, .readOnly)
    defer { CVPixelBufferUnlockBaseAddress(buf, .readOnly) }
    guard let base = CVPixelBufferGetBaseAddress(buf) else { return nil }
    let format = CVPixelBufferGetPixelFormatType(buf)
    guard format == kCVPixelFormatType_DepthFloat32 || format == kCVPixelFormatType_DisparityFloat32 else {
        return nil
    }
    let width = CVPixelBufferGetWidth(buf)
    guard x >= 0, y >= 0, x < width else { return nil }
    let bytes = CVPixelBufferGetBytesPerRow(buf)
    let ptr = base.advanced(by: y * bytes + x * MemoryLayout<Float>.size)
    let value = ptr.assumingMemoryBound(to: Float.self).pointee
    if format == kCVPixelFormatType_DisparityFloat32 {
        return value == 0 ? nil : 1.0 / value
    }
    return value
}

fileprivate func colorFromPixelBuffer(_ buf: CVPixelBuffer, x: Int, y: Int) -> SIMD3<Float>? {
    let format = CVPixelBufferGetPixelFormatType(buf)
    guard format == kCVPixelFormatType_32BGRA else {
        return nil
    }
    CVPixelBufferLockBaseAddress(buf, .readOnly)
    defer { CVPixelBufferUnlockBaseAddress(buf, .readOnly) }
    guard let base = CVPixelBufferGetBaseAddress(buf) else { return nil }
    let bytes = CVPixelBufferGetBytesPerRow(buf)
    let width = CVPixelBufferGetWidth(buf)
    let height = CVPixelBufferGetHeight(buf)
    guard x >= 0, y >= 0, x < width, y < height else { return nil }
    let offset = y * bytes + x * 4
    let ptr = base.advanced(by: offset)
    let b = Float(ptr.load(fromByteOffset: 0, as: UInt8.self)) / 255.0
    let g = Float(ptr.load(fromByteOffset: 1, as: UInt8.self)) / 255.0
    let r = Float(ptr.load(fromByteOffset: 2, as: UInt8.self)) / 255.0
    return SIMD3<Float>(r, g, b)
}

fileprivate func sampleColorFromFrames(
    _ world: simd_float3,
    frames: [CapturedFrameSample],
    normal: simd_float3?
) -> SIMD3<Float>? {
    var colorSum = SIMD3<Float>(0, 0, 0)
    var weightSum: Float = 0

    for frame in frames {
        let width = CVPixelBufferGetWidth(frame.capturedImage)
        let height = CVPixelBufferGetHeight(frame.capturedImage)

        let intr = scaledIntrinsics(frame.intrinsics,
                                    forPixelBuffer: frame.capturedImage,
                                    referenceSize: frame.imageSize)

        guard let proj = projectWorldToPixel(world, camTransform: frame.transform, intrinsics: intr, width: width, height: height) else {
            continue
        }

        if let depthMap = frame.sceneDepthMap,
           let sceneDepth = depthFromDepthMap(depthMap, x: proj.px, y: proj.py),
           proj.depth - sceneDepth > 0.03 {
            continue
        }

        guard let rgb = colorFromPixelBuffer(frame.capturedImage, x: proj.px, y: proj.py) else {
            continue
        }

        let distanceWeight = 1.0 / max(0.001, proj.depth)

        var angleWeight: Float = 1.0
        if let normal = normal {
            let camForward = simd_normalize(simd_float3(-frame.transform.columns.2.x,
                                                       -frame.transform.columns.2.y,
                                                       -frame.transform.columns.2.z))
            angleWeight = max(0.0, simd_dot(normal, camForward))
        }

        let weight = distanceWeight * angleWeight
        colorSum += rgb * weight
        weightSum += weight
    }

    guard weightSum > 0 else { return nil }
    return colorSum / weightSum
}

public final class MeshTextureBaker {
    
    // MARK: - Configuration
    static let ATLAS_SIZE = 4096
    
    public enum TextureRotation {
        case none
        case right90
        case left90
        case flipHorizontal
        case flipVertical
        case flip180
    }

    public static var textureRotation: TextureRotation = .flipHorizontal

    public static var textureRotationDescription: String {
        switch textureRotation {
        case .none: return "none"
        case .right90: return "right90"
        case .left90: return "left90"
        case .flipHorizontal: return "flipHorizontal"
        case .flipVertical: return "flipVertical"
        case .flip180: return "flip180"
        }
    }

    public static func rotateUV(_ uv: SIMD2<Float>) -> SIMD2<Float> {
        switch textureRotation {
        case .none:
            return uv
        case .right90:
            return SIMD2<Float>(uv.y, 1.0 - uv.x)
        case .left90:
            return SIMD2<Float>(1.0 - uv.y, uv.x)
        case .flipHorizontal:
            return SIMD2<Float>(1.0 - uv.x, uv.y)
        case .flipVertical:
            return SIMD2<Float>(uv.x, 1.0 - uv.y)
        case .flip180:
            return SIMD2<Float>(1.0 - uv.x, 1.0 - uv.y)
        }
    }
    
    public struct AdvancedPackageResult {
        public let packageDirectory: URL
        public let zipURL: URL
        public let manifestURL: URL
        public let deviceInfoURL: URL
        public let scanSummaryURL: URL
        public let objURL: URL
        public let mtlURL: URL
        public let textureURL: URL
    }
    
    // MARK: - Public API
    
    public static func exportUSDZ(
        anchors: [ARMeshAnchor],
        frames: [CapturedFrameSample],
        bakedTexture: UIImage? = nil,
        outputURL: URL
    ) throws {
        try exportPhotorealisticUSDZ(
            anchors: anchors,
            frames: frames,
            bakedTexture: bakedTexture,
            outputURL: outputURL
        )
    }
    
    public static func exportAdvancedPackage(
        anchors: [ARMeshAnchor],
        frames: [CapturedFrameSample],
        bakedTexture: UIImage?,
        outputDirectory: URL,
        baseName: String,
        deviceInfo: [String: Any],
        scanSummary: [String: Any]
    ) throws -> AdvancedPackageResult {
        print("📦 MeshTextureBaker v2.1: Starting advanced package export → \(baseName)")
        print("✅ COLOR CORRECTION: Enabled (fixes gray texture issue)")
        
        guard !anchors.isEmpty else { throw MeshBakerError.noAnchors }
        if bakedTexture == nil {
            guard !frames.isEmpty else { throw MeshBakerError.noFrames }
        }

        let fileManager = FileManager.default
        try fileManager.createDirectory(at: outputDirectory, withIntermediateDirectories: true, attributes: nil)
        let packageDirectory = outputDirectory.appendingPathComponent(baseName, isDirectory: true)
        if fileManager.fileExists(atPath: packageDirectory.path) {
            try fileManager.removeItem(at: packageDirectory)
        }
        let meshDirectory = packageDirectory.appendingPathComponent("mesh", isDirectory: true)
        let texturesDirectory = packageDirectory.appendingPathComponent("textures", isDirectory: true)
        let metadataDirectory = packageDirectory.appendingPathComponent("metadata", isDirectory: true)
        try fileManager.createDirectory(at: meshDirectory, withIntermediateDirectories: true, attributes: nil)
        try fileManager.createDirectory(at: texturesDirectory, withIntermediateDirectories: true, attributes: nil)
        try fileManager.createDirectory(at: metadataDirectory, withIntermediateDirectories: true, attributes: nil)

        let mergedMesh = mergeMeshAnchors(anchors)
        let uvs = generateImprovedUVs(
            positions: mergedMesh.positions,
            indices: mergedMesh.indices,
            normals: mergedMesh.normals,
            atlasSize: ATLAS_SIZE
        )

        let atlasImage: UIImage
                if let bakedTexture = bakedTexture {
                    print("🖼️ Using provided baked texture from Metal fusion")
                    // ✅ FIX: Convert Metal-backed UIImage to CPU memory before saving
                    atlasImage = Self.copyImageToCPUMemory(bakedTexture)
                } else {
                    print("🎨 Baking texture with color-corrected frames...")
                    atlasImage = bakePhotorealisticTexture(
                        positions: mergedMesh.positions,
                        uvs: uvs,
                        indices: mergedMesh.indices,
                        frames: frames,
                        atlasSize: ATLAS_SIZE
                    )
                }

                let textureURL = texturesDirectory.appendingPathComponent("atlas_0.jpg")
                // ✅ FIX: Wrap in autoreleasepool and use guard
                try autoreleasepool {
                    guard let textureData = atlasImage.jpegData(compressionQuality: 0.92) else {
                        throw MeshBakerError.exportFailed
                    }
                    try textureData.write(to: textureURL, options: .atomic)
                    let fileSize = try textureURL.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                    print(String(format: "🖼️ Atlas saved: %.1f KB", Double(fileSize) / 1024.0))
                }

        let objURL = meshDirectory.appendingPathComponent("mesh.obj")
        let mtlURL = meshDirectory.appendingPathComponent("mesh.mtl")
        try writeOBJ(
            positions: mergedMesh.positions,
            normals: mergedMesh.normals,
            uvs: uvs,
            indices: mergedMesh.indices,
            destinationURL: objURL
        )
        try writeMTL(
            textureRelativePath: "../textures/atlas_0.jpg",
            destinationURL: mtlURL
        )

        var sanitizedDeviceInfo = deviceInfo
        let privateKeys: Set<String> = ["device_name", "localized_model", "identifier_for_vendor"]
        sanitizedDeviceInfo = sanitizedDeviceInfo.filter { !privateKeys.contains($0.key) }

        let now = ISO8601DateFormatter().string(from: Date())
        var metadataEntries: [String: String] = [
            "scan_summary": "metadata/scan_summary.json"
        ]
        if !sanitizedDeviceInfo.isEmpty {
            metadataEntries["device_info"] = "metadata/device_info.json"
        }

        var manifest: [String: Any] = [
            "version": 1,
            "generated_at": now,
            "color_correction": "enabled",  // ✅ NEW
            "mesh": [
                "obj": "mesh/mesh.obj",
                "mtl": "mesh/mesh.mtl"
            ],
            "textures": [
                "atlas_0": "textures/atlas_0.jpg"
            ],
            "metadata": metadataEntries,
            "texture_rotation": textureRotationDescription,
            "atlas_size": [
                "width": Int(atlasImage.size.width),
                "height": Int(atlasImage.size.height)
            ]
        ]

        let manifestURL = metadataDirectory.appendingPathComponent("manifest.json")
        let deviceInfoURL = metadataDirectory.appendingPathComponent("device_info.json")
        let scanSummaryURL = metadataDirectory.appendingPathComponent("scan_summary.json")
        try writeJSON(manifest, to: manifestURL)
        if !sanitizedDeviceInfo.isEmpty {
            try writeJSON(sanitizedDeviceInfo, to: deviceInfoURL)
        }
        try writeJSON(scanSummary, to: scanSummaryURL)

        let zipURL = outputDirectory.appendingPathComponent("\(baseName).zip")
        if fileManager.fileExists(atPath: zipURL.path) {
            try fileManager.removeItem(at: zipURL)
        }
        try zipDirectory(sourceURL: packageDirectory, destinationURL: zipURL)
        let zipSize = (try zipURL.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0)
        print(String(format: "✅ Advanced package ready (%.1f KB)", Double(zipSize) / 1024.0))

        return AdvancedPackageResult(
            packageDirectory: packageDirectory,
            zipURL: zipURL,
            manifestURL: manifestURL,
            deviceInfoURL: deviceInfoURL,
            scanSummaryURL: scanSummaryURL,
            objURL: objURL,
            mtlURL: mtlURL,
            textureURL: textureURL
        )
    }
    
    // MARK: - Main Export Function
    private static func exportPhotorealisticUSDZ(
        anchors: [ARMeshAnchor],
        frames: [CapturedFrameSample],
        bakedTexture: UIImage?,
        outputURL: URL
    ) throws {
        print("🎨 ===== MESH TEXTURE BAKER v2.1 - WITH COLOR CORRECTION =====")
        print("📊 Anchors: \(anchors.count), Frames: \(frames.count)")
        print("✅ Color correction: ENABLED")
        
        guard !anchors.isEmpty else { throw MeshBakerError.noAnchors }
        if bakedTexture == nil {
            guard !frames.isEmpty else { throw MeshBakerError.noFrames }
        }
        
        let startTime = Date()
        
        let mergedMesh = mergeMeshAnchors(anchors)
        print("✅ Merged: \(mergedMesh.positions.count) vertices")
        
        let uvs = generateImprovedUVs(
            positions: mergedMesh.positions,
            indices: mergedMesh.indices,
            normals: mergedMesh.normals,
            atlasSize: ATLAS_SIZE
        )
        print("✅ Generated \(uvs.count) UV coordinates")
        
        let textureAtlas: UIImage
        if let bakedTexture = bakedTexture {
            textureAtlas = bakedTexture
        } else {
            textureAtlas = bakePhotorealisticTexture(
                positions: mergedMesh.positions,
                uvs: uvs,
                indices: mergedMesh.indices,
                frames: frames,
                atlasSize: ATLAS_SIZE
            )
        }
        
        try exportToUSDZ(
            positions: mergedMesh.positions,
            uvs: uvs,
            indices: mergedMesh.indices,
            texture: textureAtlas,
            outputURL: outputURL
        )
        
        let elapsed = Date().timeIntervalSince(startTime)
        print("✅ EXPORT COMPLETE in \(String(format: "%.2f", elapsed))s")
    }
    
    // MARK: - Mesh Merging
    static func mergeMeshAnchors(_ anchors: [ARMeshAnchor]) -> (positions: [SIMD3<Float>], indices: [UInt32], normals: [SIMD3<Float>]) {
        var allPositions: [SIMD3<Float>] = []
        var allIndices: [UInt32] = []
        var vertexOffset: UInt32 = 0
        
        for anchor in anchors {
            let geometry = anchor.geometry
            let vertices = geometry.vertices
            let faces = geometry.faces
            
            let vertexCount = vertices.count
            let vertexData = Data(bytes: vertices.buffer.contents(), count: vertices.buffer.length)
            
            vertexData.withUnsafeBytes { (ptr: UnsafeRawBufferPointer) in
                guard let base = ptr.baseAddress else { return }
                for i in 0..<vertexCount {
                    let offset = i * vertices.stride
                    let floatPtr = base.advanced(by: offset).bindMemory(to: Float.self, capacity: 3)
                    let local = simd_float4(floatPtr[0], floatPtr[1], floatPtr[2], 1.0)
                    let world = anchor.transform * local
                    allPositions.append(SIMD3<Float>(world.x, world.y, world.z))
                }
            }
            
            let faceData = Data(bytes: faces.buffer.contents(), count: faces.buffer.length)
            faceData.withUnsafeBytes { (ptr: UnsafeRawBufferPointer) in
                let uint32Ptr = ptr.bindMemory(to: UInt32.self)
                let indexCount = faces.count * 3
                for i in 0..<min(indexCount, uint32Ptr.count) {
                    allIndices.append(uint32Ptr[i] + vertexOffset)
                }
            }
            
            vertexOffset += UInt32(vertexCount)
        }
        
        var allNormals = Array(repeating: SIMD3<Float>(0, 0, 0), count: allPositions.count)
        for triIndex in stride(from: 0, to: allIndices.count, by: 3) {
            let i0 = Int(allIndices[triIndex])
            let i1 = Int(allIndices[triIndex + 1])
            let i2 = Int(allIndices[triIndex + 2])
            guard i0 < allPositions.count, i1 < allPositions.count, i2 < allPositions.count else { continue }
            let p0 = allPositions[i0]
            let p1 = allPositions[i1]
            let p2 = allPositions[i2]
            let e1 = p1 - p0
            let e2 = p2 - p0
            var n = simd_cross(e1, e2)
            if simd_length_squared(n) > 1e-8 {
                n = simd_normalize(n)
            } else {
                n = SIMD3<Float>(0, 1, 0)
            }
            allNormals[i0] += n
            allNormals[i1] += n
            allNormals[i2] += n
        }
        for i in 0..<allNormals.count {
            let lengthSq = simd_length_squared(allNormals[i])
            if lengthSq > 1e-8 {
                allNormals[i] = simd_normalize(allNormals[i])
            } else {
                allNormals[i] = SIMD3<Float>(0, 1, 0)
            }
        }
        
        return (allPositions, allIndices, allNormals)
    }
    
    // MARK: - UV Generation (keeping existing implementation)
    static func generateImprovedUVs(
        positions: [SIMD3<Float>],
        indices: [UInt32],
        normals: [SIMD3<Float>]? = nil,
        atlasSize: Int = ATLAS_SIZE
    ) -> [SIMD2<Float>] {
        let triangleCount = indices.count / 3
        guard triangleCount > 0 else {
            return Array(repeating: SIMD2<Float>(0.5, 0.5), count: positions.count)
        }

        var uvCoordinates = [SIMD2<Float>](repeating: SIMD2<Float>(0, 0), count: positions.count)
        var vertexUsed = [Bool](repeating: false, count: positions.count)

        var minBounds = SIMD3<Float>(Float.infinity, Float.infinity, Float.infinity)
        var maxBounds = SIMD3<Float>(-Float.infinity, -Float.infinity, -Float.infinity)
        for pos in positions {
            minBounds = simd_min(minBounds, pos)
            maxBounds = simd_max(maxBounds, pos)
        }
        let boundSize = maxBounds - minBounds

        var triangleGroups: [Int: [(Int, UInt32, UInt32, UInt32)]] = [0: [], 1: [], 2: []]
        for index in 0..<triangleCount {
            let base = index * 3
            let i0 = Int(indices[base])
            let i1 = Int(indices[base + 1])
            let i2 = Int(indices[base + 2])
            guard i0 < positions.count, i1 < positions.count, i2 < positions.count else { continue }

            let v0 = positions[i0]
            let v1 = positions[i1]
            let v2 = positions[i2]
            let edge1 = v1 - v0
            let edge2 = v2 - v0
            let normal = simd_normalize(simd_cross(edge1, edge2))
            let absNormal = SIMD3<Float>(abs(normal.x), abs(normal.y), abs(normal.z))

            let dominantAxis: Int
            if absNormal.x >= absNormal.y && absNormal.x >= absNormal.z {
                dominantAxis = 0
            } else if absNormal.y >= absNormal.x && absNormal.y >= absNormal.z {
                dominantAxis = 1
            } else {
                dominantAxis = 2
            }
            triangleGroups[dominantAxis]?.append((index, UInt32(i0), UInt32(i1), UInt32(i2)))
        }

        let margin = Float(8.0) / Float(atlasSize)
        var currentV: Float = margin

        for (axis, triangles) in triangleGroups.sorted(by: { $0.key < $1.key }) {
            guard !triangles.isEmpty else { continue }
            let groupHeight = max(Float(triangles.count) * (1.0 / Float(max(triangleCount, 1))), margin * 4)

            for (_, rawI0, rawI1, rawI2) in triangles {
                let i0 = Int(rawI0)
                let i1 = Int(rawI1)
                let i2 = Int(rawI2)
                var uv0: SIMD2<Float>
                var uv1: SIMD2<Float>
                var uv2: SIMD2<Float>

                let v0 = positions[i0]
                let v1 = positions[i1]
                let v2 = positions[i2]

                switch axis {
                case 0:
                    uv0 = SIMD2<Float>((v0.z - minBounds.z) / max(boundSize.z, 0.01), (v0.y - minBounds.y) / max(boundSize.y, 0.01))
                    uv1 = SIMD2<Float>((v1.z - minBounds.z) / max(boundSize.z, 0.01), (v1.y - minBounds.y) / max(boundSize.y, 0.01))
                    uv2 = SIMD2<Float>((v2.z - minBounds.z) / max(boundSize.z, 0.01), (v2.y - minBounds.y) / max(boundSize.y, 0.01))
                case 1:
                    uv0 = SIMD2<Float>((v0.x - minBounds.x) / max(boundSize.x, 0.01), (v0.z - minBounds.z) / max(boundSize.z, 0.01))
                    uv1 = SIMD2<Float>((v1.x - minBounds.x) / max(boundSize.x, 0.01), (v1.z - minBounds.z) / max(boundSize.z, 0.01))
                    uv2 = SIMD2<Float>((v2.x - minBounds.x) / max(boundSize.x, 0.01), (v2.z - minBounds.z) / max(boundSize.z, 0.01))
                default:
                    uv0 = SIMD2<Float>((v0.x - minBounds.x) / max(boundSize.x, 0.01), (v0.y - minBounds.y) / max(boundSize.y, 0.01))
                    uv1 = SIMD2<Float>((v1.x - minBounds.x) / max(boundSize.x, 0.01), (v1.y - minBounds.y) / max(boundSize.y, 0.01))
                    uv2 = SIMD2<Float>((v2.x - minBounds.x) / max(boundSize.x, 0.01), (v2.y - minBounds.y) / max(boundSize.y, 0.01))
                }

                let scale: Float = 0.3
                uv0 = SIMD2<Float>(uv0.x * scale + margin, uv0.y * groupHeight + currentV)
                uv1 = SIMD2<Float>(uv1.x * scale + margin, uv1.y * groupHeight + currentV)
                uv2 = SIMD2<Float>(uv2.x * scale + margin, uv2.y * groupHeight + currentV)

                uv0 = simd_clamp(uv0, SIMD2<Float>(margin), SIMD2<Float>(1 - margin))
                uv1 = simd_clamp(uv1, SIMD2<Float>(margin), SIMD2<Float>(1 - margin))
                uv2 = simd_clamp(uv2, SIMD2<Float>(margin), SIMD2<Float>(1 - margin))

                if !vertexUsed[i0] {
                    uvCoordinates[i0] = uv0
                    vertexUsed[i0] = true
                }
                if !vertexUsed[i1] {
                    uvCoordinates[i1] = uv1
                    vertexUsed[i1] = true
                }
                if !vertexUsed[i2] {
                    uvCoordinates[i2] = uv2
                    vertexUsed[i2] = true
                }
            }

            currentV += groupHeight + margin * 2
        }

        for index in 0..<uvCoordinates.count where !vertexUsed[index] {
            let pos = positions[index]
            let u = (pos.x - minBounds.x) / max(boundSize.x, 0.01)
            let v = (pos.z - minBounds.z) / max(boundSize.z, 0.01)
            uvCoordinates[index] = SIMD2<Float>(u, v)
        }

        for i in uvCoordinates.indices {
            uvCoordinates[i] = rotateUV(uvCoordinates[i])
        }
        return uvCoordinates
    }
    
    // MARK: - ✅ FIXED: Texture Baking with Proper Color Processing
    private static func bakePhotorealisticTexture(
        positions: [SIMD3<Float>],
        uvs: [SIMD2<Float>],
        indices: [UInt32],
        frames: [CapturedFrameSample],
        atlasSize: Int
    ) -> UIImage {
        print("🎨 Baking \(atlasSize)x\(atlasSize) texture atlas with color correction...")
        
        let bytesPerPixel = 4
        let bytesPerRow = atlasSize * bytesPerPixel
        var pixels = [UInt8](repeating: 0, count: atlasSize * atlasSize * bytesPerPixel)
        var weightBuffer = [Float](repeating: 0.0, count: atlasSize * atlasSize)
        var colorBuffer = [SIMD3<Float>](repeating: SIMD3<Float>(0, 0, 0), count: atlasSize * atlasSize)
        
        print("📸 Using \(frames.count) color-corrected frames")
        
        var projectionSuccess = 0
        var nearestFrameFallback = 0
        var heuristicFallback = 0
        
        for i in stride(from: 0, to: min(indices.count - 2, indices.count), by: 3) {
            let idx0 = Int(indices[i])
            let idx1 = Int(indices[i + 1])
            let idx2 = Int(indices[i + 2])
            
            guard idx0 < positions.count && idx1 < positions.count && idx2 < positions.count else { continue }
            
            let v0 = positions[idx0]
            let v1 = positions[idx1]
            let v2 = positions[idx2]
            let centerPos = (v0 + v1 + v2) / 3.0

            let edge1 = v1 - v0
            let edge2 = v2 - v0
            var normal: simd_float3? = nil
            let crossVec = simd_cross(edge1, edge2)
            let crossLen = simd_length(crossVec)
            if crossLen > 1e-6 {
                normal = crossVec / crossLen
            }

            if let color = sampleColorFromFrames(centerPos, frames: frames, normal: normal) {
                rasterizeTriangle(
                    uv0: uvs[idx0], uv1: uvs[idx1], uv2: uvs[idx2],
                    color: color,
                    atlasSize: atlasSize,
                    colorBuffer: &colorBuffer,
                    weightBuffer: &weightBuffer
                )
                projectionSuccess += 1
            } else if let color = sampleFromNearestFrame(worldPos: centerPos, frames: frames) {
                rasterizeTriangle(
                    uv0: uvs[idx0], uv1: uvs[idx1], uv2: uvs[idx2],
                    color: color,
                    atlasSize: atlasSize,
                    colorBuffer: &colorBuffer,
                    weightBuffer: &weightBuffer
                )
                nearestFrameFallback += 1
            } else {
                let color = getHeuristicColor(for: centerPos, positions: positions)
                rasterizeTriangle(
                    uv0: uvs[idx0], uv1: uvs[idx1], uv2: uvs[idx2],
                    color: color,
                    atlasSize: atlasSize,
                    colorBuffer: &colorBuffer,
                    weightBuffer: &weightBuffer
                )
                heuristicFallback += 1
            }
        }
        
        let totalTriangles = indices.count / 3
        print("📊 Sampling results:")
        print("   ✅ Projection: \(projectionSuccess) (\(percent(projectionSuccess, totalTriangles))%)")
        print("   📸 Nearest-frame: \(nearestFrameFallback) (\(percent(nearestFrameFallback, totalTriangles))%)")
        print("   🎨 Heuristic: \(heuristicFallback) (\(percent(heuristicFallback, totalTriangles))%)")
        
        // Fill sparse holes
        if projectionSuccess < Int(Float(totalTriangles) * 0.7) {
            print("🎨 Performing neighborhood fill...")
            for y in 1..<(atlasSize - 1) {
                for x in 1..<(atlasSize - 1) {
                    let idx = y * atlasSize + x
                    if weightBuffer[idx] == 0 {
                        var accum = SIMD3<Float>(0, 0, 0)
                        var count: Float = 0
                        for dy in -1...1 {
                            for dx in -1...1 {
                                let nIdx = (y + dy) * atlasSize + (x + dx)
                                let nw = weightBuffer[nIdx]
                                if nw > 0 {
                                    accum += colorBuffer[nIdx]
                                    count += 1
                                }
                            }
                        }
                        if count > 0 {
                            colorBuffer[idx] = accum / count
                            weightBuffer[idx] = 0.5
                        }
                    }
                }
            }
        }
        
        // ✅ FIXED: Write to pixel buffer with PROPER normalization and gamma correction
        let minWeight: Float = 0.001  // Prevent division by zero
        for y in 0..<atlasSize {
            for x in 0..<atlasSize {
                let idx = y * atlasSize + x
                var weight = weightBuffer[idx]
                
                if weight < minWeight { weight = minWeight }
                
                var color = colorBuffer[idx] / weight
                
                // ✅ FIX 1: Apply gamma correction (1/2.2) to restore proper brightness
                // This compensates for linear color space and restores visual appearance
                color = SIMD3<Float>(
                    pow(clamp(color.x, 0.0, 1.0), 1.0/2.2),
                    pow(clamp(color.y, 0.0, 1.0), 1.0/2.2),
                    pow(clamp(color.z, 0.0, 1.0), 1.0/2.2)
                )
                
                // ✅ FIX 2: Slight saturation boost for visual appeal
                let avg = (color.x + color.y + color.z) / 3.0
                let saturationBoost: Float = 1.15  // 15% boost
                color = SIMD3<Float>(
                    avg + (color.x - avg) * saturationBoost,
                    avg + (color.y - avg) * saturationBoost,
                    avg + (color.z - avg) * saturationBoost
                )
                
                // ✅ FIX 3: Clamp final values
                color = SIMD3<Float>(
                    clamp(color.x, 0.0, 1.0),
                    clamp(color.y, 0.0, 1.0),
                    clamp(color.z, 0.0, 1.0)
                )
                
                let pixelIdx = idx * bytesPerPixel
                pixels[pixelIdx + 0] = UInt8(color.x * 255.0)
                pixels[pixelIdx + 1] = UInt8(color.y * 255.0)
                pixels[pixelIdx + 2] = UInt8(color.z * 255.0)
                pixels[pixelIdx + 3] = 255
            }
        }
        
        // Dilate to fill edge artifacts
        dilateTexture(&pixels, width: atlasSize, height: atlasSize, iterations: 3)
        
        // Save debug atlas
        saveDebugAtlas(pixels: pixels, width: atlasSize, height: atlasSize)
        
        // Create final image
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        var mutablePixels = pixels
        guard let context = CGContext(
            data: &mutablePixels,
            width: atlasSize,
            height: atlasSize,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ), let cgImage = context.makeImage() else {
            return UIImage()
        }
        
        print("✅ Texture atlas created with proper color correction")
        return UIImage(cgImage: cgImage)
    }
    
    // MARK: - Fallback Sampling Helpers
    private static func sampleFromNearestFrame(
        worldPos: SIMD3<Float>,
        frames: [CapturedFrameSample]
    ) -> SIMD3<Float>? {
        var nearestFrame: CapturedFrameSample?
        var nearestDistance: Float = .infinity
        
        for frame in frames {
            let camPos = SIMD3<Float>(frame.transform.columns.3.x, frame.transform.columns.3.y, frame.transform.columns.3.z)
            let distance = simd_length(worldPos - camPos)
            if distance < nearestDistance {
                nearestDistance = distance
                nearestFrame = frame
            }
        }

        guard let frame = nearestFrame else { return nil }

        let width = CVPixelBufferGetWidth(frame.capturedImage)
        let height = CVPixelBufferGetHeight(frame.capturedImage)
        let centerX = width / 2
        let centerY = height / 2

        return colorFromPixelBuffer(frame.capturedImage, x: centerX, y: centerY)
    }
    
    private static func getHeuristicColor(for pos: SIMD3<Float>, positions: [SIMD3<Float>]) -> SIMD3<Float> {
        var minY: Float = Float.infinity
        var maxY: Float = -Float.infinity
        
        for p in positions {
            minY = min(minY, p.y)
            maxY = max(maxY, p.y)
        }
        
        let normalizedY = (pos.y - minY) / max(0.01, maxY - minY)
        
        if normalizedY < 0.3 {
            return SIMD3<Float>(0.70, 0.60, 0.50) // Floor - warmer tone
        } else if normalizedY > 0.8 {
            return SIMD3<Float>(0.95, 0.95, 0.95) // Ceiling
        } else {
            return SIMD3<Float>(0.85, 0.82, 0.75) // Walls
        }
    }
    
    // MARK: - Triangle Rasterization
    private static func rasterizeTriangle(
        uv0: SIMD2<Float>, uv1: SIMD2<Float>, uv2: SIMD2<Float>,
        color: SIMD3<Float>,
        atlasSize: Int,
        colorBuffer: inout [SIMD3<Float>],
        weightBuffer: inout [Float]
    ) {
        guard atlasSize > 1 else { return }
        let maxIndex = atlasSize - 1
        func uvToPixel(_ uv: SIMD2<Float>) -> SIMD2<Int> {
            let u = min(max(uv.x, 0.0), 1.0)
            let v = min(max(uv.y, 0.0), 1.0)
            let px = min(max(Int(round(u * Float(maxIndex))), 0), maxIndex)
            let py = min(max(Int(round(v * Float(maxIndex))), 0), maxIndex)
            return SIMD2<Int>(px, py)
        }

        let p0 = uvToPixel(uv0)
        let p1 = uvToPixel(uv1)
        let p2 = uvToPixel(uv2)

        let minX = max(0, min(p0.x, min(p1.x, p2.x)))
        let maxX = min(maxIndex, max(p0.x, max(p1.x, p2.x)))
        let minY = max(0, min(p0.y, min(p1.y, p2.y)))
        let maxY = min(maxIndex, max(p0.y, max(p1.y, p2.y)))

        guard maxX >= minX && maxY >= minY else { return }
        
        for y in minY...maxY {
            for x in minX...maxX {
                if isPointInTriangle(point: SIMD2<Int>(x, y), v0: p0, v1: p1, v2: p2) {
                    let idx = y * atlasSize + x
                    guard idx >= 0 && idx < colorBuffer.count else { continue }
                    colorBuffer[idx] += color
                    weightBuffer[idx] += 1.0
                }
            }
        }
    }
    
    private static func isPointInTriangle(point: SIMD2<Int>, v0: SIMD2<Int>, v1: SIMD2<Int>, v2: SIMD2<Int>) -> Bool {
        let p = SIMD2<Float>(Float(point.x), Float(point.y))
        let a = SIMD2<Float>(Float(v0.x), Float(v0.y))
        let b = SIMD2<Float>(Float(v1.x), Float(v1.y))
        let c = SIMD2<Float>(Float(v2.x), Float(v2.y))
        
        let d0 = sign(p, a, b)
        let d1 = sign(p, b, c)
        let d2 = sign(p, c, a)
        
        let hasNeg = (d0 < 0) || (d1 < 0) || (d2 < 0)
        let hasPos = (d0 > 0) || (d1 > 0) || (d2 > 0)
        
        return !(hasNeg && hasPos)
    }
    
    private static func sign(_ p1: SIMD2<Float>, _ p2: SIMD2<Float>, _ p3: SIMD2<Float>) -> Float {
        return (p1.x - p3.x) * (p2.y - p3.y) - (p2.x - p3.x) * (p1.y - p3.y)
    }
    
    // MARK: - Texture Dilation
    private static func dilateTexture(_ pixels: inout [UInt8], width: Int, height: Int, iterations: Int) {
        let bytesPerPixel = 4
        
        for _ in 0..<iterations {
            var newPixels = pixels
            
            for y in 1..<(height - 1) {
                for x in 1..<(width - 1) {
                    let idx = (y * width + x) * bytesPerPixel
                    
                    if pixels[idx] == 0 && pixels[idx + 1] == 0 && pixels[idx + 2] == 0 {
                        var r = 0, g = 0, b = 0, count = 0
                        
                        for dy in -1...1 {
                            for dx in -1...1 {
                                let nIdx = ((y + dy) * width + (x + dx)) * bytesPerPixel
                                if pixels[nIdx] != 0 || pixels[nIdx + 1] != 0 || pixels[nIdx + 2] != 0 {
                                    r += Int(pixels[nIdx])
                                    g += Int(pixels[nIdx + 1])
                                    b += Int(pixels[nIdx + 2])
                                    count += 1
                                }
                            }
                        }
                        
                        if count > 0 {
                            newPixels[idx] = UInt8(r / count)
                            newPixels[idx + 1] = UInt8(g / count)
                            newPixels[idx + 2] = UInt8(b / count)
                            newPixels[idx + 3] = 255
                        }
                    }
                }
            }
            
            pixels = newPixels
        }
    }
    
    // MARK: - Debug Atlas Saving
    private static func saveDebugAtlas(pixels: [UInt8], width: Int, height: Int) {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        var mutablePixels = pixels
        guard let context = CGContext(
            data: &mutablePixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ), let cgImage = context.makeImage() else { return }
        
        let image = UIImage(cgImage: cgImage)
        
        let timestamp = Int(Date().timeIntervalSince1970)
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory
        let assetsDir = docs.appendingPathComponent("LiDAR_Exports", isDirectory: true)
        try? FileManager.default.createDirectory(at: assetsDir, withIntermediateDirectories: true, attributes: nil)
        let atlasURL = assetsDir.appendingPathComponent("atlas_debug_\(timestamp).png")
        
        if let data = image.pngData() {
            try? data.write(to: atlasURL)
            print("🖼️ Debug atlas saved: \(atlasURL.path)")
            print("   ✅ Check this file - it should show COLORS, not gray!")
        }
    }
    
    // MARK: - USDZ Export
    private static func exportToUSDZ(
        positions: [SIMD3<Float>],
        uvs: [SIMD2<Float>],
        indices: [UInt32],
        texture: UIImage,
        outputURL: URL
    ) throws {
        print("💾 Exporting USDZ with color-corrected texture...")

        guard let device = MTLCreateSystemDefaultDevice() else {
            throw MeshBakerError.exportFailed
        }

        var finalURL = outputURL
        if finalURL.pathExtension.lowercased() != "usdz" {
            finalURL = finalURL.deletingPathExtension().appendingPathExtension("usdz")
        }
        if FileManager.default.fileExists(atPath: finalURL.path) {
            try FileManager.default.removeItem(at: finalURL)
        }
        
        USDZSupport.ensureUSDKitLoaded()
        guard MDLAsset.canExportFileExtension("usdz") else {
            throw MeshBakerError.exportFailed
        }
        
        let vertexDescriptor = MDLVertexDescriptor()
        vertexDescriptor.attributes[0] = MDLVertexAttribute(
            name: MDLVertexAttributePosition,
            format: .float3,
            offset: 0,
            bufferIndex: 0
        )
        vertexDescriptor.attributes[1] = MDLVertexAttribute(
            name: MDLVertexAttributeTextureCoordinate,
            format: .float2,
            offset: MemoryLayout<SIMD3<Float>>.stride,
            bufferIndex: 0
        )
        vertexDescriptor.layouts[0] = MDLVertexBufferLayout(
            stride: MemoryLayout<SIMD3<Float>>.stride + MemoryLayout<SIMD2<Float>>.stride
        )

        var interleaved: [Float] = []
        interleaved.reserveCapacity(positions.count * 5)
        for i in 0..<positions.count {
            let pos = positions[i]
            let uv = i < uvs.count ? uvs[i] : SIMD2<Float>(0, 0)
            interleaved.append(contentsOf: [pos.x, pos.y, pos.z, uv.x, uv.y])
        }

        let vertexData = interleaved.withUnsafeBufferPointer { Data(buffer: $0) }
        let indexData = indices.withUnsafeBufferPointer { Data(buffer: $0) }
        
        let allocator = MTKMeshBufferAllocator(device: device)
        let vertexBuffer = allocator.newBuffer(with: vertexData, type: .vertex)
        let indexBuffer = allocator.newBuffer(with: indexData, type: .index)
        
        let submesh = MDLSubmesh(
            indexBuffer: indexBuffer,
            indexCount: indices.count,
            indexType: .uInt32,
            geometryType: .triangles,
            material: nil
        )
        
        let material = MDLMaterial(name: "bakedMaterial", scatteringFunction: MDLScatteringFunction())
        var tempTextureURL: URL?
        
        if let data = texture.pngData() {
            let tempDir = FileManager.default.temporaryDirectory
            tempTextureURL = tempDir.appendingPathComponent(UUID().uuidString).appendingPathExtension("png")
            try data.write(to: tempTextureURL!)
            let property = MDLMaterialProperty(name: "baseColor", semantic: .baseColor, url: tempTextureURL!)
            material.setProperty(property)
        }

        submesh.material = material

        let mesh = MDLMesh(
            vertexBuffer: vertexBuffer,
            vertexCount: positions.count,
            descriptor: vertexDescriptor,
            submeshes: [submesh]
        )
        
        let asset = MDLAsset(bufferAllocator: allocator)
        asset.add(mesh)
        
        try asset.export(to: finalURL)
        
        if let temp = tempTextureURL {
            try? FileManager.default.removeItem(at: temp)
        }
        
        print("✅ USDZ exported with color-corrected texture!")
    }

    // MARK: - OBJ/MTL Export
    private static func writeOBJ(
        positions: [SIMD3<Float>],
        normals: [SIMD3<Float>],
        uvs: [SIMD2<Float>],
        indices: [UInt32],
        destinationURL: URL
    ) throws {
        var lines: [String] = []
        lines.append("# MeshTextureBaker v2.1 - With Color Correction")
        lines.append("mtllib mesh.mtl")
        for position in positions {
            lines.append(String(format: "v %.6f %.6f %.6f", position.x, position.y, position.z))
        }
        for normal in normals {
            lines.append(String(format: "vn %.6f %.6f %.6f", normal.x, normal.y, normal.z))
        }
        for uv in uvs {
            lines.append(String(format: "vt %.6f %.6f", uv.x, uv.y))
        }
        lines.append("usemtl bakedMaterial")
        let vertexCount = positions.count
        let uvCount = uvs.count
        let normalCount = normals.count
        for i in stride(from: 0, to: indices.count, by: 3) {
            guard i + 2 < indices.count else { continue }
            let i0 = Int(indices[i])
            let i1 = Int(indices[i + 1])
            let i2 = Int(indices[i + 2])
            guard i0 < vertexCount, i1 < vertexCount, i2 < vertexCount else { continue }
            let vt0 = min(i0, max(uvCount - 1, 0))
            let vt1 = min(i1, max(uvCount - 1, 0))
            let vt2 = min(i2, max(uvCount - 1, 0))
            let vn0 = min(i0, max(normalCount - 1, 0))
            let vn1 = min(i1, max(normalCount - 1, 0))
            let vn2 = min(i2, max(normalCount - 1, 0))
            lines.append("f \(i0 + 1)/\(vt0 + 1)/\(vn0 + 1) \(i1 + 1)/\(vt1 + 1)/\(vn1 + 1) \(i2 + 1)/\(vt2 + 1)/\(vn2 + 1)")
        }
        let objString = lines.joined(separator: "\n") + "\n"
        try objString.write(to: destinationURL, atomically: true, encoding: .utf8)
    }

    private static func writeMTL(textureRelativePath: String, destinationURL: URL) throws {
        let lines: [String] = [
            "# MeshTextureBaker v2.1 - With Color Correction",
            "newmtl bakedMaterial",
            "Kd 1.000000 1.000000 1.000000",
            "Ka 0.000000 0.000000 0.000000",
            "Ks 0.000000 0.000000 0.000000",
            "d 1.0",
            "illum 2",
            "map_Kd \(textureRelativePath)"
        ]
        try lines.joined(separator: "\n").write(to: destinationURL, atomically: true, encoding: .utf8)
    }

    private static func writeJSON(_ json: Any, to url: URL) throws {
        let data = try JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: url, options: .atomic)
    }

    private static func zipDirectory(sourceURL: URL, destinationURL: URL) throws {
        guard let enumerator = FileManager.default.enumerator(at: sourceURL, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) else {
            throw MeshBakerError.exportFailed
        }

        let sourceComponents = sourceURL.standardizedFileURL.pathComponents
        var entries: [ZipEntry] = []
        
        for case let fileURL as URL in enumerator {
            let resourceValues = try fileURL.resourceValues(forKeys: [.isDirectoryKey])
            if resourceValues.isDirectory == true { continue }

            let standardizedFileURL = fileURL.standardizedFileURL
            let fileComponents = standardizedFileURL.pathComponents
            guard fileComponents.count >= sourceComponents.count else { continue }
            let relativeComponents = fileComponents.dropFirst(sourceComponents.count)
            let relativePath = relativeComponents.joined(separator: "/")
            guard !relativePath.isEmpty else { continue }

            let data = try Data(contentsOf: standardizedFileURL)
            let modDate = resourceValues.contentModificationDate ?? Date()
            entries.append(try ZipEntry(fileName: relativePath, data: data, modificationDate: modDate))
        }

        if FileManager.default.fileExists(atPath: destinationURL.path) {
            try FileManager.default.removeItem(at: destinationURL)
        }

        guard let output = OutputStream(url: destinationURL, append: false) else {
            throw MeshBakerError.exportFailed
        }
        output.open()
        defer { output.close() }

        var centralDirectory = Data()
        var currentOffset: UInt32 = 0

        for entry in entries {
            let localHeader = entry.makeLocalFileHeader()
            try output.write(localHeader)
            try output.write(entry.data)
            let central = entry.makeCentralDirectoryHeader(localHeaderOffset: currentOffset)
            centralDirectory.append(central)
            currentOffset &+= UInt32(localHeader.count + entry.data.count)
        }

        let centralDirectoryOffset = currentOffset
        try output.write(centralDirectory)

        let endRecord = ZipEntry.makeEndOfCentralDirectoryRecord(entryCount: UInt16(entries.count), centralDirectorySize: UInt32(centralDirectory.count), centralDirectoryOffset: centralDirectoryOffset)
        try output.write(endRecord)
    }
    
    // MARK: - Helper Functions
    private static func clamp(_ value: Float, _ min: Float, _ max: Float) -> Float {
        return Swift.max(min, Swift.min(max, value))
    }
    
    private static func percent(_ value: Int, _ total: Int) -> Int {
        guard total > 0 else { return 0 }
        return Int(Float(value) / Float(total) * 100.0)
    }
    
    // MARK: - Metal Texture Safety Helper
    /// Converts a Metal-backed UIImage to CPU memory to prevent crashes
    private static func copyImageToCPUMemory(_ image: UIImage) -> UIImage {
        if let ciImage = image.ciImage {
            let context = CIContext(options: [.useSoftwareRenderer: false])
            if let cgImage = context.createCGImage(ciImage, from: ciImage.extent) {
                return UIImage(cgImage: cgImage, scale: image.scale, orientation: image.imageOrientation)
            }
        }
        
        if let cgImage = image.cgImage {
            if let copied = cgImage.copy() {
                return UIImage(cgImage: copied, scale: image.scale, orientation: image.imageOrientation)
            }
            
            let ciImage = CIImage(cgImage: cgImage)
            let context = CIContext(options: [.useSoftwareRenderer: false])
            if let cgImageCopy = context.createCGImage(ciImage, from: ciImage.extent) {
                return UIImage(cgImage: cgImageCopy, scale: image.scale, orientation: image.imageOrientation)
            }
        }
        
        print("⚠️ copyImageToCPUMemory: Returning original image (unable to create CPU copy)")
        return image
    }
}


// MARK: - Supporting Types
private extension Data {
    mutating func appendUInt16LE(_ value: UInt16) {
        var v = value.littleEndian
        Swift.withUnsafeBytes(of: &v) { rawBuffer in
            if let base = rawBuffer.baseAddress {
                append(base.assumingMemoryBound(to: UInt8.self), count: rawBuffer.count)
            }
        }
    }

    mutating func appendUInt32LE(_ value: UInt32) {
        var v = value.littleEndian
        Swift.withUnsafeBytes(of: &v) { rawBuffer in
            if let base = rawBuffer.baseAddress {
                append(base.assumingMemoryBound(to: UInt8.self), count: rawBuffer.count)
            }
        }
    }
}

private extension OutputStream {
    func write(_ data: Data) throws {
        try data.withUnsafeBytes { (rawBuffer: UnsafeRawBufferPointer) in
            guard let baseAddress = rawBuffer.baseAddress else { return }
            var bytesRemaining = rawBuffer.count
            var totalBytesWritten = 0
            while bytesRemaining > 0 {
                let written = self.write(baseAddress.advanced(by: totalBytesWritten).assumingMemoryBound(to: UInt8.self), maxLength: bytesRemaining)
                if written <= 0 {
                    throw MeshBakerError.exportFailed
                }
                bytesRemaining -= written
                totalBytesWritten += written
            }
        }
    }
}

fileprivate struct ZipEntry {
    let fileName: String
    let fileNameData: Data
    let data: Data
    let crc32: UInt32
    let lastModTime: UInt16
    let lastModDate: UInt16

    init(fileName: String, data: Data, modificationDate: Date) throws {
        guard let nameData = fileName.data(using: .utf8) else {
            throw MeshBakerError.exportFailed
        }
        self.fileName = fileName
        self.fileNameData = nameData
        self.data = data
        self.crc32 = ZipEntry.calculateCRC32(for: data)
        let dos = ZipEntry.dosDateTime(from: modificationDate)
        self.lastModTime = dos.time
        self.lastModDate = dos.date
    }

    func makeLocalFileHeader() -> Data {
        var header = Data()
        header.appendUInt32LE(0x04034B50)
        header.appendUInt16LE(20)
        header.appendUInt16LE(0)
        header.appendUInt16LE(0)
        header.appendUInt16LE(lastModTime)
        header.appendUInt16LE(lastModDate)
        header.appendUInt32LE(crc32)
        let size = UInt32(data.count)
        header.appendUInt32LE(size)
        header.appendUInt32LE(size)
        header.appendUInt16LE(UInt16(fileNameData.count))
        header.appendUInt16LE(0)
        header.append(fileNameData)
        return header
    }

    func makeCentralDirectoryHeader(localHeaderOffset: UInt32) -> Data {
        var header = Data()
        header.appendUInt32LE(0x02014B50)
        header.appendUInt16LE(20)
        header.appendUInt16LE(20)
        header.appendUInt16LE(0)
        header.appendUInt16LE(0)
        header.appendUInt16LE(lastModTime)
        header.appendUInt16LE(lastModDate)
        header.appendUInt32LE(crc32)
        let size = UInt32(data.count)
        header.appendUInt32LE(size)
        header.appendUInt32LE(size)
        header.appendUInt16LE(UInt16(fileNameData.count))
        header.appendUInt16LE(0)
        header.appendUInt16LE(0)
        header.appendUInt16LE(0)
        header.appendUInt16LE(0)
        header.appendUInt32LE(0)
        header.appendUInt32LE(localHeaderOffset)
        header.append(fileNameData)
        return header
    }

    static func makeEndOfCentralDirectoryRecord(entryCount: UInt16, centralDirectorySize: UInt32, centralDirectoryOffset: UInt32) -> Data {
        var record = Data()
        record.appendUInt32LE(0x06054B50)
        record.appendUInt16LE(0)
        record.appendUInt16LE(0)
        record.appendUInt16LE(entryCount)
        record.appendUInt16LE(entryCount)
        record.appendUInt32LE(centralDirectorySize)
        record.appendUInt32LE(centralDirectoryOffset)
        record.appendUInt16LE(0)
        return record
    }

    private static func dosDateTime(from date: Date) -> (time: UInt16, date: UInt16) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? TimeZone.current
        let components = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let year = max(1980, min(2107, components.year ?? 1980))
        let month = max(1, min(12, components.month ?? 1))
        let day = max(1, min(31, components.day ?? 1))
        let hour = max(0, min(23, components.hour ?? 0))
        let minute = max(0, min(59, components.minute ?? 0))
        let second = max(0, min(59, components.second ?? 0))

        let dosDate = UInt16(((year - 1980) << 9) | (month << 5) | day)
        let dosTime = UInt16((hour << 11) | (minute << 5) | (second / 2))
        return (dosTime, dosDate)
    }

    private static func calculateCRC32(for data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFFFFFF
        for byte in data {
            let index = Int((crc ^ UInt32(byte)) & 0xFF)
            crc = (crc >> 8) ^ crcTable[index]
        }
        return crc ^ 0xFFFFFFFF
    }

    private static let crcTable: [UInt32] = {
        (0..<256).map { i -> UInt32 in
            var crc = UInt32(i)
            for _ in 0..<8 {
                if crc & 1 != 0 {
                    crc = 0xEDB88320 ^ (crc >> 1)
                } else {
                    crc >>= 1
                }
            }
            return crc
        }
    }()
}
