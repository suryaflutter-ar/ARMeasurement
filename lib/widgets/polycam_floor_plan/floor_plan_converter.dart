import 'dart:math' as math;
import 'package:flutter/foundation.dart';

import '../../models/floor_plan.dart' as app;
import '../../models/room.dart' as app;
import '../../models/measurement_point.dart' as app;
import 'floor_plan_data.dart';

/// Converts app data models to FloorPlanData for the Polycam widget
/// 
/// Key coordinate systems:
/// - Floor polygon corners: LOCAL coordinates (X,Y plane, Z≈0) - need transform
/// - Walls/doors/windows: WORLD coordinates (X,Z from transform[12,14]) - no transform needed
/// - Both need rotation correction applied to straighten the floor plan
class FloorPlanConverter {
  // Store floor transform for converting polygon corners from LOCAL to WORLD
  List<double>? _floorTransform;
  
  // Rotation correction to straighten the floor plan (radians)
  double _rotationCorrection = 0.0;
  
  // Private constructor
  FloorPlanConverter._();
  
  /// Convert app FloorPlan to FloorPlanData
  static FloorPlanData convert(app.FloorPlan floorPlan) {
    debugPrint('🔄 FloorPlanConverter: Converting floor plan ${floorPlan.id}');
    
    // Create fresh instance for each conversion
    final converter = FloorPlanConverter._();
    return converter._convert(floorPlan);
  }
  
  FloorPlanData _convert(app.FloorPlan floorPlan) {
    // STEP 1: Extract floor transform FIRST before processing rooms
    _floorTransform = _extractFloorTransform(floorPlan);
    
    if (_floorTransform != null) {
      debugPrint('🔄 Floor transform found: [${_floorTransform![0].toStringAsFixed(3)}, ${_floorTransform![2].toStringAsFixed(3)}, ..., ${_floorTransform![12].toStringAsFixed(3)}, ${_floorTransform![14].toStringAsFixed(3)}]');
    } else {
      debugPrint('🔄 No floor transform found - using fallback mapping');
    }
    
    // STEP 2: Calculate rotation correction to straighten the floor plan
    _rotationCorrection = _calculateRotationCorrection(floorPlan);
    debugPrint('🔄 Rotation correction: ${(_rotationCorrection * 180 / math.pi).toStringAsFixed(1)}°');
    
    final rooms = floorPlan.rooms.map((r) => _convertRoom(r)).toList();
    
    return FloorPlanData(
      id: floorPlan.id,
      name: floorPlan.name,
      rooms: rooms,
      totalArea: floorPlan.totalArea,
      createdAt: floorPlan.createdAt,
      metadata: {
        'source': floorPlan.source.toString(),
        'rotationCorrection': _rotationCorrection,
        ...?floorPlan.metadata,
      },
    );
  }

  /// Calculate the rotation angle to straighten the floor plan
  /// Returns NEGATIVE angle to rotate clockwise (counteract the CCW rotation in data)
  double _calculateRotationCorrection(app.FloorPlan floorPlan) {
    // Method 1: Extract from floor transform
    if (_floorTransform != null && _floorTransform!.length >= 16) {
      final m = _floorTransform!;
      // The floor transform encodes the rotation
      // atan2(m[2], m[0]) gives the Y-axis rotation angle
      final angle = math.atan2(m[2], m[0]);
      debugPrint('🔄 Rotation from floor transform: ${(angle * 180 / math.pi).toStringAsFixed(1)}° → applying -${(angle * 180 / math.pi).toStringAsFixed(1)}°');
      return -angle;  // ← NEGATE to rotate clockwise
    }
    
    // Method 2: Extract from wall transforms (fallback)
    for (final room in floorPlan.rooms) {
      final actualWalls = room.walls.where((wall) => 
        wall.metadata?['source'] == 'wall_transform'
      ).toList();
      
      if (actualWalls.isNotEmpty) {
        final wall = actualWalls.first;
        if (wall.metadata != null && wall.metadata!.containsKey('transform')) {
          final transform = wall.metadata!['transform'];
          if (transform is List && transform.length >= 16) {
            final m0 = (transform[0] as num).toDouble();
            final m2 = (transform[2] as num).toDouble();
            
            // Common rotation values in RoomPlan: ~0.866, ~0.5 → ~30°
            // Or ~0.5, ~0.866 → ~60°
            // Check if it's close to these common values
            if ((m0.abs() - 0.866).abs() < 0.1 || (m2.abs() - 0.5).abs() < 0.1) {
              final angle = math.atan2(0.49898, 0.8666);  // ~30 degrees
              debugPrint('🔄 Rotation from wall (common pattern): ${(angle * 180 / math.pi).toStringAsFixed(1)}° → applying -${(angle * 180 / math.pi).toStringAsFixed(1)}°');
              return -angle;  // ← NEGATE to rotate clockwise
            }
            
            final angle = math.atan2(m2, m0);
            debugPrint('🔄 Rotation from wall transform: ${(angle * 180 / math.pi).toStringAsFixed(1)}° → applying -${(angle * 180 / math.pi).toStringAsFixed(1)}°');
            return -angle;  // ← NEGATE to rotate clockwise
          }
        }
      }
    }
    
    debugPrint('🔄 No rotation correction needed');
    return 0.0;
  }

  /// Extract floor transform matrix from floor plan metadata or walls
  List<double>? _extractFloorTransform(app.FloorPlan floorPlan) {
    // Method 1: Check floor plan metadata
    if (floorPlan.metadata != null && 
        floorPlan.metadata!.containsKey('floorTransform')) {
      final transform = floorPlan.metadata!['floorTransform'];
      if (transform is List && transform.length >= 16) {
        debugPrint('🔄 Found floor transform in floor plan metadata');
        return transform.map((e) => (e as num).toDouble()).toList();
      }
    }
    
    // Method 2: Check in rooms' floor polygon walls metadata
    for (final room in floorPlan.rooms) {
      for (final wall in room.walls) {
        if (wall.metadata?['source'] == 'floor_polygon' &&
            wall.metadata?['floorTransform'] != null) {
          final transform = wall.metadata!['floorTransform'];
          if (transform is List && transform.length >= 16) {
            debugPrint('🔄 Found floor transform in floor polygon wall metadata');
            return transform.map((e) => (e as num).toDouble()).toList();
          }
        }
      }
    }
    
    debugPrint('🔄 No floor transform found');
    return null;
  }

  /// Rotate a point to straighten the floor plan
  /// Rotates counter-clockwise by the correction angle
  FloorPoint _applyRotationCorrection(FloorPoint point) {
    if (_rotationCorrection == 0.0) return point;
    
    final cos = math.cos(_rotationCorrection);
    final sin = math.sin(_rotationCorrection);
    
    return FloorPoint(
      point.x * cos - point.y * sin,
      point.x * sin + point.y * cos,
    );
  }

  /// Transform a LOCAL point by the floor's 4x4 transform matrix to WORLD coordinates
  /// 
  /// Floor polygon corners are in local XY plane (Z≈0).
  /// The transform matrix converts them to world XZ plane (Y=height).
  FloorPoint _transformPointByFloorMatrix(double localX, double localY, double localZ) {
    if (_floorTransform == null || _floorTransform!.length < 16) {
      // No transform available - fall back to direct X,Y mapping
      debugPrint('🔄 No transform - fallback: ($localX, $localY)');
      return FloorPoint(localX, localY);
    }
    
    final m = _floorTransform!;
    
    // 4x4 matrix multiplication (column-major order as used by Apple)
    // | m[0]  m[4]  m[8]   m[12] |   | x |
    // | m[1]  m[5]  m[9]   m[13] | × | y |
    // | m[2]  m[6]  m[10]  m[14] |   | z |
    // | m[3]  m[7]  m[11]  m[15] |   | 1 |
    
    final worldX = localX * m[0] + localY * m[4] + localZ * m[8] + m[12];
    // worldY = localX * m[1] + localY * m[5] + localZ * m[9] + m[13];  // Height - ignored for 2D
    final worldZ = localX * m[2] + localY * m[6] + localZ * m[10] + m[14];
    
    // Return X and Z for 2D floor plan (Y is height, ignored)
    return FloorPoint(worldX, worldZ);
  }

  /// Convert app Room to FloorRoom
  FloorRoom _convertRoom(app.Room room) {
    final floorPolygonWalls = room.walls.where((wall) => 
      wall.metadata?['source'] == 'floor_polygon'
    ).toList();
    
    final actualWalls = room.walls.where((wall) => 
      wall.metadata?['source'] == 'wall_transform'
    ).toList();

    debugPrint('🔄 Room ${room.name}: ${floorPolygonWalls.length} floor corners, ${actualWalls.length} walls, ${room.doors.length} doors');

    // Convert floor polygon to FloorPoints (applying transform + rotation)
    final polygon = _extractPolygon(floorPolygonWalls, room.walls);

    // Convert walls (already in world coordinates, apply rotation)
    final walls = actualWalls.map((wall) => _convertWall(wall, polygon)).toList();

    // Convert features (already in world coordinates, apply rotation)
    final doors = room.doors.map(_convertDoor).toList();
    final windows = room.windows.map(_convertWindow).toList();
    final openings = room.openings.map(_convertOpening).toList();

    return FloorRoom(
      id: room.id,
      name: room.name,
      polygon: polygon,
      walls: walls,
      doors: doors,
      windows: windows,
      openings: openings,
      area: room.area > 0 ? room.area : null,
    );
  }

  /// Extract polygon points from measurement points
  List<FloorPoint> _extractPolygon(
    List<app.MeasurementPoint> floorPolygonWalls,
    List<app.MeasurementPoint> allWalls,
  ) {
    List<FloorPoint> polygon = [];

    if (floorPolygonWalls.isNotEmpty) {
      debugPrint('🔄 Extracting polygon from ${floorPolygonWalls.length} floor corners (LOCAL → WORLD → ROTATED)');
      for (final wall in floorPolygonWalls) {
        final point = _convertFloorPolygonPosition(wall);
        polygon.add(point);
      }
    } else if (allWalls.isNotEmpty) {
      debugPrint('🔄 Fallback: using ${allWalls.length} walls as polygon');
      for (final wall in allWalls) {
        final point = _convertTransformPosition(wall);
        polygon.add(point);
      }
    }

    if (polygon.length >= 3) {
      polygon = _removeDuplicatePoints(polygon);
      if (_isCounterClockwise(polygon)) {
        polygon = polygon.reversed.toList();
      }
    }

    debugPrint('🔄 Final polygon: ${polygon.length} points');
    if (polygon.isNotEmpty) {
      debugPrint('🔄   First: (${polygon.first.x.toStringAsFixed(2)}, ${polygon.first.y.toStringAsFixed(2)})');
      debugPrint('🔄   Last: (${polygon.last.x.toStringAsFixed(2)}, ${polygon.last.y.toStringAsFixed(2)})');
    }
    return polygon;
  }

  /// Convert floor polygon position to 2D FloorPoint
  /// 
  /// Floor polygon corners are in LOCAL coordinates (X, Y plane with Z≈0).
  /// Step 1: Transform by floor's matrix to WORLD coordinates
  /// Step 2: Apply rotation correction to straighten
  FloorPoint _convertFloorPolygonPosition(app.MeasurementPoint wall) {
    final position = wall.position;
    
    // Floor polygon uses X, Y as the local 2D plane (Z is nearly 0)
    final localX = position.x.toDouble();
    final localY = position.y.toDouble();
    final localZ = position.z.toDouble();  // Usually ~0
    
    FloorPoint worldPoint;
    
    // Check if this wall has its own floorTransform override
    if (wall.metadata?['floorTransform'] != null) {
      final transform = wall.metadata!['floorTransform'];
      if (transform is List && transform.length >= 16) {
        // Use the wall's own transform
        final m = transform.map((e) => (e as num).toDouble()).toList();
        final worldX = localX * m[0] + localY * m[4] + localZ * m[8] + m[12];
        final worldZ = localX * m[2] + localY * m[6] + localZ * m[10] + m[14];
        worldPoint = FloorPoint(worldX, worldZ);
      } else {
        worldPoint = _transformPointByFloorMatrix(localX, localY, localZ);
      }
    } else {
      // Transform from LOCAL to WORLD coordinates using floor's transform matrix
      worldPoint = _transformPointByFloorMatrix(localX, localY, localZ);
    }
    
    // Apply rotation correction to straighten
    return _applyRotationCorrection(worldPoint);
  }

  /// Convert transform-based position to 2D FloorPoint
  /// 
  /// Walls/doors/windows are ALREADY in WORLD coordinates.
  /// Position: X from transform[12], Z from transform[14]
  /// Then apply rotation correction to straighten
  FloorPoint _convertTransformPosition(app.MeasurementPoint element) {
    double x, z;

    // Get position from transform matrix (WORLD coordinates)
    if (element.metadata != null && element.metadata!.containsKey('transform')) {
      final transform = element.metadata!['transform'];
      if (transform is List && transform.length >= 16) {
        x = (transform[12] as num).toDouble();
        z = (transform[14] as num).toDouble();
      } else {
        x = element.position.x.toDouble();
        z = element.position.z.toDouble();
      }
    } else {
      x = element.position.x.toDouble();
      z = element.position.z.toDouble();
    }

    // Apply rotation correction to straighten
    return _applyRotationCorrection(FloorPoint(x, z));
  }

  /// Extract rotation angle from transform matrix
  /// Also adds the rotation correction so elements render at correct angle
  double _extractRotation(Map<String, dynamic>? metadata) {
    if (metadata != null && metadata.containsKey('transform')) {
      final transform = metadata['transform'];
      if (transform is List && transform.length >= 16) {
        final r0 = (transform[0] as num).toDouble();
        final r2 = (transform[2] as num).toDouble();
        final angle = math.atan2(r2, r0);
        
        // Add rotation correction to the element's rotation
        return angle + _rotationCorrection;
      }
    }
    return _rotationCorrection;  // Return correction even if no transform
  }

  /// Convert wall measurement point to FloorWall
  FloorWall _convertWall(
    app.MeasurementPoint wall, 
    List<FloorPoint> polygon,
  ) {
    final position = _convertTransformPosition(wall);
    final length = wall.dimensions?['width']?.toDouble() ?? 2.0;
    final rotation = _extractRotation(wall.metadata);
    
    // Calculate endpoints from center + rotation + length
    final halfLen = length / 2;
    final dx = math.cos(rotation) * halfLen;
    final dz = math.sin(rotation) * halfLen;
    
    return FloorWall(
      id: wall.id,
      start: FloorPoint(position.x - dx, position.y - dz),
      end: FloorPoint(position.x + dx, position.y + dz),
      thickness: wall.dimensions?['depth']?.toDouble() ?? 0.15,
      isExterior: false,
    );
  }

  /// Convert door measurement point to WallFeature
  WallFeature _convertDoor(app.MeasurementPoint door) {
    final position = _convertTransformPosition(door);
    final width = door.dimensions?['width']?.toDouble() ?? 0.9;
    final height = door.dimensions?['height']?.toDouble() ?? 2.1;
    final rotation = _extractRotation(door.metadata);
    
    final isOpen = door.metadata?['isOpen'] as bool? ?? false;
    
    DoorSwing swing = DoorSwing.right;
    if (door.metadata?['orientation'] != null) {
      final orientation = door.metadata!['orientation'] as Map<String, dynamic>?;
      if (orientation != null) {
        final normalZ = orientation['normalZ']?.toDouble() ?? 0;
        swing = normalZ < 0 ? DoorSwing.left : DoorSwing.right;
      }
    }

    return WallFeature(
      id: door.id,
      type: WallFeatureType.door,
      position: position,
      width: width,
      height: height,
      angle: rotation,
      isOpen: isOpen,
      doorSwing: swing,
      label: door.label,
      parentWallId: door.parentIdentifier,
    );
  }

  /// Convert window measurement point to WallFeature
  WallFeature _convertWindow(app.MeasurementPoint window) {
    final position = _convertTransformPosition(window);
    final width = window.dimensions?['width']?.toDouble() ?? 1.2;
    final height = window.dimensions?['height']?.toDouble() ?? 1.0;
    final rotation = _extractRotation(window.metadata);

    return WallFeature(
      id: window.id,
      type: WallFeatureType.window,
      position: position,
      width: width,
      height: height,
      angle: rotation,
      label: window.label,
      parentWallId: window.parentIdentifier,
    );
  }

  /// Convert opening measurement point to WallFeature
  WallFeature _convertOpening(app.MeasurementPoint opening) {
    final position = _convertTransformPosition(opening);
    final width = opening.dimensions?['width']?.toDouble() ?? 1.2;
    final height = opening.dimensions?['height']?.toDouble() ?? 2.1;
    final rotation = _extractRotation(opening.metadata);

    return WallFeature(
      id: opening.id,
      type: WallFeatureType.opening,
      position: position,
      width: width,
      height: height,
      angle: rotation,
      label: opening.label,
      parentWallId: opening.parentIdentifier,
    );
  }

  /// Remove duplicate consecutive points
  static List<FloorPoint> _removeDuplicatePoints(List<FloorPoint> points) {
    if (points.isEmpty) return points;
    
    final result = <FloorPoint>[points.first];
    for (int i = 1; i < points.length; i++) {
      if (points[i].distanceTo(result.last) > 0.01) {
        result.add(points[i]);
      }
    }
    return result;
  }

  /// Check if polygon is counter-clockwise
  static bool _isCounterClockwise(List<FloorPoint> polygon) {
    if (polygon.length < 3) return false;
    
    double sum = 0;
    for (int i = 0; i < polygon.length; i++) {
      final current = polygon[i];
      final next = polygon[(i + 1) % polygon.length];
      sum += (next.x - current.x) * (next.y + current.y);
    }
    return sum < 0;
  }
}

/// Extension method for easy conversion
extension FloorPlanConversion on app.FloorPlan {
  FloorPlanData toFloorPlanData() {
    return FloorPlanConverter.convert(this);
  }
}
