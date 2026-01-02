//
//  AppDelegate.swift
//  Runner
//
//  Main AppDelegate - Minimal registration and delegation to feature handlers
//

import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate {
  // Retain LiDAR Room Scan handler to prevent deallocation
  private var lidarRoomScanHandler: LiDARRoomScanHandler?
  
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Register plugins first (like original ar project)
    GeneratedPluginRegistrant.register(with: self)
    let result = super.application(application, didFinishLaunchingWithOptions: launchOptions)
    
    // Access rootViewController after super call to ensure Flutter is initialized
    guard let window = window, let controller = window.rootViewController as? FlutterViewController else {
      print("❌ AppDelegate: Could not get FlutterViewController")
      return result
    }
    
    // Test FlutterDartProject lookup
    let testKey = FlutterDartProject.lookupKey(forAsset: "assets/textures/wall_brick.jpg")
    print("🧪 AppDelegate: FlutterDartProject test - 'assets/textures/wall_brick.jpg' -> '\(testKey)'")
    
    // Register platform views and method channels AFTER Flutter is initialized
    // Register USDZ Viewer (for Quick Scan exports)
    print("🔌 AppDelegate: Registering USDZViewer platform view")
    let usdzViewerFactory = USDZViewerFactory(messenger: controller.binaryMessenger)
    let registrar = self.registrar(forPlugin: "USDZViewer")
    registrar?.register(usdzViewerFactory, withId: "usdz-viewer")
    print("🔌 AppDelegate: USDZViewer platform view registered successfully")
    
    // Register USDZ URL Viewer (for loading USDZ directly from URL)
    print("🔌 AppDelegate: Registering USDZURLViewer platform view")
    let usdzURLViewerFactory = USDZURLViewerFactory(messenger: controller.binaryMessenger)
    let urlRegistrar = self.registrar(forPlugin: "USDZURLViewer")
    urlRegistrar?.register(usdzURLViewerFactory, withId: "usdz-url-viewer")
    print("🔌 AppDelegate: USDZURLViewer platform view registered successfully")

    // Register USDZ Paint Viewer (for 3D Paint feature)
    print("🔌 AppDelegate: Registering USDZPaintViewer platform view")
    let usdzPaintViewerFactory = USDZPaintViewerFactory(messenger: controller.binaryMessenger)
    let paintRegistrar = self.registrar(forPlugin: "USDZPaintViewer")
    paintRegistrar?.register(usdzPaintViewerFactory, withId: "usdz-paint-viewer")
    print("🔌 AppDelegate: USDZPaintViewer platform view registered successfully")
    
    // Register Material Customization method channel (for 3D Paint)
    print("🔌 AppDelegate: Registering MaterialCustomization channel")
    let materialChannel = FlutterMethodChannel(
      name: "ar_measurement/material_customization",
      binaryMessenger: controller.binaryMessenger
    )
    materialChannel.setMethodCallHandler { (call, result) in
      MaterialCustomizationHandler.handleMethodCall(call: call, result: result)
    }
    print("🔌 AppDelegate: MaterialCustomization channel registered successfully")
    
    // Register Device Capabilities method channel (for Quick Scan and general device info)
    print("🔌 AppDelegate: Registering DeviceCapabilitiesPlugin")
    let deviceChannel = FlutterMethodChannel(
      name: "ar_measurement/device",
      binaryMessenger: controller.binaryMessenger
    )
    deviceChannel.setMethodCallHandler { (call, result) in
      DeviceCapabilitiesHandler.handleMethodCall(call: call, result: result)
    }
    print("🔌 AppDelegate: DeviceCapabilitiesPlugin registered successfully")
      
    // Register LiDAR Room Scan handler
    print("🔌 AppDelegate: Registering LiDARRoomScanHandler")
    lidarRoomScanHandler = LiDARRoomScanHandler(messenger: controller.binaryMessenger, controller: controller)
    print("🔌 AppDelegate: LiDARRoomScanHandler registered successfully")
    
    return result
  }
}
