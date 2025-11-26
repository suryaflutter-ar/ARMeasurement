//
//  USDZViewer.swift
//  Runner
//
//  USDZ Viewer for displaying Quick Scan exports
//

import Flutter
import UIKit
import SceneKit

// MARK: - USDZ Viewer Platform View Factory

class USDZViewerFactory: NSObject, FlutterPlatformViewFactory {
    private var messenger: FlutterBinaryMessenger
    
    init(messenger: FlutterBinaryMessenger) {
        self.messenger = messenger
        super.init()
    }
    
    func create(
        withFrame frame: CGRect,
        viewIdentifier viewId: Int64,
        arguments args: Any?
    ) -> FlutterPlatformView {
        return USDZViewer(
            frame: frame,
            viewIdentifier: viewId,
            arguments: args,
            binaryMessenger: messenger
        )
    }
    
    func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
        return FlutterStandardMessageCodec.sharedInstance()
    }
}

// MARK: - USDZ Viewer

class USDZViewer: NSObject, FlutterPlatformView {
    private var sceneView: SCNView
    private var scene: SCNScene?
    static var sharedScene: SCNScene?  // Public static for material customization
    static var originalMaterials: [SCNNode: [SCNMaterial]] = [:]
    
    init(
        frame: CGRect,
        viewIdentifier viewId: Int64,
        arguments args: Any?,
        binaryMessenger messenger: FlutterBinaryMessenger?
    ) {
        sceneView = SCNView(frame: frame)
        super.init()
        
        // Configure SceneView - Clear background with auto lighting
        sceneView.backgroundColor = .clear
        sceneView.autoenablesDefaultLighting = true  // Use SceneKit's default lighting
        sceneView.allowsCameraControl = true
        sceneView.showsStatistics = false
        sceneView.antialiasingMode = .multisampling4X
        
        // Make the view transparent
        sceneView.isOpaque = false
        
        // Parse arguments and load model
        if let argDict = args as? [String: Any],
           let filePath = argDict["usdzFilePath"] as? String {
            print("🎨 USDZViewer: Loading: \(filePath)")
            loadModel(filePath: filePath)
        }
    }
    
    func view() -> UIView {
        return sceneView
    }
    
    private func loadModel(filePath: String) {
        let fileURL = URL(fileURLWithPath: filePath)
        
        guard FileManager.default.fileExists(atPath: filePath) else {
            print("❌ USDZViewer: File not found")
            return
        }
        
        do {
            let loadedScene = try SCNScene(url: fileURL, options: [
                .checkConsistency: true,
                .convertToYUp: true,
                .createNormalsIfAbsent: true,
            ])
            
            scene = loadedScene
            USDZViewer.sharedScene = loadedScene  // Share scene for material customization
            sceneView.scene = loadedScene
            print("🎨 USDZViewer: Scene loaded and shared for material customization")
            
            // Store original materials
            USDZViewer.storeOriginalMaterials(scene: loadedScene)
            
            setupOptimalView(for: loadedScene)
            print("✅ USDZViewer: Model loaded")
            
        } catch {
            print("❌ USDZViewer: Error: \(error)")
        }
    }
    
    private static func storeOriginalMaterials(scene: SCNScene) {
        scene.rootNode.enumerateChildNodes { node, _ in
            if let geometry = node.geometry, !geometry.materials.isEmpty {
                originalMaterials[node] = geometry.materials
                print("🎨 Stored original materials for: \(node.name ?? "unnamed")")
            }
        }
    }
    
    private func setupOptimalView(for scene: SCNScene) {
        var minVec = SCNVector3(Float.infinity, Float.infinity, Float.infinity)
        var maxVec = SCNVector3(-Float.infinity, -Float.infinity, -Float.infinity)
        
        scene.rootNode.enumerateChildNodes { node, _ in
            let bbox = node.boundingBox
            minVec.x = min(minVec.x, bbox.min.x)
            minVec.y = min(minVec.y, bbox.min.y)
            minVec.z = min(minVec.z, bbox.min.z)
            maxVec.x = max(maxVec.x, bbox.max.x)
            maxVec.y = max(maxVec.y, bbox.max.y)
            maxVec.z = max(maxVec.z, bbox.max.z)
        }
        
        let center = SCNVector3(
            (minVec.x + maxVec.x) / 2,
            (minVec.y + maxVec.y) / 2,
            (minVec.z + maxVec.z) / 2
        )
        
        let size = SCNVector3(
            maxVec.x - minVec.x,
            maxVec.y - minVec.y,
            maxVec.z - minVec.z
        )
        
        let maxDim = max(size.x, max(size.y, size.z))
        let distance = maxDim * 2.5
        
        // Setup camera
        let cameraNode = SCNNode()
        cameraNode.camera = SCNCamera()
        cameraNode.camera?.automaticallyAdjustsZRange = true
        cameraNode.camera?.fieldOfView = 50
        
        cameraNode.position = SCNVector3(
            center.x + distance * 0.7,
            center.y + distance * 0.4,
            center.z + distance * 0.7
        )
        
        cameraNode.look(at: center)
        scene.rootNode.addChildNode(cameraNode)
        sceneView.pointOfView = cameraNode
        
        print("✅ USDZViewer: Camera configured - Using default SceneKit lighting")
    }
}

