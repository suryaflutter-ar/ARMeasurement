import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:vector_math/vector_math_64.dart';
import '../models/measurement_point.dart';
import '../models/room.dart';

class RoomDetectionService {
  static const double _roomSeparationThreshold = 2.0; // meters
  static const double _wallThicknessThreshold = 0.3; // meters
  static const int _minWallsPerRoom = 3;
  static const double _minRoomArea = 2.0; // square meters

  /// Detect multiple rooms from measurement points
  static List<Room> detectRooms(List<MeasurementPoint> measurementPoints) {
    if (measurementPoints.isEmpty) return [];

    debugPrint('🏠 Starting multi-room detection with ${measurementPoints.length} points');
    
    // Group points by type
    final walls = measurementPoints.where((p) => p.type == MeasurementType.wall).toList();
    final doors = measurementPoints.where((p) => p.type == MeasurementType.door).toList();
    final windows = measurementPoints.where((p) => p.type == MeasurementType.window).toList();
    final corners = measurementPoints.where((p) => p.type == MeasurementType.corner).toList();

    debugPrint('   Walls: ${walls.length}, Doors: ${doors.length}, Windows: ${windows.length}, Corners: ${corners.length}');
    
    // Log door and window details for debugging
    for (int i = 0; i < doors.length; i++) {
      final door = doors[i];
      debugPrint('   Door $i: ${door.label} at (${door.position.x.toStringAsFixed(2)}, ${door.position.y.toStringAsFixed(2)}, ${door.position.z.toStringAsFixed(2)})');
    }
    for (int i = 0; i < windows.length; i++) {
      final window = windows[i];
      debugPrint('   Window $i: ${window.label} at (${window.position.x.toStringAsFixed(2)}, ${window.position.y.toStringAsFixed(2)}, ${window.position.z.toStringAsFixed(2)})');
    }

    // Detect room boundaries using wall clustering
    final roomBoundaries = _detectRoomBoundaries(walls, doors);
    debugPrint('   Detected ${roomBoundaries.length} potential room boundaries');

    // Create rooms from boundaries
    final rooms = <Room>[];
    for (int i = 0; i < roomBoundaries.length; i++) {
      final boundary = roomBoundaries[i];
      final room = _createRoomFromBoundary(boundary, doors, windows, corners, i);
      if (room != null) {
        rooms.add(room);
        debugPrint('   Created room ${i + 1}: ${room.name} (${room.area.toStringAsFixed(1)}m²)');
      }
    }

    // If no rooms detected, create a single room with all points
    if (rooms.isEmpty) {
      debugPrint('   No rooms detected, creating single room with all points');
      final singleRoom = _createSingleRoom(measurementPoints);
      rooms.add(singleRoom);
    }

    debugPrint('✅ Multi-room detection complete: ${rooms.length} rooms');
    return rooms;
  }

  /// Detect room boundaries by clustering walls
  static List<List<MeasurementPoint>> _detectRoomBoundaries(
    List<MeasurementPoint> walls,
    List<MeasurementPoint> doors,
  ) {
    if (walls.length < _minWallsPerRoom) return [];

    debugPrint('🏠 RoomDetection: Processing ${walls.length} walls for room boundaries');
    
    // PRIORITY: Check for floor polygon corners first
    final floorCorners = walls.where((wall) => 
      wall.metadata?['source'] == 'floor_polygon'
    ).toList();
    
    if (floorCorners.length >= 3) {
      debugPrint('🏠 RoomDetection: Found ${floorCorners.length} floor polygon corners - using for room boundary');
      
      // Calculate room area using floor corners
      final roomArea = _calculateRoomArea(floorCorners);
      debugPrint('🏠 RoomDetection: Floor polygon area: ${roomArea.toStringAsFixed(2)}m²');
      
      if (roomArea >= _minRoomArea) {
        debugPrint('🏠 RoomDetection: Valid room boundary from floor polygon with ${floorCorners.length} corners');
        return [floorCorners];
      }
    }
    
    // FALLBACK: For RoomPlan data, try to create a single room from all walls
    // RoomPlan typically scans one room at a time
    if (walls.length >= 4) {
      debugPrint('🏠 RoomDetection: Creating single room from ${walls.length} RoomPlan walls');
      
      // Sort walls by position to create a logical boundary
      final sortedWalls = _sortWallsForRoomBoundary(walls);
      
      // Calculate room area
      final roomArea = _calculateRoomArea(sortedWalls);
      debugPrint('🏠 RoomDetection: Calculated room area: ${roomArea.toStringAsFixed(2)}m²');
      
      if (roomArea >= _minRoomArea) {
        debugPrint('🏠 RoomDetection: Valid room boundary created with ${sortedWalls.length} walls');
        return [sortedWalls];
      }
    }

    // Fallback to original clustering method
    final boundaries = <List<MeasurementPoint>>[];
    final processedWalls = <String>{};

    for (final wall in walls) {
      if (processedWalls.contains(wall.id)) continue;

      final roomWalls = <MeasurementPoint>[wall];
      processedWalls.add(wall.id);

      // Find walls that belong to the same room
      _findConnectedWalls(wall, walls, roomWalls, processedWalls, doors);

      // Check if this forms a valid room boundary
      if (roomWalls.length >= _minWallsPerRoom) {
        final roomArea = _calculateRoomArea(roomWalls);
        if (roomArea >= _minRoomArea) {
          boundaries.add(List.from(roomWalls));
        }
      }
    }

    return boundaries;
  }

  /// Sort walls to create a logical room boundary from RoomPlan data
  static List<MeasurementPoint> _sortWallsForRoomBoundary(List<MeasurementPoint> walls) {
    if (walls.length < 3) return walls;
    
    debugPrint('🏠 RoomDetection: Sorting ${walls.length} walls for room boundary');
    
    // PRIORITY: Check if we have floor polygon corners (most accurate room boundary)
    final floorCorners = walls.where((wall) => 
      wall.metadata?['source'] == 'floor_polygon'
    ).toList();
    
    if (floorCorners.isNotEmpty) {
      debugPrint('🏠 RoomDetection: Using ${floorCorners.length} floor polygon corners for room boundary');
      // Floor corners are already in the correct order from Apple RoomPlan
      return floorCorners;
    }
    
    // FALLBACK: Use angle-based sorting for regular wall points
    debugPrint('🏠 RoomDetection: No floor corners found, using angle-based sorting');
    
    // Convert to 2D points for sorting
    final points2D = walls.map((wall) => Vector2(wall.position.x, wall.position.z)).toList();
    
    // Find the center point
    double centerX = 0, centerZ = 0;
    for (final point in points2D) {
      centerX += point.x;
      centerZ += point.y;
    }
    centerX /= points2D.length;
    centerZ /= points2D.length;
    
    final center = Vector2(centerX, centerZ);
    debugPrint('🏠 RoomDetection: Room center: (${center.x.toStringAsFixed(2)}, ${center.y.toStringAsFixed(2)})');
    
    // Sort walls by angle from center (clockwise)
    final wallsWithAngles = <MapEntry<MeasurementPoint, double>>[];
    for (int i = 0; i < walls.length; i++) {
      final wall = walls[i];
      final point = points2D[i];
      final angle = math.atan2(point.y - center.y, point.x - center.x);
      wallsWithAngles.add(MapEntry(wall, angle));
    }
    
    // Sort by angle
    wallsWithAngles.sort((a, b) => a.value.compareTo(b.value));
    
    final sortedWalls = wallsWithAngles.map((entry) => entry.key).toList();
    debugPrint('🏠 RoomDetection: Sorted walls by angle from center');
    
    // Ensure the room is closed by adding the first point at the end
    if (sortedWalls.isNotEmpty) {
      final firstWall = sortedWalls.first;
      final lastWall = sortedWalls.last;
      
      // Check if the room is already closed (first and last points are close)
      final distance = firstWall.position.distanceTo(lastWall.position);
      if (distance > 0.5) { // If gap is more than 0.5m, add closing wall
        final closingWall = MeasurementPoint(
          id: 'closing_wall_${DateTime.now().millisecondsSinceEpoch}',
          position: firstWall.position,
          timestamp: DateTime.now(),
          type: MeasurementType.wall,
          label: 'Closing Wall',
        );
        sortedWalls.add(closingWall);
        debugPrint('🏠 RoomDetection: Added closing wall to complete room boundary');
      }
    }
    
    return sortedWalls;
  }

  /// Find walls connected to the current wall (same room)
  static void _findConnectedWalls(
    MeasurementPoint currentWall,
    List<MeasurementPoint> allWalls,
    List<MeasurementPoint> roomWalls,
    Set<String> processedWalls,
    List<MeasurementPoint> doors,
  ) {
    for (final wall in allWalls) {
      if (processedWalls.contains(wall.id)) continue;

      // Check if walls are connected (close proximity or through doors)
      if (_areWallsConnected(currentWall, wall, doors)) {
        roomWalls.add(wall);
        processedWalls.add(wall.id);
        
        // Recursively find more connected walls
        _findConnectedWalls(wall, allWalls, roomWalls, processedWalls, doors);
      }
    }
  }

  /// Check if two walls are connected (same room)
  static bool _areWallsConnected(
    MeasurementPoint wall1,
    MeasurementPoint wall2,
    List<MeasurementPoint> doors,
  ) {
    final distance = wall1.position.distanceTo(wall2.position);
    
    // Walls are connected if they're close enough
    if (distance <= _roomSeparationThreshold) {
      return true;
    }

    // Check if there's a door between them (indicating same room)
    for (final door in doors) {
      final doorToWall1 = door.position.distanceTo(wall1.position);
      final doorToWall2 = door.position.distanceTo(wall2.position);
      
      if (doorToWall1 <= _wallThicknessThreshold && doorToWall2 <= _wallThicknessThreshold) {
        return true;
      }
    }

    return false;
  }

  /// Create a room from a boundary
  static Room? _createRoomFromBoundary(
    List<MeasurementPoint> boundaryWalls,
    List<MeasurementPoint> allDoors,
    List<MeasurementPoint> allWindows,
    List<MeasurementPoint> allCorners,
    int roomIndex,
  ) {
    if (boundaryWalls.length < _minWallsPerRoom) return null;

    // Calculate room metrics first
    final area = _calculateRoomArea(boundaryWalls);
    final perimeter = _calculateRoomPerimeter(boundaryWalls);
    final center = _calculateRoomCenter(boundaryWalls);

    // Find doors and windows that belong to this room
    final roomDoors = _findRoomOpenings(boundaryWalls, allDoors);
    final roomWindows = _findRoomOpenings(boundaryWalls, allWindows);
    
    // If no doors/windows were assigned, assign all of them to this room (fallback)
    if (roomDoors.isEmpty && roomWindows.isEmpty && (allDoors.isNotEmpty || allWindows.isNotEmpty)) {
      debugPrint('🏠 RoomDetection: No doors/windows assigned, using fallback - assigning all to room');
      final fallbackDoors = allDoors;
      final fallbackWindows = allWindows;
      
      return Room(
        id: 'room_${DateTime.now().millisecondsSinceEpoch}_$roomIndex',
        name: _generateRoomName(roomIndex, area, fallbackDoors.length, fallbackWindows.length),
        walls: boundaryWalls,
        doors: fallbackDoors,
        windows: fallbackWindows,
        area: area,
        perimeter: perimeter,
        center: center,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );
    }

    // Generate room name based on characteristics
    final roomName = _generateRoomName(roomIndex, area, roomDoors.length, roomWindows.length);

    return Room(
      id: 'room_${DateTime.now().millisecondsSinceEpoch}_$roomIndex',
      name: roomName,
      walls: boundaryWalls,
      doors: roomDoors,
      windows: roomWindows,
      area: area,
      perimeter: perimeter,
      center: center,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );
  }

  /// Find openings (doors/windows) that belong to a room
  static List<MeasurementPoint> _findRoomOpenings(
    List<MeasurementPoint> roomWalls,
    List<MeasurementPoint> openings,
  ) {
    final roomOpenings = <MeasurementPoint>[];

    for (final opening in openings) {
      // Check if opening is close to any room wall
      // Use a more generous threshold for door/window assignment
      final assignmentThreshold = 2.0; // 2 meters - much more generous
      
      for (final wall in roomWalls) {
        if (opening.position.distanceTo(wall.position) <= assignmentThreshold) {
          roomOpenings.add(opening);
          debugPrint('🏠 RoomDetection: Assigned ${opening.type} to room (distance: ${opening.position.distanceTo(wall.position).toStringAsFixed(2)}m)');
          break;
        }
      }
    }

    debugPrint('🏠 RoomDetection: Assigned ${roomOpenings.length} openings to room (${roomOpenings.where((o) => o.type == MeasurementType.door).length} doors, ${roomOpenings.where((o) => o.type == MeasurementType.window).length} windows)');
    return roomOpenings;
  }

  /// Create a single room with all measurement points
  static Room _createSingleRoom(List<MeasurementPoint> measurementPoints) {
    final walls = measurementPoints.where((p) => p.type == MeasurementType.wall).toList();
    final doors = measurementPoints.where((p) => p.type == MeasurementType.door).toList();
    final windows = measurementPoints.where((p) => p.type == MeasurementType.window).toList();

    debugPrint('🏠 RoomDetection: Creating single room with ${walls.length} walls, ${doors.length} doors, ${windows.length} windows');

    final area = _calculateRoomArea(walls);
    final perimeter = _calculateRoomPerimeter(walls);
    final center = _calculateRoomCenter(walls);

    return Room(
      id: 'single_room_${DateTime.now().millisecondsSinceEpoch}',
      name: _generateRoomName(0, area, doors.length, windows.length),
      walls: walls,
      doors: doors,
      windows: windows,
      area: area,
      perimeter: perimeter,
      center: center,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );
  }

  /// Calculate room area using polygon area formula
  static double _calculateRoomArea(List<MeasurementPoint> walls) {
    if (walls.length < 3) return 0.0;

    // Convert 3D points to 2D polygon (using X and Z coordinates)
    final points = walls.map((wall) => Vector2(wall.position.x, wall.position.z)).toList();
    
    // Calculate area using shoelace formula
    double area = 0.0;
    for (int i = 0; i < points.length; i++) {
      final j = (i + 1) % points.length;
      area += points[i].x * points[j].y;
      area -= points[j].x * points[i].y;
    }
    
    return (area.abs() / 2.0).clamp(0.0, double.infinity);
  }

  /// Calculate room perimeter
  static double _calculateRoomPerimeter(List<MeasurementPoint> walls) {
    if (walls.length < 2) return 0.0;

    double perimeter = 0.0;
    for (int i = 0; i < walls.length; i++) {
      final nextIndex = (i + 1) % walls.length;
      perimeter += walls[i].position.distanceTo(walls[nextIndex].position);
    }
    
    return perimeter;
  }

  /// Calculate room center
  static Vector2 _calculateRoomCenter(List<MeasurementPoint> walls) {
    if (walls.isEmpty) return Vector2.zero();

    double x = 0.0, z = 0.0;
    for (final wall in walls) {
      x += wall.position.x;
      z += wall.position.z;
    }
    
    return Vector2(
      x / walls.length,
      z / walls.length,
    );
  }

  /// Generate room name based on characteristics
  static String _generateRoomName(int roomIndex, double area, int doorCount, int windowCount) {
    final roomNames = [
      'Living Room', 'Bedroom', 'Kitchen', 'Bathroom', 'Dining Room',
      'Office', 'Study', 'Hallway', 'Storage', 'Utility Room'
    ];

    if (roomIndex < roomNames.length) {
      return roomNames[roomIndex];
    }

    // Generate descriptive name based on characteristics
    if (area > 20) {
      return 'Large Room ${roomIndex + 1}';
    } else if (area > 10) {
      return 'Medium Room ${roomIndex + 1}';
    } else {
      return 'Small Room ${roomIndex + 1}';
    }
  }
}
