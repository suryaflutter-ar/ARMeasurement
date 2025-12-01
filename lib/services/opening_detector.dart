import 'package:flutter/foundation.dart';
import 'package:vector_math/vector_math_64.dart';
import '../models/measurement_point.dart';

/// Advanced opening detector for doors and windows using computational geometry
class OpeningDetector {
  /// Detect openings (doors/windows) from wall measurements
  static List<MeasurementPoint> detectOpenings(List<MeasurementPoint> walls) {
    List<MeasurementPoint> openings = [];
    
    if (walls.length < 2) return openings;
    
    debugPrint('🔍 OpeningDetector: Analyzing ${walls.length} walls for openings');
    
    // Detect corners (wall intersections)
    final corners = _detectCorners(walls);
    openings.addAll(corners);
    
    // Detect potential door/window openings in walls
    for (final wall in walls) {
      final wallOpenings = _detectWallOpenings(wall, walls);
      openings.addAll(wallOpenings);
    }
    
    debugPrint('✅ OpeningDetector: Found ${openings.length} openings (${corners.length} corners, ${openings.length - corners.length} doors/windows)');
    
    return openings;
  }
  
  /// Detect corners where walls intersect
  static List<MeasurementPoint> _detectCorners(List<MeasurementPoint> walls) {
    List<MeasurementPoint> corners = [];
    
    for (int i = 0; i < walls.length - 1; i++) {
      for (int j = i + 1; j < walls.length; j++) {
        final wall1 = walls[i];
        final wall2 = walls[j];
        
        // Check if walls are close enough to potentially intersect
        final distance = wall1.position.distanceTo(wall2.position);
        
        if (distance > 0.1 && distance < 3.0) { // Between 10cm and 3m apart
          final intersection = _calculateWallIntersection(wall1, wall2);
          
          if (intersection != null) {
            corners.add(MeasurementPoint(
              id: 'corner_${wall1.id}_${wall2.id}',
              position: intersection,
              type: MeasurementType.corner,
              label: 'Corner ${corners.length + 1}',
              timestamp: DateTime.now(),
            ));
            
            debugPrint('   📐 Found corner at: (${intersection.x.toStringAsFixed(2)}, ${intersection.y.toStringAsFixed(2)}, ${intersection.z.toStringAsFixed(2)})');
          }
        }
      }
    }
    
    return corners;
  }
  
  /// Detect potential door/window openings in a wall
  static List<MeasurementPoint> _detectWallOpenings(MeasurementPoint wall, List<MeasurementPoint> allWalls) {
    List<MeasurementPoint> openings = [];
    
    // Analyze wall for breaks that could be doors/windows
    // This is a simplified heuristic approach
    final wallPosition = wall.position;
    
    // Look for gaps in the wall structure
    final nearbyWalls = allWalls.where((w) => 
      w.id != wall.id && 
      w.position.distanceTo(wallPosition) < 2.0
    ).toList();
    
    if (nearbyWalls.length >= 2) {
      // Check for potential door openings between walls
      final doorOpenings = _detectDoorOpenings(wall, nearbyWalls);
      openings.addAll(doorOpenings);
      
      // Check for potential window openings
      final windowOpenings = _detectWindowOpenings(wall, nearbyWalls);
      openings.addAll(windowOpenings);
    }
    
    return openings;
  }
  
  /// Detect potential door openings
  static List<MeasurementPoint> _detectDoorOpenings(MeasurementPoint wall, List<MeasurementPoint> nearbyWalls) {
    List<MeasurementPoint> doors = [];
    
    // Simplified door detection based on wall gaps
    // In a real implementation, this would analyze ARKit point cloud data
    
    for (int i = 0; i < nearbyWalls.length - 1; i++) {
      final wall1 = nearbyWalls[i];
      final wall2 = nearbyWalls[i + 1];
      
      final gap = wall1.position.distanceTo(wall2.position);
      
      // Standard door width is typically 0.8-1.0 meters
      if (gap >= 0.7 && gap <= 1.2) {
        final doorPosition = Vector3(
          (wall1.position.x + wall2.position.x) / 2,
          wall1.position.y,
          (wall1.position.z + wall2.position.z) / 2,
        );
        
        doors.add(MeasurementPoint(
          id: 'door_${wall.id}_${doors.length}',
          position: doorPosition,
          type: MeasurementType.door,
          label: 'Door ${doors.length + 1}',
          timestamp: DateTime.now(),
        ));
        
        debugPrint('   🚪 Detected potential door opening: ${gap.toStringAsFixed(2)}m gap');
      }
    }
    
    return doors;
  }
  
  /// Detect potential window openings
  static List<MeasurementPoint> _detectWindowOpenings(MeasurementPoint wall, List<MeasurementPoint> nearbyWalls) {
    List<MeasurementPoint> windows = [];
    
    // Simplified window detection
    // Windows are typically smaller than doors and positioned higher
    
    for (int i = 0; i < nearbyWalls.length - 1; i++) {
      final wall1 = nearbyWalls[i];
      final wall2 = nearbyWalls[i + 1];
      
      final gap = wall1.position.distanceTo(wall2.position);
      
      // Standard window width is typically 0.6-1.2 meters
      if (gap >= 0.5 && gap <= 1.5) {
        // Windows are typically positioned higher than doors
        final windowPosition = Vector3(
          (wall1.position.x + wall2.position.x) / 2,
          wall1.position.y + 1.0, // 1 meter higher than wall base
          (wall1.position.z + wall2.position.z) / 2,
        );
        
        windows.add(MeasurementPoint(
          id: 'window_${wall.id}_${windows.length}',
          position: windowPosition,
          type: MeasurementType.window,
          label: 'Window ${windows.length + 1}',
          timestamp: DateTime.now(),
        ));
        
        debugPrint('   🪟 Detected potential window opening: ${gap.toStringAsFixed(2)}m gap');
      }
    }
    
    return windows;
  }
  
  /// Calculate intersection point between two walls
  static Vector3? _calculateWallIntersection(MeasurementPoint wall1, MeasurementPoint wall2) {
    // Simplified intersection calculation
    // In a real implementation, this would use proper 3D line intersection math
    
    final distance = wall1.position.distanceTo(wall2.position);
    
    if (distance < 0.1 || distance > 3.0) return null;
    
    // Calculate approximate intersection point
    final direction = (wall2.position - wall1.position).normalized();
    final intersection = wall1.position + direction * (distance / 2);
    
    return intersection;
  }
  
  /// Remove duplicate openings based on proximity
  static List<MeasurementPoint> removeDuplicateOpenings(List<MeasurementPoint> openings) {
    final uniqueOpenings = <String, MeasurementPoint>{};
    const duplicateThreshold = 0.2; // 20cm threshold
    
    for (final opening in openings) {
      bool isDuplicate = false;
      
      for (final existing in uniqueOpenings.values) {
        if (opening.position.distanceTo(existing.position) < duplicateThreshold &&
            opening.type == existing.type) {
          isDuplicate = true;
          break;
        }
      }
      
      if (!isDuplicate) {
        final key = '${opening.type.toString()}_${opening.position.x.toStringAsFixed(1)}_${opening.position.z.toStringAsFixed(1)}';
        uniqueOpenings[key] = opening;
      }
    }
    
    return uniqueOpenings.values.toList();
  }
  
  /// Analyze opening patterns for room structure
  static Map<String, dynamic> analyzeOpeningPatterns(List<MeasurementPoint> openings) {
    final doors = openings.where((o) => o.type == MeasurementType.door).length;
    final windows = openings.where((o) => o.type == MeasurementType.window).length;
    final corners = openings.where((o) => o.type == MeasurementType.corner).length;
    
    return {
      'totalOpenings': openings.length,
      'doors': doors,
      'windows': windows,
      'corners': corners,
      'roomComplexity': _calculateRoomComplexity(doors, windows, corners),
    };
  }
  
  /// Calculate room complexity based on opening patterns
  static String _calculateRoomComplexity(int doors, int windows, int corners) {
    final totalOpenings = doors + windows;
    
    if (corners < 3) return 'Simple';
    if (totalOpenings <= 2) return 'Simple';
    if (totalOpenings <= 4) return 'Moderate';
    return 'Complex';
  }
}
