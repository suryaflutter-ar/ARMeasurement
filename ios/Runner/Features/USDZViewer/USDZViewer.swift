//
//  USDZViewer.swift
//  Runner
//
//  USDZ Viewer for displaying Quick Scan exports
//

import Flutter
import UIKit
import SceneKit
import RealityKit
import Combine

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

class USDZViewer: NSObject, FlutterPlatformView, UIGestureRecognizerDelegate {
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
        // Use SceneKit's built‑in camera controls for full viewer:
        // pinch to zoom, one‑finger rotate, two‑finger pan.
        sceneView.allowsCameraControl = true
        sceneView.showsStatistics = false
        sceneView.antialiasingMode = .multisampling4X
        
        // Make the view transparent
        sceneView.isOpaque = false
        
        // Parse arguments and load model
        if let argDict = args as? [String: Any],
           let filePath = argDict["usdzFilePath"] as? String {
            print("🎨 USDZViewer: Loading: \(filePath)")
            
            // Parse zoomFactor - handle both Double and NSNumber
            var zoomFactor: Double = 1.0
            if let zoom = argDict["zoomFactor"] as? Double {
                zoomFactor = zoom
            } else if let zoom = argDict["zoomFactor"] as? NSNumber {
                zoomFactor = zoom.doubleValue
            }
            print("🎨 USDZViewer: Zoom factor received: \(zoomFactor)")
            
            loadModel(filePath: filePath, zoomFactor: zoomFactor)
        }
    }
    
    func view() -> UIView {
        return sceneView
    }
    
    private var lastPanLocation: CGPoint = .zero
    private var rotationY: Float = 0
    private var rotationX: Float = 0
    private var modelCenter: SCNVector3 = SCNVector3Zero
    
    private func setupRotationOnlyGesture() {
        // Explicitly block pinch gestures (zoom) - add first to intercept
        let pinchGesture = UIPinchGestureRecognizer(target: self, action: #selector(handlePinch(_:)))
        pinchGesture.delegate = self
        sceneView.addGestureRecognizer(pinchGesture)
        
        // Block two-finger pan gestures
        let twoFingerPan = UIPanGestureRecognizer(target: self, action: #selector(handleTwoFingerPan(_:)))
        twoFingerPan.minimumNumberOfTouches = 2
        twoFingerPan.maximumNumberOfTouches = 2
        twoFingerPan.delegate = self
        sceneView.addGestureRecognizer(twoFingerPan)
        
        // Add pan gesture for rotation only (one finger drag) - add last
        let panGesture = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        panGesture.maximumNumberOfTouches = 1  // Only single finger - prevents pinch/zoom
        panGesture.delegate = self
        sceneView.addGestureRecognizer(panGesture)
    }
    
    @objc private func handlePinch(_ gesture: UIPinchGestureRecognizer) {
        // Do nothing - block pinch-to-zoom completely
    }
    
    @objc private func handleTwoFingerPan(_ gesture: UIPanGestureRecognizer) {
        // Do nothing - block two-finger panning completely
    }
    
    // MARK: - UIGestureRecognizerDelegate
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        // Don't allow simultaneous gestures
        return false
    }
    
    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        // Block pinch and two-finger gestures completely
        if gestureRecognizer is UIPinchGestureRecognizer {
            return false
        }
        if let panGesture = gestureRecognizer as? UIPanGestureRecognizer,
           panGesture.minimumNumberOfTouches == 2 {
            return false
        }
        // Allow single-finger pan
        return true
    }
    
    @objc private func handlePan(_ gesture: UIPanGestureRecognizer) {
        guard let cameraNode = sceneView.pointOfView else { return }
        
        switch gesture.state {
        case .began:
            lastPanLocation = gesture.location(in: sceneView)
            
        case .changed:
            let currentLocation = gesture.location(in: sceneView)
            let deltaX = Float(currentLocation.x - lastPanLocation.x) * 0.01
            let deltaY = Float(currentLocation.y - lastPanLocation.y) * 0.01
            
            // Rotate around Y axis (horizontal rotation)
            rotationY += deltaX
            
            // Rotate around X axis (vertical rotation) - limited to prevent flipping
            rotationX += deltaY
            rotationX = max(-Float.pi / 3, min(Float.pi / 3, rotationX))
            
            // Get current camera position relative to center
            let currentPosition = cameraNode.position
            let relativePos = SCNVector3(
                currentPosition.x - modelCenter.x,
                currentPosition.y - modelCenter.y,
                currentPosition.z - modelCenter.z
            )
            
            // Calculate distance from center
            let distance = sqrt(relativePos.x * relativePos.x + relativePos.y * relativePos.y + relativePos.z * relativePos.z)
            
            // Calculate new position based on rotation
            let newX = modelCenter.x + distance * sin(rotationY) * cos(rotationX)
            let newY = modelCenter.y + distance * sin(rotationX)
            let newZ = modelCenter.z + distance * cos(rotationY) * cos(rotationX)
            
            cameraNode.position = SCNVector3(newX, newY, newZ)
            cameraNode.look(at: modelCenter)
            
            lastPanLocation = currentLocation
            
        default:
            break
        }
    }
    
    private func loadModel(filePath: String, zoomFactor: Double = 1.0) {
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
            
            setupOptimalView(for: loadedScene, zoomFactor: zoomFactor)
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
    
    private func setupOptimalView(for scene: SCNScene, zoomFactor: Double = 1.0) {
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
        
        print("🎨 USDZViewer: Original model dimensions - maxDim: \(maxDim), zoomFactor: \(zoomFactor)")
        
        // Scale the model itself for zoom effect - this makes it appear larger
        let scaleFactor = Float(zoomFactor)
        scene.rootNode.scale = SCNVector3(scaleFactor, scaleFactor, scaleFactor)
        
        // Recalculate center and size after scaling
        let scaledCenter = SCNVector3(
            center.x * scaleFactor,
            center.y * scaleFactor,
            center.z * scaleFactor
        )
        let scaledMaxDim = maxDim * scaleFactor
        
        print("🎨 USDZViewer: Scaled dimensions - scaledMaxDim: \(scaledMaxDim), scaleFactor: \(scaleFactor)")
        
        // For card previews, use a closer camera distance
        // Higher zoomFactor = scale model larger AND move camera closer
        // Use a more moderate approach - scale the model but keep camera at reasonable distance
        let baseDistance = scaledMaxDim * 1.5  // Moderate distance - 1.5x the scaled dimension
        let distance = baseDistance / Float(zoomFactor)
        
        print("🎨 USDZViewer: Camera setup - baseDistance: \(baseDistance), zoomFactor: \(zoomFactor), final distance: \(distance)")
        
        // Setup camera
        let cameraNode = SCNNode()
        cameraNode.camera = SCNCamera()
        cameraNode.camera?.automaticallyAdjustsZRange = true
        // Reduce field of view significantly for more zoom effect
        let fov = max(20.0, 60.0 / zoomFactor)  // Wider FOV range, minimum 20 degrees
        cameraNode.camera?.fieldOfView = CGFloat(fov)
        
        print("🎨 USDZViewer: Camera FOV: \(fov)")
        
        cameraNode.position = SCNVector3(
            scaledCenter.x + distance * 0.6,
            scaledCenter.y + distance * 0.4,
            scaledCenter.z + distance * 0.6
        )
        
        cameraNode.look(at: scaledCenter)
        scene.rootNode.addChildNode(cameraNode)
        sceneView.pointOfView = cameraNode
        
        // Store model center for rotation calculations
        modelCenter = scaledCenter
        
        // Initialize rotation values based on initial camera position
        let relativePos = SCNVector3(
            cameraNode.position.x - scaledCenter.x,
            cameraNode.position.y - scaledCenter.y,
            cameraNode.position.z - scaledCenter.z
        )
        rotationY = atan2(relativePos.x, relativePos.z)
        rotationX = atan2(relativePos.y, sqrt(relativePos.x * relativePos.x + relativePos.z * relativePos.z))
        
        print("✅ USDZViewer: Camera configured with zoom factor: \(zoomFactor), FOV: \(fov) - Using default SceneKit lighting")
    }
}

// MARK: - USDZ URL Viewer Platform View Factory (SceneKit-based with URL loading)

class USDZURLViewerFactory: NSObject, FlutterPlatformViewFactory {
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
        return USDZURLViewer(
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

// MARK: - USDZ URL Viewer (SceneKit-based with URL downloading and caching)
// Uses same SceneKit approach as USDZViewer for consistent controls

class USDZURLViewer: NSObject, FlutterPlatformView {
    private var sceneView: SCNView
    private var scene: SCNScene?
    private var containerView: UIView
    private var loadingIndicator: UIActivityIndicatorView?
    private var errorLabel: UILabel?

    init(
        frame: CGRect,
        viewIdentifier viewId: Int64,
        arguments args: Any?,
        binaryMessenger messenger: FlutterBinaryMessenger?
    ) {
        containerView = UIView(frame: frame)
        containerView.backgroundColor = .clear

        sceneView = SCNView(frame: frame)
        super.init()

        // Configure SceneView - same as USDZViewer for consistent controls
        sceneView.backgroundColor = .clear
        sceneView.autoenablesDefaultLighting = true
        sceneView.allowsCameraControl = true  // Built-in: pinch zoom, rotate, pan
        sceneView.showsStatistics = false
        sceneView.antialiasingMode = .multisampling4X
        sceneView.isOpaque = false

        containerView.addSubview(sceneView)
        sceneView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            sceneView.topAnchor.constraint(equalTo: containerView.topAnchor),
            sceneView.bottomAnchor.constraint(equalTo: containerView.bottomAnchor),
            sceneView.leadingAnchor.constraint(equalTo: containerView.leadingAnchor),
            sceneView.trailingAnchor.constraint(equalTo: containerView.trailingAnchor)
        ])

        // Setup loading indicator
        setupLoadingIndicator()

        // Parse arguments and load model
        if let argDict = args as? [String: Any] {
            // Parse zoomFactor
            var zoomFactor: Double = 1.0
            if let zoom = argDict["zoomFactor"] as? Double {
                zoomFactor = zoom
            } else if let zoom = argDict["zoomFactor"] as? NSNumber {
                zoomFactor = zoom.doubleValue
            }

            // Check for URL first, then fall back to file path
            if let urlString = argDict["usdzUrl"] as? String, !urlString.isEmpty {
                print("🌐 USDZURLViewer: Loading from URL: \(urlString)")
                loadModelFromURL(urlString: urlString, zoomFactor: zoomFactor)
            } else if let filePath = argDict["usdzFilePath"] as? String, !filePath.isEmpty {
                print("📁 USDZURLViewer: Loading from file: \(filePath)")
                loadModelFromFile(filePath: filePath, zoomFactor: zoomFactor)
            } else {
                showError("No USDZ URL or file path provided")
            }
        } else {
            showError("Invalid arguments")
        }
    }

    func view() -> UIView {
        return containerView
    }

    private func setupLoadingIndicator() {
        let indicator = UIActivityIndicatorView(style: .medium)
        indicator.color = .gray
        indicator.hidesWhenStopped = true
        indicator.translatesAutoresizingMaskIntoConstraints = false
        containerView.addSubview(indicator)

        NSLayoutConstraint.activate([
            indicator.centerXAnchor.constraint(equalTo: containerView.centerXAnchor),
            indicator.centerYAnchor.constraint(equalTo: containerView.centerYAnchor)
        ])

        indicator.startAnimating()
        loadingIndicator = indicator
    }

    private func showError(_ message: String) {
        print("❌ USDZURLViewer: \(message)")

        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }

            self.loadingIndicator?.stopAnimating()

            let label = UILabel()
            label.text = "⚠️"
            label.font = .systemFont(ofSize: 32)
            label.textAlignment = .center
            label.translatesAutoresizingMaskIntoConstraints = false
            self.containerView.addSubview(label)

            NSLayoutConstraint.activate([
                label.centerXAnchor.constraint(equalTo: self.containerView.centerXAnchor),
                label.centerYAnchor.constraint(equalTo: self.containerView.centerYAnchor)
            ])

            self.errorLabel = label
        }
    }

    private func loadModelFromURL(urlString: String, zoomFactor: Double) {
        guard let url = URL(string: urlString) else {
            showError("Invalid URL")
            return
        }

        // Create a unique cache filename based on URL hash
        let fileManager = FileManager.default
        let cacheDir = fileManager.urls(for: .cachesDirectory, in: .userDomainMask).first!
        let urlHash = String(urlString.hashValue)
        let fileName = url.lastPathComponent.isEmpty ? "model.usdz" : url.lastPathComponent
        let destinationURL = cacheDir.appendingPathComponent("usdz_cache_\(urlHash)_\(fileName)")

        // Check if file is already cached and valid
        if fileManager.fileExists(atPath: destinationURL.path) {
            // Validate cached file - check minimum size and ZIP signature
            if let attributes = try? fileManager.attributesOfItem(atPath: destinationURL.path),
               let fileSize = attributes[.size] as? Int,
               fileSize > 1024 {  // Minimum 1KB for valid USDZ
                // Check ZIP signature (USDZ is a ZIP file)
                if let data = fileManager.contents(atPath: destinationURL.path),
                   data.count >= 2,
                   data[0] == 0x50, data[1] == 0x4B {  // "PK" signature
                    print("✅ USDZURLViewer: Using cached file: \(destinationURL.path) (\(fileSize) bytes)")
                    loadSceneFromFile(destinationURL.path, zoomFactor: zoomFactor)
                    return
                } else {
                    print("⚠️ USDZURLViewer: Cached file has invalid signature, re-downloading...")
                    try? fileManager.removeItem(at: destinationURL)
                }
            } else {
                print("⚠️ USDZURLViewer: Cached file too small or invalid, re-downloading...")
                try? fileManager.removeItem(at: destinationURL)
            }
        }

        // Download file first with API key header
        print("🌐 USDZURLViewer: Downloading from URL (not cached)...")

        var request = URLRequest(url: url)
        request.setValue("ntpnOdu7aD77e2VYRXTLe6orcf557LrK9ymz53Zp", forHTTPHeaderField: "X-Api-Key")

        URLSession.shared.downloadTask(with: request) { [weak self] tempURL, response, error in
            guard let self = self else { return }

            if let error = error {
                DispatchQueue.main.async {
                    self.showError("Download failed: \(error.localizedDescription)")
                }
                return
            }

            guard let tempURL = tempURL else {
                DispatchQueue.main.async {
                    self.showError("Download failed: No file received")
                }
                return
            }

            do {
                try fileManager.moveItem(at: tempURL, to: destinationURL)
                print("✅ USDZURLViewer: Downloaded and cached to \(destinationURL.path)")

                DispatchQueue.main.async {
                    self.loadSceneFromFile(destinationURL.path, zoomFactor: zoomFactor)
                }
            } catch {
                DispatchQueue.main.async {
                    self.showError("Failed to save file: \(error.localizedDescription)")
                }
            }
        }.resume()
    }

    private func loadModelFromFile(filePath: String, zoomFactor: Double) {
        guard FileManager.default.fileExists(atPath: filePath) else {
            showError("File not found")
            return
        }
        loadSceneFromFile(filePath, zoomFactor: zoomFactor)
    }

    private func loadSceneFromFile(_ filePath: String, zoomFactor: Double) {
        loadingIndicator?.stopAnimating()

        let fileURL = URL(fileURLWithPath: filePath)

        do {
            let loadedScene = try SCNScene(url: fileURL, options: [
                .checkConsistency: true,
                .convertToYUp: true,
                .createNormalsIfAbsent: true,
            ])

            scene = loadedScene
            sceneView.scene = loadedScene

            setupOptimalView(for: loadedScene, zoomFactor: zoomFactor)
            print("✅ USDZURLViewer: Model loaded with SceneKit controls")

        } catch {
            showError("Failed to load: \(error.localizedDescription)")
        }
    }

    private func setupOptimalView(for scene: SCNScene, zoomFactor: Double) {
        // Calculate bounding box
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

        // Scale the model for zoom effect
        let scaleFactor = Float(zoomFactor)
        scene.rootNode.scale = SCNVector3(scaleFactor, scaleFactor, scaleFactor)

        // Recalculate center after scaling
        let scaledCenter = SCNVector3(
            center.x * scaleFactor,
            center.y * scaleFactor,
            center.z * scaleFactor
        )
        let scaledMaxDim = maxDim * scaleFactor

        // Camera distance
        let baseDistance = scaledMaxDim * 1.5
        let distance = baseDistance / Float(zoomFactor)

        // Setup camera
        let cameraNode = SCNNode()
        cameraNode.camera = SCNCamera()
        cameraNode.camera?.automaticallyAdjustsZRange = true
        let fov = max(20.0, 60.0 / zoomFactor)
        cameraNode.camera?.fieldOfView = CGFloat(fov)

        cameraNode.position = SCNVector3(
            scaledCenter.x + distance * 0.6,
            scaledCenter.y + distance * 0.4,
            scaledCenter.z + distance * 0.6
        )

        cameraNode.look(at: scaledCenter)
        scene.rootNode.addChildNode(cameraNode)
        sceneView.pointOfView = cameraNode

        print("✅ USDZURLViewer: Camera configured, FOV: \(fov)")
    }
}

