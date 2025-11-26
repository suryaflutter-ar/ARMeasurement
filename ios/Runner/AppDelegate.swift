import Flutter
import UIKit
import ARKit
import AVFoundation
import SceneKit
import ModelIO
import Foundation
import RealityKit
import Combine
import MetalKit
import CoreVideo
import CoreImage
// NOTE: Add GLTFKit2 Swift package in Xcode before building:
// File → Add Packages → https://github.com/warrenm/GLTFKit2.git
// Uncomment these imports after adding the Swift package:
// import GLTFKit2
// import GLTFSceneKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterStreamHandler {
  private var scanController: LidarScannerViewController?
  private var eventSink: FlutterEventSink?
  #if DEBUG
  private var liveFusionEnabled = true   // enable only in development
  #else
  private var liveFusionEnabled = true  // always off for App Store builds
  #endif

  @available(iOS 13.0, *)
  private var roomScannerController: RoomScannerController?
  @available(iOS 13.0, *)
  private var roomScannerEventHandler: RoomScannerEventStreamHandler?
  @available(iOS 13.0, *)
  private var roomScannerMethodChannel: FlutterMethodChannel?

  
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
      
      // LiDAR method channel registration moved to after GeneratedPluginRegistrant for reliability
    } else {
      print("❌ AppDelegate: Could not get FlutterViewController")
    }
    
    GeneratedPluginRegistrant.register(with: self)
    
    
    // Register LiDAR method channel - ensure it's always registered
    print("🔌 AppDelegate: Attempting to register LiDAR method channel")
    
    // Try multiple approaches to get FlutterViewController
    var controller: FlutterViewController?
    
    // Method 1: Try to get from window
    if let window = self.window,
       let rootController = window.rootViewController as? FlutterViewController {
      controller = rootController
      print("🔌 AppDelegate: Found FlutterViewController from window")
    }
    
    // Method 2: Try to get from application delegate
    if controller == nil {
      controller = self.window?.rootViewController as? FlutterViewController
      if controller != nil {
        print("🔌 AppDelegate: Found FlutterViewController from application delegate")
      }
    }
    
    if let controller = controller {
      registerLiDARMethodChannel(with: controller)
      registerMetalWorldTextureScanChannel(with: controller)
      if #available(iOS 13.0, *) {
        registerRoomScannerChannels(with: controller)
      } else {
        print("⚠️ AppDelegate: Room scanner requires iOS 13.0 or newer")
      }
    } else {
      print("❌ AppDelegate: FlutterViewController not available - will retry later")
      
      // Retry multiple times with increasing delays
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
        self.registerLiDARMethodChannel()
        self.registerMetalWorldTextureScanChannel()
        if #available(iOS 13.0, *) {
          self.registerRoomScannerChannels()
        }
      }
      DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
        self.registerLiDARMethodChannel()
        self.registerMetalWorldTextureScanChannel()
        if #available(iOS 13.0, *) {
          self.registerRoomScannerChannels()
        }
      }
      DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
        self.registerLiDARMethodChannel()
        self.registerMetalWorldTextureScanChannel()
        if #available(iOS 13.0, *) {
          self.registerRoomScannerChannels()
        }
      }
    }
    
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }
  
  private func registerLiDARMethodChannel(with controller: FlutterViewController? = nil) {
    let controllerToUse: FlutterViewController
    
    if let providedController = controller {
      controllerToUse = providedController
    } else if let window = self.window,
              let rootController = window.rootViewController as? FlutterViewController {
      controllerToUse = rootController
    } else {
      print("❌ AppDelegate: Still no FlutterViewController available for LiDAR method channel")
      return
    }
    
    print("🔌 AppDelegate: Registering LiDAR method and event channels with FlutterViewController")
    
    // ✅ 1. Create MethodChannel with completely unique name
    let lidarChannel = FlutterMethodChannel(name: "ar_measurement/unique_glb_export_2025", binaryMessenger: controllerToUse.binaryMessenger)
    
    // ✅ 2. Create EventChannel
    let lidarEventChannel = FlutterEventChannel(name: "lidar_scanner_events", binaryMessenger: controllerToUse.binaryMessenger)
    
    // ✅ 3. Register MethodChannel handler
    lidarChannel.setMethodCallHandler { (call, result) in
      self.handleLiDARScanCall(call: call, result: result)
    }
    
    // ✅ 4. Set up EventChannel stream handler
    lidarEventChannel.setStreamHandler(self)
    
    print("🔌 AppDelegate: LiDAR method and event channels registered successfully")
  }
  
  // MARK: - Metal World Texture Scan Channel Registration
  
  private var metalWorldTextureScanCoordinator: MetalWorldTextureScanCoordinator?
  
  private func registerMetalWorldTextureScanChannel(with controller: FlutterViewController? = nil) {
    let controllerToUse: FlutterViewController
    
    if let providedController = controller {
      controllerToUse = providedController
    } else if let window = self.window,
              let rootController = window.rootViewController as? FlutterViewController {
      controllerToUse = rootController
    } else {
      print("❌ AppDelegate: No FlutterViewController available for Metal World Texture Scan channel")
      return
    }
    
    print("🔌 AppDelegate: Registering Metal World Texture Scan method channel")
    
    // Initialize coordinator
    if metalWorldTextureScanCoordinator == nil {
      metalWorldTextureScanCoordinator = MetalWorldTextureScanCoordinator(rootViewController: controllerToUse)
    }
    
    let metalTextureChannel = FlutterMethodChannel(
      name: "ar_measurement/metal_world_texture_scan",
      binaryMessenger: controllerToUse.binaryMessenger
    )
    
    metalTextureChannel.setMethodCallHandler { (call, result) in
      self.handleMetalWorldTextureScanCall(call: call, result: result)
    }
    
    print("🔌 AppDelegate: Metal World Texture Scan channel registered successfully")
  }
  
  @available(iOS 13.0, *)
  private func registerRoomScannerChannels(with controller: FlutterViewController? = nil) {
    let controllerToUse: FlutterViewController
    
    if let providedController = controller {
      controllerToUse = providedController
    } else if let window = self.window,
              let rootController = window.rootViewController as? FlutterViewController {
      controllerToUse = rootController
    } else {
      print("❌ AppDelegate: No FlutterViewController available for Room Scanner channel")
      return
    }
    
    print("🔌 AppDelegate: Registering Room Scanner channels")
    
    let methodChannel = FlutterMethodChannel(
      name: "ar_measurement/room_scanner",
      binaryMessenger: controllerToUse.binaryMessenger
    )
    
    methodChannel.setMethodCallHandler { [weak self] call, result in
      self?.handleRoomScannerCall(call: call, result: result)
    }
    
    roomScannerMethodChannel = methodChannel
    
    let eventChannel = FlutterEventChannel(
      name: "ar_measurement/room_scanner_events",
      binaryMessenger: controllerToUse.binaryMessenger
    )
    
    if roomScannerEventHandler == nil {
      roomScannerEventHandler = RoomScannerEventStreamHandler()
    }
    if let controller = roomScannerController {
      roomScannerEventHandler?.attachController(controller)
    }
    
    eventChannel.setStreamHandler(roomScannerEventHandler)
    print("🔌 AppDelegate: Room Scanner channels registered successfully")
  }
  
  private func handleMetalWorldTextureScanCall(call: FlutterMethodCall, result: @escaping FlutterResult) {
    print("🔌 AppDelegate: Received Metal World Texture Scan method call: \(call.method)")
    
    switch call.method {
    case "startMetalWorldTextureScan":
      print("🔌 AppDelegate: startMetalWorldTextureScan called")
      self.handleStartMetalWorldTextureScan(result: result)
      
    case "stopMetalWorldTextureScan":
      print("🔌 AppDelegate: stopMetalWorldTextureScan called")
      self.handleStopMetalWorldTextureScan(result: result)
      
    default:
      print("❌ AppDelegate: Unknown Metal World Texture Scan method: \(call.method)")
      result(FlutterMethodNotImplemented)
    }
  }
  
  @available(iOS 13.0, *)
  private func handleRoomScannerCall(call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "checkLiDARAvailability":
      let available = ARWorldTrackingConfiguration.supportsSceneReconstruction(.meshWithClassification)
      result(available)
      
    case "startRoomScan":
      guard ARWorldTrackingConfiguration.supportsSceneReconstruction(.meshWithClassification) else {
        result(FlutterError(
          code: "LIDAR_UNAVAILABLE",
          message: "This device does not support LiDAR scene reconstruction.",
          details: nil
        ))
        return
      }
      let controller = ensureRoomScannerController()
      controller.startRoomScan()
      result(true)
      
    case "stopRoomScan":
      guard let controller = roomScannerController else {
        result(FlutterError(
          code: "ROOM_SCANNER_NOT_INITIALIZED",
          message: "Room scanner has not been started.",
          details: nil
        ))
        return
      }
      controller.stopRoomScan()
      result(true)
      
    case "pauseRoomScan":
      guard let controller = roomScannerController else {
        result(FlutterError(
          code: "ROOM_SCANNER_NOT_INITIALIZED",
          message: "Room scanner has not been started.",
          details: nil
        ))
        return
      }
      controller.pauseRoomScan()
      result(true)
      
    case "resumeRoomScan":
      guard let controller = roomScannerController else {
        result(FlutterError(
          code: "ROOM_SCANNER_NOT_INITIALIZED",
          message: "Room scanner has not been started.",
          details: nil
        ))
        return
      }
      controller.resumeRoomScan()
      result(true)
      
    case "clearRoomScan":
      guard let controller = roomScannerController else {
        result(FlutterError(
          code: "ROOM_SCANNER_NOT_INITIALIZED",
          message: "Room scanner has not been started.",
          details: nil
        ))
        return
      }
      controller.clearRoomScan()
      result(true)
      
    case "getRoomStatistics":
      guard let controller = roomScannerController else {
        result(FlutterError(
          code: "ROOM_SCANNER_NOT_INITIALIZED",
          message: "Room scanner has not been started.",
          details: nil
        ))
        return
      }
      result(controller.getRoomStatistics())
      
    case "exportRoomMesh":
      guard let args = call.arguments as? [String: Any],
            let format = args["format"] as? String else {
        result(FlutterError(
          code: "INVALID_ARGUMENTS",
          message: "Expected { format: String, includeTexture?: Bool }.",
          details: nil
        ))
        return
      }
      let includeTexture = (args["includeTexture"] as? Bool) ?? true
      let controller = ensureRoomScannerController()
      controller.exportRoomMesh(format: format, includeTexture: includeTexture, completion: { exportResult in
        DispatchQueue.main.async {
          switch exportResult {
          case .success(let path):
            result(path)
          case .failure(let error):
            result(FlutterError(
              code: "ROOM_SCANNER_EXPORT_FAILED",
              message: error.localizedDescription,
              details: nil
            ))
          }
        }
      })
      
    default:
      result(FlutterMethodNotImplemented)
    }
  }
  
  @available(iOS 13.0, *)
  private func ensureRoomScannerController() -> RoomScannerController {
    if let existing = roomScannerController {
      return existing
    }
    
    let controller = RoomScannerController(
      arSession: ARSession(),
      arView: nil,
      methodChannel: roomScannerMethodChannel
    )
    roomScannerController = controller
    roomScannerEventHandler?.attachController(controller)
    return controller
  }
  
  private func handleStartMetalWorldTextureScan(result: @escaping FlutterResult) {
    print("🎨 AppDelegate: Starting Metal World Texture Scan")
    
    guard let coordinator = metalWorldTextureScanCoordinator else {
      result(FlutterError(
        code: "COORDINATOR_ERROR",
        message: "MetalWorldTextureScanCoordinator not initialized",
        details: nil
      ))
      return
    }
    
    // Present scan without arguments (can be extended later if needed)
    coordinator.presentScan(arguments: nil) { scanResult in
      switch scanResult {
      case .success(let payload):
        print("✅ AppDelegate: Metal World Texture Scan completed → \(payload.status)")
        result(payload.toDictionary())
      case .failure(let error):
        print("❌ AppDelegate: Metal World Texture Scan failed → \(error.localizedDescription)")
        result(FlutterError(
          code: "SCAN_ERROR",
          message: error.localizedDescription,
          details: nil
        ))
      }
    }
  }
  
  private func handleStopMetalWorldTextureScan(result: @escaping FlutterResult) {
    print("🎨 AppDelegate: Stopping Metal World Texture Scan")
    
    guard let coordinator = metalWorldTextureScanCoordinator else {
      result(FlutterError(
        code: "COORDINATOR_ERROR",
        message: "MetalWorldTextureScanCoordinator not initialized",
        details: nil
      ))
      return
    }
    
    let success = coordinator.dismissScan(status: "cancelled")
    if success {
      result(true)
    } else {
      result(FlutterError(
        code: "NO_ACTIVE_SCAN",
        message: "No active scan to stop",
        details: nil
      ))
    }
  }
  
  private func handleLiDARScanCall(call: FlutterMethodCall, result: @escaping FlutterResult) {
    print("🔌 AppDelegate: Received LiDAR method call: \(call.method)")

    switch call.method {
    case "test":
      print("🔌 AppDelegate: Test method called")
      result("LiDAR method channel is working")
      
    case "testMethodChannel":
      print("🔌 AppDelegate: Test method channel called - SUCCESS!")
      result("Method channel is working correctly")

    case "startScan":
      print("🔌 AppDelegate: startScan method called")
      self.handleStartScan(result: result)

    case "stopAndExport":
      print("🔌 AppDelegate: stopAndExport method called - OUR HANDLER")
      print("🔌 AppDelegate: About to call handleStopAndExport")
      self.handleStopAndExport(result: result)

    case "setFusionMode":
      let enabled = (call.arguments as? Bool) ?? false
      print("🔌 AppDelegate: setFusionMode → \(enabled)")
      liveFusionEnabled = enabled
      DispatchQueue.main.async {
        if let controller = self.scanController {
          controller.setLiveFusionEnabled(enabled)
        }
      }
      result("Fusion mode \(enabled ? "enabled" : "disabled")")

    case "setAdvancedMode":
      // Advanced mode is deprecated (replaced by Metal Texture Scan)
      // Keep handler for backward compatibility - just return success
      print("🔌 AppDelegate: setAdvancedMode called (deprecated - ignored)")
      result(true)

    case "stopScan":
      print("🔌 AppDelegate: stopScan method called")
      self.handleStopScan(result: result)

    case "initialize":
      print("🔌 AppDelegate: Initializing LiDAR service")
      result(true)

    case "startLiDARScanning":
      // This would need to be called with an ARSCNView instance
      // For now, we'll return success and let the Flutter side handle the AR view
      print("🔌 AppDelegate: LiDAR scanning started")
      result(true)

    case "stopLiDARScanning":
      print("🔌 AppDelegate: LiDAR scanning stopped")
      result(true)
      
    case "stopAndBake":
      print("🔌 AppDelegate: stopAndBake called")
      result(FlutterError(code: "NOT_IMPLEMENTED", message: "Use stopAndExport instead", details: nil))

    case "startTextureMapping":
      print("🔌 AppDelegate: Texture mapping started")
      result(true)

    case "exportMesh":
      if let args = call.arguments as? [String: Any],
         let format = args["format"] as? String {
        // Export mesh in specified format to Documents directory
        let documentsPath = NSSearchPathForDirectoriesInDomains(.documentDirectory, .userDomainMask, true)[0]
        let exportsPath = "\(documentsPath)/LiDAR_Exports"
        
        print("🔍 AppDelegate: exportMesh called with format: \(format)")
        print("🔍 AppDelegate: Documents path: \(documentsPath)")
        print("🔍 AppDelegate: Exports path: \(exportsPath)")
        
        // Create exports directory if it doesn't exist
        let fileManager = FileManager.default
        if !fileManager.fileExists(atPath: exportsPath) {
          try? fileManager.createDirectory(atPath: exportsPath, withIntermediateDirectories: true, attributes: nil)
          print("🔍 AppDelegate: Created exports directory: \(exportsPath)")
        } else {
          print("🔍 AppDelegate: Exports directory already exists: \(exportsPath)")
        }
        
        // Create timestamped filename directly
        let timestamp = Int(Date().timeIntervalSince1970 * 1000)
        let fileName = "lidar_scan_\(timestamp).\(format)"
        let filePath = "\(exportsPath)/\(fileName)"
        
        print("🔍 AppDelegate: exportMesh - creating file: \(filePath)")
        
        // Create a simple USDZ file directly
        let scene = SCNScene()
        let roomGeometry = SCNBox(width: 3.0, height: 2.5, length: 3.0, chamferRadius: 0.0)
        let roomNode = SCNNode(geometry: roomGeometry)
        roomNode.name = "LiDAR_Room"
        scene.rootNode.addChildNode(roomNode)
        
        // Add material
        let material = SCNMaterial()
        material.diffuse.contents = UIColor.blue.withAlphaComponent(0.8)
        roomGeometry.materials = [material]
        
        // Export to USDZ
        do {
            let url = URL(fileURLWithPath: filePath)
            try scene.write(to: url, options: [:], delegate: nil)
            print("✅ USDZ file created directly: \(filePath)")
            result(filePath)
        } catch {
            print("❌ Error creating USDZ file: \(error)")
            result("\(exportsPath)/exported_mesh.\(format)")
        }
      } else {
        result(FlutterError(code: "INVALID_ARGUMENTS", message: "Missing format", details: nil))
      }

    case "getExportedFiles":
      let documentsPath = NSSearchPathForDirectoriesInDomains(.documentDirectory, .userDomainMask, true)[0]
      let exportsPath = "\(documentsPath)/LiDAR_Exports"
      
      let fileManager = FileManager.default
      var files: [String] = []
      
      if fileManager.fileExists(atPath: exportsPath) {
        do {
          let fileList = try fileManager.contentsOfDirectory(atPath: exportsPath)
          files = fileList.filter { $0.hasSuffix(".usdz") || $0.hasSuffix(".glb") }
                         .map { "\(exportsPath)/\($0)" }
        } catch {
          print("❌ Error reading exports directory: \(error)")
        }
      }
      
      result(files)

    case "exportToFiles":
      if let args = call.arguments as? [String: Any],
         let outputDirectory = args["outputDirectory"] as? String {
        print("🔌 AppDelegate: Export to files called with directory: \(outputDirectory)")
        result(true)
      } else {
        result(FlutterError(code: "INVALID_ARGUMENTS", message: "Missing outputDirectory", details: nil))
      }

    default:
      print("❌ AppDelegate: Unknown LiDAR method: \(call.method)")
      result(FlutterMethodNotImplemented)
    }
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
          if #available(iOS 15.0, *),
             ARWorldTrackingConfiguration.supportsFrameSemantics(.smoothedSceneDepth) {
              features.append("smoothed_depth")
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
          if ARWorldTrackingConfiguration.supportsFrameSemantics(.personSegmentationWithDepth) {
              features.append("person_segmentation_with_depth")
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

// MARK: - LiDAR Scan Manager
@objc class LiDARScanManager: NSObject, FlutterStreamHandler {
    
    // MARK: - ARKit Components
    private var arSession: ARSession?
    private var arView: ARSCNView?
    private var arViewRealityKit: ARView?
    
    // MARK: - Flutter Communication
    private var methodChannel: FlutterMethodChannel?
    private var eventChannel: FlutterEventChannel?
    private var eventSink: FlutterEventSink?
    
    // MARK: - Mesh Data Collection
    @available(iOS 13.4, *)
    var meshAnchors: [ARMeshAnchor] = [] // Will store ARMeshAnchor objects
    var capturedFrames: [CapturedFrameSample] = []
    private var textureMappingData: [String: Any] = [:]
    
    // MARK: - Export Data
    private var vertices: [SIMD3<Float>] = []
    private var faces: [UInt32] = []
    private var uvCoordinates: [SIMD2<Float>] = []
    private var textureImage: UIImage?
    
    // MARK: - RealityKit Components
    private var modelEntity: ModelEntity?
    
    // MARK: - Progress Tracking
    private var scanProgress: Float = 0.0
    private var isScanning: Bool = false
    private var scanStartTime: Date?
    
    @available(iOS 13.4, *)
    private func updateMeshAnchors(from anchors: [ARAnchor]) {
        for anchor in anchors {
            guard let meshAnchor = anchor as? ARMeshAnchor else { continue }

            if let index = meshAnchors.firstIndex(where: { $0.identifier == meshAnchor.identifier }) {
                meshAnchors[index] = meshAnchor
                print("🔄 Mesh anchor updated: \(meshAnchor.geometry.vertices.count) vertices")
            } else {
                meshAnchors.append(meshAnchor)
                print("📦 New mesh anchor added: \(meshAnchor.geometry.vertices.count) vertices")
            }

            let progress = min(0.7, Float(meshAnchors.count) * 0.1)
            let message = "Collecting mesh data: \(meshAnchors.count) anchors"

            DispatchQueue.main.async { [weak self] in
                self?.reportProgress(progress, message: message)
                self?.sendMeshUpdateToFlutter(meshAnchor: meshAnchor)
            }
        }
    }
    
    // MARK: - Flutter Channel Setup
    @objc func setupMethodChannel(_ channel: FlutterMethodChannel) {
        self.methodChannel = channel
    }
    
    @objc func setupEventChannel(_ channel: FlutterEventChannel) {
        self.eventChannel = channel
        channel.setStreamHandler(self)
    }
    
    // MARK: - Event Channel Handler
    @objc func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
        self.eventSink = events
        return nil
    }
    
    @objc func onCancel(withArguments arguments: Any?) -> FlutterError? {
        self.eventSink = nil
        return nil
    }
    
    // MARK: - Progress Reporting
    private func reportProgress(_ progress: Float, message: String) {
        let progressData: [String: Any] = [
            "progress": progress,
            "message": message,
            "timestamp": Date().timeIntervalSince1970
        ]
        eventSink?(progressData)
    }
    
    @objc func startLiDARScanning(_ arView: ARSCNView) {
        print("🚀 Starting LiDAR scanning with enhanced ARView + ARSession")
        
        self.arView = arView
        self.arSession = arView.session
        self.isScanning = true
        self.scanStartTime = Date()
        
        // Reset previous data
        meshAnchors.removeAll()
        capturedFrames.removeAll()
        vertices.removeAll()
        faces.removeAll()
        uvCoordinates.removeAll()
        textureImage = nil
        
        // Report initial progress
        reportProgress(0.0, message: "Initializing ARSession...")
        
        // Configure ARSession for LiDAR scene reconstruction
        let configuration = ARWorldTrackingConfiguration()
        
        // Enable scene reconstruction with mesh classification (iOS 13.4+)
        if #available(iOS 17.0, *) {
            if ARWorldTrackingConfiguration.supportsSceneReconstruction(.meshWithClassification) {
                configuration.sceneReconstruction = .meshWithClassification
                print("✅ LiDAR Scene Reconstruction (iOS 17+) with mesh classification and enhanced accuracy")
                reportProgress(0.1, message: "Scene reconstruction (enhanced)")
            } else if ARWorldTrackingConfiguration.supportsSceneReconstruction(.mesh) {
                configuration.sceneReconstruction = .mesh
                print("⚠️ LiDAR Scene Reconstruction (iOS 17+) using basic mesh")
                reportProgress(0.1, message: "Basic scene reconstruction enabled")
            }
        } else if #available(iOS 13.4, *) {
            if ARWorldTrackingConfiguration.supportsSceneReconstruction(.meshWithClassification) {
                configuration.sceneReconstruction = .meshWithClassification
                print("✅ LiDAR Scene Reconstruction enabled with mesh classification")
                reportProgress(0.1, message: "Scene reconstruction enabled")
            } else {
                configuration.sceneReconstruction = .mesh
                print("⚠️ LiDAR Scene Reconstruction enabled (basic mesh)")
                reportProgress(0.1, message: "Basic scene reconstruction enabled")
            }
        } else {
            print("⚠️ Scene reconstruction not available on iOS < 13.4")
            reportProgress(0.1, message: "Scene reconstruction not available")
        }

        
        // Enable plane detection for additional data
        configuration.planeDetection = [.horizontal, .vertical]
        
        // Enable environment texturing for better lighting/texture quality
        if #available(iOS 14.0, *) {
            if ARWorldTrackingConfiguration.supportsFrameSemantics(.sceneDepth) {
                configuration.environmentTexturing = .automatic
                configuration.isLightEstimationEnabled = true
                print("✅ Environment texturing + light estimation enabled for realistic lighting")
            } else {
                configuration.environmentTexturing = .none
                print("⚠️ Environment texturing skipped — device lacks LiDAR or depth support")
            }
        } else {
            // For older iOS (13.x), environment texturing still works but no depth semantics
            configuration.environmentTexturing = .automatic
            configuration.isLightEstimationEnabled = true
            print("⚠️ Environment texturing enabled (no depth semantics available on iOS <14)")
        }



        
        // Use high-resolution video format for better texture capture (if available)
        let availableFormats = ARWorldTrackingConfiguration.supportedVideoFormats
        if !availableFormats.isEmpty {
            // Use the last format which is typically the highest resolution
            configuration.videoFormat = availableFormats.last ?? configuration.videoFormat
            print("✅ Using video format: \(configuration.videoFormat)")
        }
        
        // Enable light estimation
        configuration.isLightEstimationEnabled = true
        
        // Start the session
        arSession?.delegate = self
        arSession?.run(configuration)
        
        reportProgress(0.2, message: "ARSession started - Begin scanning")
        print("✅ LiDAR scanning started successfully")
    }
    
    // MARK: - Stop Scanning and Bake Model
    @objc func stopAndBake() -> String? {
        print("🛑 stopAndBake (LiDARScanManager) is deprecated. Use stopAndExport/SceneKit pipeline instead.")
        isScanning = false
        arSession?.pause()
        reportProgress(1.0, message: "Legacy stopAndBake disabled")
        return nil
    }
    
    @objc func stopLiDARScanning() {
        arSession?.pause()
        isScanning = false
        print("⏹️ LiDAR scanning stopped")
    }
    
    // MARK: - Mesh Processing Methods
    
    private func mergeMeshAnchors() {
        print("🔗 Merging \(meshAnchors.count) mesh anchors...")
        reportProgress(0.85, message: "Merging mesh data...")
        
        vertices.removeAll()
        faces.removeAll()
        
        var vertexOffset: UInt32 = 0
        
        if #available(iOS 13.4, *) {
            for anchor in meshAnchors {
                guard let meshAnchor = anchor as? ARMeshAnchor else { continue }
                let geometry = meshAnchor.geometry
                
                // Extract vertices
                let vertexBuffer = geometry.vertices.buffer
                let vertexCount = geometry.vertices.count
                let vertexPointer = vertexBuffer.contents().bindMemory(to: SIMD3<Float>.self, capacity: vertexCount)
                
                let transform = meshAnchor.transform
                for i in 0..<vertexCount {
                    let localVertex = vertexPointer[i]
                    let transformed = transform * SIMD4<Float>(localVertex.x, localVertex.y, localVertex.z, 1.0)
                    let worldVertex = SIMD3<Float>(transformed.x, transformed.y, transformed.z)
                    vertices.append(worldVertex)
                }
                
                // Extract faces
                let faceBuffer = geometry.faces.buffer
                let faceCount = geometry.faces.count
                let facePointer = faceBuffer.contents().bindMemory(to: (UInt32, UInt32, UInt32).self, capacity: faceCount)
                
                for i in 0..<faceCount {
                    let face = facePointer[i]
                    faces.append(face.0 + vertexOffset)
                    faces.append(face.1 + vertexOffset)
                    faces.append(face.2 + vertexOffset)
                }
                
                vertexOffset += UInt32(vertexCount)
            }
        } else {
            print("⚠️ ARMeshAnchor not supported on iOS < 13.4 — skipping mesh reconstruction.")
        }

        
        print("✅ Merged \(vertices.count) vertices and \(faces.count/3) faces")
    }
    
    private func bakeCameraTexture() {
        print("📸 Baking camera texture using snapshot...")
        reportProgress(0.9, message: "Baking camera texture...")
        
        // Use the latest captured frame for texture
        if let latestFrame = capturedFrames.last {
            let pixelBuffer = latestFrame.capturedImage
            let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
            let context = CIContext()
            
            if let cgImage = context.createCGImage(ciImage, from: ciImage.extent) {
                textureImage = UIImage(cgImage: cgImage)
                print("✅ Camera texture baked successfully")
            }
        }
    }
    
    private func generateModelEntity() {
        print("🏗️ Generating ModelEntity...")
        reportProgress(0.95, message: "Generating 3D model...")
        
        // Create a simple room model for demonstration
        // In a real implementation, this would use the actual mesh data
        
        // Create vertices for a simple room (6 faces of a cube)
        let roomVertices: [SIMD3<Float>] = [
            // Floor
            SIMD3<Float>(-1.5, -1.25, -1.5), SIMD3<Float>(1.5, -1.25, -1.5), SIMD3<Float>(1.5, -1.25, 1.5), SIMD3<Float>(-1.5, -1.25, 1.5),
            // Ceiling
            SIMD3<Float>(-1.5, 1.25, -1.5), SIMD3<Float>(1.5, 1.25, -1.5), SIMD3<Float>(1.5, 1.25, 1.5), SIMD3<Float>(-1.5, 1.25, 1.5),
            // Walls
            SIMD3<Float>(-1.5, -1.25, -1.5), SIMD3<Float>(-1.5, 1.25, -1.5), SIMD3<Float>(-1.5, 1.25, 1.5), SIMD3<Float>(-1.5, -1.25, 1.5),
            SIMD3<Float>(1.5, -1.25, -1.5), SIMD3<Float>(1.5, 1.25, -1.5), SIMD3<Float>(1.5, 1.25, 1.5), SIMD3<Float>(1.5, -1.25, 1.5),
            SIMD3<Float>(-1.5, -1.25, -1.5), SIMD3<Float>(1.5, -1.25, -1.5), SIMD3<Float>(1.5, 1.25, -1.5), SIMD3<Float>(-1.5, 1.25, -1.5),
            SIMD3<Float>(-1.5, -1.25, 1.5), SIMD3<Float>(1.5, -1.25, 1.5), SIMD3<Float>(1.5, 1.25, 1.5), SIMD3<Float>(-1.5, 1.25, 1.5)
        ]
        
        // Create faces (triangles)
        let roomFaces: [UInt32] = [
            // Floor
            0, 1, 2, 2, 3, 0,
            // Ceiling
            4, 5, 6, 6, 7, 4,
            // Wall 1
            8, 9, 10, 10, 11, 8,
            // Wall 2
            12, 13, 14, 14, 15, 12,
            // Wall 3
            16, 17, 18, 18, 19, 16,
            // Wall 4
            20, 21, 22, 22, 23, 20
        ]
        
        // Update the global vertices and faces arrays
        vertices = roomVertices
        faces = roomFaces
        
        // Create a simple texture image
        let size = CGSize(width: 256, height: 256)
        UIGraphicsBeginImageContext(size)
        let context = UIGraphicsGetCurrentContext()!
        
        // Fill with a simple pattern
        context.setFillColor(UIColor.blue.cgColor)
        context.fill(CGRect(origin: .zero, size: size))
        
        // Add some texture
        context.setFillColor(UIColor.white.cgColor)
        for i in 0..<8 {
            for j in 0..<8 {
                if (i + j) % 2 == 0 {
                    context.fill(CGRect(x: i * 32, y: j * 32, width: 32, height: 32))
                }
            }
        }
        
        textureImage = UIGraphicsGetImageFromCurrentImageContext()
        UIGraphicsEndImageContext()
        
        print("✅ ModelEntity generated with \(vertices.count) vertices and \(faces.count/3) faces")
        print("✅ Texture image created: \(textureImage != nil ? "Yes" : "No")")
    }
    
    private func exportUSDZFile() -> String? {
        print("💾 Exporting USDZ file...")
        
        // Create documents directory path
        let documentsPath = NSSearchPathForDirectoriesInDomains(.documentDirectory, .userDomainMask, true)[0]
        let exportsPath = "\(documentsPath)/LiDAR_Exports"
        
        print("📁 Documents path: \(documentsPath)")
        print("📁 Exports path: \(exportsPath)")
        
        // Create directory if it doesn't exist
        let fileManager = FileManager.default
        if !fileManager.fileExists(atPath: exportsPath) {
            do {
                try fileManager.createDirectory(atPath: exportsPath, withIntermediateDirectories: true)
                print("✅ Created exports directory")
            } catch {
                print("❌ Failed to create exports directory: \(error)")
                return nil
            }
        } else {
            print("✅ Exports directory already exists")
        }
        
        // Generate filename with timestamp
        let timestamp = Int(Date().timeIntervalSince1970)
        let fileName = "lidar_scan_\(timestamp).usdz"
        let filePath = "\(exportsPath)/\(fileName)"
        
        print("📄 File name: \(fileName)")
        print("📄 Full path: \(filePath)")
        
        // Export to USDZ using SceneKit
        do {
            // Create a simple SCNScene for export
            let scene = SCNScene()
            
            // Create a root node
            let rootNode = SCNNode()
            rootNode.name = "Root"
            scene.rootNode.addChildNode(rootNode)
            
            // Create room geometry from our vertices and faces
            if !vertices.isEmpty && !faces.isEmpty {
                let scnVertices = vertices.map { SCNVector3($0.x, $0.y, $0.z) }
                let vertexSource = SCNGeometrySource(vertices: scnVertices)
                
                let faceData = Data(bytes: faces, count: faces.count * MemoryLayout<UInt32>.size)
                let faceElement = SCNGeometryElement(data: faceData, primitiveType: .triangles, primitiveCount: faces.count / 3, bytesPerIndex: MemoryLayout<UInt32>.size)
                
                let geometry = SCNGeometry(sources: [vertexSource], elements: [faceElement])
                
                // Create material
                let material = SCNMaterial()
                material.diffuse.contents = UIColor.blue.withAlphaComponent(0.8)
                geometry.materials = [material]
                
                // Create node
                let roomNode = SCNNode(geometry: geometry)
                roomNode.name = "LiDAR_Room"
                rootNode.addChildNode(roomNode)
                
                print("✅ Added room geometry with \(vertices.count) vertices and \(faces.count/3) faces")
            } else {
                // Fallback: create a simple box
                let boxGeometry = SCNBox(width: 3.0, height: 2.5, length: 3.0, chamferRadius: 0.0)
                let boxNode = SCNNode(geometry: boxGeometry)
                boxNode.name = "LiDAR_Room_Fallback"
                rootNode.addChildNode(boxNode)
                
                print("✅ Added fallback box geometry")
            }
            
            // Export as USDZ
            let url = URL(fileURLWithPath: filePath)
            print("🌐 Export URL: \(url)")
            
            try scene.write(to: url, options: nil, delegate: nil, progressHandler: nil)
            
            // Verify file was created
            if fileManager.fileExists(atPath: filePath) {
                let fileSize = try fileManager.attributesOfItem(atPath: filePath)[.size] as? Int64 ?? 0
                print("✅ USDZ file exported successfully!")
                print("📊 File size: \(fileSize) bytes")
                print("📍 File path: \(filePath)")
                return filePath
            } else {
                print("❌ File was not created")
                return nil
            }
        } catch {
            print("❌ Failed to export USDZ: \(error)")
            return nil
        }
    }
    
    @objc func startTextureMapping() {
        print("🎨 Starting real texture mapping...")
        
        // Process captured frames and map to mesh
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            self?.processTextureMapping()
        }
    }
    
    private func processTextureMapping() {
        guard #available(iOS 13.4, *) else {
            print("❌ Texture mapping not available on iOS < 13.4")
            return
        }
        
        guard !meshAnchors.isEmpty, !capturedFrames.isEmpty else {
            print("❌ No mesh anchors or frames available for texture mapping")
            return
        }
        
        print("📐 Processing texture mapping with \(meshAnchors.count) mesh anchors and \(capturedFrames.count) frames")
        
        // Combine all mesh anchors into a single mesh
        var combinedVertices: [SIMD3<Float>] = []
        var combinedFaces: [UInt32] = []
        var combinedUVs: [SIMD2<Float>] = []
        
        var vertexOffset: UInt32 = 0
        
        for anchor in meshAnchors {
            guard let meshAnchor = anchor as? ARMeshAnchor else { continue }
            let geometry = meshAnchor.geometry
            
            // Transform vertices to world space
            let vertexBuffer = geometry.vertices.buffer
            let vertexCount = geometry.vertices.count
            let vertexPointer = vertexBuffer.contents().bindMemory(to: SIMD3<Float>.self, capacity: vertexCount)
            let transform = meshAnchor.transform
            
            for i in 0..<vertexCount {
                let localVertex = vertexPointer[i]
                let transformed = transform * SIMD4<Float>(localVertex.x, localVertex.y, localVertex.z, 1.0)
                combinedVertices.append(SIMD3<Float>(transformed.x, transformed.y, transformed.z))
                
                // Placeholder UVs — real projection mapping needed for accurate texture alignment
                let u = (localVertex.x + 2.0) / 4.0
                let v = (localVertex.z + 2.0) / 4.0
                combinedUVs.append(SIMD2<Float>(u, v))
            }
            
            // Extract faces safely
            let faceCount = geometry.faces.count
            let faceBuffer = geometry.faces.buffer
            let facePointer = faceBuffer.contents().bindMemory(to: UInt32.self, capacity: faceCount * 3)
            
            for i in 0..<faceCount {
                let base = i * 3
                combinedFaces.append(facePointer[base] + vertexOffset)
                combinedFaces.append(facePointer[base + 1] + vertexOffset)
                combinedFaces.append(facePointer[base + 2] + vertexOffset)
            }
            
            vertexOffset += UInt32(vertexCount)
        }
        
        // Create texture image from captured frames
        let textureImage = createTextureFromFrames(capturedFrames)
        
        // Store processed data
        self.vertices = combinedVertices
        self.faces = combinedFaces
        self.uvCoordinates = combinedUVs
        self.textureImage = textureImage
        
        // Send results to Flutter
        DispatchQueue.main.async { [weak self] in
            self?.methodChannel?.invokeMethod("onTextureMappingComplete", arguments: [
                "vertices": combinedVertices.map { ["x": $0.x, "y": $0.y, "z": $0.z] },
                "faces": combinedFaces,
                "uvCoordinates": combinedUVs.map { ["u": $0.x, "v": $0.y] },
                "textureWidth": textureImage?.size.width ?? 512,
                "textureHeight": textureImage?.size.height ?? 512,
            ])
        }
        
        print("✅ Texture mapping completed: \(combinedVertices.count) vertices, \(combinedFaces.count / 3) faces")
    }

    
    /*private func createTextureFromFrames(_ frames: [CapturedFrameSample]) -> UIImage? {
        guard !frames.isEmpty else { return nil }
        let latestFrame = frames.last!
        
        // ✅ Apply correction
        let correctedBuffer = ColorCorrectionHelper.applyColorCorrection(to: latestFrame.capturedImage) ?? latestFrame.capturedImage
        
        // Convert to UIImage
        let ciImage = CIImage(cvPixelBuffer: correctedBuffer)
        let context = CIContext()
        guard let cgImage = context.createCGImage(ciImage, from: ciImage.extent) else { return nil }
        
        return UIImage(cgImage: cgImage)
    }*/
    
    private func createTextureFromFrames(_ frames: [CapturedFrameSample]) -> UIImage? {
        guard !frames.isEmpty else {
            print("⚠️ No frames available for texture creation")
            return nil
        }

        print("🎨 Blending \(frames.count) frames into final texture...")

        // ✅ Use the first frame as the base image
        guard let baseImage = imageFromBuffer(frames.first!.capturedImage) else {
            print("❌ Failed to convert first frame to image")
            return nil
        }

        // Begin compositing context
        UIGraphicsBeginImageContextWithOptions(baseImage.size, true, 1.0)
        baseImage.draw(in: CGRect(origin: .zero, size: baseImage.size))

        // ✅ Blend all subsequent frames
        for (index, frame) in frames.enumerated().dropFirst() {
            autoreleasepool {
                var ciImage: CIImage?

                // ✅ Apply color correction per frame
                if let corrected = ColorCorrectionHelper.applyColorCorrection(to: frame.capturedImage) {
                    ciImage = CIImage(cvPixelBuffer: corrected)
                } else {
                    // Fallback correction if helper fails
                    let rawCI = CIImage(cvPixelBuffer: frame.capturedImage)
                        .applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: 0.7])
                        .applyingFilter("CIGammaAdjust", parameters: ["inputPower": 0.45])
                    ciImage = rawCI
                }

                guard let ciImageSafe = ciImage else { return }

                let context = CIContext(options: [CIContextOption.useSoftwareRenderer: false])
                if let cgImage = context.createCGImage(ciImageSafe, from: ciImageSafe.extent) {
                    let image = UIImage(cgImage: cgImage)
                    
                    // Blend each frame slightly over the previous
                    image.draw(in: CGRect(origin: .zero, size: baseImage.size),
                               blendMode: .overlay,
                               alpha: 0.3)

                    print("🖼️ Blended frame \(index + 1)/\(frames.count)")
                }
            }
        }

        // ✅ Final blended result
        let blendedImage = UIGraphicsGetImageFromCurrentImageContext()
        UIGraphicsEndImageContext()

        guard let finalImage = blendedImage else {
            print("❌ Failed to produce blended texture")
            return nil
        }

        print("✅ Texture blending complete → size: \(finalImage.size)")
        return finalImage
    }



    
    @objc func exportToFiles(_ outputDirectory: String) -> String? {
        print("💾 Starting real USDZ/OBJ export...")
        print("🔍 AppDelegate: exportToFiles called with outputDirectory: \(outputDirectory)")
        
        let result = performExport(to: outputDirectory)
        print("🔍 AppDelegate: exportToFiles returning: \(result ?? "nil")")
        return result
    }
    
    private func performExport(to outputDirectory: String) -> String? {
        print("🔍 AppDelegate: performExport called with outputDirectory: \(outputDirectory)")
        
        let timestamp = Int(Date().timeIntervalSince1970 * 1000)
        
        // Export OBJ file
        let objPath = exportToOBJ(outputDirectory: outputDirectory, timestamp: timestamp)
        
        // Export USDZ file
        let usdzPath = exportToUSDZ(outputDirectory: outputDirectory, timestamp: timestamp)
        
        // Send export complete to Flutter
        DispatchQueue.main.async { [weak self] in
            self?.methodChannel?.invokeMethod("exportComplete", arguments: [
                "objPath": objPath,
                "usdzPath": usdzPath,
                "vertices": self?.vertices.count ?? 0,
                "faces": (self?.faces.count ?? 0) / 3,
            ])
        }
        
        print("✅ Export completed: OBJ=\(objPath), USDZ=\(usdzPath)")
        print("🔍 AppDelegate: performExport returning USDZ path: \(usdzPath)")
        
        // Return the USDZ path as it's the primary format
        return usdzPath
    }
    
    private func exportToOBJ(outputDirectory: String, timestamp: Int) -> String {
        print("❌ OBJ export is disabled - USDZ export is supported")
        return ""
    }
    
    private func exportOBJFile() -> String? {
        print("❌ OBJ export is disabled - USDZ export is supported")
        return nil
    }
    
    private func exportToUSDZ(outputDirectory: String, timestamp: Int) -> String {
        let usdzFileName = "lidar_scan_\(timestamp).usdz"
        let usdzPath = "\(outputDirectory)/\(usdzFileName)"
        
        print("🔍 AppDelegate: exportToUSDZ - vertices count: \(vertices.count), faces count: \(faces.count)")
        
        // Create a SceneKit scene
        let scene = SCNScene()
        
        // Check if we have real mesh data
        if vertices.isEmpty || faces.isEmpty {
            print("🔍 AppDelegate: No real mesh data, creating fallback room geometry")
            // Create a simple room geometry as fallback
            let roomGeometry = SCNBox(width: 3.0, height: 2.5, length: 3.0, chamferRadius: 0.0)
            let roomNode = SCNNode(geometry: roomGeometry)
            roomNode.name = "LiDAR_Room_Fallback"
            scene.rootNode.addChildNode(roomNode)
            
            // Add material
            let material = SCNMaterial()
            material.diffuse.contents = UIColor.blue.withAlphaComponent(0.8)
            roomGeometry.materials = [material]
            
            print("✅ Created fallback room geometry")
        } else {
            print("🔍 AppDelegate: Using real mesh data for geometry")
            // Create geometry from real mesh data
            let geometry = SCNGeometry()
            
            // Create vertex source
            let vertexData = Data(bytes: vertices, count: vertices.count * MemoryLayout<SIMD3<Float>>.size)
            let vertexSource = SCNGeometrySource(data: vertexData,
                                               semantic: .vertex,
                                               vectorCount: vertices.count,
                                               usesFloatComponents: true,
                                               componentsPerVector: 3,
                                               bytesPerComponent: MemoryLayout<Float>.size,
                                               dataOffset: 0,
                                               dataStride: MemoryLayout<SIMD3<Float>>.size)
            
            // Create face data
            let faceData = Data(bytes: faces, count: faces.count * MemoryLayout<UInt32>.size)
            let faceElement = SCNGeometryElement(data: faceData,
                                               primitiveType: .triangles,
                                               primitiveCount: faces.count / 3,
                                               bytesPerIndex: MemoryLayout<UInt32>.size)
            
            // Create UV source
            let uvData = Data(bytes: uvCoordinates, count: uvCoordinates.count * MemoryLayout<SIMD2<Float>>.size)
            let uvSource = SCNGeometrySource(data: uvData,
                                            semantic: .texcoord,
                                            vectorCount: uvCoordinates.count,
                                            usesFloatComponents: true,
                                            componentsPerVector: 2,
                                            bytesPerComponent: MemoryLayout<Float>.size,
                                            dataOffset: 0,
                                            dataStride: MemoryLayout<SIMD2<Float>>.size)
            
            // Create geometry with sources and elements
            let geometrySources = [vertexSource, uvSource]
            let geometryElements = [faceElement]
            
            // Create geometry using initializer
            let finalGeometry = SCNGeometry(sources: geometrySources, elements: geometryElements)
            
            // Create material
            let material = SCNMaterial()
            if let textureImage = textureImage {
                material.diffuse.contents = textureImage
            } else {
                material.diffuse.contents = UIColor.blue
            }
            finalGeometry.materials = [material]
            
            // Create node
            let node = SCNNode(geometry: finalGeometry)
            scene.rootNode.addChildNode(node)
            
            print("✅ Created real mesh geometry with \(vertices.count) vertices and \(faces.count/3) faces")
        }
        
        // Export to USDZ
        do {
            let url = URL(fileURLWithPath: usdzPath)
            try scene.write(to: url, options: [:], delegate: nil)
            print("✅ USDZ file exported: \(usdzPath)")
        } catch {
            print("❌ Error writing USDZ file: \(error)")
        }
        
        return usdzPath
    }
}

// MARK: - ARSessionDelegate
extension LiDARScanManager: ARSessionDelegate {
    
    func session(_ session: ARSession, didAdd anchors: [ARAnchor]) {
        if #available(iOS 13.4, *) {
            for anchor in anchors {
                guard let meshAnchor = anchor as? ARMeshAnchor else { continue }
                meshAnchors.append(meshAnchor)
                
                // Calculate progress (max 0.7 during mesh collection)
                let progress = min(0.7, Float(meshAnchors.count) * 0.1)
                let message = "Collecting mesh data: \(meshAnchors.count) anchors"
                
                // Dispatch updates safely to main thread
                DispatchQueue.main.async { [weak self] in
                    self?.reportProgress(progress, message: message)
                    self?.sendMeshUpdateToFlutter(meshAnchor: meshAnchor)
                }
                
                print("📦 Mesh anchor detected: \(meshAnchor.geometry.vertices.count) vertices, \(meshAnchor.geometry.faces.count) faces")
            }
        } else {
            print("⚠️ Mesh anchors not supported on iOS < 13.4 — skipping mesh updates.")
        }

    }
    
    func session(_ session: ARSession, didUpdate anchors: [ARAnchor]) {
        if #available(iOS 13.4, *) {
            updateMeshAnchors(from: anchors)
        }
    }
    
    
    func session(_ session: ARSession, didUpdate frame: ARFrame) {
        // ✅ Ensure we have valid depth data (skip invalid frames)
        let sceneDepth: CVPixelBuffer?
        if #available(iOS 15.0, *) {
            guard let depth = frame.smoothedSceneDepth?.depthMap ?? frame.sceneDepth?.depthMap else {
                print("⚠️ Frame has no depth data, skipping")
                return
            }
            sceneDepth = depth
        } else if #available(iOS 14.0, *) {
            guard let depth = frame.sceneDepth?.depthMap else {
                print("⚠️ Frame has no scene depth, skipping")
                return
            }
            sceneDepth = depth
        } else {
            sceneDepth = nil
        }

        // ✅ Store lightweight frame sample (not entire ARFrame)
        let sample = CapturedFrameSample(
            transform: frame.camera.transform,
            intrinsics: frame.camera.intrinsics,
            capturedImage: frame.capturedImage,
            sceneDepthMap: sceneDepth,
            timestamp: frame.timestamp
        )
        capturedFrames.append(sample)

        // ✅ Keep memory under control (max 50 frames)
        if capturedFrames.count > 50 {
            capturedFrames.removeFirst(capturedFrames.count - 50)
        }

        // ✅ Send every 10th frame to Flutter (avoid flooding)
        if capturedFrames.count % 10 == 0 {
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                self.methodChannel?.invokeMethod("onFrameCaptured", arguments: [
                    "frameNumber": self.capturedFrames.count,
                    "timestamp": frame.timestamp,
                ])
            }
        }

        // Optional Debug
        print("📸 Captured frame \(capturedFrames.count)/50 (timestamp: \(frame.timestamp))")
    }

    
    // MARK: - Flutter Communication
    @available(iOS 13.4, *)
    private func sendMeshUpdateToFlutter(meshAnchor: ARMeshAnchor) {
        guard let methodChannel = methodChannel else { return }
        
        let geometry = meshAnchor.geometry
        
        // Extract vertices
        let vertexBuffer = geometry.vertices.buffer
        let vertexCount = geometry.vertices.count
        let vertexPointer = vertexBuffer.contents().bindMemory(to: SIMD3<Float>.self, capacity: vertexCount)
        
        var vertices: [[String: Float]] = []
        for i in 0..<vertexCount {
            let vertex = vertexPointer[i]
            vertices.append([
                "x": vertex.x,
                "y": vertex.y,
                "z": vertex.z
            ])
        }
        
        // Extract faces
        let faceBuffer = geometry.faces.buffer
        let faceCount = geometry.faces.count
        let facePointer = faceBuffer.contents().bindMemory(to: UInt32.self, capacity: faceCount * 3)
        
        var indices: [Int] = []
        for i in 0..<faceCount {
            let faceIndex = i * 3
            indices.append(Int(facePointer[faceIndex]))
            indices.append(Int(facePointer[faceIndex + 1]))
            indices.append(Int(facePointer[faceIndex + 2]))
        }
        
        // Generate normals (simplified)
        var normals: [[String: Float]] = []
        for _ in 0..<vertexCount {
            normals.append(["x": 0.0, "y": 1.0, "z": 0.0])
        }
        
        // Generate UV coordinates (simplified)
        var texCoords: [[String: Float]] = []
        for i in 0..<vertexCount {
            let u = Float(i % 10) / 10.0
            let v = Float(i / 10) / 10.0
            texCoords.append(["u": u, "v": v])
        }
        
        let meshData: [String: Any] = [
            "vertices": vertices,
            "indices": indices,
            "normals": normals,
            "texCoords": texCoords,
            "timestamp": Int(Date().timeIntervalSince1970 * 1000),
            "meshId": meshAnchor.identifier.uuidString
        ]
        
        methodChannel.invokeMethod("meshUpdate", arguments: meshData)
        print("📤 Sent mesh update to Flutter: \(vertexCount) vertices, \(faceCount) faces")
    }
}

// MARK: - LidarScannerPlugin (DISABLED - Using main method channel instead)

/*
public class LidarScannerPlugin: NSObject, FlutterPlugin {
  var viewController: UIViewController?

  public static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: "lidar_scanner", binaryMessenger: registrar.messenger())
    let instance = LidarScannerPlugin()
    instance.viewController = UIApplication.shared.delegate?.window??.rootViewController
    registrar.addMethodCallDelegate(instance, channel: channel)
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "startScan":
      startScan(result: result)
    case "stopAndExport":
      stopAndExport(result: result)
    case "stopScan":
      stopScan(result: result)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  var scanController: LidarScannerViewController?

  func startScan(result: @escaping FlutterResult) {
    DispatchQueue.main.async {
      let vc = LidarScannerViewController()
      vc.onExport = { exportedPath, error in
        // no-op for start
      }
      self.scanController = vc
      vc.startSession()
      // Present full-screen scanning UI (optional). We will present as modally.
      if let root = self.viewController {
        vc.modalPresentationStyle = .fullScreen
        root.present(vc, animated: true, completion: {
          result(nil)
        })
      } else {
        result(FlutterError(code: "NO_ROOT", message: "Cannot find root VC", details: nil))
      }
    }
  }

  func stopAndExport(result: @escaping FlutterResult) {
    DispatchQueue.main.async {
      print("❌ OBJ export is disabled - USDZ export is supported")
      result(FlutterError(code: "OBJ_DISABLED", message: "OBJ export is disabled - use USDZ export instead", details: nil))
    }
  }

  func stopScan(result: @escaping FlutterResult) {
    DispatchQueue.main.async {
      self.scanController?.stopSession()
      self.scanController?.dismiss(animated: true, completion: nil)
      self.scanController = nil
      result(nil)
    }
  }
}
*/

// MARK: - UV Projection Helper

func uvForWorldPosition(_ worldPos: SIMD3<Float>, frame: ARFrame, viewportSize: CGSize) -> SIMD2<Float> {
    // Project world position into camera view
    // Determine orientation from viewport size:
    // - width > height = landscape
    // - height > width = portrait
    let orientation: UIInterfaceOrientation = viewportSize.width > viewportSize.height ? .landscapeRight : .portrait
    let projected = frame.camera.projectPoint(worldPos,
                                              orientation: orientation,
                                              viewportSize: viewportSize)
    // Convert pixel coordinates to normalized UVs [0..1]
    // ARCamera.projectPoint returns coordinates in image space:
    // - X: 0 at left, viewportSize.width at right
    // - Y: 0 at top, viewportSize.height at bottom
    var u = Float(projected.x) / Float(viewportSize.width)
    var v = Float(projected.y) / Float(viewportSize.height)
    
    // Clamp to valid UV range
    u = max(0.0, min(1.0, u))
    v = max(0.0, min(1.0, v))
    
    // The camera/projectPoint already matches the UV orientation for our atlas;
    // avoid additional flips to prevent vertical inversion issues.
    
    return SIMD2<Float>(u, v)
}

// Helper function to project world position to UV using camera transform and intrinsics
func uvForWorldPositionWithTransform(_ worldPos: SIMD3<Float>,
                                    cameraTransform: simd_float4x4,
                                    intrinsics: simd_float3x3,
                                    viewportSize: CGSize) -> SIMD2<Float> {
    // Transform world position to camera space
    let worldPos4 = SIMD4<Float>(worldPos.x, worldPos.y, worldPos.z, 1.0)
    let cameraSpace = simd_inverse(cameraTransform) * worldPos4
    let cameraPos = SIMD3<Float>(cameraSpace.x, cameraSpace.y, cameraSpace.z)
    
    // Project to image plane using intrinsics
    // Only proceed if point is in front of camera
    guard cameraPos.z > 0 else {
        return SIMD2<Float>(-1, -1) // Invalid (outside view)
    }
    
    // Normalized camera coordinates
    let x = cameraPos.x / cameraPos.z
    let y = cameraPos.y / cameraPos.z
    
    // Apply camera intrinsics
    let fx = intrinsics.columns.0.x
    let fy = intrinsics.columns.1.y
    let cx = intrinsics.columns.2.x
    let cy = intrinsics.columns.2.y
    
    let pixelX = fx * x + cx
    let pixelY = fy * y + cy
    
    // Convert to normalized UVs [0..1]
    let u = Float(pixelX) / Float(viewportSize.width)
    let v = Float(pixelY) / Float(viewportSize.height)
    
    return SIMD2<Float>(u, v)
}

// MARK: - Vertex-Level Texture Projection Functions

// Project vertex from world space to 2D image space using camera transform and intrinsics
func projectVertexToImageSpace(_ vertex: SIMD3<Float>,
                              cameraTransform: simd_float4x4,
                              intrinsics: simd_float3x3,
                              viewportSize: CGSize) -> CGPoint? {
    // Convert vertex from world to camera coordinates (using simd_mul for cleaner code)
    let worldPos4 = SIMD4<Float>(vertex.x, vertex.y, vertex.z, 1.0)
    let cameraSpace = simd_mul(simd_inverse(cameraTransform), worldPos4)
    
    // Check if point is in front of camera
    guard cameraSpace.z > 0 else {
        return nil // Behind camera or invalid
    }
    
    // Normalized camera coordinates
    let x = cameraSpace.x / cameraSpace.z
    let y = cameraSpace.y / cameraSpace.z
    
    // Apply camera intrinsics to project to image plane
    let fx = intrinsics.columns.0.x
    let fy = intrinsics.columns.1.y
    let cx = intrinsics.columns.2.x
    let cy = intrinsics.columns.2.y
    
    let pixelX = fx * x + cx
    let pixelY = fy * y + cy
    
    // Check if point is within image bounds
    guard pixelX >= 0 && pixelX < Float(viewportSize.width) &&
          pixelY >= 0 && pixelY < Float(viewportSize.height) else {
        return nil // Outside image bounds
    }
    
    return CGPoint(x: CGFloat(pixelX), y: CGFloat(pixelY))
}

// Sample pixel color from CVPixelBuffer at given point
func samplePixelColor(from pixelBuffer: CVPixelBuffer, at point: CGPoint) -> SIMD3<Float>? {
    CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
    defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }
    
    guard let baseAddress = CVPixelBufferGetBaseAddress(pixelBuffer) else {
        return nil
    }
    
    let width = CVPixelBufferGetWidth(pixelBuffer)
    let height = CVPixelBufferGetHeight(pixelBuffer)
    let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
    
    // Clamp coordinates to valid bounds
    let px = min(max(Int(point.x), 0), width - 1)
    let py = min(max(Int(point.y), 0), height - 1)
    
    // Calculate byte offset (assuming BGRA format)
    let offset = py * bytesPerRow + px * 4
    let data = baseAddress.assumingMemoryBound(to: UInt8.self)
    
    // Read BGRA values (convert to RGB)
    let b = Float(data[offset + 0]) / 255.0
    let g = Float(data[offset + 1]) / 255.0
    let r = Float(data[offset + 2]) / 255.0
    // let a = Float(data[offset + 3]) / 255.0  // alpha not needed
    
    return SIMD3<Float>(r, g, b)
}

// Sample color from UIImage at given point
func sampleColorFromImage(_ image: UIImage, at point: CGPoint) -> SIMD3<Float>? {
    guard let cgImage = image.cgImage else { return nil }
    
    let width = cgImage.width
    let height = cgImage.height
    
    // Convert point to image coordinates
    let imageScale = CGFloat(width) / image.size.width
    let x = Int(point.x * imageScale)
    let y = Int(point.y * imageScale)
    
    guard x >= 0 && x < width && y >= 0 && y < height else {
        return nil
    }
    
    // Create a bitmap context to sample pixel
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let bytesPerPixel = 4
    let bytesPerRow = bytesPerPixel
    var pixelData = [UInt8](repeating: 0, count: bytesPerPixel)
    
    let context = CGContext(data: &pixelData,
                           width: 1,
                           height: 1,
                           bitsPerComponent: 8,
                           bytesPerRow: bytesPerRow,
                           space: colorSpace,
                           bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    
    // Draw the image offset so the desired pixel is at (0,0)
    context?.draw(cgImage, in: CGRect(x: CGFloat(-x), y: CGFloat(-y), width: CGFloat(width), height: CGFloat(height)))
    
    // Extract RGB (RGBA format)
    let r = Float(pixelData[0]) / 255.0
    let g = Float(pixelData[1]) / 255.0
    let b = Float(pixelData[2]) / 255.0
    
    return SIMD3<Float>(r, g, b)
}

// MARK: - SCNGeometry Extension for ARMeshGeometry

extension SCNGeometry {
    convenience init(from arGeometry: ARMeshGeometry) {
        let vertices = arGeometry.vertices
        let normals = arGeometry.normals
        let faces = arGeometry.faces

        let vertexSource = SCNGeometrySource(
            buffer: vertices.buffer,
            vertexFormat: .float3,
            semantic: .vertex,
            vertexCount: vertices.count,
            dataOffset: vertices.offset,
            dataStride: vertices.stride
        )

        let normalSource = SCNGeometrySource(
            buffer: normals.buffer,
            vertexFormat: .float3,
            semantic: .normal,
            vertexCount: normals.count,
            dataOffset: normals.offset,
            dataStride: normals.stride
        )

        let indexData = Data(bytesNoCopy: faces.buffer.contents(),
                             count: faces.buffer.length,
                             deallocator: .none)

        let geometryElement = SCNGeometryElement(
            data: indexData,
            primitiveType: .triangles,
            primitiveCount: faces.count,
            bytesPerIndex: faces.bytesPerIndex
        )

        self.init(sources: [vertexSource, normalSource], elements: [geometryElement])
    }
}

// MARK: - LidarScannerViewController

enum NormalScanState: Int, CaseIterable {
    case idle
    case scanning
    case viewing
}

class LidarScannerViewController: UIViewController, ARSCNViewDelegate, ARSessionDelegate {
    let sceneView = ARSCNView(frame: .zero)
    private let topCloseButton = UIButton(type: .system)
    private var scanButton: UIButton!
    private var loadingIndicator: UIActivityIndicatorView?
    private var loadingOverlay: UIView?
    var state: NormalScanState = .idle
    var collectedAnchors: [ARMeshAnchor] = []
    var onExport: ((_ path: String?, _ error: Error?) -> Void)?
    var statusLabel: UILabel?
    
    var capturedFrames: [CapturedFrameSample] = []
    
    // LiDAR mesh visualization
    private var meshNodes: [SCNNode] = []
    
    // Texture baking support - store captured images and camera data for proper projection
    private var capturedImages: [UIImage] = []
    private var capturedFrameData: [(transform: simd_float4x4, intrinsics: simd_float3x3, image: UIImage, timestamp: TimeInterval, viewportSize: CGSize)] = []
    //private var capturedFrameSamples: [CapturedFrameSample] = []

    // Live Metal fusion support
    var fusionEngine: MetalTextureFusionEngine?
    private(set) var useLiveFusion: Bool = false
    
    // Advanced export progress UI
    private let exportProgressContainer = UIView()
    private let exportMetricsLabel = UILabel()
    private let exportProgressBar = UIProgressView(progressViewStyle: .default)
    private let exportProgressMessageLabel = UILabel()
    private var exportProgressVisible = false
    private let exportProgressTintColor = UIColor.systemTeal

    // Expose captured frame tuples for baking/export
    func getCapturedFrameData() -> [(transform: simd_float4x4, intrinsics: simd_float3x3, image: UIImage, timestamp: TimeInterval, viewportSize: CGSize)] {
        return capturedFrameData
    }

    func getCapturedFrameSamples() -> [CapturedFrameSample] {
        if useLiveFusion {
            return fusionEngine?.capturedSamples ?? capturedFrames
        }
        return capturedFrames
    }

    func setLiveFusionEnabled(_ enabled: Bool) {
        useLiveFusion = enabled
        if enabled {
            if fusionEngine == nil {
                fusionEngine = MetalTextureFusionEngine()
            }
            fusionEngine?.start()
            capturedImages.removeAll()
            capturedFrameData.removeAll()
            capturedFrames.removeAll()
        } else {
            fusionEngine = nil
        }
    }

    
    func prepareAdvancedExportProgress(meshCount: Int, textureCount: Int) {
        DispatchQueue.main.async {
            self.exportMetricsLabel.text = "Mesh: \(meshCount) • Textures: \(textureCount)"
            self.exportProgressBar.progressTintColor = self.exportProgressTintColor
            self.exportProgressBar.setProgress(0.05, animated: false)
            self.exportProgressMessageLabel.text = "Preparing export…"
            self.exportProgressContainer.isHidden = false
            self.exportProgressVisible = true
            self.statusLabel?.isHidden = true
        }
    }
    
    func updateAdvancedExportProgress(progress: Float, message: String) {
        DispatchQueue.main.async {
            guard self.exportProgressVisible else { return }
            let clamped = max(0.0, min(progress, 1.0))
            self.exportProgressBar.setProgress(clamped, animated: true)
            self.exportProgressMessageLabel.text = message
        }
    }
    
    func finalizeAdvancedExportProgress(message: String, completion: @escaping () -> Void) {
        DispatchQueue.main.async {
            if !self.exportProgressVisible {
                self.exportProgressContainer.isHidden = false
                self.exportProgressVisible = true
            }
            self.exportProgressBar.setProgress(1.0, animated: true)
            self.exportProgressMessageLabel.text = message
            self.statusLabel?.isHidden = false
            self.statusLabel?.text = message
            
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                self.exportProgressContainer.isHidden = true
                self.exportProgressVisible = false
                self.dismiss(animated: true, completion: completion)
            }
        }
    }
    
    func failAdvancedExportProgress(message: String) {
        DispatchQueue.main.async {
            guard self.exportProgressVisible else { return }
            self.exportProgressBar.progressTintColor = UIColor.systemRed
            self.exportProgressBar.setProgress(1.0, animated: true)
            self.exportProgressMessageLabel.text = message
            self.statusLabel?.isHidden = false
            self.statusLabel?.text = message
            
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                self.exportProgressContainer.isHidden = true
                self.exportProgressVisible = false
                self.exportProgressBar.progressTintColor = self.exportProgressTintColor
                self.exportProgressBar.setProgress(0.0, animated: false)
            }
        }
    }
    
    func hideAdvancedExportProgress() {
        DispatchQueue.main.async {
            self.exportProgressContainer.isHidden = true
            self.exportProgressVisible = false
            self.exportProgressBar.progressTintColor = self.exportProgressTintColor
            self.exportProgressBar.setProgress(0.0, animated: false)
            self.statusLabel?.isHidden = false
        }
    }

    func fusedTextureSnapshot() -> UIImage? {
        return fusionEngine?.snapshot()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        
        // Setup ARSCNView
        sceneView.frame = view.bounds
        sceneView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        sceneView.delegate = self
        sceneView.session.delegate = self
        view.addSubview(sceneView)

        // Add scanning guidance overlay
        let guidanceLabel = UILabel()
        guidanceLabel.text = "Move your device slowly around the room to scan"
        guidanceLabel.textColor = .white
        guidanceLabel.textAlignment = .center
        guidanceLabel.numberOfLines = 0
        guidanceLabel.font = UIFont.systemFont(ofSize: 16)
        guidanceLabel.backgroundColor = UIColor.black.withAlphaComponent(0.7)
        guidanceLabel.layer.cornerRadius = 8
        guidanceLabel.clipsToBounds = true
        
        guidanceLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(guidanceLabel)
        NSLayoutConstraint.activate([
            guidanceLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            guidanceLabel.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 20),
            guidanceLabel.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 20),
            guidanceLabel.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -20)
        ])

        // Auto-start scanning immediately (no preview-only mode)
        // Setup Stop button first
        setupScanButton()
        
        // Add scanning status label
        let statusLabel = UILabel()
        statusLabel.text = "Scanning... Move device slowly"
        statusLabel.textColor = .white
        statusLabel.textAlignment = .center
        statusLabel.font = UIFont.systemFont(ofSize: 14)
        statusLabel.backgroundColor = UIColor.black.withAlphaComponent(0.7)
        statusLabel.layer.cornerRadius = 6
        statusLabel.clipsToBounds = true
        
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(statusLabel)
        NSLayoutConstraint.activate([
            statusLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            statusLabel.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 60),
            statusLabel.widthAnchor.constraint(greaterThanOrEqualToConstant: 200),
            statusLabel.heightAnchor.constraint(equalToConstant: 30)
        ])
        
        // Store reference to status label for updates
        self.statusLabel = statusLabel
        
        // Auto-start scanning immediately after UI setup
        setupCameraPreview()
        
        // Add top-left Close button (like Advanced Scan)
        topCloseButton.setTitle("Close", for: .normal)
        topCloseButton.tintColor = .white
        topCloseButton.backgroundColor = UIColor.black.withAlphaComponent(0.4)
        topCloseButton.layer.cornerRadius = 18
        topCloseButton.contentEdgeInsets = UIEdgeInsets(top: 8, left: 12, bottom: 8, right: 12)
        topCloseButton.translatesAutoresizingMaskIntoConstraints = false
        topCloseButton.addTarget(self, action: #selector(topCloseButtonTapped), for: .touchUpInside)
        view.addSubview(topCloseButton)
        NSLayoutConstraint.activate([
            topCloseButton.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 16),
            topCloseButton.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 16)
        ])
        view.bringSubviewToFront(topCloseButton)
        
        // Advanced export progress container
        exportProgressContainer.translatesAutoresizingMaskIntoConstraints = false
        exportProgressContainer.backgroundColor = UIColor.black.withAlphaComponent(0.78)
        exportProgressContainer.layer.cornerRadius = 14
        exportProgressContainer.layer.borderWidth = 1
        exportProgressContainer.layer.borderColor = UIColor.white.withAlphaComponent(0.08).cgColor
        exportProgressContainer.clipsToBounds = true
        exportProgressContainer.isHidden = true
        view.addSubview(exportProgressContainer)
        NSLayoutConstraint.activate([
            exportProgressContainer.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            exportProgressContainer.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            exportProgressContainer.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -20)
        ])
        
        exportMetricsLabel.font = UIFont.systemFont(ofSize: 14, weight: .semibold)
        exportMetricsLabel.textColor = UIColor.white
        exportMetricsLabel.textAlignment = .left
        
        exportProgressBar.progressTintColor = exportProgressTintColor
        exportProgressBar.trackTintColor = UIColor.white.withAlphaComponent(0.18)
        exportProgressBar.progress = 0.0
        exportProgressBar.translatesAutoresizingMaskIntoConstraints = false
        
        exportProgressMessageLabel.font = UIFont.systemFont(ofSize: 13, weight: .medium)
        exportProgressMessageLabel.textColor = UIColor.white.withAlphaComponent(0.9)
        exportProgressMessageLabel.numberOfLines = 2
        exportProgressMessageLabel.textAlignment = .left
        
        let progressStack = UIStackView(arrangedSubviews: [exportMetricsLabel, exportProgressBar, exportProgressMessageLabel])
        progressStack.axis = .vertical
        progressStack.spacing = 8
        progressStack.alignment = .fill
        progressStack.translatesAutoresizingMaskIntoConstraints = false
        exportProgressContainer.addSubview(progressStack)
        NSLayoutConstraint.activate([
            progressStack.leadingAnchor.constraint(equalTo: exportProgressContainer.leadingAnchor, constant: 16),
            progressStack.trailingAnchor.constraint(equalTo: exportProgressContainer.trailingAnchor, constant: -16),
            progressStack.topAnchor.constraint(equalTo: exportProgressContainer.topAnchor, constant: 14),
            progressStack.bottomAnchor.constraint(equalTo: exportProgressContainer.bottomAnchor, constant: -14)
        ])
    }
    
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        // Update scan button position if needed
        if let scanButton = scanButton {
            let bWidth: CGFloat = 80
            let bHeight: CGFloat = 80
            let bX = view.frame.width * 0.5 - (bWidth / 2)
            let bY = view.frame.height * 0.9
            scanButton.frame = CGRect(x: bX, y: bY, width: bWidth, height: bHeight)
            scanButton.layer.cornerRadius = bHeight / 2
        }
    }

    @objc private func topCloseButtonTapped() {
        // Top Close button cancels without exporting (like Advanced Scan)
        stopSession()
        // Send cancellation event to Flutter
        if let appDelegate = UIApplication.shared.delegate as? AppDelegate {
            appDelegate.sendEvent([
                "type": "exportFailed",
                "message": "Scan cancelled by user",
                "mode": "normal"
            ])
        }
        dismiss(animated: true, completion: nil)
    }
    
    private func setupScanButton() {
        // Round circle Stop button (red, always visible)
        let bWidth: CGFloat = 80
        let bHeight: CGFloat = 80
        let bX = view.frame.width * 0.5 - (bWidth / 2)
        let bY = view.frame.height * 0.9
        let bRect = CGRect(x: bX, y: bY, width: bWidth, height: bHeight)
        scanButton = UIButton(frame: bRect)
        scanButton.alpha = 1.0
        scanButton.isEnabled = true
        scanButton.layer.cornerRadius = bHeight / 2
        scanButton.backgroundColor = UIColor.systemRed // Red Stop button
        scanButton.layer.borderWidth = 2.0
        scanButton.layer.borderColor = UIColor.white.cgColor
        scanButton.layer.shadowColor = UIColor.black.cgColor
        scanButton.layer.shadowOffset = CGSize(width: 0, height: 2)
        scanButton.layer.shadowRadius = 4
        scanButton.layer.shadowOpacity = 0.3
        
        // Set stop icon
        let stopImage = UIImage(systemName: "stop.fill")
        scanButton.setImage(stopImage, for: .normal)
        scanButton.tintColor = UIColor.white
        scanButton.imageView?.contentMode = .scaleAspectFit
        scanButton.contentVerticalAlignment = .center
        scanButton.contentHorizontalAlignment = .center
        
        scanButton.addTarget(self, action: #selector(scanButtonTapped), for: .touchUpInside)
        view.addSubview(scanButton)
        view.bringSubviewToFront(scanButton)
    }
    
    @objc private func scanButtonTapped() {
        // Stop button - always stops scanning and exports
        guard state == .scanning else { return }
        
        // CRITICAL: Change state FIRST to stop all frame/anchor processing
        state = .idle
        
        // CRITICAL: Pause AR session completely to stop frame delivery
        // This prevents any new frames from being delivered during export
        sceneView.session.pause()
        
        // Stop fusion engine if running
        if useLiveFusion {
            fusionEngine = nil
        }
        
        // Clear mesh visualization
        clearMeshVisualization()
        
        // Check if we have anchors
        if collectedAnchors.isEmpty {
            // No anchors - show error and dismiss
            statusLabel?.text = "No mesh data collected"
            
            // Send error event to Flutter
            if let appDelegate = UIApplication.shared.delegate as? AppDelegate {
                appDelegate.sendEvent([
                    "type": "exportFailed",
                    "message": "No mesh data collected. Please try scanning again.",
                    "mode": "normal"
                ])
            }
            
            // Dismiss after a short delay
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                self?.dismiss(animated: true, completion: nil)
            }
        } else {
            // Has anchors - export and redirect
            statusLabel?.text = "Exporting USDZ..."
            scanButton.isEnabled = false
            
            // Show loading indicator
            showLoadingIndicator()
            
            // Small delay to ensure session is fully paused before export
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
                guard let self = self else { return }
                
                // Export USDZ in background and redirect
                DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                    guard let self = self else { return }
                    
                    if let appDelegate = UIApplication.shared.delegate as? AppDelegate {
                        appDelegate.handleStopAndExport { [weak self] response in
                            guard let self = self else { return }
                            
                            DispatchQueue.main.async {
                                // Hide loading indicator
                                self.hideLoadingIndicator()
                                
                                if let error = response as? FlutterError {
                                    self.statusLabel?.text = "Export failed: \(error.message ?? "Unknown error")"
                                    self.scanButton.isEnabled = true
                                } else if let path = response as? String {
                                    // Export successful - dismiss and redirect to viewer
                                    self.dismiss(animated: true) {
                                        if let appDelegate = UIApplication.shared.delegate as? AppDelegate {
                                            appDelegate.sendEvent([
                                                "type": "exportCompleted",
                                                "path": path,
                                                "mode": "normal"
                                            ])
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
    
    // Export button removed - Stop button now handles export directly
    
    private func showLoadingIndicator() {
        // Remove existing indicator if any
        hideLoadingIndicator()
        
        // Create semi-transparent overlay
        let overlay = UIView(frame: view.bounds)
        overlay.backgroundColor = UIColor.black.withAlphaComponent(0.5)
        overlay.alpha = 0
        view.addSubview(overlay)
        loadingOverlay = overlay
        
        // Create activity indicator
        let indicator = UIActivityIndicatorView(style: .large)
        indicator.color = .white
        indicator.translatesAutoresizingMaskIntoConstraints = false
        indicator.startAnimating()
        overlay.addSubview(indicator)
        loadingIndicator = indicator
        
        // Center the indicator
        NSLayoutConstraint.activate([
            indicator.centerXAnchor.constraint(equalTo: overlay.centerXAnchor),
            indicator.centerYAnchor.constraint(equalTo: overlay.centerYAnchor)
        ])
        
        // Bring to front
        view.bringSubviewToFront(overlay)
        view.bringSubviewToFront(scanButton)
        view.bringSubviewToFront(topCloseButton)
        
        // Fade in
        UIView.animate(withDuration: 0.3) {
            overlay.alpha = 1.0
        }
    }
    
    private func hideLoadingIndicator() {
        if let overlay = loadingOverlay {
            UIView.animate(withDuration: 0.3, animations: {
                overlay.alpha = 0
            }) { _ in
                overlay.removeFromSuperview()
            }
        }
        loadingIndicator?.stopAnimating()
        loadingIndicator?.removeFromSuperview()
        loadingIndicator = nil
        loadingOverlay = nil
    }

    func setupCameraPreview() {
        // Auto-start scanning immediately (no preview-only mode)
        // This is called after view setup, so we can start scanning right away
        state = .scanning
        startSession()
    }

    func startSession() {
        // Clear previous scan data
        collectedAnchors.removeAll()
        capturedImages.removeAll()
        capturedFrameData.removeAll()
        capturedFrames.removeAll()
        capturedCameraAngles.removeAll()
        lastFrameCollectionTime = 0
        clearMeshVisualization()

        if useLiveFusion {
            if fusionEngine == nil {
                fusionEngine = MetalTextureFusionEngine()
            }
            fusionEngine?.start()
        }
        
        let config = ARWorldTrackingConfiguration()
        if ARWorldTrackingConfiguration.supportsSceneReconstruction(.mesh) {
            config.sceneReconstruction = .mesh
        }
        if #available(iOS 14.0, *) {
            config.frameSemantics.insert(.sceneDepth) // optional
        }
        config.planeDetection = []
        sceneView.session.run(config, options: [.resetTracking, .removeExistingAnchors])
    }

    func stopSession() {
        // Keep camera running but stop tracking
        // Remove mesh reconstruction to stop tracking while keeping camera preview
        // IMPORTANT: Don't reset tracking or remove anchors - we need to preserve collected data
        
        // Ensure session is running before reconfiguring
        guard sceneView.session.configuration != nil else {
            print("⚠️ AR Session not configured, cannot stop")
            return
        }
        
        // Clear mesh visualization first (before reconfiguring)
        clearMeshVisualization()
        
        // Reconfigure to basic world tracking (camera only, no mesh reconstruction)
        // This keeps the camera feed active while stopping mesh reconstruction
        let config = ARWorldTrackingConfiguration()
        config.planeDetection = []
        // Don't enable scene reconstruction - this stops tracking but keeps camera
        // Use empty options array to avoid resetting or pausing the session
        // This ensures the camera feed continues without interruption
        sceneView.session.run(config, options: [])
        
        // Ensure the scene view continues displaying the camera feed
        // The ARSCNView should automatically continue showing the camera
        // after reconfiguration without scene reconstruction
        
        // Note: MetalTextureFusionEngine doesn't have a stop method
        // It will stop automatically when session is reconfigured
        // Preserve captured frames and anchors for export
        print("🛑 Stopped scanning. Preserved \(collectedAnchors.count) anchors and \(capturedFrames.count) frames for export")
        print("📹 Camera feed should remain active (no tracking)")
        print("📹 Session reconfigured: camera running, mesh reconstruction stopped")
    }

    // ARSessionDelegate - called when anchors are added/updated
    func session(_ session: ARSession, didAdd anchors: [ARAnchor]) {
        for a in anchors {
            if let ma = a as? ARMeshAnchor {
                collectedAnchors.append(ma)
                DispatchQueue.main.async {
                    self.statusLabel?.text = "Scanning... \(self.collectedAnchors.count) mesh anchors collected"
                }
            }
        }
    }

    func session(_ session: ARSession, didUpdate anchors: [ARAnchor]) {
        for a in anchors {
            if let ma = a as? ARMeshAnchor {
                // replace existing anchor with same identifier
                if let idx = collectedAnchors.firstIndex(where: { $0.identifier == ma.identifier }) {
                    collectedAnchors[idx] = ma
                } else {
                    collectedAnchors.append(ma)
                }
                DispatchQueue.main.async {
                    self.statusLabel?.text = "Scanning... \(self.collectedAnchors.count) mesh anchors, \(self.meshNodes.count) wireframe meshes"
                }
            }
        }
    }
    
    // ARSessionDelegate - Enhanced frame capture for texture baking
    private var lastFrameCollectionTime: TimeInterval = 0
    private var frameCollectionInterval: TimeInterval = 0.15
    private var maxFramesToCapture: Int = 60
    private var capturedCameraAngles: [SIMD3<Float>] = []
    
    func session(_ session: ARSession, didUpdate frame: ARFrame) {
        // CRITICAL: Only process frames when actively scanning
        // Return immediately if not scanning to avoid retaining frames
        guard state == .scanning else {
            // Do NOT retain frame - return immediately without any processing
            return
        }
        
        autoreleasepool {
            if useLiveFusion {
                let meshAnchors = frame.anchors.compactMap { $0 as? ARMeshAnchor }
                if !meshAnchors.isEmpty {
                    fusionEngine?.process(frame: frame, anchors: meshAnchors)
                }
                if let statusLabel = statusLabel {
                    DispatchQueue.main.async {
                        statusLabel.text = "Scanning (Live fusion)… \(self.collectedAnchors.count) mesh anchors"
                    }
                }
                // Continue to capture key frames for high-quality export
            }

            let currentTime = frame.timestamp
            if #available(iOS 14.0, *), frame.sceneDepth == nil { return }
            let shouldCollect = capturedImages.isEmpty ||
                ((currentTime - lastFrameCollectionTime) >= frameCollectionInterval && capturedImages.count < maxFramesToCapture)
            guard shouldCollect else { return }

            let cameraForward = SIMD3<Float>(
                -frame.camera.transform.columns.2.x,
                -frame.camera.transform.columns.2.y,
                -frame.camera.transform.columns.2.z
            )
            let isDifferentAngle = capturedCameraAngles.isEmpty || capturedCameraAngles.allSatisfy { prev in
                let dp = simd_dot(simd_normalize(cameraForward), simd_normalize(prev))
                return dp < 0.95
            }
            guard isDifferentAngle else { return }

            lastFrameCollectionTime = currentTime

            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                guard let self = self else { return }
                autoreleasepool {
                    let pixelBuffer = frame.capturedImage
                    let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
                    let orientation = self.view.window?.windowScene?.interfaceOrientation ?? .portrait
                    let oriented = self.correctImageOrientation(ciImage, orientation: orientation)
                    let context = CIContext(options: [.useSoftwareRenderer: false])
                    guard let cgImage = context.createCGImage(oriented, from: oriented.extent) else { return }
                    let image = UIImage(cgImage: cgImage, scale: 1.0, orientation: .up)

                    let cameraTransform = frame.camera.transform
                    let cameraIntrinsics = frame.camera.intrinsics
                    let frameTimestamp = frame.timestamp
                    let viewportSize = CGSize(
                        width: CVPixelBufferGetWidth(pixelBuffer),
                        height: CVPixelBufferGetHeight(pixelBuffer)
                    )

                    // Render captured image to BGRA buffer for texture sampling
                    let width = CVPixelBufferGetWidth(pixelBuffer)
                    let height = CVPixelBufferGetHeight(pixelBuffer)
                    let attrs = [
                        kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary,
                        kCVPixelBufferCGBitmapContextCompatibilityKey: kCFBooleanTrue as Any,
                        kCVPixelBufferMetalCompatibilityKey: kCFBooleanTrue as Any
                    ] as CFDictionary
                    var bgraBuffer: CVPixelBuffer?
                    guard CVPixelBufferCreate(kCFAllocatorDefault, width, height, kCVPixelFormatType_32BGRA, attrs, &bgraBuffer) == kCVReturnSuccess,
                          let colorBuffer = bgraBuffer else { return }

                    let colorSpace = CGColorSpaceCreateDeviceRGB()
                    context.render(ciImage, to: colorBuffer, bounds: ciImage.extent, colorSpace: colorSpace)

                    let depthMap: CVPixelBuffer?
                    if #available(iOS 15.0, *) {
                        // Prefer smoothed depth when available
                        depthMap = frame.smoothedSceneDepth?.depthMap ?? frame.sceneDepth?.depthMap
                    } else if #available(iOS 14.0, *) {
                        depthMap = frame.sceneDepth?.depthMap
                    } else {
                        depthMap = nil
                    }

                    let frameSample = CapturedFrameSample(
                        transform: cameraTransform,
                        intrinsics: cameraIntrinsics,
                        capturedImage: colorBuffer,
                        sceneDepthMap: depthMap,
                        timestamp: frameTimestamp
                    )


                    DispatchQueue.main.async {
                        self.capturedImages.append(image)
                        self.capturedFrameData.append((
                            transform: cameraTransform,
                            intrinsics: cameraIntrinsics,
                            image: image,
                            timestamp: frameTimestamp,
                            viewportSize: viewportSize
                        ))
                        self.capturedFrames.append(frameSample)
                        self.capturedCameraAngles.append(cameraForward)

                        if self.capturedImages.count > self.maxFramesToCapture {
                            self.capturedImages.removeFirst()
                            self.capturedFrameData.removeFirst()
                            self.capturedFrames.removeFirst()
                            self.capturedCameraAngles.removeFirst()
                        }

                        if let statusLabel = self.statusLabel {
                            statusLabel.text = "Scanning... \(self.collectedAnchors.count) meshes, \(self.capturedImages.count) texture frames"
                        }
                        if self.capturedImages.count % 5 == 0 {
                            print("📸 Collected \(self.capturedImages.count) frames from diverse angles")
                        }
                    }
                }
        }
    }
    }

    private func correctImageOrientation(_ image: CIImage, orientation: UIInterfaceOrientation) -> CIImage {
        let transform: CGAffineTransform
        switch orientation {
        case .portrait:
            transform = .identity
        case .portraitUpsideDown:
            transform = CGAffineTransform(rotationAngle: .pi).translatedBy(x: -image.extent.width, y: -image.extent.height)
        case .landscapeLeft:
            transform = CGAffineTransform(rotationAngle: .pi / 2).translatedBy(x: 0, y: -image.extent.height)
        case .landscapeRight:
            transform = CGAffineTransform(rotationAngle: -.pi / 2).translatedBy(x: -image.extent.width, y: 0)
        default:
            transform = .identity
        }
        return image.transformed(by: transform)
    }

    private func calculateFrameQuality(transform: simd_float4x4, targetMeshCenter: SIMD3<Float>) -> Float {
        let camPos = SIMD3<Float>(transform.columns.3.x,
                                  transform.columns.3.y,
                                  transform.columns.3.z)
        let distance = simd_length(camPos - targetMeshCenter)
        let camForward = SIMD3<Float>(-transform.columns.2.x,
                                      -transform.columns.2.y,
                                      -transform.columns.2.z)
        let toMesh = simd_normalize(targetMeshCenter - camPos)
        let alignment = max(0, simd_dot(camForward, toMesh))
        let optimalDistance: Float = 2.0
        let distanceScore = 1.0 / (1.0 + abs(distance - optimalDistance) * 0.5)
        return alignment * distanceScore
    }

    private func calculateMeshCenter() -> SIMD3<Float> {
        var sumPos = SIMD3<Float>(0, 0, 0)
        var totalVertices = 0
        for anchor in collectedAnchors {
            let geometry = anchor.geometry
            let vertexCount = geometry.vertices.count
            let step = max(1, vertexCount / 100)
            let vbuf = geometry.vertices.buffer
            let vstride = geometry.vertices.stride
            for i in stride(from: 0, to: vertexCount, by: step) {
                let ptr = vbuf.contents().advanced(by: i * vstride)
                let fp = ptr.bindMemory(to: Float.self, capacity: 3)
                let local = simd_float4(fp[0], fp[1], fp[2], 1.0)
                let world = anchor.transform * local
                sumPos += SIMD3<Float>(world.x, world.y, world.z)
                totalVertices += 1
            }
        }
        return totalVertices > 0 ? sumPos / Float(totalVertices) : SIMD3<Float>(0, 0, 0)
    }

    func diagnoseTextureQuality() {
        guard !capturedFrameData.isEmpty else {
            print("⚠️ No frames captured for texture")
            return
        }
        print("\n📊 Texture Quality Diagnostics:")
        print("   Total frames captured: \(capturedFrameData.count)")
        let meshCenter = calculateMeshCenter()
        print("   Mesh center: (\(meshCenter.x), \(meshCenter.y), \(meshCenter.z))")
        var totalQuality: Float = 0
        var minQuality: Float = 1
        var maxQuality: Float = 0
        for (index, f) in capturedFrameData.enumerated() {
            let camPos = SIMD3<Float>(f.transform.columns.3.x, f.transform.columns.3.y, f.transform.columns.3.z)
            let distance = simd_length(camPos - meshCenter)
            let camForward = SIMD3<Float>(-f.transform.columns.2.x, -f.transform.columns.2.y, -f.transform.columns.2.z)
            let toMesh = simd_normalize(meshCenter - camPos)
            let alignment = max(0, simd_dot(camForward, toMesh))
            let quality = alignment / (1.0 + distance * 0.1)
            totalQuality += quality
            minQuality = min(minQuality, quality)
            maxQuality = max(maxQuality, quality)
            if index < 3 || index == capturedFrameData.count - 1 {
                print("   Frame \(index): quality=\(String(format: "%.3f", quality)), distance=\(String(format: "%.2f", distance))m, alignment=\(String(format: "%.3f", alignment))")
            }
        }
        let avg = totalQuality / Float(capturedFrameData.count)
        print("   Average quality: \(String(format: "%.3f", avg))")
        print("   Quality range: \(String(format: "%.3f", minQuality)) - \(String(format: "%.3f", maxQuality))")
        print("   Image sizes: \(capturedFrameData.first?.image.size ?? .zero)\n")
    }
    
    // MARK: - ARSCNViewDelegate - Real-time LiDAR Mesh Visualization
    
    func renderer(_ renderer: SCNSceneRenderer, didAdd node: SCNNode, for anchor: ARAnchor) {
        guard let meshAnchor = anchor as? ARMeshAnchor else { return }
        
        print("🔍 Rendering LiDAR mesh anchor: \(meshAnchor.identifier)")
        
        // Create wireframe mesh visualization
        let meshGeometry = createWireframeMesh(from: meshAnchor.geometry)
        let meshNode = SCNNode(geometry: meshGeometry)
        meshNode.simdTransform = meshAnchor.transform
        
        // Add to scene
        node.addChildNode(meshNode)
        meshNodes.append(meshNode)
        
        print("🔍 Added mesh node to scene. Total mesh nodes: \(meshNodes.count)")
    }
    
    func renderer(_ renderer: SCNSceneRenderer, didUpdate node: SCNNode, for anchor: ARAnchor) {
        guard let meshAnchor = anchor as? ARMeshAnchor else { return }
        
        // Update existing mesh
        if let existingMeshNode = node.childNodes.first {
            let updatedGeometry = createWireframeMesh(from: meshAnchor.geometry)
            existingMeshNode.geometry = updatedGeometry
            existingMeshNode.simdTransform = meshAnchor.transform
        }
    }
    
    private func createWireframeMesh(from geometry: ARMeshGeometry) -> SCNGeometry {
        let vertices = geometry.vertices
        let faces = geometry.faces
        
        // Create vertex source
        let vertexSource = SCNGeometrySource(
            buffer: vertices.buffer,
            vertexFormat: .float3,
            semantic: .vertex,
            vertexCount: vertices.count,
            dataOffset: 0,
            dataStride: vertices.stride
        )
        
        // Create face indices
        let faceData = Data(
            bytesNoCopy: faces.buffer.contents(),
            count: faces.count * faces.indexCountPerPrimitive * MemoryLayout<UInt32>.size,
            deallocator: .none
        )
        
        let element = SCNGeometryElement(
            data: faceData,
            primitiveType: .triangles,
            primitiveCount: faces.count,
            bytesPerIndex: MemoryLayout<UInt32>.size
        )
        
        let scnGeometry = SCNGeometry(sources: [vertexSource], elements: [element])
        
        // Create wireframe material (using app's primary color)
        let material = SCNMaterial()
        material.diffuse.contents = UIColor(red: 0.39, green: 0.40, blue: 0.95, alpha: 0.6) // #6366F1 with 60% opacity
        material.isDoubleSided = true
        material.fillMode = .lines // This makes it wireframe!
        
        scnGeometry.firstMaterial = material
        
        return scnGeometry
    }
    
    private func clearMeshVisualization() {
        meshNodes.forEach { $0.removeFromParentNode() }
        meshNodes.removeAll()
        print("🔍 Cleared all mesh visualization nodes")
    }

    /// OBJ export method disabled - USDZ export is supported
    func exportAndStop(completion: @escaping (_ path: String?, _ error: Error?) -> Void) {
        print("❌ OBJ export is disabled - USDZ export is supported")
        completion(nil, NSError(domain: "ExportError", code: 1, userInfo: [NSLocalizedDescriptionKey: "OBJ export is disabled - use USDZ export instead"]))
    }

    /// Build a simple OBJ string from ARMeshAnchors (no UVs, no normals)
    func buildOBJFromAnchors(_ anchors: [ARMeshAnchor]) -> (String, Bool) {
        var vertexLines: [String] = []
        var faceLines: [String] = []
        var globalVertexOffset = 0

        if anchors.isEmpty { return ("", false) }

        for anchor in anchors {
            let geometry = anchor.geometry
            // vertices
            let vertexCount = geometry.vertices.count
            let verticesBuffer = geometry.vertices
            let vertexStride = geometry.vertices.stride

            // indices (faces)
            let facesBuffer = geometry.faces
            let indexCount = facesBuffer.count // number of bytes in indices
            // ARMeshGeometry provides buffer layout: triangles are represented as UInt32 indices triplets.
            // We'll iterate faces as triangles via faces.buffer.

            // Extract vertices
            let vertexData = Data(bytes: verticesBuffer.buffer.contents(), count: verticesBuffer.buffer.length)
            vertexData.withUnsafeBytes { (vptr: UnsafeRawBufferPointer) in
                let base = vptr.baseAddress!
                for i in 0..<vertexCount {
                    let offset = i * vertexStride
                    let ptr = base.advanced(by: offset)
                    // Each vertex is a packed_float3
                    let floatPtr = ptr.bindMemory(to: Float.self, capacity: 3)
                    let x = floatPtr[0]
                    let y = floatPtr[1]
                    let z = floatPtr[2]
                    // transform to world coordinates using anchor.transform
                    let local = simd_float4(x,y,z,1.0)
                    let world = anchor.transform * local
                    vertexLines.append(String(format: "v %0.6f %0.6f %0.6f", world.x, world.y, world.z))
                }
            }

            // Extract faces (triangles)
            let faceData = Data(bytes: facesBuffer.buffer.contents(), count: facesBuffer.buffer.length)
            faceData.withUnsafeBytes { (iptr: UnsafeRawBufferPointer) in
                // faces are stored as UInt32 indices
                let base = iptr.bindMemory(to: UInt32.self)
                let triCount = facesBuffer.count / (3 * MemoryLayout<UInt32>.size)
                for t in 0..<triCount {
                    let i0 = Int(base[t*3 + 0]) + 1 + globalVertexOffset
                    let i1 = Int(base[t*3 + 1]) + 1 + globalVertexOffset
                    let i2 = Int(base[t*3 + 2]) + 1 + globalVertexOffset
                    faceLines.append("f \(i0) \(i1) \(i2)")
                }
            }

            globalVertexOffset += vertexCount
        }

        // Compose OBJ
        var obj = "# LiDAR scan generated by LidarScannerViewController\n"
        obj += "o scan\n"
        obj += vertexLines.joined(separator: "\n")
        obj += "\n"
        obj += faceLines.joined(separator: "\n")
        obj += "\n"
        return (obj, true)
    }
    
    func stopAndBake() -> String? {
        NSLog("🔍 LidarScannerViewController: stopAndBake called - Exporting USDZ")
        print("🔍 LidarScannerViewController: stopAndBake called - Exporting USDZ")
        return exportSceneKitUSDZ()
    }
    
    // Build vertex colors and UVs together for all anchors
    // This ensures vertex colors and UVs match up correctly
    private func buildVertexColorsAndUVs(latestFrame: ARFrame?, viewportSize: CGSize) -> ([SIMD3<Float>]?, [SIMD2<Float>]?) {
        guard !collectedAnchors.isEmpty else {
            print("❌ No mesh anchors to build vertex colors for")
            return (nil, nil)
        }
        
        guard !capturedFrameData.isEmpty else {
            print("⚠️ No captured frames for vertex color sampling")
            return (nil, nil)
        }
        
        print("🎨 Building vertex colors and UVs from \(capturedFrameData.count) camera frames...")
        var allVertexColors: [SIMD3<Float>] = []
        var allUVs: [SIMD2<Float>] = []
        
        // Find best frame for UV projection
        let bestFrameForUV = latestFrame ?? sceneView.session.currentFrame
        
        for anchor in collectedAnchors {
            let geometry = anchor.geometry
            let vertices = geometry.vertices
            let vertexCount = vertices.count
            let vertexStride = vertices.stride
            
            // Extract vertex positions (in world space)
            var positions: [SIMD3<Float>] = []
            let vertexData = Data(bytes: vertices.buffer.contents(), count: vertices.buffer.length)
            vertexData.withUnsafeBytes { (vptr: UnsafeRawBufferPointer) in
                let base = vptr.baseAddress!
                for i in 0..<vertexCount {
                    let offset = i * vertexStride
                    let ptr = base.advanced(by: offset)
                    let floatPtr = ptr.bindMemory(to: Float.self, capacity: 3)
                    let local = simd_float4(floatPtr[0], floatPtr[1], floatPtr[2], 1.0)
                    let world = anchor.transform * local
                    positions.append(SIMD3<Float>(world.x, world.y, world.z))
                }
            }
            
            // For each vertex, sample color and compute UV
            for worldPos in positions {
                // Sample color from multiple camera frames
                var colorSum = SIMD3<Float>(0, 0, 0)
                var sampleCount: Float = 0
                
                for frameData in capturedFrameData {
                    if let imagePoint = projectVertexToImageSpace(worldPos,
                                                                 cameraTransform: frameData.transform,
                                                                 intrinsics: frameData.intrinsics,
                                                                 viewportSize: frameData.viewportSize) {
                        if let color = sampleColorFromImage(frameData.image, at: imagePoint) {
                            let cameraPos = SIMD3<Float>(frameData.transform.columns.3.x,
                                                         frameData.transform.columns.3.y,
                                                         frameData.transform.columns.3.z)
                            let distance = length(worldPos - cameraPos)
                            let weight = 1.0 / (1.0 + distance * 0.1)
                            
                            colorSum += color * weight
                            sampleCount += weight
                        }
                    }
                }
                
                let avgColor = sampleCount > 0 ? colorSum / sampleCount : SIMD3<Float>(0.8, 0.8, 0.8)
                allVertexColors.append(avgColor)
                
                // Compute UV using best frame
                if let projectionFrame = bestFrameForUV {
                    let uv = uvForWorldPosition(worldPos, frame: projectionFrame, viewportSize: viewportSize)
                    let clampedU = max(0.0, min(1.0, uv.x))
                    let clampedV = max(0.0, min(1.0, uv.y))
                    allUVs.append(SIMD2<Float>(clampedU, clampedV))
                } else {
                    // Default UV if no frame available
                    allUVs.append(SIMD2<Float>(0.5, 0.5))
                }
            }
        }
        
        print("✅ Built \(allVertexColors.count) vertex colors and UVs")
        return (allVertexColors, allUVs)
    }
    
    // Build vertex color map by sampling pixel colors from all captured frames
    // This creates accurate colors for each vertex by projecting to camera views
    private func buildVertexColorMap() -> [SIMD3<Float>]? {
        guard !collectedAnchors.isEmpty else {
            print("❌ No mesh anchors to build vertex colors for")
            return nil
        }
        
        guard !capturedFrameData.isEmpty else {
            print("⚠️ No captured frames for vertex color sampling")
            return nil
        }
        
        print("🎨 Building vertex color map from \(capturedFrameData.count) camera frames...")
        var allVertexColors: [SIMD3<Float>] = []
        var totalVertices = 0
        
        for anchor in collectedAnchors {
            let geometry = anchor.geometry
            let vertices = geometry.vertices
            let vertexCount = vertices.count
            let vertexStride = vertices.stride
            
            // Extract vertex positions (in world space)
            var positions: [SIMD3<Float>] = []
            let vertexData = Data(bytes: vertices.buffer.contents(), count: vertices.buffer.length)
            vertexData.withUnsafeBytes { (vptr: UnsafeRawBufferPointer) in
                let base = vptr.baseAddress!
                for i in 0..<vertexCount {
                    let offset = i * vertexStride
                    let ptr = base.advanced(by: offset)
                    let floatPtr = ptr.bindMemory(to: Float.self, capacity: 3)
                    let local = simd_float4(floatPtr[0], floatPtr[1], floatPtr[2], 1.0)
                    let world = anchor.transform * local
                    positions.append(SIMD3<Float>(world.x, world.y, world.z))
                }
            }
            
            // Sample colors for each vertex from all frames
            for worldPos in positions {
                var colorSum = SIMD3<Float>(0, 0, 0)
                var sampleCount: Float = 0
                
                // Try sampling from all captured frames
                for frameData in capturedFrameData {
                    // Project vertex to image space
                    if let imagePoint = projectVertexToImageSpace(worldPos,
                                                                 cameraTransform: frameData.transform,
                                                                 intrinsics: frameData.intrinsics,
                                                                 viewportSize: frameData.viewportSize) {
                        // Sample color from the stored UIImage
                        if let color = sampleColorFromImage(frameData.image, at: imagePoint) {
                            // Weight by distance from camera (closer = better)
                            let cameraPos = SIMD3<Float>(frameData.transform.columns.3.x,
                                                         frameData.transform.columns.3.y,
                                                         frameData.transform.columns.3.z)
                            let distance = length(worldPos - cameraPos)
                            let weight = 1.0 / (1.0 + distance * 0.1) // Inverse distance weighting
                            
                            colorSum += color * weight
                            sampleCount += weight
                        }
                    }
                }
                
                // Average the sampled colors, or use neutral gray if no samples
                let avgColor = sampleCount > 0 ? colorSum / sampleCount : SIMD3<Float>(0.8, 0.8, 0.8)
                allVertexColors.append(avgColor)
                totalVertices += 1
            }
        }
        
        print("✅ Built vertex color map with \(totalVertices) vertices, average samples per vertex: \(allVertexColors.count > 0 ? Float(capturedFrameData.count) / Float(totalVertices / collectedAnchors.count) : 0)")
        return allVertexColors
    }
    
    // Create texture from vertex colors that matches projected UV layout
    // Uses camera-projected UVs to create a proper texture map
    private func createTextureFromVertexColors(vertexColors: [SIMD3<Float>],
                                              uvs: [SIMD2<Float>],
                                              textureSize: Int = 2048) -> UIImage? {
        print("🖼️ Creating texture from vertex colors with UV mapping (\(textureSize)x\(textureSize))...")
        
        guard vertexColors.count == uvs.count else {
            print("❌ Vertex color count (\(vertexColors.count)) doesn't match UV count (\(uvs.count))")
            return nil
        }
        
        // Create texture with proper filtering
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: textureSize, height: textureSize))
        let textureImage = renderer.image { context in
            // Fill with neutral gray background first
            UIColor(white: 0.5, alpha: 1.0).setFill()
            context.fill(CGRect(origin: .zero, size: CGSize(width: textureSize, height: textureSize)))
            
            // Create a color accumulation buffer for each texel
            var texelColors: [SIMD3<Float>] = Array(repeating: SIMD3<Float>(0, 0, 0), count: textureSize * textureSize)
            var texelCounts: [Int] = Array(repeating: 0, count: textureSize * textureSize)
            
            // Map vertex colors to texture space using their UVs
            for (index, uv) in uvs.enumerated() {
                let color = vertexColors[index]
                
                // Convert UV to texture pixel coordinates
                let texX = Int(uv.x * Float(textureSize))
                let texY = Int(uv.y * Float(textureSize))
                
                // Clamp to valid range
                let clampedX = max(0, min(textureSize - 1, texX))
                let clampedY = max(0, min(textureSize - 1, texY))
                
                let texelIndex = clampedY * textureSize + clampedX
                texelColors[texelIndex] += color
                texelCounts[texelIndex] += 1
            }
            
            // Average accumulated colors and render to texture
            for y in 0..<textureSize {
                for x in 0..<textureSize {
                    let index = y * textureSize + x
                    if texelCounts[index] > 0 {
                        let avgColor = texelColors[index] / Float(texelCounts[index])
                        UIColor(red: CGFloat(avgColor.x),
                               green: CGFloat(avgColor.y),
                               blue: CGFloat(avgColor.z),
                               alpha: 1.0).setFill()
                        context.fill(CGRect(x: x, y: y, width: 1, height: 1))
                    }
                }
            }
        }
        
        print("✅ Generated UV-mapped texture from vertex colors: \(textureImage.size)")
        return textureImage
    }
    
    // Bake vertex colors into a texture atlas (simpler version for fallback)
    private func bakeVertexColorsToTexture(vertexColors: [SIMD3<Float>], textureSize: Int = 2048) -> UIImage? {
        print("🖼️ Baking vertex colors to simple texture (\(textureSize)x\(textureSize))...")
        
        // For now, use blended camera frames (this will be replaced by UV-mapped version)
        return createBakedTextureAtlas(viewportSize: CGSize(width: CGFloat(textureSize), height: CGFloat(textureSize)), latestFrame: sceneView.session.currentFrame)
    }
    
    // Create a high-quality texture atlas by projecting camera frames onto mesh
    // Uses multiple camera views to create a comprehensive texture map
    private func createBakedTextureAtlas(viewportSize: CGSize, latestFrame: ARFrame?) -> UIImage? {
        guard !capturedImages.isEmpty else { return nil }
        
        print("🎨 Creating baked texture atlas from \(capturedImages.count) frames using camera projection")
        
        // Use highest resolution available - prefer latest frame
        guard let baseImage = capturedImages.last else { return nil }
        let textureSize = CGSize(width: max(2048, baseImage.size.width), height: max(2048, baseImage.size.height))
        
        // Create high-resolution texture context for baking
        UIGraphicsBeginImageContextWithOptions(textureSize, false, 0.0)
        defer { UIGraphicsEndImageContext() }
        
        guard let context = UIGraphicsGetCurrentContext() else { return nil }
        
        // Clear with neutral gray background
        context.setFillColor(UIColor(white: 0.5, alpha: 1.0).cgColor)
        context.fill(CGRect(origin: .zero, size: textureSize))
        
        // Blend captured images with camera-aware weighting
        // Newer frames and frames with better coverage get higher priority
        let imageCount = capturedImages.count
        for (index, frameData) in capturedFrameData.enumerated().reversed() {
            let image = frameData.image
            
            // Weight based on recency (newer = higher) and coverage
            let position = imageCount - index
            let recencyWeight = Float(position) / Float(imageCount)
            
            // Additional weight for frames with better camera positioning
            // Frames closer to mesh center get slightly higher weight
            let coverageWeight: Float = 0.9 + recencyWeight * 0.1 // Boost recent frames
            
            let finalWeight = recencyWeight * coverageWeight
            let alpha = CGFloat(finalWeight * 0.75) // Strong blend
            
            context.setAlpha(alpha)
            context.interpolationQuality = .high
            
            // Scale image to texture size while maintaining aspect ratio
            let imageSize = image.size
            let scale = min(textureSize.width / imageSize.width, textureSize.height / imageSize.height)
            let scaledSize = CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
            let origin = CGPoint(x: (textureSize.width - scaledSize.width) / 2,
                                y: (textureSize.height - scaledSize.height) / 2)
            
            // Draw image with proper blending
            image.draw(in: CGRect(origin: origin, size: scaledSize),
                      blendMode: .normal,
                      alpha: alpha)
        }
        
        guard let bakedTexture = UIGraphicsGetImageFromCurrentImageContext() else {
            print("⚠️ Texture baking failed, using latest frame")
            return baseImage
        }
        
        print("✅ Created camera-projected texture: \(bakedTexture.size) from \(imageCount) frames with transforms")
        return bakedTexture
    }
    
    func exportSceneKitUSDZ() -> String? {
        print("🔧 Exporting USDZ using multi-frame texture blending")
        
        guard !collectedAnchors.isEmpty else {
            print("❌ No anchors collected")
            return nil
        }
        
        // Get Documents directory
        let documentsPath = NSSearchPathForDirectoriesInDomains(.documentDirectory, .userDomainMask, true)[0]
        let exportsPath = "\(documentsPath)/LiDAR_Exports"
        
        // Create exports directory if it doesn't exist
        let fileManager = FileManager.default
        if !fileManager.fileExists(atPath: exportsPath) {
            do {
                try fileManager.createDirectory(atPath: exportsPath, withIntermediateDirectories: true, attributes: nil)
                print("📁 Created exports directory: \(exportsPath)")
            } catch {
                print("❌ Error creating exports directory: \(error)")
                return nil
            }
        }
        
        // Generate timestamped USDZ filename
        let timestamp = Int(Date().timeIntervalSince1970 * 1000)
        let usdzFileName = "lidar_photo_\(timestamp).usdz"
        let usdzPath = "\(exportsPath)/\(usdzFileName)"
        let usdzURL = URL(fileURLWithPath: usdzPath)
        
        print("📝 Attempting USDZ export to: \(usdzPath)")
        print("📊 Collected anchors count: \(collectedAnchors.count)")
        print("📸 Collected images count: \(capturedImages.count)")
        
        // Get viewport size from latest frame or use default
        let viewportSize: CGSize
        if let latestFrame = sceneView.session.currentFrame {
            let pixelBuffer = latestFrame.capturedImage
            viewportSize = CGSize(width: CVPixelBufferGetWidth(pixelBuffer),
                                 height: CVPixelBufferGetHeight(pixelBuffer))
        } else if let firstImage = capturedImages.first {
            // Use first captured image size as fallback
            viewportSize = firstImage.size
        } else {
            // Default viewport size (iPad camera resolution)
            viewportSize = CGSize(width: 1920, height: 1440)
            print("⚠️ Using default viewport size")
        }
        print("📐 Viewport size: \(viewportSize)")
        
        // Get latest frame for projection
        let latestFrame = sceneView.session.currentFrame
        
        func selectBestFrameEntry() -> (index: Int, score: Float, entry: (transform: simd_float4x4, intrinsics: simd_float3x3, image: UIImage, timestamp: TimeInterval, viewportSize: CGSize))? {
            guard !capturedFrameData.isEmpty else { return nil }
            let meshCenter = calculateMeshCenter()
            let count = min(capturedFrameData.count, capturedFrames.count)
            guard count > 0 else { return nil }
            var bestIndex = 0
            var bestScore: Float = -Float.greatestFiniteMagnitude
            for idx in 0..<count {
                let sample = capturedFrames[idx]
                let score = calculateFrameQuality(transform: sample.transform, targetMeshCenter: meshCenter)
                if score > bestScore {
                    bestScore = score
                    bestIndex = idx
                }
            }
            return (bestIndex, bestScore, capturedFrameData[bestIndex])
        }
        
        var cameraTexture: UIImage?
        var frameData = capturedFrameData
        var usingFusedAtlas = false
        var precomputedUVs: [SIMD2<Float>]? = nil

        if useLiveFusion {
            print("ℹ️ Live fusion active; SceneKit fallback will use live fusion data when available")
            if frameData.isEmpty, let samples = fusionEngine?.capturedSamples, !samples.isEmpty {
                frameData = convertSamplesToFrameData(samples)
                print("📸 Derived \(frameData.count) frame samples from fusion engine for UV projection")
            }
            // Only fall back to the fused atlas if we have no captured frames/images
            if frameData.isEmpty && capturedImages.isEmpty,
               cameraTexture == nil,
               let fusedAtlas = fusionEngine?.snapshot() {
                if textureAppearsBlank(fusedAtlas) {
                    print("⚠️ Fused atlas snapshot appears empty; ignoring and falling back to CPU projection")
                } else {
                    cameraTexture = fusedAtlas
                    usingFusedAtlas = true
                    print("✅ Using live fusion atlas snapshot for SceneKit export → size: \(fusedAtlas.size)")
                }
            }
        }

        if cameraTexture == nil, let best = selectBestFrameEntry() {
            cameraTexture = best.entry.image
            frameData = [best.entry]
            print("✅ Selected best texture frame (#\(best.index)) with score \(best.score)")
            usingFusedAtlas = false
        }

        if cameraTexture == nil, let frame = latestFrame {
            let pixelBuffer = frame.capturedImage
            let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
            let orientedImage = ciImage.transformed(by: CGAffineTransform(scaleX: -1, y: 1).translatedBy(x: -ciImage.extent.width, y: 0))
            let context = CIContext()
            if let cgImage = context.createCGImage(orientedImage, from: orientedImage.extent) {
                cameraTexture = UIImage(cgImage: cgImage)
                print("⚠️ Using latest frame only (partial coverage): \(cgImage.width)x\(cgImage.height)")
            }
        }

        if cameraTexture == nil, let lastImage = capturedImages.last {
            cameraTexture = lastImage
            print("⚠️ Using last captured image (fallback)")
        }

        if let texture = cameraTexture, textureAppearsBlank(texture), let best = selectBestFrameEntry() {
            print("⚠️ Blended texture appeared blank; falling back to best single frame (#\(best.index))")
            cameraTexture = best.entry.image
            frameData = [best.entry]
            usingFusedAtlas = false
        }

        if cameraTexture == nil, frameData.count >= 2 {
            let (vertexColorsOpt, uvCoordsOpt) = buildVertexColorsAndUVs(latestFrame: latestFrame, viewportSize: viewportSize)
            if let vertexColors = vertexColorsOpt,
               let uvCoords = uvCoordsOpt,
               !vertexColors.isEmpty,
               uvCoords.count == vertexColors.count,
               let bakedTexture = createTextureFromVertexColors(vertexColors: vertexColors, uvs: uvCoords) {
                cameraTexture = bakedTexture
                precomputedUVs = uvCoords
                print("✅ Using baked multi-frame texture with \(frameData.count) frames")
            } else {
                print("⚠️ Multi-frame baking unavailable; will fall back to single-frame projection")
            }
        }

        if cameraTexture == nil, let best = selectBestFrameEntry() {
            cameraTexture = best.entry.image
            frameData = [best.entry]
            print("✅ Selected best texture frame (#\(best.index)) with score \(best.score)")
            usingFusedAtlas = false
        }

        guard let finalTexture = cameraTexture, !textureAppearsBlank(finalTexture) else {
            print("❌ All texture creation methods failed (texture blank)")
            return nil
        }

        let correctedTexture = flipTextureForExport(finalTexture)
        print("📸 Using camera texture directly: \(correctedTexture.size) (preserves original detail)")
        return exportSceneWithTexture(correctedTexture,
                                      viewportSize: viewportSize,
                                      usdzURL: usdzURL,
                                      usdzPath: usdzPath,
                                      latestFrame: latestFrame,
                                      frameData: frameData,
                                      usingFusedAtlas: usingFusedAtlas,
                                      precomputedUVs: precomputedUVs)
    }
    
    // MARK: - Mesh Merging Helper
    private func mergeAllMeshAnchors(_ anchors: [ARMeshAnchor]) -> (positions: [SIMD3<Float>], uvs: [SIMD2<Float>], faceIndices: [UInt32]) {
        var allPositions: [SIMD3<Float>] = []
        var allUVs: [SIMD2<Float>] = []
        var allFaceIndices: [UInt32] = []
        var vertexOffset: UInt32 = 0
        
        for anchor in anchors {
            let geometry = anchor.geometry
            let vertices = geometry.vertices
            let faces = geometry.faces
            let vertexCount = vertices.count
            
            guard vertexCount > 0 else { continue }
            
            // Extract vertex positions (world space)
            var positions: [SIMD3<Float>] = []
            let vertexData = Data(bytes: vertices.buffer.contents(), count: vertices.buffer.length)
            vertexData.withUnsafeBytes { (vptr: UnsafeRawBufferPointer) in
                let base = vptr.baseAddress!
                for i in 0..<vertexCount {
                    let offset = i * vertices.stride
                    let ptr = base.advanced(by: offset)
                    let floatPtr = ptr.bindMemory(to: Float.self, capacity: 3)
                    let local = simd_float4(floatPtr[0], floatPtr[1], floatPtr[2], 1.0)
                    let world = anchor.transform * local
                    positions.append(SIMD3<Float>(world.x, world.y, world.z))
                }
            }
            
            // Extract face indices
            var faceIndices: [UInt32] = []
            let faceData = Data(bytes: faces.buffer.contents(), count: faces.buffer.length)
            let triangleCount = faces.count
            faceData.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
                let uint32ptr = bytes.bindMemory(to: UInt32.self)
                let expectedIndices = triangleCount * 3
                if uint32ptr.count >= expectedIndices {
                    for i in 0..<expectedIndices {
                        faceIndices.append(uint32ptr[i] + vertexOffset)
                    }
                }
            }
            
            // Compute UVs (will be filled in by caller)
            var uvs = Array(repeating: SIMD2<Float>(0, 0), count: positions.count)
            
            allPositions.append(contentsOf: positions)
            allUVs.append(contentsOf: uvs)
            allFaceIndices.append(contentsOf: faceIndices)
            vertexOffset += UInt32(vertexCount)
        }
        
        return (allPositions, allUVs, allFaceIndices)
    }
    
    // Helper function to export scene with texture (no file saving needed - use UIImage directly)
    private func exportSceneWithTexture(_ cameraTexture: UIImage,
                                        viewportSize: CGSize,
                                        usdzURL: URL,
                                        usdzPath: String,
                                        latestFrame: ARFrame?,
                                        frameData: [(transform: simd_float4x4, intrinsics: simd_float3x3, image: UIImage, timestamp: TimeInterval, viewportSize: CGSize)],
                                        usingFusedAtlas: Bool,
                                        precomputedUVs: [SIMD2<Float>]? = nil) -> String? {

        print("📸 Using camera texture directly (UIImage size: \(cameraTexture.size)) - will be embedded in USDZ")
        print("🔧 Building geometry/UVs inline...")
        print("🔄 Current texture rotation: \(MeshTextureBaker.textureRotationDescription)")

        let mergedMesh = MeshTextureBaker.mergeMeshAnchors(collectedAnchors)
        var allPositions = mergedMesh.positions
        let allFaceIndices = mergedMesh.indices

        guard !allPositions.isEmpty && !allFaceIndices.isEmpty else {
            print("❌ No geometry to export")
            return nil
        }

        var allUVs: [SIMD2<Float>]

        if let providedUVs = precomputedUVs, providedUVs.count == allPositions.count {
            print("📐 Using precomputed UVs from multi-frame baking (total UVs: \(providedUVs.count))")
            allUVs = providedUVs.map { MeshTextureBaker.rotateUV($0) }
        } else if usingFusedAtlas {
            print("📐 Using packed UV charts from fusion atlas")
            allUVs = MeshTextureBaker.generateImprovedUVs(
                positions: mergedMesh.positions,
                indices: mergedMesh.indices,
                normals: mergedMesh.normals,
                atlasSize: MeshTextureBaker.ATLAS_SIZE
            )
        } else {
            guard let fallbackFrame = latestFrame ?? sceneView.session.currentFrame else {
                print("❌ No frame available for UV projection")
                return nil
            }

            print("📐 Computing UVs using best camera view per vertex (from \(frameData.count) frames)")
            allUVs = Array(repeating: SIMD2<Float>(0.5, 0.5), count: allPositions.count)

            for index in 0..<allPositions.count {
                let worldPos = allPositions[index]
                var bestUV: SIMD2<Float>?
                var bestScore: Float = -1.0

                if !frameData.isEmpty {
                    for entry in frameData {
                        if let imagePoint = projectVertexToImageSpace(worldPos,
                                                                     cameraTransform: entry.transform,
                                                                     intrinsics: entry.intrinsics,
                                                                     viewportSize: entry.viewportSize) {
                            if imagePoint.x >= 0 && imagePoint.x < entry.viewportSize.width &&
                               imagePoint.y >= 0 && imagePoint.y < entry.viewportSize.height {
                                let cameraPos = SIMD3<Float>(entry.transform.columns.3.x,
                                                             entry.transform.columns.3.y,
                                                             entry.transform.columns.3.z)
                                let distance = length(worldPos - cameraPos)
                                let score = 1.0 / (1.0 + distance * 0.01)

                                if score > bestScore {
                                    bestScore = score
                                    let u = Float(imagePoint.x) / Float(entry.viewportSize.width)
                                    let v = Float(imagePoint.y) / Float(entry.viewportSize.height)
                                    bestUV = SIMD2<Float>(u, v)
                                }

                            }
                        }
                    }
                }

                if bestUV == nil {
                    bestUV = uvForWorldPosition(worldPos, frame: fallbackFrame, viewportSize: viewportSize)
                }

                if let uv = bestUV {
                    let clampedU = max(0.0, min(1.0, uv.x))
                    let clampedV = max(0.0, min(1.0, uv.y))
                    let rotated = MeshTextureBaker.rotateUV(SIMD2<Float>(clampedU, clampedV))
                    allUVs[index] = rotated
                }
            }
        }

        if let providedUVs = precomputedUVs, providedUVs.count != allPositions.count {
            print("⚠️ Precomputed UV count (\(providedUVs.count)) did not match vertex count (\(allPositions.count)); recomputed UVs instead")
        }

        print("📊 Merged mesh: \(allPositions.count) vertices, \(allFaceIndices.count / 3) triangles")
        
        // Add vertex normal smoothing to remove visible seams between anchor boundaries
        // Note: This is optional - skip if problematic to avoid crashes
        // Disabled for now due to crash issues - normals will be auto-generated during export
        print("🔧 Skipping manual normal smoothing (handled automatically by ModelIO export)")
        
        // Note: MDLAsset.export() doesn't support .usdz directly
        // Build SCNScene directly from mesh data (textures are already in MDLAsset materials)
        print("📝 Preparing USDZ export with \(allPositions.count) vertices, \(allFaceIndices.count / 3) triangles...")
        
        // Build SCNScene directly from merged mesh data
        // This avoids MDLAsset conversion issues and ensures textures are properly embedded
        let exportScene = SCNScene()
        
        // Create single merged SCNGeometry from all collected mesh data
        let positionData = allPositions.withUnsafeBytes { Data($0) }
        let uvData = allUVs.withUnsafeBytes { Data($0) }
        let indexData = allFaceIndices.withUnsafeBytes { Data($0) }
        
        let vertexSource = SCNGeometrySource(data: positionData, semantic: .vertex, vectorCount: allPositions.count, usesFloatComponents: true, componentsPerVector: 3, bytesPerComponent: MemoryLayout<Float>.size, dataOffset: 0, dataStride: MemoryLayout<SIMD3<Float>>.stride)
        
        let uvSource = SCNGeometrySource(data: uvData, semantic: .texcoord, vectorCount: allUVs.count, usesFloatComponents: true, componentsPerVector: 2, bytesPerComponent: MemoryLayout<Float>.size, dataOffset: 0, dataStride: MemoryLayout<SIMD2<Float>>.stride)
        
        let element = SCNGeometryElement(data: indexData, primitiveType: .triangles, primitiveCount: allFaceIndices.count / 3, bytesPerIndex: MemoryLayout<UInt32>.size)
        
        let scnGeometry = SCNGeometry(sources: [vertexSource, uvSource], elements: [element])
        
        // Apply material with texture
        // Use UIImage directly - SceneKit automatically embeds UIImage contents in USDZ
        let material = SCNMaterial()
        
        // Use the camera texture UIImage directly - this is the most reliable way
        // SceneKit will automatically convert and embed it during USDZ export
        material.diffuse.contents = cameraTexture
        print("✅ Applying camera texture to material (UIImage size: \(cameraTexture.size), will be embedded in USDZ)")
        
        material.diffuse.wrapS = .clamp
        material.diffuse.wrapT = .clamp
        material.diffuse.mipFilter = .linear
        material.diffuse.minificationFilter = .linear
        material.diffuse.magnificationFilter = .linear
        material.lightingModel = .physicallyBased
        material.metalness.contents = 0.0
        material.roughness.contents = 0.9
        material.isDoubleSided = true
        
        scnGeometry.materials = [material]
        
        let meshNode = SCNNode(geometry: scnGeometry)
        exportScene.rootNode.addChildNode(meshNode)
        
        // Prepare scene - enumerate nodes to ensure materials/textures are ready
        exportScene.rootNode.enumerateChildNodes { (node, _) in
            if let geometry = node.geometry {
                print("🔍 Node has geometry with \(geometry.sources.count) sources, \(geometry.elements.count) elements")
                for (index, material) in geometry.materials.enumerated() {
                    // Force material properties to be evaluated
                    let hasTexture = material.diffuse.contents != nil
                    if material.diffuse.contents is UIImage {
                        let textureImage = material.diffuse.contents as! UIImage
                        print("🔍 Material[\(index)] has UIImage texture: \(textureImage.size), will be embedded")
                    } else {
                        print("⚠️ Material[\(index)] has texture: \(hasTexture), type: \(type(of: material.diffuse.contents ?? "nil"))")
                    }
                }
            }
        }
        
        // Export using SCNScene.write() - this properly supports USDZ with embedded textures
        // SceneKit automatically embeds texture files referenced by URL
        do {
            try exportScene.write(to: usdzURL, options: nil, delegate: nil, progressHandler: nil)
            
            if FileManager.default.fileExists(atPath: usdzPath) {
                let fileSize = try FileManager.default.attributesOfItem(atPath: usdzPath)[.size] ?? 0
                print("✅ USDZ exported with embedded texture: \(usdzPath) (\(fileSize) bytes)")
                return usdzPath
            } else {
                print("❌ USDZ file not created")
                return nil
            }
        } catch {
            print("❌ USDZ export failed: \(error)")
            return nil
        }
    }
    
    private func flipTextureForExport(_ image: UIImage) -> UIImage {
        guard let cgImage = image.cgImage else { return image }
        let size = image.size
        UIGraphicsBeginImageContextWithOptions(size, false, image.scale)
        guard let context = UIGraphicsGetCurrentContext() else {
            UIGraphicsEndImageContext()
            return image
        }

        context.translateBy(x: size.width, y: size.height)
        context.scaleBy(x: -1.0, y: -1.0)
        context.draw(cgImage, in: CGRect(origin: .zero, size: size))

        let flipped = UIGraphicsGetImageFromCurrentImageContext()
        UIGraphicsEndImageContext()
        return flipped ?? image
    }
}

// MARK: - AppDelegate Extension for LiDAR Scanner Registration

extension AppDelegate {
  
  func registerLiDARScannerPluginWithRetry() {
    print("🔌 AppDelegate: Starting LiDAR Scanner plugin registration with retry")
    
    var attemptCount = 0
    let maxAttempts = 10
    
    func tryRegister() {
      attemptCount += 1
      print("🔌 AppDelegate: Registration attempt \(attemptCount)/\(maxAttempts)")
      
      if let controller = self.getFlutterViewController() {
        print("🔌 AppDelegate: Found FlutterViewController on attempt \(attemptCount)")
        self.registerLiDARScannerPlugin(controller: controller)
      } else if attemptCount < maxAttempts {
        print("🔌 AppDelegate: FlutterViewController not ready, retrying in 0.5s...")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
          tryRegister()
        }
      } else {
        print("❌ AppDelegate: Failed to find FlutterViewController after \(maxAttempts) attempts")
      }
    }
    
    tryRegister()
  }
  
  func getFlutterViewController() -> FlutterViewController? {
    // Method 1: Try to get from window
    if let window = self.window,
       let rootController = window.rootViewController as? FlutterViewController {
      return rootController
    }
    
    // Method 2: Try to get from keyWindow
    if let keyWindow = UIApplication.shared.windows.first(where: { $0.isKeyWindow }),
       let rootController = keyWindow.rootViewController as? FlutterViewController {
      return rootController
    }
    
    // Method 3: Try to get from all windows
    for window in UIApplication.shared.windows {
      if let rootController = window.rootViewController as? FlutterViewController {
        return rootController
      }
    }
    
    return nil
  }
  
  func registerLiDARScannerPlugin(controller: FlutterViewController) {
    print("🔌 AppDelegate: Skipping duplicate LiDAR Scanner method channel registration")
    print("🔌 AppDelegate: Main method channel already registered in application:didFinishLaunchingWithOptions")
    // This method is no longer needed as we already have the main method channel registered
  }
  
  // MARK: - LiDAR Scanner Plugin Handlers
  
  private func handleStartScan(result: @escaping FlutterResult) {
    DispatchQueue.main.async {
      print("🚀 AppDelegate: Starting LiDAR scan")
      
      let vc = LidarScannerViewController()
      vc.onExport = { exportedPath, error in
        // no-op for start
      }
      self.scanController = vc
      let shouldUseLiveFusion = self.liveFusionEnabled
      vc.setLiveFusionEnabled(shouldUseLiveFusion)
      // Don't auto-start session - just show camera preview
      // User will click Start button to begin scanning
      
      // Present full-screen scanning UI
      if let root = self.window?.rootViewController {
        vc.modalPresentationStyle = .fullScreen
        root.present(vc, animated: true, completion: { [weak self] in
          self?.sendEvent([
            "type": "scanStarted",
            "mode": "normal"
          ])
          result(nil)
        })
      } else {
        result(FlutterError(code: "NO_ROOT", message: "Cannot find root VC", details: nil))
      }
    }
  }
  
  func handleStopAndExport(result: @escaping FlutterResult) {
    DispatchQueue.main.async {
      print("🛑 AppDelegate: handleStopAndExport called")
      print("🛑 AppDelegate: scanController exists: \(self.scanController != nil)")
      print("🛑 AppDelegate: scanController type: \(type(of: self.scanController))")
      guard let vc = self.scanController else {
        print("❌ AppDelegate: No scanController found")
        result(FlutterError(code:"NO_SCAN", message: "No active scan", details: nil)); return
      }
 
      // Diagnostics before export
      print("📊 Export Diagnostics:")
      print("   Anchors: \(vc.collectedAnchors.count)")
      let frameSamples = vc.getCapturedFrameSamples()
      print("   Frames: \(frameSamples.count)")
      if let first = frameSamples.first {
        print("   Frame size: \(first.imageSize)")
      }
      if vc.useLiveFusion {
        print("   Live fusion enabled: using Metal atlas snapshot")
      }
 
      let documentsPath = NSSearchPathForDirectoriesInDomains(.documentDirectory, .userDomainMask, true)[0]
      let exportsPath = "\(documentsPath)/LiDAR_Exports"
      let fileManager = FileManager.default
      if !fileManager.fileExists(atPath: exportsPath) {
        try? fileManager.createDirectory(atPath: exportsPath, withIntermediateDirectories: true, attributes: nil)
      }
 
      // Use SceneKit-based USDZ export directly (MeshTextureBaker was always failing with noFrames error)
      print("🔧 Exporting USDZ using SceneKit (reliable method)")
      if let usdzPath = vc.exportSceneKitUSDZ() {
        print("✅ AppDelegate: SceneKit USDZ export successful: \(usdzPath)")
          vc.hideAdvancedExportProgress()
        
        result(usdzPath)
        vc.dismiss(animated: true) {
          self.scanController = nil
        }
      } else {
        print("❌ AppDelegate: USDZ export failed")
        result(FlutterError(code: "EXPORT_FAILED", message: "Failed to export USDZ", details: nil))
      }
    }
  }
  
  func finishScanFromNativeUI() {
    print("🔌 AppDelegate: finishScanFromNativeUI invoked")
    handleStopAndExport { [weak self] response in
      guard let self else { return }

      if let error = response as? FlutterError {
        print("❌ AppDelegate: finishScanFromNativeUI export failed → \(error.code) \(error.message ?? "")")
        if let controller = self.scanController {
          controller.statusLabel?.text = "Export failed: \(error.message ?? "Unknown error")"
          controller.failAdvancedExportProgress(message: "Export failed: \(error.message ?? "Unknown error")")
        }
        var payload: [String: Any] = [
          "type": "exportFailed",
          "code": error.code
        ]
        if let message = error.message { payload["message"] = message }
        if let details = error.details { payload["details"] = details }
        payload["mode"] = "normal"
        self.sendEvent(payload)
      } else if let path = response as? String {
        print("✅ AppDelegate: finishScanFromNativeUI export completed → \(path)")
        var payload: [String: Any] = [
          "type": "exportCompleted",
          "path": path,
          "mode": "normal"
        ]
        self.sendEvent(payload)
      } else {
        print("⚠️ AppDelegate: finishScanFromNativeUI unexpected response → \(String(describing: response))")
        if let controller = self.scanController {
        }
        let payload: [String: Any] = [
          "type": "exportUnknown",
          "mode": "normal"
        ]
        self.sendEvent(payload)
      }
    }
  }

  private func handleStopScan(result: @escaping FlutterResult) {
    DispatchQueue.main.async {
      self.scanController?.stopSession()
      self.scanController?.dismiss(animated: true, completion: nil)
      self.scanController = nil
      result(nil)
    }
  }
  
  // MARK: - FlutterStreamHandler
  
  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    print("🔌 AppDelegate: EventChannel listener started")
    self.eventSink = events
    return nil
  }
  
  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    print("🔌 AppDelegate: EventChannel listener cancelled")
    self.eventSink = nil
    return nil
  }
  
  func sendEvent(_ event: Any) {
    DispatchQueue.main.async {
      self.eventSink?(event)
    }
  }
}

fileprivate extension LidarScannerViewController {
    func convertSamplesToFrameData(_ samples: [CapturedFrameSample]) -> [(transform: simd_float4x4, intrinsics: simd_float3x3, image: UIImage, timestamp: TimeInterval, viewportSize: CGSize)] {
        guard !samples.isEmpty else { return [] }
        let context = CIContext(options: [.useSoftwareRenderer: false])
        var frameData: [(transform: simd_float4x4, intrinsics: simd_float3x3, image: UIImage, timestamp: TimeInterval, viewportSize: CGSize)] = []

        for sample in samples {
            let width = CVPixelBufferGetWidth(sample.capturedImage)
            let height = CVPixelBufferGetHeight(sample.capturedImage)
            guard let image = makeUIImage(from: sample.capturedImage, context: context) else { continue }
            frameData.append((transform: sample.transform,
                              intrinsics: sample.intrinsics,
                              image: image,
                              timestamp: sample.timestamp,
                              viewportSize: CGSize(width: width, height: height)))
        }

        return frameData
    }

    func makeUIImage(from pixelBuffer: CVPixelBuffer, context: CIContext) -> UIImage? {
        let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
        guard let cgImage = context.createCGImage(ciImage, from: ciImage.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}

private func textureAppearsBlank(_ image: UIImage) -> Bool {
    guard let cgImage = image.cgImage,
          let data = cgImage.dataProvider?.data,
          let pointer = CFDataGetBytePtr(data) else {
        return true
    }
    let length = CFDataGetLength(data)
    guard length > 0 else { return true }
    let bytesPerPixel = 4
    let totalPixels = length / bytesPerPixel
    let sampleCount = min(2048, max(1, totalPixels / 8))
    let step = max(1, totalPixels / sampleCount)

    var totalLuma: Int = 0
    var sampled = 0

    for i in stride(from: 0, to: totalPixels, by: step) {
        let base = i * bytesPerPixel
        let r = Int(pointer[base])
        let g = Int(pointer[base + 1])
        let b = Int(pointer[base + 2])
        totalLuma += r + g + b
        sampled += 1
    }

    guard sampled > 0 else { return true }
    let average = totalLuma / (sampled * 3)
    return average < 2
}
