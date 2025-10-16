import Flutter
import UIKit
import ARKit
import AVFoundation
import SceneKit

@main
@objc class AppDelegate: FlutterAppDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Test FlutterDartProject lookup
    let testKey = FlutterDartProject.lookupKey(forAsset: "assets/textures/wall_brick.jpg")
    print("🧪 AppDelegate: FlutterDartProject test - 'assets/textures/wall_brick.jpg' -> '\(testKey)'")
    
    // Register USDZ Viewer platform view BEFORE GeneratedPluginRegistrant
    if let controller = window?.rootViewController as? FlutterViewController {
      print("🔌 AppDelegate: Registering USDZViewer platform view")
      let usdzViewerFactory = USDZViewerFactory(messenger: controller.binaryMessenger)
      let registrar = self.registrar(forPlugin: "USDZViewer")
      registrar?.register(usdzViewerFactory, withId: "usdz-viewer")
      print("🔌 AppDelegate: USDZViewer platform view registered successfully")
      
      // Register USDZ Paint Viewer platform view
      print("🔌 AppDelegate: Registering USDZPaintViewer platform view")
      let usdzPaintViewerFactory = USDZPaintViewerFactory(messenger: controller.binaryMessenger)
      let paintRegistrar = self.registrar(forPlugin: "USDZPaintViewer")
      paintRegistrar?.register(usdzPaintViewerFactory, withId: "usdz-paint-viewer")
      print("🔌 AppDelegate: USDZPaintViewer platform view registered successfully")
      
      // Register material customization method channel
      print("🔌 AppDelegate: Registering MaterialCustomization channel")
      let materialChannel = FlutterMethodChannel(name: "ar_measurement/material_customization", binaryMessenger: controller.binaryMessenger)
      materialChannel.setMethodCallHandler { (call, result) in
        self.handleMaterialCustomizationCall(call: call, result: result)
      }
      print("🔌 AppDelegate: MaterialCustomization channel registered successfully")
      
      // Register device capabilities plugin
      print("🔌 AppDelegate: Registering DeviceCapabilitiesPlugin")
      let channel = FlutterMethodChannel(name: "ar_measurement/device", binaryMessenger: controller.binaryMessenger)
      channel.setMethodCallHandler { (call, result) in
        self.handleDeviceCapabilitiesCall(call: call, result: result)
      }
      print("🔌 AppDelegate: DeviceCapabilitiesPlugin registered successfully")
    } else {
      print("❌ AppDelegate: Could not get FlutterViewController")
    }
    
    GeneratedPluginRegistrant.register(with: self)
    
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }
  
  private func handleDeviceCapabilitiesCall(call: FlutterMethodCall, result: @escaping FlutterResult) {
    print("🔌 AppDelegate: Received method call: \(call.method)")
    
    switch call.method {
    case "getIOSCapabilities":
      print("🔌 AppDelegate: Processing getIOSCapabilities")
      getIOSCapabilities(result: result)
    case "getDeviceModel":
      print("🔌 AppDelegate: Processing getDeviceModel")
      getDeviceModel(result: result)
    case "getOSVersion":
      print("🔌 AppDelegate: Processing getOSVersion")
      getOSVersion(result: result)
    default:
      print("❌ AppDelegate: Unknown method: \(call.method)")
      result(FlutterMethodNotImplemented)
    }
  }
  
  private func getIOSCapabilities(result: @escaping FlutterResult) {
    print("🔌 AppDelegate: Starting getIOSCapabilities")
    var capabilities: [String: Any] = [:]
    
    // Check LiDAR availability - correct method for LiDAR detection
    if #available(iOS 14.0, *) {
      let hasLiDAR = ARWorldTrackingConfiguration.supportsFrameSemantics(.sceneDepth)
      print("🔌 AppDelegate: LiDAR detection result: \(hasLiDAR)")
      capabilities["hasLiDAR"] = hasLiDAR
    } else {
      print("🔌 AppDelegate: iOS version too old for LiDAR")
      capabilities["hasLiDAR"] = false
    }
    
    // Check depth camera (TrueDepth)
    let hasDepthCamera = checkDepthCameraAvailability()
    capabilities["hasDepthCamera"] = hasDepthCamera
    
    // Check ARKit support
    let hasARKit = ARWorldTrackingConfiguration.isSupported
    capabilities["hasARKit"] = hasARKit
    
    capabilities["hasARCore"] = false
    
    // Check RoomPlan availability (iOS 16.0+, LiDAR required)
    let hasRoomPlan = checkRoomPlanAvailability()
    capabilities["supportsRoomPlan"] = hasRoomPlan
    
    // Get device model
    capabilities["deviceModel"] = getDeviceModelString()
    
    // Get OS version
    capabilities["osVersion"] = UIDevice.current.systemVersion
    
    // Get supported features
    capabilities["supportedFeatures"] = getSupportedFeatures()
    
    print("🔌 AppDelegate: Returning capabilities: \(capabilities)")
    result(capabilities)
  }
  
  private func checkRoomPlanAvailability() -> Bool {
    // RoomPlan requires iOS 16.0+ and LiDAR
    if #available(iOS 16.0, *) {
      // Check if LiDAR is available (RoomPlan requires LiDAR)
      if ARWorldTrackingConfiguration.supportsFrameSemantics(.sceneDepth) {
        print("🔌 AppDelegate: RoomPlan available (iOS 16.0+ with LiDAR)")
        return true
      } else {
        print("🔌 AppDelegate: RoomPlan not available (no LiDAR)")
        return false
      }
    } else {
      print("🔌 AppDelegate: RoomPlan not available (iOS version too old)")
      return false
    }
  }
  
  private func checkDepthCameraAvailability() -> Bool {
    // Check if TrueDepth camera is available (front camera with depth capability)
    if AVCaptureDevice.default(.builtInTrueDepthCamera, for: .video, position: .front) != nil {
      return true
    }
    
    // Also check for dual camera with depth capability (back cameras)
    if AVCaptureDevice.default(.builtInDualCamera, for: .video, position: .back) != nil {
      return true
    }
    
    // Check for triple camera (iPhone 11 Pro and later)
    if AVCaptureDevice.default(.builtInTripleCamera, for: .video, position: .back) != nil {
      return true
    }
    
    return false
  }
  
  private func getDeviceModel(result: @escaping FlutterResult) {
    result(getDeviceModelString())
  }
  
  private func getOSVersion(result: @escaping FlutterResult) {
    result(UIDevice.current.systemVersion)
  }
  
  private func getDeviceModelString() -> String {
    var systemInfo = utsname()
    uname(&systemInfo)
    let machineMirror = Mirror(reflecting: systemInfo.machine)
    let identifier = machineMirror.children.reduce("") { identifier, element in
      guard let value = element.value as? Int8, value != 0 else { return identifier }
      return identifier + String(UnicodeScalar(UInt8(value)))
    }
    
    return mapDeviceIdentifier(identifier)
  }
  
  private func mapDeviceIdentifier(_ identifier: String) -> String {
    let deviceMap: [String: String] = [
      // iPhone models with LiDAR
      "iPhone13,2": "iPhone 12",
      "iPhone13,3": "iPhone 12 Pro",
      "iPhone13,4": "iPhone 12 Pro Max",
      "iPhone14,4": "iPhone 13 mini",
      "iPhone14,5": "iPhone 13",
      "iPhone14,2": "iPhone 13 Pro",
      "iPhone14,3": "iPhone 13 Pro Max",
      "iPhone14,7": "iPhone 14",
      "iPhone14,8": "iPhone 14 Plus",
      "iPhone15,2": "iPhone 14 Pro",
      "iPhone15,3": "iPhone 14 Pro Max",
      "iPhone15,4": "iPhone 15",
      "iPhone15,5": "iPhone 15 Plus",
      "iPhone16,1": "iPhone 15 Pro",
      "iPhone16,2": "iPhone 15 Pro Max",
      
      // iPad models with LiDAR
      "iPad13,1": "iPad Pro 11-inch (3rd generation)",
      "iPad13,2": "iPad Pro 11-inch (3rd generation)",
      "iPad13,4": "iPad Pro 12.9-inch (5th generation)",
      "iPad13,5": "iPad Pro 12.9-inch (5th generation)",
      "iPad13,6": "iPad Pro 12.9-inch (5th generation)",
      "iPad13,7": "iPad Pro 12.9-inch (5th generation)",
      "iPad14,3": "iPad Pro 11-inch (4th generation)",
      "iPad14,4": "iPad Pro 11-inch (4th generation)",
      "iPad14,5": "iPad Pro 12.9-inch (6th generation)",
      "iPad14,6": "iPad Pro 12.9-inch (6th generation)",
    ]
    
    return deviceMap[identifier] ?? identifier
  }
  
  private func getSupportedFeatures() -> [String] {
    var features: [String] = ["basic_camera", "photo_processing"]
    
    if ARWorldTrackingConfiguration.isSupported {
      features.append("arkit")
      features.append("plane_detection")
    }
    
    if #available(iOS 14.0, *) {
      if ARWorldTrackingConfiguration.supportsFrameSemantics(.sceneDepth) {
        features.append("lidar_scanning")
        features.append("precise_measurement")
        features.append("occlusion")
      }
    }
    
    if checkDepthCameraAvailability() {
      features.append("depth_estimation")
      features.append("portrait_mode")
    }
    
    if #available(iOS 13.0, *) {
      if ARWorldTrackingConfiguration.supportsFrameSemantics(.personSegmentation) {
        features.append("person_segmentation")
      }
    }
    
    return features
  }
  
  private func handleMaterialCustomizationCall(call: FlutterMethodCall, result: @escaping FlutterResult) {
    print("📞 AppDelegate: Received method call: \(call.method)")
    print("📞 AppDelegate: Call arguments: \(String(describing: call.arguments))")
    
    guard let scene = USDZViewer.sharedScene else {
      print("❌ AppDelegate: No scene available in USDZViewer.sharedScene")
      result(FlutterError(code: "NO_SCENE", message: "No 3D scene loaded", details: nil))
      return
    }
    
    print("✅ AppDelegate: Scene found, processing \(call.method)")
    
    switch call.method {
    case "applyWallColor":
      if let args = call.arguments as? [String: Any],
         let red = args["red"] as? Int,
         let green = args["green"] as? Int,
         let blue = args["blue"] as? Int {
        let color = UIColor(red: CGFloat(red)/255.0, green: CGFloat(green)/255.0, blue: CGFloat(blue)/255.0, alpha: 1.0)
        applyColorToWalls(scene: scene, color: color)
        result(true)
      } else {
        result(false)
      }
      
    case "applyFloorColor":
      if let args = call.arguments as? [String: Any],
         let red = args["red"] as? Int,
         let green = args["green"] as? Int,
         let blue = args["blue"] as? Int {
        let color = UIColor(red: CGFloat(red)/255.0, green: CGFloat(green)/255.0, blue: CGFloat(blue)/255.0, alpha: 1.0)
        applyColorToFloor(scene: scene, color: color)
        result(true)
      } else {
        result(false)
      }
      
    case "hideFurniture":
      hideFurnitureInScene(scene: scene)
      result(true)
      
    case "showFurniture":
      showFurnitureInScene(scene: scene)
      result(true)
      
    case "resetMaterials":
      resetAllMaterials(scene: scene)
      result(true)
      
    case "resetWallMaterials":
      resetWallMaterials(scene: scene)
      result(true)
      
    case "resetFloorMaterials":
      resetFloorMaterials(scene: scene)
      result(true)
      
    case "applyTexture":
      if let args = call.arguments as? [String: Any] {
        let success = applyTexture(arguments: args, scene: scene)
        result(success)
      } else {
        result(false)
      }
      
    case "applyWallTexture":
      if let args = call.arguments as? [String: Any],
         let textureName = args["textureName"] as? String {
        let success = applyWallTexture(scene: scene, textureName: textureName)
        result(success)
      } else {
        result(false)
      }
      
    case "applyFloorTexture":
      if let args = call.arguments as? [String: Any],
         let textureName = args["textureName"] as? String {
        let success = applyFloorTexture(scene: scene, textureName: textureName)
        result(success)
      } else {
        result(false)
      }
      
    case "debugTextureLoading":
      // Debug method to test texture loading and return results to Flutter
      if let args = call.arguments as? [String: Any],
         let textureName = args["textureName"] as? String {
        let debugInfo = USDZPaintViewer.debugTextureLoading(textureName: textureName)
        result(debugInfo)
      } else {
        result(["error": "Invalid arguments"])
      }
      
    default:
      result(FlutterMethodNotImplemented)
    }
  }
  
  private func applyColorToWalls(scene: SCNScene, color: UIColor) {
    scene.rootNode.enumerateChildNodes { node, _ in
      let nodeName = node.name?.lowercased() ?? ""
      
      if nodeName.contains("wall") {
        if let geometry = node.geometry {
          let material = SCNMaterial()
          material.diffuse.contents = color
          material.lightingModel = .physicallyBased
          material.metalness.contents = 0.0
          material.roughness.contents = 0.8
          geometry.materials = [material]
          print("🎨 Applied color to wall: \(node.name ?? "unnamed")")
        }
      }
    }
  }
  
  private func applyColorToFloor(scene: SCNScene, color: UIColor) {
    scene.rootNode.enumerateChildNodes { node, _ in
      let nodeName = node.name?.lowercased() ?? ""
      
      if nodeName.contains("floor") {
        if let geometry = node.geometry {
          let material = SCNMaterial()
          material.diffuse.contents = color
          material.lightingModel = .physicallyBased
          material.metalness.contents = 0.0
          material.roughness.contents = 0.6
          geometry.materials = [material]
          print("🎨 Applied color to floor: \(node.name ?? "unnamed")")
        }
      }
    }
  }
  
  private func hideFurnitureInScene(scene: SCNScene) {
    scene.rootNode.enumerateChildNodes { node, _ in
      let nodeName = node.name?.lowercased() ?? ""
      
      if nodeName.contains("object") || 
         nodeName.contains("furniture") ||
         nodeName.contains("table") ||
         nodeName.contains("chair") ||
         nodeName.contains("sofa") ||
         nodeName.contains("bed") ||
         nodeName.contains("cabinet") ||
         nodeName.contains("storage") {
        node.isHidden = true
        print("🎨 Hidden furniture node: \(node.name ?? "unnamed")")
      }
    }
  }
  
  private func showFurnitureInScene(scene: SCNScene) {
    scene.rootNode.enumerateChildNodes { node, _ in
      node.isHidden = false
    }
  }
  
  private func resetAllMaterials(scene: SCNScene) {
    // Reset all materials to original state
    scene.rootNode.enumerateChildNodes { node, _ in
      if let geometry = node.geometry {
        // Reset to original materials if stored, otherwise use default white
        let material = SCNMaterial()
        material.diffuse.contents = UIColor.white
        material.lightingModel = .physicallyBased
        material.metalness.contents = 0.0
        material.roughness.contents = 0.8
        geometry.materials = [material]
        print("🎨 Reset materials for: \(node.name ?? "unnamed")")
      }
    }
  }
  
  private func resetWallMaterials(scene: SCNScene) {
    scene.rootNode.enumerateChildNodes { node, _ in
      let nodeName = node.name?.lowercased() ?? ""
      
      if nodeName.contains("wall") {
        if let geometry = node.geometry {
          // Restore original materials if available
          if let originalMaterials = USDZViewer.originalMaterials[node] {
            geometry.materials = originalMaterials
            print("🎨 Restored original wall materials: \(node.name ?? "unnamed")")
          } else {
            // Fallback to white material if no originals stored
            let material = SCNMaterial()
            material.diffuse.contents = UIColor.white
            material.lightingModel = .physicallyBased
            material.metalness.contents = 0.0
            material.roughness.contents = 0.8
            geometry.materials = [material]
            print("🎨 Reset wall colors to default (no originals): \(node.name ?? "unnamed")")
          }
        }
      }
    }
  }
  
  private func resetFloorMaterials(scene: SCNScene) {
    scene.rootNode.enumerateChildNodes { node, _ in
      let nodeName = node.name?.lowercased() ?? ""
      
      if nodeName.contains("floor") {
        if let geometry = node.geometry {
          // Restore original materials if available
          if let originalMaterials = USDZViewer.originalMaterials[node] {
            geometry.materials = originalMaterials
            print("🎨 Restored original floor materials: \(node.name ?? "unnamed")")
          } else {
            // Fallback to white material if no originals stored
            let material = SCNMaterial()
            material.diffuse.contents = UIColor.white
            material.lightingModel = .physicallyBased
            material.metalness.contents = 0.0
            material.roughness.contents = 0.8
            geometry.materials = [material]
            print("🎨 Reset floor colors to default (no originals): \(node.name ?? "unnamed")")
          }
        }
      }
    }
  }
  
  // MARK: - Texture Application Methods
  
  private func applyTexture(arguments: [String: Any], scene: SCNScene) -> Bool {
    guard let nodeName = arguments["nodeName"] as? String,
          let texturePath = arguments["texturePath"] as? String else {
      print("❌ Missing nodeName or texturePath in arguments")
      return false
    }

    // Load texture image
    var textureImage: UIImage?
    if let image = UIImage(named: texturePath) {
      textureImage = image // from Assets
    } else if FileManager.default.fileExists(atPath: texturePath) {
      textureImage = UIImage(contentsOfFile: texturePath) // from file system
    }

    guard let finalTexture = textureImage else {
      print("❌ Texture not found at path: \(texturePath)")
      return false
    }

    // Find and apply texture to specific node
    if let node = scene.rootNode.childNode(withName: nodeName, recursively: true) {
      applyTextureToNode(node: node, texture: finalTexture, nodeName: nodeName)
      print("✅ Applied texture to node \(nodeName)")
      return true
    } else {
      print("❌ Node \(nodeName) not found in scene")
      return false
    }
  }
  
  private func applyWallTexture(scene: SCNScene, textureName: String) -> Bool {
    guard let textureImage = loadTextureImage(name: textureName) else {
      print("❌ Failed to load texture: \(textureName)")
      return false
    }
    
    var appliedCount = 0
    scene.rootNode.enumerateChildNodes { node, _ in
      let nodeName = node.name?.lowercased() ?? ""
      
      // Check if this is a wall node
      if nodeName.contains("wall") || nodeName.contains("surface") {
        if let geometry = node.geometry {
          applyTextureToNode(node: node, texture: textureImage, nodeName: nodeName)
          appliedCount += 1
        }
      }
    }
    
    print("🎨 Applied wall texture '\(textureName)' to \(appliedCount) nodes")
    return appliedCount > 0
  }
  
  private func applyFloorTexture(scene: SCNScene, textureName: String) -> Bool {
    print("🎨 AppDelegate: applyFloorTexture called with textureName: \(textureName)")
    print("🎨 AppDelegate: Scene has \(scene.rootNode.childNodes.count) child nodes")
    
    guard let textureImage = loadTextureImage(name: textureName) else {
      print("❌ AppDelegate: Failed to load floor texture: \(textureName)")
      return false
    }
    
    print("✅ AppDelegate: Successfully loaded texture image: \(textureName)")
    
    var appliedCount = 0
    var totalNodes = 0
    var allNodeNames: [String] = []
    
    // First pass: collect all node names for debugging
    scene.rootNode.enumerateChildNodes { node, _ in
      totalNodes += 1
      let nodeName = node.name?.lowercased() ?? "unnamed"
      allNodeNames.append(nodeName)
      print("🔍 AppDelegate: Node \(totalNodes): '\(nodeName)' - Geometry: \(node.geometry != nil)")
    }
    
    print("🔍 AppDelegate: All node names: \(allNodeNames)")
    
    // Second pass: apply textures with broader matching
    scene.rootNode.enumerateChildNodes { node, _ in
      let nodeName = node.name?.lowercased() ?? "unnamed"
      
      // Try multiple patterns to find floor nodes
      let isFloorNode = nodeName.contains("floor") || 
                       nodeName.contains("ground") || 
                       nodeName.contains("surface") ||
                       nodeName.contains("plane") ||
                       nodeName.contains("base") ||
                       nodeName.contains("bottom")
      
      if isFloorNode {
        if let geometry = node.geometry {
          print("✅ AppDelegate: Applying texture to floor node: '\(nodeName)'")
          applyTextureToNode(node: node, texture: textureImage, nodeName: nodeName)
          appliedCount += 1
        } else {
          print("⚠️ AppDelegate: Floor node '\(nodeName)' has no geometry")
        }
      }
    }
    
    print("🎨 AppDelegate: Applied floor texture '\(textureName)' to \(appliedCount) out of \(totalNodes) total nodes")
    
    // If no specific floor nodes found, try applying to all nodes with geometry (fallback)
    if appliedCount == 0 {
      print("⚠️ AppDelegate: No specific floor nodes found, trying fallback approach...")
      scene.rootNode.enumerateChildNodes { node, _ in
        let nodeName = node.name?.lowercased() ?? "unnamed"
        if let geometry = node.geometry {
          print("🔄 AppDelegate: Fallback - applying texture to node: '\(nodeName)'")
          applyTextureToNode(node: node, texture: textureImage, nodeName: nodeName)
          appliedCount += 1
        }
      }
      print("🎨 AppDelegate: Fallback applied texture to \(appliedCount) nodes")
    }
    
    return appliedCount > 0
  }
  
  private func applyTextureToNode(node: SCNNode, texture: UIImage, nodeName: String) {
    guard let geometry = node.geometry else { return }
    
    // Create new material with texture
    let material = SCNMaterial()
    material.diffuse.contents = texture
    material.diffuse.wrapS = .repeat
    material.diffuse.wrapT = .repeat
    material.lightingModel = .physicallyBased
    material.isDoubleSided = true
    
    // Apply texture scaling for realistic appearance
    if nodeName.contains("wall") {
      material.diffuse.contentsTransform = SCNMatrix4MakeScale(4.0, 4.0, 1.0)
    } else if nodeName.contains("floor") {
      material.diffuse.contentsTransform = SCNMatrix4MakeScale(6.0, 6.0, 1.0)
    }
    
    geometry.materials = [material]
  }
  
  private func loadTextureImage(name: String) -> UIImage? {
    // Handle "none" case
    if name == "none" {
      return nil
    }
    
    // Method 1: Try direct load from assets catalog (most common)
    if let image = UIImage(named: name) {
      return image
    }
    
    // Method 2: Try with .jpg extension
    if let image = UIImage(named: "\(name).jpg") {
      return image
    }
    
    // Method 3: Try with .png extension  
    if let image = UIImage(named: "\(name).png") {
      return image
    }
    
    // Method 4: Try loading from file path in bundle
    if let image = loadTextureFromBundle(name: name) {
      return image
    }
    
    print("❌ Failed to load texture: '\(name)'")
    return nil
  }
  
  private func loadTextureFromBundle(name: String) -> UIImage? {
    let possiblePaths = [
      name,
      "\(name).jpg",
      "\(name).png",
      "assets/textures/\(name)",
      "assets/textures/\(name).jpg", 
      "assets/textures/\(name).png",
      "Textures/\(name)",
      "Textures/\(name).jpg",
      "Textures/\(name).png",
      "textures/\(name)",
      "textures/\(name).jpg",
      "textures/\(name).png"
    ]
    
    for path in possiblePaths {
      // Remove extension for this method
      let resourceName = (path as NSString).deletingPathExtension
      let pathExtension = (path as NSString).pathExtension
      let fileExtension = pathExtension.isEmpty ? nil : pathExtension
      
      if let bundlePath = Bundle.main.path(forResource: resourceName, ofType: fileExtension) {
        if let image = UIImage(contentsOfFile: bundlePath) {
          return image
        }
      }
    }
    
    return nil
  }
}

// MARK: - USDZ Viewer Platform View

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

// MARK: - USDZ Paint Viewer Platform View

class USDZPaintViewerFactory: NSObject, FlutterPlatformViewFactory {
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
        return USDZPaintViewer(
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

class USDZPaintViewer: NSObject, FlutterPlatformView {
    private var sceneView: SCNView
    private var scene: SCNScene?
    private static var sharedScene: SCNScene?
    private static var methodChannel: FlutterMethodChannel?
    private var originalMaterials: [SCNNode: [SCNMaterial]] = [:]
    
    init(
        frame: CGRect,
        viewIdentifier viewId: Int64,
        arguments args: Any?,
        binaryMessenger messenger: FlutterBinaryMessenger?
    ) {
        sceneView = SCNView(frame: frame)
        super.init()
        
        // Configure SceneView
        sceneView.backgroundColor = UIColor(white: 0.95, alpha: 1.0)
        sceneView.autoenablesDefaultLighting = true
        sceneView.allowsCameraControl = true
        sceneView.showsStatistics = false
        sceneView.antialiasingMode = .multisampling4X
        
        // Parse arguments and load model
        if let argDict = args as? [String: Any],
           let filePath = argDict["usdzFilePath"] as? String {
            print("🎨 USDZPaintViewer: Loading: \(filePath)")
            loadModel(filePath: filePath)
            
            // Hide furniture if requested
            if let hideFurniture = argDict["hideFurniture"] as? Bool, hideFurniture {
                self.hideFurniture()
            }
        }
    }
    
    func view() -> UIView {
        return sceneView
    }
    
    static func setupMethodChannel(channel: FlutterMethodChannel) {
        methodChannel = channel
        channel.setMethodCallHandler { (call, result) in
            USDZPaintViewer.handleMethodCall(call: call, result: result)
        }
    }
    
    private static func handleMethodCall(call: FlutterMethodCall, result: @escaping FlutterResult) {
        guard let scene = sharedScene else {
            result(FlutterError(code: "NO_SCENE", message: "No scene loaded", details: nil))
            return
        }
        
        switch call.method {
        case "applyWallColor":
            if let args = call.arguments as? [String: Any],
               let red = args["red"] as? Int,
               let green = args["green"] as? Int,
               let blue = args["blue"] as? Int {
                let color = UIColor(red: CGFloat(red)/255.0, green: CGFloat(green)/255.0, blue: CGFloat(blue)/255.0, alpha: 1.0)
                applyColorToWalls(scene: scene, color: color)
                result(true)
            } else {
                result(false)
            }
            
        case "applyFloorColor":
            if let args = call.arguments as? [String: Any],
               let red = args["red"] as? Int,
               let green = args["green"] as? Int,
               let blue = args["blue"] as? Int {
                let color = UIColor(red: CGFloat(red)/255.0, green: CGFloat(green)/255.0, blue: CGFloat(blue)/255.0, alpha: 1.0)
                applyColorToFloor(scene: scene, color: color)
                result(true)
            } else {
                result(false)
            }
            
        case "applyWallTexture":
            print("🎨 USDZPaintViewer: Received applyWallTexture method call")
            if let args = call.arguments as? [String: Any],
               let textureName = args["textureName"] as? String {
                print("🎨 USDZPaintViewer: Calling applyWallTexture with textureName: '\(textureName)'")
                print("🎨 USDZPaintViewer: Texture name received: '\(textureName)'")
                let success = USDZPaintViewer.applyWallTexture(scene: scene, textureName: textureName)
                print("🎨 USDZPaintViewer: applyWallTexture result: \(success)")
                result(success)
            } else {
                print("❌ USDZPaintViewer: Invalid arguments for applyWallTexture")
                result(false)
            }
            
        case "applyFloorTexture":
            print("🎨 USDZPaintViewer: Received applyFloorTexture method call")
            if let args = call.arguments as? [String: Any],
               let textureName = args["textureName"] as? String {
                print("🎨 USDZPaintViewer: Calling applyFloorTexture with textureName: '\(textureName)'")
                print("🎨 USDZPaintViewer: Texture name received: '\(textureName)'")
                let success = USDZPaintViewer.applyFloorTexture(scene: scene, textureName: textureName)
                print("🎨 USDZPaintViewer: applyFloorTexture result: \(success)")
                result(success)
            } else {
                print("❌ USDZPaintViewer: Invalid arguments for applyFloorTexture")
                result(false)
            }
            
        case "resetMaterials":
            // Reset functionality would restore original materials
            print("🎨 USDZPaintViewer: Material reset not yet implemented")
            result(false)
            
        case "getTextureName":
            // Return the texture name being passed for debugging
            if let args = call.arguments as? [String: Any],
               let textureName = args["textureName"] as? String {
                print("🔍 USDZPaintViewer: Texture name requested: '\(textureName)'")
                result(textureName)
            } else {
                result("unknown")
            }
            
        case "debugTextureLoading":
            // Debug method to test texture loading and return results to Flutter
            if let args = call.arguments as? [String: Any],
               let textureName = args["textureName"] as? String {
                let debugInfo = USDZPaintViewer.debugTextureLoading(textureName: textureName)
                result(debugInfo)
            } else {
                result(["error": "Invalid arguments"])
            }
            
        case "testTextureVisibility":
            // Test method to apply a bright test texture to verify visibility
            if let args = call.arguments as? [String: Any],
               let testType = args["testType"] as? String {
                let success = USDZPaintViewer.testTextureVisibility(scene: scene, testType: testType)
                result(success)
            } else {
                result(false)
            }
            
        case "hideFurniture":
            hideFurnitureInScene(scene: scene)
            result(true)
            
        case "showFurniture":
            showFurnitureInScene(scene: scene)
            result(true)
            
        default:
            result(FlutterMethodNotImplemented)
        }
    }
    
    private func loadModel(filePath: String) {
        let fileURL = URL(fileURLWithPath: filePath)
        
        guard FileManager.default.fileExists(atPath: filePath) else {
            print("❌ USDZPaintViewer: File not found")
            return
        }
        
        do {
            let loadedScene = try SCNScene(url: fileURL, options: [
                .checkConsistency: true,
                .convertToYUp: true,
                .createNormalsIfAbsent: true,
            ])
            
            scene = loadedScene
            USDZPaintViewer.sharedScene = loadedScene
            sceneView.scene = loadedScene
            
            // Share scene globally for AppDelegate use
            USDZViewer.sharedScene = loadedScene
            print("🎨 USDZPaintViewer: Scene shared globally for AppDelegate access")
            
            // Store original materials
            storeOriginalMaterials(scene: loadedScene)
            
            setupOptimalView(for: loadedScene)
            print("✅ USDZPaintViewer: Model loaded and ready for customization")
            
        } catch {
            print("❌ USDZPaintViewer: Error loading model: \(error)")
        }
    }
    
    private func storeOriginalMaterials(scene: SCNScene) {
        scene.rootNode.enumerateChildNodes { node, _ in
            if let geometry = node.geometry, !geometry.materials.isEmpty {
                self.originalMaterials[node] = geometry.materials
            }
        }
    }
    
    private func hideFurniture() {
        guard let scene = scene else { return }
        USDZPaintViewer.hideFurnitureInScene(scene: scene)
    }
    
    private static func hideFurnitureInScene(scene: SCNScene) {
        scene.rootNode.enumerateChildNodes { node, _ in
            // RoomPlan typically names furniture objects differently than walls/floors
            // Common patterns: "object_", "furniture_", or check if it's not a wall/floor/ceiling
            let nodeName = node.name?.lowercased() ?? ""
            
            if nodeName.contains("object") || 
               nodeName.contains("furniture") ||
               nodeName.contains("table") ||
               nodeName.contains("chair") ||
               nodeName.contains("sofa") ||
               nodeName.contains("bed") ||
               nodeName.contains("cabinet") ||
               nodeName.contains("storage") {
                node.isHidden = true
                print("🎨 Hidden furniture node: \(node.name ?? "unnamed")")
            }
        }
    }
    
    private static func showFurnitureInScene(scene: SCNScene) {
        scene.rootNode.enumerateChildNodes { node, _ in
            node.isHidden = false
        }
    }
    
    private static func applyColorToWalls(scene: SCNScene, color: UIColor) {
        scene.rootNode.enumerateChildNodes { node, _ in
            let nodeName = node.name?.lowercased() ?? ""
            
            if nodeName.contains("wall") {
                if let geometry = node.geometry {
                    let material = SCNMaterial()
                    material.diffuse.contents = color
                    material.lightingModel = .physicallyBased
                    material.metalness.contents = 0.0
                    material.roughness.contents = 0.8
                    geometry.materials = [material]
                    print("🎨 Applied color to wall: \(node.name ?? "unnamed")")
                }
            }
        }
    }
    
    private static func applyColorToFloor(scene: SCNScene, color: UIColor) {
        scene.rootNode.enumerateChildNodes { node, _ in
            let nodeName = node.name?.lowercased() ?? ""
            
            if nodeName.contains("floor") {
                if let geometry = node.geometry {
                    let material = SCNMaterial()
                    material.diffuse.contents = color
                    material.lightingModel = .physicallyBased
                    material.metalness.contents = 0.0
                    material.roughness.contents = 0.6
                    geometry.materials = [material]
                    print("🎨 Applied color to floor: \(node.name ?? "unnamed")")
                }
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
        
        print("✅ USDZPaintViewer: Camera configured")
    }
    
    // MARK: - Texture Helpers
    
    static func testTextureVisibility(scene: SCNScene, testType: String) -> Bool {
        print("🧪 USDZPaintViewer: Testing texture visibility with type: \(testType)")
        
        // Create a bright test texture
        let testImage: UIImage?
        if testType == "bright_red" {
            testImage = createSolidColorImage(color: UIColor.red, size: CGSize(width: 512, height: 512))
        } else if testType == "bright_blue" {
            testImage = createSolidColorImage(color: UIColor.blue, size: CGSize(width: 512, height: 512))
        } else {
            testImage = createSolidColorImage(color: UIColor.green, size: CGSize(width: 512, height: 512))
        }
        
        guard let image = testImage else {
            print("❌ USDZPaintViewer: Failed to create test image")
            return false
        }
        
        var appliedCount = 0
        
        // Apply bright test texture to all nodes with geometry
        scene.rootNode.enumerateChildNodes { node, _ in
            if let geometry = node.geometry {
                let nodeName = node.name?.lowercased() ?? "test_node"
                print("🧪 USDZPaintViewer: Applying BRIGHT TEST texture to: '\(nodeName)'")
                
                let material = SCNMaterial()
                material.diffuse.contents = image
                material.lightingModel = .constant
                material.diffuse.intensity = 1.0
                material.isDoubleSided = true
                
                geometry.materials = [material]
                appliedCount += 1
            }
        }
        
        print("🧪 USDZPaintViewer: Applied BRIGHT TEST texture to \(appliedCount) nodes")
        return appliedCount > 0
    }
    
    static func createSolidColorImage(color: UIColor, size: CGSize) -> UIImage? {
        UIGraphicsBeginImageContextWithOptions(size, false, 0.0)
        color.setFill()
        UIRectFill(CGRect(origin: .zero, size: size))
        let image = UIGraphicsGetImageFromCurrentImageContext()
        UIGraphicsEndImageContext()
        return image
    }
    
    static func applyWallTexture(scene: SCNScene, textureName: String) -> Bool {
        print("🎨 USDZPaintViewer: applyWallTexture called with textureName: \(textureName)")
        print("🎨 USDZPaintViewer: Scene has \(scene.rootNode.childNodes.count) child nodes")
        
        guard let textureImage = loadTextureImage(name: textureName) else {
            print("❌ USDZPaintViewer: Failed to load wall texture: \(textureName)")
            return false
        }

        print("✅ USDZPaintViewer: Successfully loaded texture image: \(textureName)")
        
        var appliedCount = 0
        var totalNodes = 0
        var allNodeNames: [String] = []
        
        // First pass: collect all node names for debugging
        scene.rootNode.enumerateChildNodes { node, _ in
            totalNodes += 1
            let nodeName = node.name?.lowercased() ?? "unnamed"
            allNodeNames.append(nodeName)
            print("🔍 USDZPaintViewer: Node \(totalNodes): '\(nodeName)' - Geometry: \(node.geometry != nil)")
        }
        
        print("🔍 USDZPaintViewer: All node names: \(allNodeNames)")
        
        // Second pass: apply textures with broader matching
        scene.rootNode.enumerateChildNodes { node, _ in
            let nodeName = node.name?.lowercased() ?? "unnamed"
            
            // Try multiple patterns to find wall nodes
            let isWallNode = nodeName.contains("wall") || 
                            nodeName.contains("surface") ||
                            nodeName.contains("wall_") ||
                            nodeName.contains("_wall") ||
                            (nodeName.contains("room") && nodeName.contains("wall")) ||
                            nodeName == "wall" ||
                            nodeName == "walls"
            
            if isWallNode {
                if let geometry = node.geometry {
                    print("✅ USDZPaintViewer: Found wall node: '\(nodeName)' - applying texture")
                    applyTextureToNode(node: node, texture: textureImage, nodeName: nodeName)
                    appliedCount += 1
                } else {
                    print("⚠️ USDZPaintViewer: Wall node '\(nodeName)' has no geometry")
                }
            } else {
                print("🔍 USDZPaintViewer: Skipping non-wall node: '\(nodeName)'")
            }
        }

        print("🎨 USDZPaintViewer: Applied wall texture '\(textureName)' to \(appliedCount) out of \(totalNodes) total nodes")
        
        // If no specific wall nodes found, try applying to all nodes with geometry (fallback)
        if appliedCount == 0 {
            print("⚠️ USDZPaintViewer: No specific wall nodes found, trying fallback approach...")
            scene.rootNode.enumerateChildNodes { node, _ in
                let nodeName = node.name?.lowercased() ?? "unnamed"
                if let geometry = node.geometry {
                    print("🔄 USDZPaintViewer: Fallback - applying texture to node: '\(nodeName)'")
                    applyTextureToNode(node: node, texture: textureImage, nodeName: nodeName)
                    appliedCount += 1
                }
            }
            print("🎨 USDZPaintViewer: Fallback applied texture to \(appliedCount) nodes")
        }
        
        return appliedCount > 0
    }

    static func applyFloorTexture(scene: SCNScene, textureName: String) -> Bool {
        print("🎨 USDZPaintViewer: applyFloorTexture called with textureName: \(textureName)")
        print("🎨 USDZPaintViewer: Scene has \(scene.rootNode.childNodes.count) child nodes")
        
        guard let textureImage = loadTextureImage(name: textureName) else {
            print("❌ USDZPaintViewer: Failed to load floor texture: \(textureName)")
            return false
        }

        print("✅ USDZPaintViewer: Successfully loaded texture image: \(textureName)")
        
        var appliedCount = 0
        var totalNodes = 0
        var allNodeNames: [String] = []
        
        // First pass: collect all node names for debugging
        scene.rootNode.enumerateChildNodes { node, _ in
            totalNodes += 1
            let nodeName = node.name?.lowercased() ?? "unnamed"
            allNodeNames.append(nodeName)
            print("🔍 USDZPaintViewer: Node \(totalNodes): '\(nodeName)' - Geometry: \(node.geometry != nil)")
        }
        
        print("🔍 USDZPaintViewer: All node names: \(allNodeNames)")
        
        // Second pass: apply textures with broader matching
        scene.rootNode.enumerateChildNodes { node, _ in
            let nodeName = node.name?.lowercased() ?? "unnamed"
            
            // Try multiple patterns to find floor nodes
            let isFloorNode = nodeName.contains("floor") || 
                             nodeName.contains("ground") || 
                             nodeName.contains("surface") ||
                             nodeName.contains("plane") ||
                             nodeName.contains("base") ||
                             nodeName.contains("bottom") ||
                             (nodeName.contains("room") && nodeName.contains("floor")) ||
                             nodeName == "floor" ||
                             nodeName == "ground"
            
            if isFloorNode {
                if let geometry = node.geometry {
                    print("✅ USDZPaintViewer: Found floor node: '\(nodeName)' - applying texture")
                    applyTextureToNode(node: node, texture: textureImage, nodeName: nodeName)
                    appliedCount += 1
                } else {
                    print("⚠️ USDZPaintViewer: Floor node '\(nodeName)' has no geometry")
                }
            } else {
                print("🔍 USDZPaintViewer: Skipping non-floor node: '\(nodeName)'")
            }
        }

        print("🎨 USDZPaintViewer: Applied floor texture '\(textureName)' to \(appliedCount) out of \(totalNodes) total nodes")
        
        // If no specific floor nodes found, try applying to all nodes with geometry (fallback)
        if appliedCount == 0 {
            print("⚠️ USDZPaintViewer: No specific floor nodes found, trying fallback approach...")
            scene.rootNode.enumerateChildNodes { node, _ in
                let nodeName = node.name?.lowercased() ?? "unnamed"
                if let geometry = node.geometry {
                    print("🔄 USDZPaintViewer: Fallback - applying texture to node: '\(nodeName)'")
                    applyTextureToNode(node: node, texture: textureImage, nodeName: nodeName)
                    appliedCount += 1
                }
            }
            print("🎨 USDZPaintViewer: Fallback applied texture to \(appliedCount) nodes")
        }
        
        return appliedCount > 0
    }

    static func applyTextureToNode(node: SCNNode, texture: UIImage, nodeName: String) {
        guard let geometry = node.geometry else { return }

        print("🎨 USDZPaintViewer: Applying texture to node: '\(nodeName)'")
        print("🎨 USDZPaintViewer: Texture image size: \(texture.size)")
        
        let material = SCNMaterial()
        
        // CRITICAL: Set diffuse texture as the PRIMARY content
        material.diffuse.contents = texture
        material.diffuse.wrapS = .repeat
        material.diffuse.wrapT = .repeat
        
        // Make texture HIGHLY visible by setting diffuse color to white
        material.diffuse.intensity = 1.0
        
        // Use constant lighting model for maximum texture visibility
        material.lightingModel = .constant
        
        // Ensure material is visible from both sides
        material.isDoubleSided = true
        
        // Disable other material properties that might interfere
        material.specular.contents = UIColor.black
        material.emission.contents = UIColor.black
        material.normal.contents = nil
        material.roughness.contents = nil
        material.metalness.contents = nil
        
        // Set minimal texture scaling for maximum visibility
        if nodeName.contains("wall") {
            material.diffuse.contentsTransform = SCNMatrix4MakeScale(1.0, 1.0, 1.0)
            print("🎨 USDZPaintViewer: Applied wall texture with 1x scaling (full size)")
        } else if nodeName.contains("floor") {
            material.diffuse.contentsTransform = SCNMatrix4MakeScale(1.0, 1.0, 1.0)
            print("🎨 USDZPaintViewer: Applied floor texture with 1x scaling (full size)")
        } else {
            material.diffuse.contentsTransform = SCNMatrix4MakeScale(1.0, 1.0, 1.0)
            print("🎨 USDZPaintViewer: Applied texture with 1x scaling (full size)")
        }

        // Replace all materials with our new textured material
        geometry.materials = [material]
        
        print("✅ USDZPaintViewer: Successfully applied HIGHLY VISIBLE texture to '\(nodeName)'")
        print("✅ USDZPaintViewer: Using constant lighting model for maximum visibility")
    }

    /**
     * FIX: Correctly loads a texture image from the Flutter assets bundle
     * by using FlutterDartProject.lookupKey(forAsset:).
     */
    static func loadTextureImage(name: String) -> UIImage? {
        print("🔍 USDZPaintViewer: Loading texture: '\(name)'")
        
        // Handle "none" case
        if name == "none" {
            print("✅ USDZPaintViewer: Texture 'none' - returning nil")
            return nil
        }
        
        // --- START OF FIX: Flutter-native asset lookup mechanism ---
        
        // 1. Try resolving for a .jpg file
        let jpgAssetPath = "assets/textures/\(name).jpg"
        var key = FlutterDartProject.lookupKey(forAsset: jpgAssetPath)
        print("🔍 USDZPaintViewer: Trying Flutter asset lookup for JPG: '\(jpgAssetPath)' -> key: '\(key)'")
        print("🔍 USDZPaintViewer: Bundle main path: \(Bundle.main.bundlePath)")
        
        if let path = Bundle.main.path(forResource: key, ofType: nil) {
            print("🔍 USDZPaintViewer: Found bundle path: \(path)")
            if let image = UIImage(contentsOfFile: path) {
                print("✅ USDZPaintViewer: SUCCESS - Loaded texture from Flutter assets (JPG): \(path)")
                print("✅ USDZPaintViewer: Image size: \(image.size)")
                return image
            } else {
                print("❌ USDZPaintViewer: Failed to create UIImage from path: \(path)")
            }
        } else {
            print("❌ USDZPaintViewer: No bundle path found for key: \(key)")
        }
        
        // 2. Fallback: Try resolving for a .png file
        let pngAssetPath = "assets/textures/\(name).png"
        key = FlutterDartProject.lookupKey(forAsset: pngAssetPath)
        print("🔍 USDZPaintViewer: Trying Flutter asset lookup for PNG: '\(pngAssetPath)' -> key: '\(key)'")
        
        if let path = Bundle.main.path(forResource: key, ofType: nil) {
            if let image = UIImage(contentsOfFile: path) {
                print("✅ USDZPaintViewer: SUCCESS - Loaded texture from Flutter assets (PNG): \(path)")
                print("✅ USDZPaintViewer: Image size: \(image.size)")
                return image
            }
        }
        
        // 3. Fallback: Try resolving without an explicit extension (for cases where Flutter infers it)
        let noExtAssetPath = "assets/textures/\(name)"
        key = FlutterDartProject.lookupKey(forAsset: noExtAssetPath)
        print("🔍 USDZPaintViewer: Trying Flutter asset lookup without extension: '\(noExtAssetPath)' -> key: '\(key)'")
        
        if let path = Bundle.main.path(forResource: key, ofType: nil) {
            if let image = UIImage(contentsOfFile: path) {
                print("✅ USDZPaintViewer: SUCCESS - Loaded texture from Flutter assets (No Extension): \(path)")
                print("✅ USDZPaintViewer: Image size: \(image.size)")
                return image
            }
        }
        
        // --- END OF FIX ---
        
        print("❌ USDZPaintViewer: Texture image '\(name)' not found in Flutter bundle via key lookup.")
        
        // If necessary, you can keep the Assets Catalog lookup as a last resort, 
        // but the Flutter lookup is the primary fix.
        print("🔍 USDZPaintViewer: Trying Assets Catalog as fallback...")
        if let image = UIImage(named: name) {
            print("✅ USDZPaintViewer: SUCCESS - Loaded texture from Assets Catalog: \(name)")
            print("✅ USDZPaintViewer: Image size: \(image.size)")
            return image
        }

        print("❌ USDZPaintViewer: FAILED - Texture '\(name)' not found in Flutter assets or Assets Catalog")
        return nil
    }
    
    static func debugTextureLoading(textureName: String) -> [String: Any] {
        var debugInfo: [String: Any] = [:]
        
        print("🔍 USDZPaintViewer: DEBUG - Testing texture loading for: '\(textureName)'")
        
        // Test FlutterDartProject lookup
        let jpgAssetPath = "assets/textures/\(textureName).jpg"
        let key = FlutterDartProject.lookupKey(forAsset: jpgAssetPath)
        debugInfo["flutter_lookup_key"] = key
        debugInfo["flutter_asset_path"] = jpgAssetPath
        debugInfo["bundle_path"] = Bundle.main.bundlePath
        
        print("🔍 USDZPaintViewer: DEBUG - Flutter key: '\(key)'")
        
        // Test bundle path resolution
        if let path = Bundle.main.path(forResource: key, ofType: nil) {
            debugInfo["bundle_file_path"] = path
            debugInfo["file_exists"] = FileManager.default.fileExists(atPath: path)
            print("🔍 USDZPaintViewer: DEBUG - Bundle path: '\(path)'")
            print("🔍 USDZPaintViewer: DEBUG - File exists: \(FileManager.default.fileExists(atPath: path))")
        } else {
            debugInfo["bundle_file_path"] = "NOT_FOUND"
            debugInfo["file_exists"] = false
            print("🔍 USDZPaintViewer: DEBUG - Bundle path NOT FOUND")
        }
        
        // Test actual texture loading
        if let image = loadTextureImage(name: textureName) {
            debugInfo["texture_loaded"] = true
            debugInfo["image_size"] = "\(image.size.width)x\(image.size.height)"
            print("🔍 USDZPaintViewer: DEBUG - Texture loaded successfully: \(image.size)")
        } else {
            debugInfo["texture_loaded"] = false
            print("🔍 USDZPaintViewer: DEBUG - Texture loading failed")
        }
        
        return debugInfo
    }
    
}
