import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import '../models/measurement_point.dart';
import '../models/floor_plan.dart';
import 'roomplan_service.dart';
import 'room_detection_service.dart';

class JsonLoaderService {
  /// Load and process a JSON file from assets
  static Future<FloorPlan> loadFloorPlanFromJson(String assetPath) async {
    try {
      debugPrint('🏠 JsonLoader: Loading JSON from assets: $assetPath');
      
      // Load JSON from assets
      final jsonString = await rootBundle.loadString(assetPath);
      final jsonData = json.decode(jsonString);
      
      debugPrint('🏠 JsonLoader: JSON loaded successfully, size: ${jsonString.length} characters');
      
      // Parse using RoomPlan service - we need to access the private method
      // For now, let's create a public wrapper method
      final measurements = await _extractMeasurementsFromJson(jsonData);
      debugPrint('🏠 JsonLoader: Extracted ${measurements.length} measurements');
      
      if (measurements.isEmpty) {
        throw Exception('No measurements found in JSON file');
      }
      
      // Generate floor plan from measurements
      final floorPlan = await _generateFloorPlanFromMeasurements(measurements, assetPath);
      
      debugPrint('🏠 JsonLoader: Generated floor plan with ${floorPlan.rooms.length} rooms');
      return floorPlan;
      
    } catch (e) {
      debugPrint('🏠 JsonLoader: Error loading JSON: $e');
      rethrow;
    }
  }
  
  /// Generate a floor plan from measurement points
  static Future<FloorPlan> _generateFloorPlanFromMeasurements(
    List<MeasurementPoint> measurements, 
    String sourcePath
  ) async {
    // Use RoomDetectionService to detect rooms
    final rooms = RoomDetectionService.detectRooms(measurements);
    
    if (rooms.isEmpty) {
      throw Exception('No rooms detected from measurements');
    }
    
    // Calculate total area
    final totalArea = rooms.fold(0.0, (sum, room) => sum + room.area);
    
    // Create floor plan
    final floorPlan = FloorPlan(
      id: 'json_floor_plan_${DateTime.now().millisecondsSinceEpoch}',
      name: 'Floor Plan from ${_extractFileName(sourcePath)}',
      rooms: rooms,
      totalArea: totalArea,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      source: FloorPlanSource.imported,
      metadata: {
        'source_file': sourcePath,
        'measurement_count': measurements.length,
        'room_count': rooms.length,
        'generation_method': 'json_import',
      },
    );
    
    return floorPlan;
  }
  
  /// Extract filename from path
  static String _extractFileName(String path) {
    final parts = path.split('/');
    return parts.isNotEmpty ? parts.last : 'Unknown';
  }
  
      /// Extract measurements from JSON data (wrapper for RoomPlan service)
      static Future<List<MeasurementPoint>> _extractMeasurementsFromJson(Map<String, dynamic> jsonData) async {
        // Use RoomPlan service to extract measurements directly from JSON data
        final measurements = RoomPlanService.extractMeasurementsFromJson(jsonData);
        return measurements;
      }
  
  /// List available JSON files in assets
  static Future<List<String>> listAvailableJsonFiles() async {
    // This would need to be implemented based on your asset structure
    // For now, return the known files
    return [
      'assets/json/room_scan_1759294310.json',
      'assets/json/room_scan_1759473320.json',
      'assets/json/floor/room_scan_1759477656.json',
    ];
  }
}
