import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:vector_math/vector_math_64.dart';
import '../models/measurement_point.dart';
import '../models/room.dart';
import '../models/floor_plan.dart';

/// Service to clean up and optimize floor plan data
/// Removes fake windows/doors that are actually wall segments
class FloorPlanCleanerService {
  static const double _wallProximityThreshold = 0.3; // 30cm - very close to wall
  static const double _duplicateThreshold = 0.1; // 10cm - duplicate position
  // Future use: static const double _minWindowSize = 0.5; // Minimum realistic window width
  // Future use: static const double _minDoorSize = 0.6; // Minimum realistic door width

  /// Clean a floor plan by removing fake windows and optimizing room structure
  static FloorPlan cleanFloorPlan(FloorPlan floorPlan) {
    debugPrint('🧹 FloorPlanCleaner: Starting floor plan cleanup');
    debugPrint('🧹 FloorPlanCleaner: Original - ${floorPlan.rooms.length} rooms');

    final cleanedRooms = floorPlan.rooms.map((room) => _cleanRoom(room)).toList();

    // Count changes
    final originalWindows = floorPlan.rooms.fold(0, (sum, room) => sum + room.windows.length);
    final cleanedWindows = cleanedRooms.fold(0, (sum, room) => sum + room.windows.length);
    final originalDoors = floorPlan.rooms.fold(0, (sum, room) => sum + room.doors.length);
    final cleanedDoors = cleanedRooms.fold(0, (sum, room) => sum + room.doors.length);

    debugPrint('🧹 FloorPlanCleaner: Windows: $originalWindows → $cleanedWindows (removed ${originalWindows - cleanedWindows})');
    debugPrint('🧹 FloorPlanCleaner: Doors: $originalDoors → $cleanedDoors (removed ${originalDoors - cleanedDoors})');

    return FloorPlan(
      id: floorPlan.id,
      name: floorPlan.name,
      rooms: cleanedRooms,
      totalArea: floorPlan.totalArea,
      createdAt: floorPlan.createdAt,
      updatedAt: DateTime.now(),
      source: floorPlan.source,
      metadata: {
        ...floorPlan.metadata ?? {},
        'cleaned': true,
        'original_window_count': originalWindows,
        'cleaned_window_count': cleanedWindows,
        'original_door_count': originalDoors,
        'cleaned_door_count': cleanedDoors,
      },
    );
  }

  /// Clean a single room by removing fake windows/doors
  static Room _cleanRoom(Room room) {
    debugPrint('🧹 FloorPlanCleaner: Cleaning room "${room.name}"');
    debugPrint('🧹 FloorPlanCleaner:   Original - ${room.walls.length} walls, ${room.doors.length} doors, ${room.windows.length} windows');

    // Filter windows - remove those that are actually wall segments
    final realWindows = _filterFakeWindows(room.windows, room.walls);
    
    // Filter doors - remove duplicates and those too close to walls
    final realDoors = _filterFakeDoors(room.doors, room.walls);

    debugPrint('🧹 FloorPlanCleaner:   Cleaned - ${room.walls.length} walls, ${realDoors.length} doors, ${realWindows.length} windows');

    return Room(
      id: room.id,
      name: room.name,
      walls: room.walls,
      doors: realDoors,
      windows: realWindows,
      area: room.area,
      perimeter: room.perimeter,
      center: room.center,
      createdAt: room.createdAt,
      updatedAt: DateTime.now(),
    );
  }

  /// Filter out fake windows that are actually wall segments or corners
  static List<MeasurementPoint> _filterFakeWindows(
    List<MeasurementPoint> windows,
    List<MeasurementPoint> walls,
  ) {
    if (windows.isEmpty || walls.isEmpty) return windows;

    final realWindows = <MeasurementPoint>[];

    for (final window in windows) {
      // Check 1: Is this window too close to a wall corner?
      if (_isTooCloseToWallCorner(window, walls)) {
        debugPrint('🧹 FloorPlanCleaner:     Removing fake window "${window.label}" - too close to wall corner');
        continue;
      }

      // Check 2: Is this window at almost the same position as a wall?
      if (_isDuplicateOfWall(window, walls)) {
        debugPrint('🧹 FloorPlanCleaner:     Removing fake window "${window.label}" - duplicate of wall position');
        continue;
      }

      // Check 3: Is this window in a position that makes sense?
      if (!_isReasonableWindowPosition(window, walls)) {
        debugPrint('🧹 FloorPlanCleaner:     Removing fake window "${window.label}" - unreasonable position');
        continue;
      }

      // This appears to be a real window
      realWindows.add(window);
    }

    return realWindows;
  }

  /// Filter out fake doors
  static List<MeasurementPoint> _filterFakeDoors(
    List<MeasurementPoint> doors,
    List<MeasurementPoint> walls,
  ) {
    if (doors.isEmpty) return doors;

    final realDoors = <MeasurementPoint>[];
    final seenPositions = <Vector3>[];

    for (final door in doors) {
      // Check for duplicates
      if (_isDuplicatePosition(door.position, seenPositions)) {
        debugPrint('🧹 FloorPlanCleaner:     Removing duplicate door "${door.label}"');
        continue;
      }

      // Check if door is in a reasonable position
      if (!_isReasonableDoorPosition(door, walls)) {
        debugPrint('🧹 FloorPlanCleaner:     Removing fake door "${door.label}" - unreasonable position');
        continue;
      }

      realDoors.add(door);
      seenPositions.add(door.position);
    }

    return realDoors;
  }

  /// Check if a window is too close to a wall corner (likely a wall segment)
  static bool _isTooCloseToWallCorner(
    MeasurementPoint window,
    List<MeasurementPoint> walls,
  ) {
    for (final wall in walls) {
      final distance = _distance2D(window.position, wall.position);
      if (distance < _wallProximityThreshold) {
        return true;
      }
    }
    return false;
  }

  /// Check if window position is a duplicate of a wall position
  static bool _isDuplicateOfWall(
    MeasurementPoint window,
    List<MeasurementPoint> walls,
  ) {
    for (final wall in walls) {
      final distance = _distance2D(window.position, wall.position);
      if (distance < _duplicateThreshold) {
        return true;
      }
    }
    return false;
  }

  /// Check if window is in a reasonable position
  static bool _isReasonableWindowPosition(
    MeasurementPoint window,
    List<MeasurementPoint> walls,
  ) {
    // Window should be reasonably far from all wall corners (between walls)
    // Count how many walls are within 1 meter
    int nearbyWalls = 0;
    for (final wall in walls) {
      final distance = _distance2D(window.position, wall.position);
      if (distance < 1.0) {
        nearbyWalls++;
      }
    }

    // A real window should be between walls (1-2 nearby walls)
    // If 0 or 3+ nearby walls, it's suspicious
    return nearbyWalls >= 1 && nearbyWalls <= 2;
  }

  /// Check if door is in a reasonable position
  static bool _isReasonableDoorPosition(
    MeasurementPoint door,
    List<MeasurementPoint> walls,
  ) {
    // Door should be between two wall segments
    // Similar logic to windows but doors can be at corners
    if (walls.length < 2) return true;

    // Find the two closest walls
    final distances = walls.map((wall) => 
      _distance2D(door.position, wall.position)
    ).toList();
    distances.sort();

    // Door should be reasonably close to at least one wall
    return distances.first < 2.0;
  }

  /// Check if a position is a duplicate of existing positions
  static bool _isDuplicatePosition(
    Vector3 position,
    List<Vector3> existingPositions,
  ) {
    for (final existing in existingPositions) {
      if (_distance2D(position, existing) < _duplicateThreshold) {
        return true;
      }
    }
    return false;
  }

  /// Calculate 2D distance (X-Z plane) between two 3D points
  static double _distance2D(Vector3 a, Vector3 b) {
    final dx = a.x - b.x;
    final dz = a.z - b.z;
    return math.sqrt((dx * dx + dz * dz).abs());
  }

  /// Optimize wall positions by removing intermediate points on straight lines
  static List<MeasurementPoint> _optimizeWalls(List<MeasurementPoint> walls) {
    if (walls.length < 3) return walls;

    final optimized = <MeasurementPoint>[];
    
    // Always keep first wall
    optimized.add(walls.first);

    for (int i = 1; i < walls.length - 1; i++) {
      final prev = walls[i - 1].position;
      final current = walls[i].position;
      final next = walls[i + 1].position;

      // Check if current point is on the line between prev and next
      if (!_isOnStraightLine(prev, current, next)) {
        optimized.add(walls[i]);
      } else {
        debugPrint('🧹 FloorPlanCleaner:     Removing redundant wall point at (${current.x.toStringAsFixed(2)}, ${current.z.toStringAsFixed(2)})');
      }
    }

    // Always keep last wall
    optimized.add(walls.last);

    return optimized;
  }

  /// Check if point B is on the straight line between A and C
  static bool _isOnStraightLine(Vector3 a, Vector3 b, Vector3 c) {
    // Calculate cross product to see if points are collinear
    final ab = b - a;
    final ac = c - a;
    
    // Use 2D cross product (Z component of 3D cross product)
    final crossProduct = ab.x * ac.z - ab.z * ac.x;
    
    // If cross product is near zero, points are collinear
    return crossProduct.abs() < 0.1;
  }
}

