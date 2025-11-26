//
//  RoomScannerController.swift
//  Runner
//
//  Optional room-scale LiDAR scanner pipeline designed to coexist with
//  the existing Normal (Live Fusion) and Advanced (Metal) flows.
//
//  The controller is intentionally self-contained so that it can be wired
//  up behind a feature flag without disturbing current behaviour.
//

import Foundation
import ARKit
import RealityKit
import Metal
import MetalKit
import simd
import UIKit
import Flutter

@available(iOS 13.0, *)
final class RoomScannerController: NSObject {

    // MARK: - Public API

    init(arSession: ARSession = ARSession(),
         arView: ARView?,
         methodChannel: FlutterMethodChannel?) {
        self.arSession = arSession
        self.arView = arView
        self.flutterChannel = methodChannel
        super.init()
        self.arSession.delegate = self
    }

    func setEventSink(_ sink: FlutterEventSink?) {
        eventSink = sink
    }

    func startRoomScan() {
        guard ARWorldTrackingConfiguration.supportsSceneReconstruction(.meshWithClassification) else {
            sendError("LiDAR not available on this device")
            return
        }

        let configuration = ARWorldTrackingConfiguration()
        configuration.sceneReconstruction = .meshWithClassification
        configuration.planeDetection = [.horizontal, .vertical]
        
        if #available(iOS 14.0, *) {
            if ARWorldTrackingConfiguration.supportsFrameSemantics(.sceneDepth) {
                configuration.frameSemantics.insert(.sceneDepth)
            }
            if ARWorldTrackingConfiguration.supportsFrameSemantics(.smoothedSceneDepth) {
                configuration.frameSemantics.insert(.smoothedSceneDepth)
            }
        }
        
        if #available(iOS 13.4, *) {
            let availableFormats = ARWorldTrackingConfiguration.supportedVideoFormats
            if let preferred = availableFormats.sorted(by: { lhs, rhs in
                lhs.imageResolution.width * lhs.imageResolution.height >
                rhs.imageResolution.width * rhs.imageResolution.height
            }).first {
                configuration.videoFormat = preferred
                print("✅ RoomScannerController: using video format \(preferred.imageResolution)")
            }
        }

        configuration.environmentTexturing = .automatic
        configuration.isLightEstimationEnabled = true

        // Reset tracking for a new scan
        arSession.run(configuration, options: [.resetTracking, .removeExistingAnchors])

        isScanning = true
        scanStartTime = Date()
        meshAnchors.removeAll()
        textureFrames.removeAll()
        totalVertices = 0
        totalFaces = 0
        roomBounds = nil

        sendEvent([
            "type": "scanStarted",
            "timestamp": Date().timeIntervalSince1970
        ])

        print("🚀 RoomScannerController: room scan started")
    }

    func stopRoomScan() {
        guard isScanning else { return }
        isScanning = false
        arSession.pause()

        sendEvent([
            "type": "scanStopped",
            "timestamp": Date().timeIntervalSince1970,
            "totalVertices": totalVertices,
            "totalFaces": totalFaces,
            "duration": scanStartTime.map { Date().timeIntervalSince($0) } ?? 0,
            "capturedFrames": textureFrames.count
        ])

        print("⏹️ RoomScannerController: room scan stopped")
    }

    func pauseRoomScan() {
        arSession.pause()
        sendEvent(["type": "scanPaused"])
    }

    func resumeRoomScan() {
        guard let configuration = arSession.configuration as? ARWorldTrackingConfiguration else { return }
        arSession.run(configuration, options: [])
        sendEvent(["type": "scanResumed"])
    }

    func clearRoomScan() {
        meshAnchors.removeAll()
        textureFrames.removeAll()
        totalVertices = 0
        totalFaces = 0
        roomBounds = nil

        sendEvent(["type": "scanCleared"])
        print("🗑️ RoomScannerController: cleared cached scan data")
    }

    func exportRoomMesh(format: String, includeTexture: Bool,
                        completion: @escaping (Result<String, Error>) -> Void) {
        guard !meshAnchors.isEmpty else {
            completion(.failure(RoomScannerError.noMeshData))
            return
        }

        sendEvent(["type": "exportStarted", "format": format])

        meshQueue.async { [weak self] in
            guard let self else { return }
            do {
                let combinedMesh = try self.combineMeshAnchors(Array(self.meshAnchors.values))
                var textureImage: UIImage?

                if includeTexture {
                    self.sendEvent([
                        "type": "exportProgress",
                        "stage": "Generating texture",
                        "progress": 0.35
                    ])
                    textureImage = try self.generateRoomTexture(mesh: combinedMesh)
                }

                self.sendEvent([
                    "type": "exportProgress",
                    "stage": "Writing file",
                    "progress": 0.7
                ])

                let outputPath: String
                switch format.lowercased() {
                case "usdz":
                    outputPath = try self.exportAsUSDZ(mesh: combinedMesh, texture: textureImage)
                case "obj":
                    outputPath = try self.exportAsOBJ(mesh: combinedMesh, texture: textureImage)
                case "ply":
                    outputPath = try self.exportAsPLY(mesh: combinedMesh, includeColor: includeTexture)
                default:
                    throw RoomScannerError.unsupportedFormat(format)
                }

                self.sendEvent([
                    "type": "exportCompleted",
                    "path": outputPath,
                    "format": format,
                    "vertices": self.totalVertices,
                    "faces": self.totalFaces
                ])

                completion(.success(outputPath))
            } catch {
                self.sendEvent([
                    "type": "error",
                    "message": error.localizedDescription
                ])
                completion(.failure(error))
            }
        }
    }

    func getRoomStatistics() -> [String: Any] {
        var bounds: [String: [Float]] = [:]
        if let roomBounds {
            bounds = [
                "min": [roomBounds.min.x, roomBounds.min.y, roomBounds.min.z],
                "max": [roomBounds.max.x, roomBounds.max.y, roomBounds.max.z]
            ]
        }

        return [
            "isScanning": isScanning,
            "totalVertices": totalVertices,
            "totalFaces": totalFaces,
            "meshCount": meshAnchors.count,
            "capturedFrames": textureFrames.count,
            "scanDuration": scanStartTime.map { Date().timeIntervalSince($0) } ?? 0,
            "roomBounds": bounds
        ]
    }

    // MARK: - Private stored properties

    private let arSession: ARSession
    private weak var arView: ARView?
    private weak var flutterChannel: FlutterMethodChannel?
    private var eventSink: FlutterEventSink?

    private var meshAnchors: [UUID: ARMeshAnchor] = [:]

    private var isScanning = false
    private var scanStartTime: Date?
    private var totalVertices: Int = 0
    private var totalFaces: Int = 0
    var roomBounds: (min: SIMD3<Float>, max: SIMD3<Float>)?

    var textureFrames: [CapturedFrame] = []
    private let maxTextureFrames = 300
    private var frameCaptureCadence = 0
    private let captureDistanceThreshold: Float = 0.15

    private var lastMeshUpdateTime = Date(timeIntervalSince1970: 0)
    private let meshUpdateThrottle: TimeInterval = 0.1

    private let meshQueue = DispatchQueue(label: "com.ar_measurement.roomscanner.mesh",
                                          qos: .userInitiated)

    // MARK: - Helpers

    private func sendEvent(_ payload: [String: Any]) {
        DispatchQueue.main.async { [weak self] in
            self?.eventSink?(payload)
        }
    }

    private func sendError(_ message: String) {
        sendEvent(["type": "error", "message": message])
    }
}

// MARK: - ARSessionDelegate

@available(iOS 13.0, *)
extension RoomScannerController: ARSessionDelegate {

    func session(_ session: ARSession, didAdd anchors: [ARAnchor]) {
        for anchor in anchors.compactMap({ $0 as? ARMeshAnchor }) {
            processMeshAnchor(anchor, isNew: true)
        }
    }

    func session(_ session: ARSession, didUpdate anchors: [ARAnchor]) {
        for anchor in anchors.compactMap({ $0 as? ARMeshAnchor }) {
            processMeshAnchor(anchor, isNew: false)
        }
    }

    func session(_ session: ARSession, didRemove anchors: [ARAnchor]) {
        for anchor in anchors.compactMap({ $0 as? ARMeshAnchor }) {
            meshAnchors.removeValue(forKey: anchor.identifier)
        }
    }

    func session(_ session: ARSession, didUpdate frame: ARFrame) {
        guard isScanning else { return }

        if shouldCaptureTextureFrame(frame: frame) {
            captureTextureFrame(frame)
        }

        let now = Date()
        guard now.timeIntervalSince(lastMeshUpdateTime) >= meshUpdateThrottle else { return }
        lastMeshUpdateTime = now

        sendEvent([
            "type": "meshUpdate",
            "totalVertices": totalVertices,
            "totalFaces": totalFaces,
            "meshCount": meshAnchors.count,
            "capturedFrames": textureFrames.count,
            "timestamp": frame.timestamp
        ])
    }

    private func processMeshAnchor(_ meshAnchor: ARMeshAnchor, isNew: Bool) {
        meshAnchors[meshAnchor.identifier] = meshAnchor
        
        if isNew {
            totalVertices += meshAnchor.geometry.vertices.count
            totalFaces += meshAnchor.geometry.faces.count
        } else {
            totalVertices = meshAnchors.values.reduce(into: 0) { $0 += $1.geometry.vertices.count }
            totalFaces = meshAnchors.values.reduce(into: 0) { $0 += $1.geometry.faces.count }
        }
        
        updateRoomBounds(meshAnchor: meshAnchor)
    }
}

// MARK: - Texture capture

@available(iOS 13.0, *)
private extension RoomScannerController {

    func shouldCaptureTextureFrame(frame: ARFrame) -> Bool {
        guard textureFrames.count < maxTextureFrames else { return false }
        frameCaptureCadence += 1

        let cameraTransform = frame.camera.transform
        let cameraPosition = SIMD3<Float>(cameraTransform.columns.3.x,
                                          cameraTransform.columns.3.y,
                                          cameraTransform.columns.3.z)

        if let lastFrame = textureFrames.last {
            let distance = simd_distance(cameraPosition, lastFrame.cameraPosition)
            if distance < captureDistanceThreshold {
                return false
            }
        }

        if frameCaptureCadence < 3 {
            return false
        }

        frameCaptureCadence = 0
        return true
    }

    func captureTextureFrame(_ frame: ARFrame) {
        let cameraTransform = frame.camera.transform
        let cameraPosition = SIMD3<Float>(cameraTransform.columns.3.x,
                                          cameraTransform.columns.3.y,
                                          cameraTransform.columns.3.z)

        let captured = CapturedFrame(image: frame.capturedImage,
                                     cameraTransform: cameraTransform,
                                     cameraIntrinsics: frame.camera.intrinsics,
                                     cameraPosition: cameraPosition,
                                     timestamp: frame.timestamp)

        textureFrames.append(captured)
    }

    func updateRoomBounds(meshAnchor: ARMeshAnchor) {
        guard #available(iOS 13.4, *) else { return }
        
        let transform = meshAnchor.transform
        let vertices = meshAnchor.geometry.vertices
        let count = vertices.count
        guard count > 0 else { return }
        
        let buffer = vertices.buffer
        let stride = vertices.stride
        let offset = vertices.offset
        let baseAddress = buffer.contents().advanced(by: offset)
        
        for index in 0..<count {
            let elementAddress = baseAddress.advanced(by: index * stride)
            let floatPtr = elementAddress.assumingMemoryBound(to: Float.self)
            let localVertex = SIMD3<Float>(floatPtr[0], floatPtr[1], floatPtr[2])
            let worldVertex = transform * SIMD4<Float>(localVertex.x, localVertex.y, localVertex.z, 1.0)
            let position = SIMD3<Float>(worldVertex.x, worldVertex.y, worldVertex.z)
            
            if let bounds = roomBounds {
                roomBounds = (
                    min: SIMD3<Float>(min(bounds.min.x, position.x),
                                      min(bounds.min.y, position.y),
                                      min(bounds.min.z, position.z)),
                    max: SIMD3<Float>(max(bounds.max.x, position.x),
                                      max(bounds.max.y, position.y),
                                      max(bounds.max.z, position.z))
                )
            } else {
                roomBounds = (min: position, max: position)
            }
        }
    }
}

// MARK: - Models

struct CapturedFrame {
    let image: CVPixelBuffer
    let cameraTransform: simd_float4x4
    let cameraIntrinsics: simd_float3x3
    let cameraPosition: SIMD3<Float>
    let timestamp: TimeInterval
}

struct CombinedMesh {
    var vertices: [SIMD3<Float>]
    var normals: [SIMD3<Float>]
    var uvCoordinates: [SIMD2<Float>]
    var faces: [UInt32]
    var classification: [ARMeshClassification]
}

enum RoomScannerError: LocalizedError {
    case noMeshData
    case unsupportedFormat(String)
    case textureGenerationFailed

    var errorDescription: String? {
        switch self {
        case .noMeshData:
            return "No mesh data available. Please run a scan first."
        case .unsupportedFormat(let format):
            return "Unsupported export format: \(format)"
        case .textureGenerationFailed:
            return "Failed to generate texture atlas."
        }
    }
}


