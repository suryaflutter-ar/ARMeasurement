import 'dart:async';

import 'package:flutter/services.dart';
import 'package:open_filex/open_filex.dart';

class LidarScanner {
  static const MethodChannel _channel = MethodChannel(
    'ar_measurement/unique_glb_export_2025',
  );
  static const EventChannel _eventChannel = EventChannel(
    'lidar_scanner_events',
  );
  
  /// Broadcast stream of scanning status events from the native iOS layer.
  static Stream<dynamic> get scanningEvents =>
      _eventChannel.receiveBroadcastStream();

  // ---------------------------------------------------------------------------
  // 🔹 Test Utilities
  // ---------------------------------------------------------------------------

  static Future<String> testMethodChannel() async {
    print('🔍 LidarScanner: Testing method channel communication');
    final result = await _channel.invokeMethod<String>('testMethodChannel');
    print('✅ LidarScanner: Method channel → $result');
    return result ?? 'No result';
  }

  // ---------------------------------------------------------------------------
  // 🔹 LiDAR Lifecycle
  // ---------------------------------------------------------------------------

  static Future<void> startScan() async {
    print('🔍 LidarScanner: Calling startScan()');
      await _channel.invokeMethod('startScan');
    print('✅ LidarScanner: startScan started');
  }

  /// Stop scanning and export a photorealistic USDZ file.
  static Future<String> stopAndExport() async {
    print('🔍 LidarScanner: Requesting stopAndExport() from iOS');
    try {
      final path = await _channel.invokeMethod<String>('stopAndExport');
      if (path == null || path.isEmpty) {
        throw Exception('iOS returned empty export path');
      }
      print('✅ LidarScanner: stopAndExport completed → $path');
      return path;
    } on PlatformException catch (e) {
      print('❌ LidarScanner: stopAndExport failed → ${e.message}');
      rethrow;
    }
  }

  /// Stop scanning without exporting (optional).
  static Future<void> stopScan() async {
    print('🔍 LidarScanner: Calling stopScan()');
    await _channel.invokeMethod('stopScan');
  }

  static Future<void> setFusionMode(bool enabled) async {
    print('🔍 LidarScanner: setFusionMode($enabled)');
    await _channel.invokeMethod('setFusionMode', enabled);
  }

  static Future<void> setAdvancedMode(bool advanced) async {
    print('🔍 LidarScanner: setAdvancedMode($advanced)');
    await _channel.invokeMethod('setAdvancedMode', advanced);
  }

  // ---------------------------------------------------------------------------
  // 🔹 Quick Look Preview (iOS / Android viewer)
  // ---------------------------------------------------------------------------

  static Future<void> previewModel(String filePath) async {
    try {
      print('🔍 LidarScanner: Opening model preview → $filePath');
      await OpenFilex.open(filePath);
    } catch (e) {
      print('⚠️ LidarScanner: previewModel failed → $e');
    }
  }
}
