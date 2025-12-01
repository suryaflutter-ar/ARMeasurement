import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import '../models/device_capabilities.dart';
import '../config/feature_flags.dart';
import 'roomplan_service.dart';

class DeviceDetectionService {
  static const MethodChannel _channel = MethodChannel('ar_measurement/device');

  static Future<DeviceCapabilities> getDeviceCapabilities() async {
    try {
      if (Platform.isIOS) {
        return await _getIOSCapabilities();
      } else if (Platform.isAndroid) {
        return await _getAndroidCapabilities();
      } else {
        return _getDefaultCapabilities();
      }
    } catch (e) {
      debugPrint('Error detecting device capabilities: $e');
      return _getDefaultCapabilities();
    }
  }

  static Future<DeviceCapabilities> _getIOSCapabilities() async {
    try {
      debugPrint('🔌 Attempting to call native iOS capabilities...');
      final Map<dynamic, dynamic>? result = 
          await _channel.invokeMethod('getIOSCapabilities');
      
      if (result != null) {
        debugPrint('✅ Native iOS capabilities received: $result');
        return DeviceCapabilities.fromJson(Map<String, dynamic>.from(result));
      } else {
        debugPrint('⚠️ Native iOS capabilities returned null');
      }
    } catch (e) {
      debugPrint('❌ Native plugin not available, using fallback detection: $e');
    }

    // Fallback detection for iOS using device info
    debugPrint('🔄 Using fallback iOS capabilities detection...');
    return _getFallbackIOSCapabilities();
  }
  
  static Future<DeviceCapabilities> _getFallbackIOSCapabilities() async {
    // Use basic device detection without native code
    final deviceModel = await _getFallbackDeviceModel();
    final osVersion = await _getFallbackOSVersion();
    
    // Device capabilities - detect real capabilities
    final hasLiDAR = _isLiDARDevice(deviceModel);
    final hasDepthCamera = _hasDepthCamera(deviceModel);
    final hasARKit = Platform.isIOS; // Basic ARKit available on iOS
    final hasARCore = Platform.isAndroid; // Basic ARCore available on Android
    
    // Check RoomPlan availability (iOS 16.0+, LiDAR required)
    final hasRoomPlan = FeatureFlags.enableRoomPlanIntegration && 
                       Platform.isIOS && 
                       await RoomPlanService.isAvailable();
    
    // Debug logging
    debugPrint('🔍 Universal Device Detection Results:');
    debugPrint('  📱 Device Model: $deviceModel');
    debugPrint('  🖥️ Platform: ${Platform.isIOS ? 'iOS' : 'Android'}');
    debugPrint('  📡 LiDAR Scanner: $hasLiDAR (${_isLiDARDevice(deviceModel) ? "DETECTED" : "NOT DETECTED"})');
    debugPrint('  📷 Depth Camera: $hasDepthCamera (${_hasDepthCamera(deviceModel) ? "DETECTED" : "NOT DETECTED"})');
    debugPrint('  🥽 AR Support: ${hasARKit || hasARCore} (${hasARKit ? "ARKit" : "ARCore"})');
    debugPrint('  🏠 RoomPlan Support: $hasRoomPlan');
    debugPrint('  ⭐ Recommended Mode: ${_getUniversalRecommendedMode(hasLiDAR, hasDepthCamera, hasARKit, hasARCore, hasRoomPlan)}');
    
    // Additional debug info for iPad Pro
    if (deviceModel.contains('iPad Pro')) {
      debugPrint('🍎 iPad Pro detected - checking LiDAR support...');
      debugPrint('  - Model: $deviceModel');
      debugPrint('  - LiDAR check result: ${_isLiDARDevice(deviceModel)}');
    }
    
    return DeviceCapabilities(
      hasLiDAR: hasLiDAR,
      hasDepthCamera: hasDepthCamera, 
      hasARKit: hasARKit,
      hasARCore: hasARCore,
      deviceModel: deviceModel,
      osVersion: osVersion,
      supportedFeatures: _getUniversalSupportedFeatures(hasLiDAR, hasDepthCamera, hasARKit, hasARCore, hasRoomPlan),
      supportsRoomPlan: hasRoomPlan,
    );
  }

  static Future<DeviceCapabilities> _getAndroidCapabilities() async {
    try {
      final Map<dynamic, dynamic>? result = 
          await _channel.invokeMethod('getAndroidCapabilities');
      
      if (result != null) {
        return DeviceCapabilities.fromJson(Map<String, dynamic>.from(result));
      }
    } catch (e) {
      debugPrint('Error getting Android capabilities: $e');
    }

    // Fallback detection for Android
    final deviceModel = await _getDeviceModel();
    final osVersion = await _getOSVersion();
    
    return DeviceCapabilities(
      hasLiDAR: false, // Most Android devices don't have LiDAR
      hasDepthCamera: _androidHasDepthCamera(deviceModel),
      hasARKit: false,
      hasARCore: true, // Assume ARCore support for modern Android
      deviceModel: deviceModel,
      osVersion: osVersion,
      supportedFeatures: _getAndroidSupportedFeatures(deviceModel),
    );
  }

  static DeviceCapabilities _getDefaultCapabilities() {
    return DeviceCapabilities(
      hasLiDAR: false,
      hasDepthCamera: false,
      hasARKit: Platform.isIOS,
      hasARCore: Platform.isAndroid,
      deviceModel: 'Unknown',
      osVersion: 'Unknown',
      supportedFeatures: ['basic_camera', 'photo_processing'],
    );
  }

  static Future<String> _getDeviceModel() async {
    try {
      final String? model = await _channel.invokeMethod('getDeviceModel');
      return model ?? 'Unknown';
    } catch (e) {
      return 'Unknown';
    }
  }

  static Future<String> _getOSVersion() async {
    try {
      final String? version = await _channel.invokeMethod('getOSVersion');
      return version ?? 'Unknown';
    } catch (e) {
      return 'Unknown';
    }
  }
  
  static Future<String> _getFallbackDeviceModel() async {
    // Try to get real device model first
    try {
      final realModel = await _getDeviceModel();
      if (realModel != 'Unknown' && realModel.isNotEmpty) {
        debugPrint('📱 Detected real device model: $realModel');
        return realModel;
      }
    } catch (e) {
      debugPrint('⚠️ Could not get real device model: $e');
    }
    
    // Fallback to generic device names
    if (Platform.isIOS) {
      // Return generic iOS device for universal compatibility
      debugPrint('📱 Using fallback iOS device model');
      return 'iOS Device (Universal)';
    } else if (Platform.isAndroid) {
      // Return generic Android device for universal compatibility
      debugPrint('📱 Using fallback Android device model');
      return 'Android Device (Universal)';
    }
    return 'Mobile Device (Universal)';
  }
  
  static Future<String> _getFallbackOSVersion() async {
    if (Platform.isIOS) {
      return 'iOS 13.0+'; // Minimum for ARKit
    }
    return 'Unknown';
  }

  static bool _isLiDARDevice(String deviceModel) {
    // Handle generic device names
    if (deviceModel.contains('iOS Device (Universal)')) {
      // For testing/demo purposes, assume it's a modern iPhone
      // In real app, you'd want to detect actual device model
      return false; // Conservative approach - no LiDAR unless specifically detected
    }
    
    final lidarDevices = [
      // iPhone models with LiDAR
      'iPhone 12 Pro',
      'iPhone 12 Pro Max',
      'iPhone 13 Pro',
      'iPhone 13 Pro Max',
      'iPhone 14 Pro',
      'iPhone 14 Pro Max',
      'iPhone 15 Pro',
      'iPhone 15 Pro Max',
      
      // iPad Pro models with LiDAR
      'iPad Pro 11-inch (3rd generation)',
      'iPad Pro 12.9-inch (5th generation)',
      'iPad Pro 11-inch (4th generation)',  // This is your iPad Pro 11-inch!
      'iPad Pro 12.9-inch (6th generation)',
      
      // Generic iPad Pro patterns
      'iPad Pro (4th generation)',
      'iPad Pro (5th generation)',
      'iPad Pro (6th generation)',
    ];
    
    return lidarDevices.any((device) => deviceModel.contains(device));
  }

  static bool _hasDepthCamera(String deviceModel) {
    // Handle generic device names
    if (deviceModel.contains('iOS Device (Universal)')) {
      // For testing/demo purposes, assume it's a modern iPhone
      // In real app, you'd want to detect actual device model
      return true; // Most modern iPhones have depth cameras
    }
    
    // Devices with TrueDepth camera or dual camera with depth
    final depthDevices = [
      'iPhone X',
      'iPhone XS',
      'iPhone XR',
      'iPhone 11',
      'iPhone 12',
      'iPhone 13',
      'iPhone 14',
      'iPhone 15',
      'iPad Pro',
    ];
    
    return depthDevices.any((device) => deviceModel.contains(device));
  }

  static bool _androidHasDepthCamera(String deviceModel) {
    final depthDevices = [
      'Pixel 4',
      'Pixel 5',
      'Pixel 6',
      'Pixel 7',
      'Galaxy S20',
      'Galaxy S21',
      'Galaxy S22',
      'Galaxy S23',
      'Galaxy Note',
    ];
    
    return depthDevices.any((device) => deviceModel.contains(device));
  }

  static List<String> _getIOSSupportedFeatures(bool hasLiDAR, bool hasDepthCamera) {
    List<String> features = ['basic_camera', 'arkit', 'plane_detection'];
    
    if (hasLiDAR) {
      features.addAll(['lidar_scanning', 'precise_measurement', 'occlusion']);
    }
    
    if (hasDepthCamera) {
      features.addAll(['depth_estimation', 'portrait_mode']);
    }
    
    features.add('photo_processing');
    return features;
  }

  static List<String> _getAndroidSupportedFeatures(String deviceModel) {
    List<String> features = ['basic_camera', 'arcore', 'photo_processing'];
    
    if (_androidHasDepthCamera(deviceModel)) {
      features.addAll(['depth_estimation', 'enhanced_measurement']);
    }
    
    return features;
  }

  static Future<bool> isARSupported() async {
    final capabilities = await getDeviceCapabilities();
    return capabilities.supportsBasicAR;
  }

  static Future<bool> isLiDARSupported() async {
    final capabilities = await getDeviceCapabilities();
    return capabilities.hasLiDAR;
  }

  static Future<MeasurementMode> getRecommendedMeasurementMode() async {
    final capabilities = await getDeviceCapabilities();
    return capabilities.recommendedMode;
  }


  static String _getUniversalRecommendedMode(bool hasLiDAR, bool hasDepthCamera, bool hasARKit, bool hasARCore, bool hasRoomPlan) {
    if (hasRoomPlan) return 'Apple RoomPlan (Professional)';
    if (hasLiDAR) return 'LiDAR Scanning';
    if (hasDepthCamera && (hasARKit || hasARCore)) return 'Enhanced AR';
    if (hasARKit || hasARCore) return 'Basic AR';
    return 'Photo Processing';
  }

  static List<String> _getUniversalSupportedFeatures(bool hasLiDAR, bool hasDepthCamera, bool hasARKit, bool hasARCore, bool hasRoomPlan) {
    List<String> features = ['basic_camera', 'photo_processing'];
    
    if (hasARKit) {
      features.addAll(['arkit', 'plane_detection']);
    }
    
    if (hasARCore) {
      features.addAll(['arcore', 'plane_detection']);
    }
    
    if (hasDepthCamera) {
      features.addAll(['depth_estimation', 'enhanced_measurement']);
    }
    
    if (hasLiDAR) {
      features.addAll(['lidar_scanning', 'precise_measurement', 'mesh_reconstruction']);
    }
    
    if (hasRoomPlan) {
      features.addAll(['roomplan', 'professional_scanning', 'apple_native', 'multi_room']);
    }
    
    return features;
  }
}
