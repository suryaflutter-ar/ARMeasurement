import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Service for LiDAR Room Scanning
/// Handles communication with native iOS LiDAR scanning module
class LiDARRoomScannerService {
  static const MethodChannel _methodChannel =
      MethodChannel('ar_measurement/lidar_room_scan');
  static const EventChannel _eventChannel =
      EventChannel('ar_measurement/lidar_room_scan_events');

  Stream<RoomScanEvent>? _eventStream;

  // Check if LiDAR is available
  Future<bool> checkLiDARAvailability() async {
    try {
      debugPrint('🔍 LiDARRoomScannerService: Checking LiDAR availability...');
      debugPrint('🔍 LiDARRoomScannerService: Method channel name: ar_measurement/lidar_room_scan');
      debugPrint('🔍 LiDARRoomScannerService: Calling invokeMethod...');
      
      final dynamic result = await _methodChannel.invokeMethod('checkLiDARAvailability')
          .timeout(
            const Duration(seconds: 5),
            onTimeout: () {
              debugPrint('❌ LiDARRoomScannerService: Method call timed out after 5 seconds');
              throw TimeoutException('Method call timed out', const Duration(seconds: 5));
            },
          );
      
      debugPrint('🔍 LiDARRoomScannerService: Received result: $result (type: ${result.runtimeType})');
      final bool available = result as bool;
      debugPrint('🔍 LiDARRoomScannerService: LiDAR available: $available');
      return available;
    } on PlatformException catch (e) {
      debugPrint('❌ PlatformException checking LiDAR availability: ${e.code} - ${e.message}');
      debugPrint('❌ Details: ${e.details}');
      return false;
    } on TimeoutException catch (e) {
      debugPrint('❌ TimeoutException checking LiDAR availability: $e');
      return false;
    } catch (e, stackTrace) {
      debugPrint('❌ Error checking LiDAR availability: $e');
      debugPrint('❌ Stack trace: $stackTrace');
      return false;
    }
  }

  // Start room scan
  Future<bool> startRoomScan() async {
    try {
      final bool result = await _methodChannel.invokeMethod('startRoomScan');
      return result;
    } catch (e) {
      debugPrint('Error starting room scan: $e');
      return false;
    }
  }

  // Stop room scan
  Future<void> stopRoomScan() async {
    try {
      await _methodChannel.invokeMethod('stopRoomScan');
    } catch (e) {
      debugPrint('Error stopping room scan: $e');
    }
  }

  // Pause room scan
  Future<void> pauseRoomScan() async {
    try {
      await _methodChannel.invokeMethod('pauseRoomScan');
    } catch (e) {
      debugPrint('Error pausing room scan: $e');
    }
  }

  // Resume room scan
  Future<void> resumeRoomScan() async {
    try {
      await _methodChannel.invokeMethod('resumeRoomScan');
    } catch (e) {
      debugPrint('Error resuming room scan: $e');
    }
  }

  // Clear room scan
  Future<void> clearRoomScan() async {
    try {
      await _methodChannel.invokeMethod('clearRoomScan');
    } catch (e) {
      debugPrint('Error clearing room scan: $e');
    }
  }

  // Get room statistics
  Future<RoomStatistics?> getRoomStatistics() async {
    try {
      final Map<dynamic, dynamic> stats =
          await _methodChannel.invokeMethod('getRoomStatistics');
      return RoomStatistics.fromMap(Map<String, dynamic>.from(stats));
    } catch (e) {
      debugPrint('Error getting room statistics: $e');
      return null;
    }
  }

  // Export room mesh
  Future<String?> exportRoomMesh({
    required String format,
    bool includeTexture = true,
  }) async {
    try {
      final String? path = await _methodChannel.invokeMethod(
        'exportRoomMesh',
        {
          'format': format,
          'includeTexture': includeTexture,
        },
      );
      return path;
    } catch (e) {
      debugPrint('Error exporting room mesh: $e');
      return null;
    }
  }

  // Hybrid scan (Pipeline C) controls

  Future<bool> startHybridScan() async {
    try {
      final bool result = await _methodChannel.invokeMethod('startHybridScan');
      return result;
    } catch (e) {
      debugPrint('Error starting hybrid scan: $e');
      return false;
    }
  }

  Future<void> stopHybridScan() async {
    try {
      await _methodChannel.invokeMethod('stopHybridScan');
    } catch (e) {
      debugPrint('Error stopping hybrid scan: $e');
    }
  }

  Future<String?> exportHybridScan() async {
    try {
      final String? path =
          await _methodChannel.invokeMethod('exportHybridScan');
      return path;
    } catch (e) {
      debugPrint('Error exporting hybrid scan: $e');
      return null;
    }
  }

  // Listen to scan events
  Stream<RoomScanEvent> get events {
    _eventStream ??= _eventChannel
        .receiveBroadcastStream()
        .map((dynamic event) => RoomScanEvent.fromMap(Map<String, dynamic>.from(event)));
    return _eventStream!;
  }
}

// Data Models
class RoomStatistics {
  final bool isScanning;
  final int totalVertices;
  final int totalFaces;
  final int meshCount;
  final int capturedFrames;
  final double scanDuration;
  final RoomBounds? roomBounds;

  RoomStatistics({
    required this.isScanning,
    required this.totalVertices,
    required this.totalFaces,
    required this.meshCount,
    required this.capturedFrames,
    required this.scanDuration,
    this.roomBounds,
  });

  factory RoomStatistics.fromMap(Map<String, dynamic> map) {
    return RoomStatistics(
      isScanning: map['isScanning'] as bool? ?? false,
      totalVertices: map['totalVertices'] as int? ?? 0,
      totalFaces: map['totalFaces'] as int? ?? 0,
      meshCount: map['meshCount'] as int? ?? 0,
      capturedFrames: map['capturedFrames'] as int? ?? 0,
      scanDuration: (map['scanDuration'] as num?)?.toDouble() ?? 0.0,
      roomBounds: map['roomBounds'] != null
          ? RoomBounds.fromMap(Map<String, dynamic>.from(map['roomBounds']))
          : null,
    );
  }
}

class RoomBounds {
  final List<double> min;
  final List<double> max;

  RoomBounds({required this.min, required this.max});

  factory RoomBounds.fromMap(Map<String, dynamic> map) {
    return RoomBounds(
      min: List<double>.from(map['min']),
      max: List<double>.from(map['max']),
    );
  }

  double get width => max[0] - min[0];
  double get height => max[1] - min[1];
  double get depth => max[2] - min[2];
}

class RoomScanEvent {
  final String type;
  final Map<String, dynamic> data;

  RoomScanEvent({required this.type, required this.data});

  factory RoomScanEvent.fromMap(Map<String, dynamic> map) {
    return RoomScanEvent(
      type: map['type'] as String,
      data: map,
    );
  }
}

