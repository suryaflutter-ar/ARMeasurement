//
//  MetalTextureFusionEngine.swift
//  LiDAR Live Texture Fusion - FINAL CORRECTED VERSION
//  ✅ Fixes texture dragging when moving iPad during scanning
//  ✅ Uses existing MeshTextureBaker methods
//  ✅ iOS 14.0+ compatibility
//

import Foundation
import Metal
import MetalKit
import ARKit
import simd
import UIKit
import CoreImage

final class MetalTextureFusionEngine {

    private struct FusionVertex {
        var world: SIMD3<Float>
        var uv: SIMD2<Float>
    }

    private let device: MTLDevice
    private let commandQueue: MTLCommandQueue
    private let pipelineState: MTLRenderPipelineState
    private let vertexDescriptor: MTLVertexDescriptor
    private let samplerState: MTLSamplerState

    private var textureCache: CVMetalTextureCache?
    private var atlasTexture: MTLTexture
    private let atlasSize: Int
    private var frameCount: UInt32 = 0
    private var previousViewMatrix: simd_float4x4?
    
    // ✅ FIX 1: Balanced motion detection - allow accumulation during slow/stationary scanning
    private let motionThreshold: Float = 0.08  // Increased to allow accumulation during slow movement
    private let extremeMotionThreshold: Float = 0.15  // Only skip truly fast motion
    
    // Motion tracking with larger buffer for better smoothing
    private var motionHistory: [Float] = []
    private let motionHistorySize = 5  // Increased for better averaging
    
    // ✅ FIX 2: Reduce pose smoothing to prevent lag
    private var poseHistory: [simd_float4x4] = []
    private let poseHistorySize = 2  // Minimal smoothing
    
    private var lastStableFrame: UInt32 = 0
    private let stabilityThreshold: UInt32 = 2  // Reduced from 10 - allow accumulation much sooner
    
    private var angularVelocity: Float = 0.0
    private let angularThreshold: Float = 0.015
    
    private let ciContext: CIContext
    private let colorSpace = CGColorSpaceCreateDeviceRGB()
    private(set) var capturedSamples: [CapturedFrameSample] = []
    private let maxCapturedSamples = 20

    init?() {
        guard let device = MTLCreateSystemDefaultDevice(),
              let commandQueue = device.makeCommandQueue() else {
            return nil
        }

        self.device = device
        self.commandQueue = commandQueue
        self.atlasSize = MeshTextureBaker.ATLAS_SIZE
        self.ciContext = CIContext(mtlDevice: device, options: [
            CIContextOption.useSoftwareRenderer: false,
            CIContextOption.cacheIntermediates: true,
            CIContextOption.highQualityDownsample: true
        ])

        vertexDescriptor = MTLVertexDescriptor()
        vertexDescriptor.attributes[0].bufferIndex = 0
        vertexDescriptor.attributes[0].format = .float3
        vertexDescriptor.attributes[0].offset = 0
        vertexDescriptor.attributes[1].bufferIndex = 0
        vertexDescriptor.attributes[1].format = .float2
        vertexDescriptor.attributes[1].offset = MemoryLayout<SIMD3<Float>>.stride
        vertexDescriptor.layouts[0].stride = MemoryLayout<FusionVertex>.stride

        do {
            let library = try device.makeDefaultLibrary(bundle: .main)
            let pipelineDescriptor = MTLRenderPipelineDescriptor()
            pipelineDescriptor.vertexFunction = library.makeFunction(name: "fusion_vertex")
            pipelineDescriptor.fragmentFunction = library.makeFunction(name: "fusion_fragment")
            pipelineDescriptor.vertexDescriptor = vertexDescriptor
            pipelineDescriptor.colorAttachments[0].pixelFormat = .bgra8Unorm_srgb

            pipelineDescriptor.colorAttachments[0].isBlendingEnabled = true
            pipelineDescriptor.colorAttachments[0].sourceRGBBlendFactor = .sourceAlpha
            pipelineDescriptor.colorAttachments[0].sourceAlphaBlendFactor = .one
            pipelineDescriptor.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
            pipelineDescriptor.colorAttachments[0].destinationAlphaBlendFactor = .one

            pipelineState = try device.makeRenderPipelineState(descriptor: pipelineDescriptor)
        } catch {
            print("❌ MetalTextureFusionEngine: Failed pipeline → \(error)")
            return nil
        }

        let samplerDescriptor = MTLSamplerDescriptor()
        samplerDescriptor.minFilter = .linear
        samplerDescriptor.magFilter = .linear
        samplerDescriptor.mipFilter = .linear
        samplerDescriptor.sAddressMode = .clampToEdge
        samplerDescriptor.tAddressMode = .clampToEdge
        samplerDescriptor.maxAnisotropy = 8
        samplerDescriptor.normalizedCoordinates = true
        guard let samplerState = device.makeSamplerState(descriptor: samplerDescriptor) else {
            return nil
        }
        self.samplerState = samplerState

        // Atlas texture
        let atlasDescriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm_srgb,
            width: atlasSize,
            height: atlasSize,
            mipmapped: true
        )
        atlasDescriptor.usage = [.renderTarget, .shaderRead, .shaderWrite]
        atlasDescriptor.storageMode = .private
        guard let atlasTexture = device.makeTexture(descriptor: atlasDescriptor) else {
            return nil
        }
        atlasTexture.label = "LiDARFusionAtlas"
        self.atlasTexture = atlasTexture

        CVMetalTextureCacheCreate(nil, nil, device, nil, &textureCache)
        clearAtlas()
    }

    func start() {
        frameCount = 0
        capturedSamples.removeAll()
        previousViewMatrix = nil
        motionHistory.removeAll()
        poseHistory.removeAll()
        lastStableFrame = 0
        angularVelocity = 0.0
        clearAtlas()
    }

    func process(frame: ARFrame, anchors: [ARMeshAnchor]) {
        guard let cache = textureCache else { return }

        // Get camera transform
        let cameraToWorld = frame.camera.transform
        let rawWorldToCamera = simd_inverse(cameraToWorld)
        
        // ✅ FIX 5: Minimal pose smoothing to reduce lag
        poseHistory.append(rawWorldToCamera)
        if poseHistory.count > poseHistorySize {
            poseHistory.removeFirst()
        }
        
        let worldToCamera: simd_float4x4 = {
            guard poseHistory.count > 1 else { return rawWorldToCamera }
            return blendPose(rawWorldToCamera, poseHistory[poseHistory.count - 2], weight: 0.3)
        }()
        
        let motionEval = evaluateCameraMotion(current: worldToCamera)
        previousViewMatrix = worldToCamera
        
        switch motionEval.state {
        case .unstable:
            lastStableFrame = 0
            return  // Only skip during truly unstable motion
        case .settling:
            // ✅ FIX: Don't reset lastStableFrame or frameCount during settling
            // Allow accumulation to continue, just with stricter depth tolerance
            if lastStableFrame < stabilityThreshold {
                lastStableFrame = max(0, lastStableFrame - 1)  // Slight penalty but don't reset
            }
        case .stable:
            if lastStableFrame < stabilityThreshold {
                lastStableFrame += 1
            }
        }
        
        let stabilityRatio = min(1.0, Float(lastStableFrame) / Float(stabilityThreshold))
        if motionEval.state != .stable {
            angularVelocity *= 0.9
        } else {
            angularVelocity *= 0.7
        }

        // Camera texture
        let pixelBuffer = frame.capturedImage
        let frameWidth = CVPixelBufferGetWidth(pixelBuffer)
        let frameHeight = CVPixelBufferGetHeight(pixelBuffer)

        var cameraImage: MTLTexture?
        var metalTexture: CVMetalTexture?
        CVMetalTextureCacheCreateTextureFromImage(kCFAllocatorDefault, cache, pixelBuffer, nil,
                                                   .bgra8Unorm_srgb, frameWidth, frameHeight, 0, &metalTexture)
        if let mt = metalTexture { cameraImage = CVMetalTextureGetTexture(mt) }

        // Depth texture with iOS version compatibility
        var depthImage: MTLTexture?
        var depthFlag: UInt32 = 0
        let depthSampleBuffer: CVPixelBuffer?
        
        if #available(iOS 15.0, *) {
            if let depthData = frame.smoothedSceneDepth?.depthMap ?? frame.sceneDepth?.depthMap {
                var metalDepthTexture: CVMetalTexture?
                CVMetalTextureCacheCreateTextureFromImage(kCFAllocatorDefault, cache, depthData, nil,
                                                           .r32Float, CVPixelBufferGetWidth(depthData),
                                                           CVPixelBufferGetHeight(depthData), 0, &metalDepthTexture)
                if let mt = metalDepthTexture {
                    depthImage = CVMetalTextureGetTexture(mt)
                    depthFlag = 1
                }
            }
        } else if #available(iOS 14.0, *) {
            if let depthData = frame.sceneDepth?.depthMap {
                var metalDepthTexture: CVMetalTexture?
                CVMetalTextureCacheCreateTextureFromImage(kCFAllocatorDefault, cache, depthData, nil,
                                                           .r32Float, CVPixelBufferGetWidth(depthData),
                                                           CVPixelBufferGetHeight(depthData), 0, &metalDepthTexture)
                if let mt = metalDepthTexture {
                    depthImage = CVMetalTextureGetTexture(mt)
                    depthFlag = 1
                }
            }
        }

        // Get depth buffer for capture
        if depthImage != nil {
            if #available(iOS 14.0, *) {
                depthSampleBuffer = frame.sceneDepth?.depthMap
            } else {
                depthSampleBuffer = nil
            }
        } else {
            depthSampleBuffer = nil
        }
        
        captureSampleIfNeeded(from: frame, depthMap: depthSampleBuffer)

        // Use MeshTextureBaker's merge function
        let mergedMesh = MeshTextureBaker.mergeMeshAnchors(anchors)
        guard !mergedMesh.positions.isEmpty, !mergedMesh.indices.isEmpty else { return }

        // Generate UVs using MeshTextureBaker
        let uvs = MeshTextureBaker.generateImprovedUVs(
            positions: mergedMesh.positions,
            indices: mergedMesh.indices,
            normals: mergedMesh.normals,
            atlasSize: atlasSize
        )
        guard uvs.count == mergedMesh.positions.count else { return }

        // Create fusion vertices
        var fusionVertices = zip(mergedMesh.positions, uvs).map { FusionVertex(world: $0.0, uv: $0.1) }
        guard let vbuf = device.makeBuffer(bytes: &fusionVertices,
                                           length: MemoryLayout<FusionVertex>.stride * fusionVertices.count,
                                           options: .storageModeShared),
              let ibuf = device.makeBuffer(bytes: mergedMesh.indices,
                                           length: MemoryLayout<UInt32>.stride * mergedMesh.indices.count,
                                           options: .storageModeShared) else { return }

        // Render pass
        guard let commandBuffer = commandQueue.makeCommandBuffer() else { return }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = atlasTexture
        pass.colorAttachments[0].loadAction = frameCount == 0 ? .clear : .load
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)

        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.setRenderPipelineState(pipelineState)
        encoder.setVertexBuffer(vbuf, offset: 0, index: 0)
        if let cam = cameraImage { encoder.setFragmentTexture(cam, index: 0) }
        if let dep = depthImage { encoder.setFragmentTexture(dep, index: 1) }
        encoder.setFragmentSamplerState(samplerState, index: 0)

        // Intrinsics scaling
        var intr = frame.camera.intrinsics
        let refW = Float(frame.camera.imageResolution.width)
        let refH = Float(frame.camera.imageResolution.height)
        intr[0,0] *= Float(frameWidth) / refW
        intr[1,1] *= Float(frameHeight) / refH
        intr[0,2] *= Float(frameWidth) / refW
        intr[1,2] *= Float(frameHeight) / refH

        var viewMatrix = worldToCamera
        var frameRes = SIMD2<Float>(Float(frameWidth), Float(frameHeight))
        var frameCounter = frameCount
        
        // ✅ FIX 8: Stricter depth tolerance based on motion
        var depthTolerance: Float = motionEval.depthTolerance
        var motionInfo = SIMD4<Float>(
            motionEval.state == .stable ? 0.0 : 1.0,
            angularVelocity,
            stabilityRatio,
            motionEval.smoothedMotion
        )

        let orientation: UIInterfaceOrientation = {
            if Thread.isMainThread {
                return UIApplication.shared.connectedScenes
                    .compactMap { ($0 as? UIWindowScene)?.interfaceOrientation }
                    .first ?? .portrait
            } else {
                var result: UIInterfaceOrientation = .portrait
                DispatchQueue.main.sync(execute: {
                    result = UIApplication.shared.connectedScenes
                        .compactMap { ($0 as? UIWindowScene)?.interfaceOrientation }
                        .first ?? .portrait
                })
                return result
            }
        }()

        let displayTransform = frame.displayTransform(for: orientation, viewportSize: CGSize(width: frameWidth, height: frameHeight))
        var displayMatrix = simd_float3x3(
            SIMD3<Float>(Float(displayTransform.a), Float(displayTransform.c), Float(displayTransform.tx)),
            SIMD3<Float>(Float(displayTransform.b), Float(displayTransform.d), Float(displayTransform.ty)),
            SIMD3<Float>(0, 0, 1)
        )
        
        // Set fragment uniforms
        encoder.setFragmentBytes(&intr, length: MemoryLayout<simd_float3x3>.stride, index: 0)
        encoder.setFragmentBytes(&viewMatrix, length: MemoryLayout<simd_float4x4>.stride, index: 1)
        encoder.setFragmentBytes(&frameRes, length: MemoryLayout<SIMD2<Float>>.stride, index: 2)
        encoder.setFragmentBytes(&frameCounter, length: MemoryLayout<UInt32>.stride, index: 3)
        encoder.setFragmentBytes(&depthFlag, length: MemoryLayout<UInt32>.stride, index: 4)
        encoder.setFragmentBytes(&depthTolerance, length: MemoryLayout<Float>.stride, index: 5)
        encoder.setFragmentBytes(&displayMatrix, length: MemoryLayout<simd_float3x3>.stride, index: 6)
        encoder.setFragmentBytes(&motionInfo, length: MemoryLayout<SIMD4<Float>>.stride, index: 7)

        encoder.drawIndexedPrimitives(type: .triangle,
                                      indexCount: mergedMesh.indices.count,
                                      indexType: .uint32,
                                      indexBuffer: ibuf,
                                      indexBufferOffset: 0)
        encoder.endEncoding()

        if let blit = commandBuffer.makeBlitCommandEncoder() {
            blit.generateMipmaps(for: atlasTexture)
            blit.endEncoding()
        }

        commandBuffer.commit()
        frameCount += 1
    }

    func snapshot() -> UIImage? {
        guard frameCount > 0 else { return nil }
        let width = atlasTexture.width
        let height = atlasTexture.height
        let bytesPerRow = width * 4
        let byteCount = bytesPerRow * height

        guard let buffer = device.makeBuffer(length: byteCount, options: .storageModeShared),
              let cmd = commandQueue.makeCommandBuffer(),
              let blit = cmd.makeBlitCommandEncoder() else { return nil }

        blit.copy(from: atlasTexture,
                  sourceSlice: 0,
                  sourceLevel: 0,
                  sourceOrigin: MTLOrigin(),
                  sourceSize: MTLSize(width: width, height: height, depth: 1),
                  to: buffer,
                  destinationOffset: 0,
                  destinationBytesPerRow: bytesPerRow,
                  destinationBytesPerImage: byteCount)
        blit.endEncoding()

        cmd.commit()
        cmd.waitUntilCompleted()

        let data = Data(bytes: buffer.contents(), count: byteCount)
        guard let provider = CGDataProvider(data: data as CFData),
              let cgImage = CGImage(width: width,
                                    height: height,
                                    bitsPerComponent: 8,
                                    bitsPerPixel: 32,
                                    bytesPerRow: bytesPerRow,
                                    space: CGColorSpaceCreateDeviceRGB(),
                                    bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                                    provider: provider,
                                    decode: nil,
                                    shouldInterpolate: true,
                                    intent: .defaultIntent)
        else { return nil }
        return UIImage(cgImage: cgImage)
    }

    private func calculateMotionDelta(from a: simd_float4x4, to b: simd_float4x4) -> Float {
        let pa = SIMD3<Float>(a.columns.3.x, a.columns.3.y, a.columns.3.z)
        let pb = SIMD3<Float>(b.columns.3.x, b.columns.3.y, b.columns.3.z)
        let tDelta = simd_length(pb - pa)
        
        let fa = -SIMD3<Float>(a.columns.2.x, a.columns.2.y, a.columns.2.z)
        let fb = -SIMD3<Float>(b.columns.2.x, b.columns.2.y, b.columns.2.z)
        let rDelta = 1.0 - simd_dot(simd_normalize(fa), simd_normalize(fb))
        
        // ✅ FIX 10: Track angular velocity separately
        angularVelocity = rDelta
        
        // Weight rotation more heavily to detect turns
         return tDelta + rDelta * 0.6
    }

    private func calculateSmoothedPose() -> simd_float4x4 {
        guard !poseHistory.isEmpty else { return previousViewMatrix ?? matrix_identity_float4x4 }
        if poseHistory.count == 1 { return poseHistory[0] }
        
        return blendPose(poseHistory.last!, poseHistory[poseHistory.count - 2], weight: 0.3)
    }

    private func blendPose(_ current: simd_float4x4, _ previous: simd_float4x4, weight: Float) -> simd_float4x4 {
        let clamped = max(0.0, min(weight, 1.0))
        var result = current
        result.columns.0 = simd_mix(previous.columns.0, current.columns.0, SIMD4<Float>(repeating: clamped))
        result.columns.1 = simd_mix(previous.columns.1, current.columns.1, SIMD4<Float>(repeating: clamped))
        result.columns.2 = simd_mix(previous.columns.2, current.columns.2, SIMD4<Float>(repeating: clamped))
        let translation = simd_mix(
            SIMD3<Float>(previous.columns.3.x, previous.columns.3.y, previous.columns.3.z),
            SIMD3<Float>(current.columns.3.x, current.columns.3.y, current.columns.3.z),
            SIMD3<Float>(repeating: clamped)
        )
        result.columns.3 = SIMD4<Float>(translation.x, translation.y, translation.z, 1.0)
        return result
    }

    private enum MotionState {
        case unstable
        case settling
        case stable
    }
    
    private struct MotionEvaluation {
        let state: MotionState
        let depthTolerance: Float
        let smoothedMotion: Float
    }
    
    private func evaluateCameraMotion(current: simd_float4x4) -> MotionEvaluation {
        guard let prev = previousViewMatrix else {
            // ✅ FIX: Start as stable on first frame to allow immediate accumulation
            return MotionEvaluation(state: .stable, depthTolerance: 0.03, smoothedMotion: 0.0)
        }

        let motionDelta = calculateMotionDelta(from: prev, to: current)
        motionHistory.append(motionDelta)
        if motionHistory.count > motionHistorySize {
            motionHistory.removeFirst()
        }

        let smoothedMotion = motionHistory.reduce(0, +) / Float(motionHistory.count)
        let maxMotion = motionHistory.max() ?? smoothedMotion

        // ✅ FIX: Only mark as unstable for truly extreme motion
        if maxMotion > extremeMotionThreshold || smoothedMotion > extremeMotionThreshold * 0.9 {
            return MotionEvaluation(state: .unstable, depthTolerance: 0.015, smoothedMotion: smoothedMotion)
        }

        // ✅ FIX: More lenient settling threshold - allow accumulation during slow movement
        if smoothedMotion > motionThreshold || angularVelocity > angularThreshold * 1.5 {
            let tolerance = max(0.02, 0.03 - smoothedMotion * 0.05)
            return MotionEvaluation(state: .settling, depthTolerance: tolerance, smoothedMotion: smoothedMotion)
        }

        // ✅ FIX: Stable state - use reasonable tolerance for good accumulation
        let adaptiveTolerance = max(0.025, 0.035 - smoothedMotion * 0.01)
        return MotionEvaluation(state: .stable, depthTolerance: adaptiveTolerance, smoothedMotion: smoothedMotion)
    }

    private func captureSampleIfNeeded(from frame: ARFrame, depthMap: CVPixelBuffer?) {
        if lastStableFrame < stabilityThreshold / 2 { return }
        
        if capturedSamples.count >= maxCapturedSamples && frameCount % 2 != 0 { return }

        let pixelBuffer = frame.capturedImage
        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)
        var colorBuffer: CVPixelBuffer?
        let attrs: [CFString: Any] = [
            kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary,
            kCVPixelBufferMetalCompatibilityKey: kCFBooleanTrue as Any
        ]
        CVPixelBufferCreate(kCFAllocatorDefault, width, height, kCVPixelFormatType_32BGRA, attrs as CFDictionary, &colorBuffer)
        guard let cb = colorBuffer else { return }

        let ci = CIImage(cvPixelBuffer: pixelBuffer)
        ciContext.render(ci, to: cb, bounds: ci.extent, colorSpace: colorSpace)

        let sample = CapturedFrameSample(
            transform: frame.camera.transform,
            intrinsics: frame.camera.intrinsics,
            capturedImage: cb,
            sceneDepthMap: depthMap,
            timestamp: frame.timestamp
        )
        capturedSamples.append(sample)
        if capturedSamples.count > maxCapturedSamples { capturedSamples.removeFirst() }
    }

    private func clearAtlas() {
        guard let cmd = commandQueue.makeCommandBuffer() else { return }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = atlasTexture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        if let enc = cmd.makeRenderCommandEncoder(descriptor: pass) { enc.endEncoding() }
        cmd.commit()
        cmd.waitUntilCompleted()
        frameCount = 0
        lastStableFrame = 0
    }
}
