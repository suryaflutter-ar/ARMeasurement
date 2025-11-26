//
//  DeviceCapabilitiesHandler.swift
//  Runner
//
//  Handles device capability detection for Quick Scan and other features
//

import Flutter
import UIKit
import ARKit
import AVFoundation

class DeviceCapabilitiesHandler {
    
    static func handleMethodCall(call: FlutterMethodCall, result: @escaping FlutterResult) {
        print("🔌 DeviceCapabilities: Received method call: \(call.method)")
        
        switch call.method {
        case "getIOSCapabilities":
            print("🔌 DeviceCapabilities: Processing getIOSCapabilities")
            getIOSCapabilities(result: result)
        case "getDeviceModel":
            print("🔌 DeviceCapabilities: Processing getDeviceModel")
            getDeviceModel(result: result)
        case "getOSVersion":
            print("🔌 DeviceCapabilities: Processing getOSVersion")
            getOSVersion(result: result)
        default:
            print("❌ DeviceCapabilities: Unknown method: \(call.method)")
            result(FlutterMethodNotImplemented)
        }
    }
    
    private static func getIOSCapabilities(result: @escaping FlutterResult) {
        print("🔌 DeviceCapabilities: Starting getIOSCapabilities")
        var capabilities: [String: Any] = [:]
        
        // Check LiDAR availability - correct method for LiDAR detection
        if #available(iOS 14.0, *) {
            let hasLiDAR = ARWorldTrackingConfiguration.supportsFrameSemantics(.sceneDepth)
            print("🔌 DeviceCapabilities: LiDAR detection result: \(hasLiDAR)")
            capabilities["hasLiDAR"] = hasLiDAR
        } else {
            print("🔌 DeviceCapabilities: iOS version too old for LiDAR")
            capabilities["hasLiDAR"] = false
        }
        
        // Check depth camera (TrueDepth)
        let hasDepthCamera = checkDepthCameraAvailability()
        capabilities["hasDepthCamera"] = hasDepthCamera
        
        // Check ARKit support
        let hasARKit = ARWorldTrackingConfiguration.isSupported
        capabilities["hasARKit"] = hasARKit
        
        capabilities["hasARCore"] = false
        
        // Check RoomPlan availability (iOS 16.0+, LiDAR required) - Quick Scan feature
        let hasRoomPlan = checkRoomPlanAvailability()
        capabilities["supportsRoomPlan"] = hasRoomPlan
        
        // Get device model
        capabilities["deviceModel"] = getDeviceModelString()
        
        // Get OS version
        capabilities["osVersion"] = UIDevice.current.systemVersion
        
        // Get supported features
        capabilities["supportedFeatures"] = getSupportedFeatures()
        
        print("🔌 DeviceCapabilities: Returning capabilities: \(capabilities)")
        result(capabilities)
    }
    
    // MARK: - Quick Scan (RoomPlan) Support
    
    static func checkRoomPlanAvailability() -> Bool {
        // RoomPlan requires iOS 16.0+ and LiDAR
        if #available(iOS 16.0, *) {
            // Check if LiDAR is available (RoomPlan requires LiDAR)
            if ARWorldTrackingConfiguration.supportsFrameSemantics(.sceneDepth) {
                print("🔌 DeviceCapabilities: RoomPlan available (iOS 16.0+ with LiDAR)")
                return true
            } else {
                print("🔌 DeviceCapabilities: RoomPlan not available (no LiDAR)")
                return false
            }
        } else {
            print("🔌 DeviceCapabilities: RoomPlan not available (iOS version too old)")
            return false
        }
    }
    
    // MARK: - Device Detection Helpers
    
    private static func checkDepthCameraAvailability() -> Bool {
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
    
    private static func getDeviceModel(result: @escaping FlutterResult) {
        result(getDeviceModelString())
    }
    
    private static func getOSVersion(result: @escaping FlutterResult) {
        result(UIDevice.current.systemVersion)
    }
    
    private static func getDeviceModelString() -> String {
        var systemInfo = utsname()
        uname(&systemInfo)
        let machineMirror = Mirror(reflecting: systemInfo.machine)
        let identifier = machineMirror.children.reduce("") { identifier, element in
            guard let value = element.value as? Int8, value != 0 else { return identifier }
            return identifier + String(UnicodeScalar(UInt8(value)))
        }
        
        return mapDeviceIdentifier(identifier)
    }
    
    private static func mapDeviceIdentifier(_ identifier: String) -> String {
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
    
    private static func getSupportedFeatures() -> [String] {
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
}

