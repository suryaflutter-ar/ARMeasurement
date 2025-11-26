import 'dart:async';

import 'package:flutter/services.dart';

/// Service for Metal World Texture Scan functionality
/// Uses MetalWorldTextureScanModule for real-time texture fusion during LiDAR scanning
class MetalTextureScanService {
  static const MethodChannel _channel = MethodChannel(
    'ar_measurement/metal_world_texture_scan',
  );
  
  /// Start Metal World Texture Scan with MetalTextureFusionEngine enabled
  /// Returns a map with status and export paths (meshPath, texturePath, usdzPath)
  static Future<Map<String, dynamic>> startScan() async {
    print('🎨 MetalTextureScanService: Calling startMetalWorldTextureScan()');
    try {
      final result = await _channel.invokeMethod<Map<dynamic, dynamic>>('startMetalWorldTextureScan');
      print('✅ MetalTextureScanService: Metal World Texture Scan started');
      return Map<String, dynamic>.from(result ?? {});
    } on PlatformException catch (e) {
      print('❌ MetalTextureScanService: startScan failed → ${e.message}');
      rethrow;
    }
  }

  /// Stop scanning without exporting
  static Future<void> stopScan() async {
    print('🎨 MetalTextureScanService: Calling stopMetalWorldTextureScan()');
    try {
      await _channel.invokeMethod('stopMetalWorldTextureScan');
      print('✅ MetalTextureScanService: Metal World Texture Scan stopped');
    } on PlatformException catch (e) {
      print('❌ MetalTextureScanService: stopScan failed → ${e.message}');
      rethrow;
    }
  }
}

