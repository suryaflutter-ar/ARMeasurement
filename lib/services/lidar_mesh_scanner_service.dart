import 'package:flutter/services.dart';

class LiDARMeshScannerService {
  static const MethodChannel _channel = MethodChannel('com.app.lidar_mesh_scanner');

  /// Check if device supports LiDAR mesh scanning
  Future<bool> isLiDARAvailable() async {
    try {
      final bool isAvailable = await _channel.invokeMethod('checkLiDARAvailability');
      return isAvailable;
    } catch (e) {
      print('Error checking LiDAR availability: $e');
      return false;
    }
  }

  /// Start the scanning process
  Future<bool> startScanning() async {
    try {
      final bool started = await _channel.invokeMethod('startScanning');
      return started;
    } catch (e) {
      print('Error starting scan: $e');
      return false;
    }
  }

  /// Stop the scanning process
  Future<bool> stopScanning() async {
    try {
      final bool stopped = await _channel.invokeMethod('stopScanning');
      return stopped;
    } catch (e) {
      print('Error stopping scan: $e');
      return false;
    }
  }

  /// Export mesh in specified format (obj, ply, stl)
  Future<String?> exportMesh(String format) async {
    try {
      final String? filePath = await _channel.invokeMethod('exportMesh', {
        'format': format,
      });
      return filePath;
    } catch (e) {
      print('Error exporting mesh: $e');
      return null;
    }
  }
}


