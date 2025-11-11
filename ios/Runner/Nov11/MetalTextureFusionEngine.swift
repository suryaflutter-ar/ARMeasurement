//
//  MetalTextureFusionEngine.swift
//  LiDAR Live Texture Fusion - ULTRA-AGGRESSIVE ANTI-DRAGGING
//  ✅ PREVENTS texture dragging during fast scanning
//  ✅ Predictive motion handling - acts BEFORE dragging occurs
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
    
    // ✅ ULTRA-AGGRESSIVE FIX 1: Much lower motion thresholds
    private let motionThreshold: Float = 0.05  // Reduced from 0.12 - detect motion earlier
    private let extremeMotionThreshold: Float = 0.15  // Reduced from 0.25 - skip frames sooner
    
    // ✅ FIX 2: Shorter motion history for faster response
    private var motionHistory: [Float] = []
    private let motionHistorySize = 3  // Reduced from 5 for faster reaction
    
    // ✅ FIX 3: NO POSE SMOOTHING during any motion (it causes lag)
    private var previousRawPose: simd_float4x4?
    private var isInMotion: Bool = false
    
    // ✅ FIX 4: Current motion magnitude for shader
    private var currentMotionMagnitude: Float = 0.0
    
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
        previousRawPose = nil
        motionHistory.removeAll()
        currentMotionMagnitude = 0.0
        isInMotion = false
        clearAtlas()
    }

    func process(frame: ARFrame, anchors: [ARMeshAnchor]) {
        guard let cache = textureCache else { return }

        let cameraToWorld = frame.camera.transform
        let rawWorldToCamera = simd_inverse(cameraToWorld)
        
        // ✅ CRITICAL FIX 5: Instantaneous motion detection (no smoothing)
        var instantMotion: Float = 0.0
        var shouldSkipFrame = false
        
        if let prev = previousRawPose {
            instantMotion = calculateMotionDelta(from: prev, to: rawWorldToCamera)
            
            // Update motion history
            motionHistory.append(instantMotion)
            if motionHistory.count > motionHistorySize {
                motionHistory.removeFirst()
            }
            
            // Use INSTANT motion for immediate response (not averaged!)
            currentMotionMagnitude = instantMotion
            
            // ✅ ULTRA-AGGRESSIVE: Skip frames at lower threshold
            if instantMotion > extremeMotionThreshold {
                shouldSkipFrame = true
                isInMotion = true
                print("⚠️ ULTRA: Skipping frame - instant motion: \(instantMotion)")
            } else if instantMotion > motionThreshold {
                // Moderate motion - DRAMATICALLY reduce frame count
                frameCount = max(0, frameCount / 5)  // Even more aggressive
                isInMotion = true
                print("⚠️ ULTRA: Motion detected (\(instantMotion)) - aggressive reset")
            } else {
                // Motion is settling
                if isInMotion && instantMotion < motionThreshold * 0.5 {
                    isInMotion = false
                    print("✅ Motion settled - resuming normal operation")
                }
            }
        }
        
        previousRawPose = rawWorldToCamera
        
        // Skip if motion is too fast
        if shouldSkipFrame {
            return
        }
        
        // ✅ CRITICAL FIX 6: NO POSE SMOOTHING during motion (prevents lag)
        // Use raw pose for immediate, accurate projection
        let worldToCamera = rawWorldToCamera
        previousViewMatrix = worldToCamera

        // Camera texture
        let pixelBuffer = frame.capturedImage
        let frameWidth = CVPixelBufferGetWidth(pixelBuffer)
        let frameHeight = CVPixelBufferGetHeight(pixelBuffer)

        var cameraImage: MTLTexture?
        var metalTexture: CVMetalTexture?
        CVMetalTextureCacheCreateTextureFromImage(kCFAllocatorDefault, cache, pixelBuffer, nil,
                                                   .bgra8Unorm_srgb, frameWidth, frameHeight, 0, &metalTexture)
        if let mt = metalTexture { cameraImage = CVMetalTextureGetTexture(mt) }

        // Depth texture
        var depthImage: MTLTexture?
        var depthFlag: UInt32 = 0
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

        let depthSampleBuffer: CVPixelBuffer?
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

        let mergedMesh = MeshTextureBaker.mergeMeshAnchors(anchors)
        guard !mergedMesh.positions.isEmpty, !mergedMesh.indices.isEmpty else { return }

        let uvs = MeshTextureBaker.generateImprovedUVs(
            positions: mergedMesh.positions,
            indices: mergedMesh.indices,
            normals: mergedMesh.normals,
            atlasSize: atlasSize
        )
        guard uvs.count == mergedMesh.positions.count else { return }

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
        
        // ✅ CRITICAL FIX 7: Motion-aware depth tolerance
        // During motion, make tolerance MUCH stricter
        var depthTolerance: Float
        if isInMotion || currentMotionMagnitude > motionThreshold * 0.5 {
            depthTolerance = 0.015  // Ultra-strict during motion (1.5cm)
        } else {
            depthTolerance = 0.025  // Still strict when stationary (2.5cm)
        }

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

        // ✅ NEW: Pass motion magnitude to shader
        var motionMagnitude = currentMotionMagnitude

        // Set fragment uniforms
        encoder.setFragmentBytes(&intr, length: MemoryLayout<simd_float3x3>.stride, index: 0)
        encoder.setFragmentBytes(&viewMatrix, length: MemoryLayout<simd_float4x4>.stride, index: 1)
        encoder.setFragmentBytes(&frameRes, length: MemoryLayout<SIMD2<Float>>.stride, index: 2)
        encoder.setFragmentBytes(&frameCounter, length: MemoryLayout<UInt32>.stride, index: 3)
        encoder.setFragmentBytes(&depthFlag, length: MemoryLayout<UInt32>.stride, index: 4)
        encoder.setFragmentBytes(&depthTolerance, length: MemoryLayout<Float>.stride, index: 5)
        encoder.setFragmentBytes(&displayMatrix, length: MemoryLayout<simd_float3x3>.stride, index: 6)
        encoder.setFragmentBytes(&motionMagnitude, length: MemoryLayout<Float>.stride, index: 7)  // NEW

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
        // Translation delta
        let pa = SIMD3<Float>(a.columns.3.x, a.columns.3.y, a.columns.3.z)
        let pb = SIMD3<Float>(b.columns.3.x, b.columns.3.y, b.columns.3.z)
        let tDelta = simd_length(pb - pa)
        
        // Rotation delta
        let fa = -SIMD3<Float>(a.columns.2.x, a.columns.2.y, a.columns.2.z)
        let fb = -SIMD3<Float>(b.columns.2.x, b.columns.2.y, b.columns.2.z)
        let rDelta = 1.0 - simd_dot(simd_normalize(fa), simd_normalize(fb))
        
        // ✅ Weight rotation more heavily - rotation causes more apparent dragging
        return tDelta + rDelta * 0.5  // Increased from 0.3
    }

    private func captureSampleIfNeeded(from frame: ARFrame, depthMap: CVPixelBuffer?) {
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
    }
}
