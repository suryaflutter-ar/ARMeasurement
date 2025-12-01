import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:vector_math/vector_math_64.dart';
import '../models/measurement_point.dart';
import '../models/room.dart';

class RoomReconstructionService {
  // Future use: static const double _wallMergeDistance = 0.5; // 50cm
  // Future use: static const double _minWallLength = 0.3; // 30cm minimum wall length

  /// Convert raw AR measurement points into a proper Room with optimized boundaries
  static Room reconstructRoom(String roomId, String roomName, List<MeasurementPoint> rawPoints) {
    if (rawPoints.isEmpty) {
      return _createEmptyRoom(roomId, roomName);
    }

    debugPrint('🏠 RoomReconstruction: Reconstructing room from ${rawPoints.length} points');

    // Step 1: Separate points by type and priority
    final floorPolygonPoints = rawPoints.where((p) => 
      p.type == MeasurementType.wall && 
      p.metadata?['source'] == 'floor_polygon'
    ).toList();
    
    final wallPoints = rawPoints.where((p) => 
      p.type == MeasurementType.wall && 
      (p.metadata?['source'] != 'floor_polygon' || p.metadata?['source'] == null)
    ).toList();
    
    final doorPoints = rawPoints.where((p) => p.type == MeasurementType.door).toList();
    final windowPoints = rawPoints.where((p) => p.type == MeasurementType.window).toList();
    final openingPoints = rawPoints.where((p) => p.type == MeasurementType.opening).toList();
    final cornerPoints = rawPoints.where((p) => p.type == MeasurementType.corner).toList();

    debugPrint('🏠 RoomReconstruction: Floor polygon: ${floorPolygonPoints.length}, Walls: ${wallPoints.length}, Doors: ${doorPoints.length}, Windows: ${windowPoints.length}, Openings: ${openingPoints.length}, Corners: ${cornerPoints.length}');
    
    // Debug: Log all door details
    for (int i = 0; i < doorPoints.length; i++) {
      final door = doorPoints[i];
      debugPrint('🏠 RoomReconstruction: Door $i: ${door.label} at (${door.position.x.toStringAsFixed(2)}, ${door.position.y.toStringAsFixed(2)}, ${door.position.z.toStringAsFixed(2)})');
    }
    
    // Debug: Check if floor polygon points are being found
    if (floorPolygonPoints.isEmpty) {
      debugPrint('🏠 RoomReconstruction: WARNING - No floor polygon points found!');
      debugPrint('🏠 RoomReconstruction: All wall points:');
      for (int i = 0; i < rawPoints.where((p) => p.type == MeasurementType.wall).length; i++) {
        final point = rawPoints.where((p) => p.type == MeasurementType.wall).elementAt(i);
        debugPrint('🏠 RoomReconstruction: Wall $i: source=${point.metadata?['source']}, type=${point.type}');
      }
    } else {
      debugPrint('🏠 RoomReconstruction: SUCCESS - Found ${floorPolygonPoints.length} floor polygon points');
    }

    // Step 2: Prioritize floor polygon corners for room boundary
    List<MeasurementPoint> boundaryPoints;
    if (floorPolygonPoints.length >= 3) {
      debugPrint('🏠 RoomReconstruction: Using ${floorPolygonPoints.length} floor polygon corners for room boundary');
      // Log floor polygon corner coordinates
      for (int i = 0; i < floorPolygonPoints.length; i++) {
        final point = floorPolygonPoints[i];
        debugPrint('🏠 RoomReconstruction: Floor corner $i: (${point.position.x.toStringAsFixed(2)}, ${point.position.y.toStringAsFixed(2)}, ${point.position.z.toStringAsFixed(2)})');
      }
      boundaryPoints = floorPolygonPoints;
    } else {
      debugPrint('🏠 RoomReconstruction: Using wall/corner points for room boundary (${wallPoints.length + cornerPoints.length} points)');
      boundaryPoints = [...wallPoints, ...cornerPoints];
    }
    
    if (boundaryPoints.length < 3) {
      debugPrint('🏠 RoomReconstruction: Not enough boundary points (${boundaryPoints.length}), creating empty room');
      return _createEmptyRoom(roomId, roomName);
    }

    // Step 3: Create room boundary (use floor polygon only for clean shape)
    List<MeasurementPoint> optimizedWalls;
    if (floorPolygonPoints.length >= 3) {
      debugPrint('🏠 RoomReconstruction: Using floor polygon only for clean room boundary');
      // Use only floor polygon corners for the room boundary to maintain clean shape
      optimizedWalls = List<MeasurementPoint>.from(floorPolygonPoints);
      debugPrint('🏠 RoomReconstruction: Using ${optimizedWalls.length} floor polygon corners for room boundary');
    } else {
      debugPrint('🏠 RoomReconstruction: Applying convex hull algorithm to wall/corner points');
      optimizedWalls = _createOptimizedBoundary(boundaryPoints);
    }
    debugPrint('🏠 RoomReconstruction: Optimized to ${optimizedWalls.length} wall points');

    // Step 4: Calculate room properties using floor polygon walls for accurate area
    final area = _calculatePolygonArea(optimizedWalls);
    final perimeter = _calculatePerimeter(optimizedWalls);
    final center = _calculateCentroid(optimizedWalls);
    
    debugPrint('🏠 RoomReconstruction: Area calculation using ${optimizedWalls.length} floor polygon walls');
    debugPrint('🏠 RoomReconstruction: Floor polygon wall positions:');
    for (int i = 0; i < optimizedWalls.length; i++) {
      final wall = optimizedWalls[i];
      debugPrint('🏠 RoomReconstruction: Wall $i: (${wall.position.x.toStringAsFixed(2)}, ${wall.position.z.toStringAsFixed(2)})');
    }

    debugPrint('🏠 RoomReconstruction: Room area: ${area.toStringAsFixed(2)}m², perimeter: ${perimeter.toStringAsFixed(2)}m');

    // Step 5: Position doors, windows, and openings on walls
    debugPrint('🏠 RoomReconstruction: BEFORE positioning - ${doorPoints.length} doors, ${windowPoints.length} windows, ${openingPoints.length} openings');
    
    // For door matching, we need both floor polygon walls AND actual walls from JSON
    // Floor polygon walls provide clean room shape, actual walls provide door parent IDs
    final allWallsForMatching = List<MeasurementPoint>.from(optimizedWalls);
    
    // Add actual walls from JSON (these have the IDs that doors reference)
    final actualWalls = rawPoints.where((m) => 
      m.type == MeasurementType.wall && 
      m.metadata?['source'] == 'wall_transform'
    ).toList();
    
    debugPrint('🏠 RoomReconstruction: Adding ${actualWalls.length} actual walls for door matching');
    for (final wall in actualWalls) {
      allWallsForMatching.add(wall);
      debugPrint('🏠 RoomReconstruction: Added actual wall for matching: ${wall.id}');
    }
    
    final positionedDoors = _positionOnWalls(doorPoints, allWallsForMatching);
    final positionedWindows = _positionOnWalls(windowPoints, allWallsForMatching);
    final positionedOpenings = _positionOnWalls(openingPoints, allWallsForMatching);

    debugPrint('🏠 RoomReconstruction: AFTER positioning - ${positionedDoors.length} doors, ${positionedWindows.length} windows, ${positionedOpenings.length} openings');
    debugPrint('🏠 RoomReconstruction: Final room - ${optimizedWalls.length} walls, ${positionedDoors.length} doors, ${positionedWindows.length} windows, ${positionedOpenings.length} openings');

    // Create final room with both floor polygon walls (for shape) and actual walls (for door matching)
    final finalWalls = List<MeasurementPoint>.from(optimizedWalls);
    finalWalls.addAll(actualWalls);
    
    // Add reference origin point for rotation if it exists
    final referenceOrigin = cornerPoints.firstWhere(
      (p) => p.metadata?['source'] == 'reference_origin',
      orElse: () => MeasurementPoint(
        id: 'dummy',
        position: Vector3.zero(),
        timestamp: DateTime.now(),
        type: MeasurementType.corner,
      ),
    );
    if (referenceOrigin.id == 'reference_origin') {
      finalWalls.add(referenceOrigin);
      debugPrint('🧭 RoomReconstruction: Added reference origin for rotation (${referenceOrigin.metadata?['rotationDegrees']}°)');
    }
    
    debugPrint('🏠 RoomReconstruction: Final room includes ${optimizedWalls.length} floor polygon walls + ${actualWalls.length} actual walls = ${finalWalls.length} total walls');

    return Room(
      id: roomId,
      name: roomName,
      walls: finalWalls,
      doors: positionedDoors,
      windows: positionedWindows,
      openings: positionedOpenings,
      area: area,
      perimeter: perimeter,
      center: Vector2(center.x, center.z), // Convert 3D to 2D
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );
  }

  /// Create optimized room boundary using convex hull + corner detection
  static List<MeasurementPoint> _createOptimizedBoundary(List<MeasurementPoint> points) {
    if (points.length < 3) return points;

    debugPrint('🏠 RoomReconstruction: Creating boundary from ${points.length} points');

    // Step 1: Convert to 2D points (X, Z plane)
    final points2D = points.map((p) => Vector2(p.position.x, p.position.z)).toList();
    
    // Step 2: Apply convex hull algorithm
    final hullIndices = _convexHull(points2D);
    debugPrint('🏠 RoomReconstruction: Convex hull found ${hullIndices.length} boundary points');
    
    // Step 3: Get hull points
    final hullPoints = hullIndices.map((i) => points[i]).toList();
    
    // Step 4: For RoomPlan data, try to create a more rectangular room
    final optimizedPoints = _optimizeRoomPlanBoundary(hullPoints);
    debugPrint('🏠 RoomReconstruction: Optimized to ${optimizedPoints.length} final boundary points');
    
    return optimizedPoints;
  }

  /// Optimize RoomPlan boundary to preserve actual room shape
  static List<MeasurementPoint> _optimizeRoomPlanBoundary(List<MeasurementPoint> hullPoints) {
    if (hullPoints.length < 3) return hullPoints;

    debugPrint('🏠 RoomReconstruction: Optimizing RoomPlan boundary with ${hullPoints.length} points');
    
    // For RoomPlan data, preserve the actual room shape instead of forcing a rectangle
    // The convex hull already gives us the room boundary, so we'll use that
    
    // Sort points to create a proper polygon (clockwise or counter-clockwise)
    final sortedPoints = _sortPointsForPolygon(hullPoints);
    
    debugPrint('🏠 RoomReconstruction: Preserved actual room shape with ${sortedPoints.length} points');
    
    // Log the room shape for debugging
    for (int i = 0; i < sortedPoints.length; i++) {
      final point = sortedPoints[i];
      debugPrint('🏠 RoomReconstruction: Point $i: (${point.position.x.toStringAsFixed(2)}, ${point.position.z.toStringAsFixed(2)})');
    }
    
    return sortedPoints;
  }

  /// Sort points to create a proper polygon
  static List<MeasurementPoint> _sortPointsForPolygon(List<MeasurementPoint> points) {
    if (points.length < 3) return points;
    
    debugPrint('🏠 RoomReconstruction: Sorting ${points.length} points for polygon');
    
    // Calculate centroid
    final centroid = _calculateCentroid(points);
    debugPrint('🏠 RoomReconstruction: Centroid: (${centroid.x.toStringAsFixed(2)}, ${centroid.z.toStringAsFixed(2)})');
    
    // Sort points by angle from centroid
    final sortedPoints = List<MeasurementPoint>.from(points);
    sortedPoints.sort((a, b) {
      final angleA = math.atan2(a.position.z - centroid.z, a.position.x - centroid.x);
      final angleB = math.atan2(b.position.z - centroid.z, b.position.x - centroid.x);
      return angleA.compareTo(angleB);
    });
    
    // Log sorted points for debugging
    for (int i = 0; i < sortedPoints.length; i++) {
      final point = sortedPoints[i];
      debugPrint('🏠 RoomReconstruction: Sorted point $i: (${point.position.x.toStringAsFixed(2)}, ${point.position.z.toStringAsFixed(2)})');
    }
    
    return sortedPoints;
  }

  /// Convex Hull using Graham Scan algorithm
  static List<int> _convexHull(List<Vector2> points) {
    if (points.length < 3) return List.generate(points.length, (i) => i);

    // Find the bottom-most point (lowest Y, then leftmost X)
    int bottomIndex = 0;
    for (int i = 1; i < points.length; i++) {
      if (points[i].y < points[bottomIndex].y || 
          (points[i].y == points[bottomIndex].y && points[i].x < points[bottomIndex].x)) {
        bottomIndex = i;
      }
    }

    // Sort points by polar angle with respect to bottom point
    final sortedIndices = List.generate(points.length, (i) => i);
    final bottom = points[bottomIndex];
    
    sortedIndices.sort((a, b) {
      if (a == bottomIndex) return -1;
      if (b == bottomIndex) return 1;
      
      final angleA = math.atan2(points[a].y - bottom.y, points[a].x - bottom.x);
      final angleB = math.atan2(points[b].y - bottom.y, points[b].x - bottom.x);
      
      if (angleA != angleB) {
        return angleA.compareTo(angleB);
      }
      
      // If angles are equal, sort by distance
      final distA = points[a].distanceTo(bottom);
      final distB = points[b].distanceTo(bottom);
      return distA.compareTo(distB);
    });

    // Graham scan
    final hull = <int>[];
    
    for (final index in sortedIndices) {
      // Remove points that create clockwise turn
      while (hull.length >= 2) {
        final cross = _crossProduct(
          points[hull[hull.length - 2]], 
          points[hull[hull.length - 1]], 
          points[index]
        );
        if (cross <= 0) {
          hull.removeLast();
        } else {
          break;
        }
      }
      hull.add(index);
    }
    
    return hull;
  }

  /// Calculate cross product for three points (for convex hull)
  static double _crossProduct(Vector2 a, Vector2 b, Vector2 c) {
    return (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x);
  }




  /// Position doors/windows on the nearest wall segments with improved accuracy
  static List<MeasurementPoint> _positionOnWalls(List<MeasurementPoint> features, List<MeasurementPoint> walls) {
    if (features.isEmpty || walls.length < 2) return features;

    debugPrint('🏠 RoomReconstruction: Positioning ${features.length} features on ${walls.length} walls');

    return features.map((feature) {
      // First, try to find the exact parent wall by ID
      MeasurementPoint? parentWall;
      if (feature.parentIdentifier != null) {
        try {
          parentWall = walls.firstWhere(
            (wall) => wall.id == feature.parentIdentifier,
          );
          debugPrint('🏠 RoomReconstruction: Found parent wall ${parentWall.id} for ${feature.type} "${feature.label}"');
        } catch (e) {
          debugPrint('🏠 RoomReconstruction: Parent wall ${feature.parentIdentifier} not found for ${feature.type} "${feature.label}", using fallback');
          parentWall = null;
        }
      }
      
      Vector3 finalPosition;
      if (parentWall != null) {
        // ✅ KEEP the door's original precise position from JSON
        // DO NOT overwrite with parent wall's center position
        finalPosition = feature.position;
        debugPrint('🏠 RoomReconstruction: ${feature.type} "${feature.label}" positioned on parent wall (${parentWall.id})');
        debugPrint('🏠 RoomReconstruction: ✅ Preserved original door position: (${finalPosition.x.toStringAsFixed(3)}, ${finalPosition.z.toStringAsFixed(3)})');
      } else {
        // Fallback to spatial projection
        double minDistance = double.infinity;
        Vector3? nearestPosition;
        
        for (int i = 0; i < walls.length; i++) {
          final wallStart = walls[i].position;
          final wallEnd = walls[(i + 1) % walls.length].position;
          
          // Project feature onto wall line
          final projected = _projectPointOnLine(feature.position, wallStart, wallEnd);
          final distance = feature.position.distanceTo(projected);
          
          if (distance < minDistance) {
            minDistance = distance;
            nearestPosition = projected;
          }
        }
        
        if (nearestPosition != null && minDistance < 5.0) {
          finalPosition = nearestPosition;
          debugPrint('🏠 RoomReconstruction: ${feature.type} "${feature.label}" projected to wall (distance: ${minDistance.toStringAsFixed(2)}m)');
        } else {
          finalPosition = feature.position;
          debugPrint('🏠 RoomReconstruction: ${feature.type} "${feature.label}" kept at original position (distance: ${minDistance.toStringAsFixed(2)}m)');
        }
      }
      
      debugPrint('🏠 RoomReconstruction: ${feature.type} "${feature.label}" final position: (${finalPosition.x.toStringAsFixed(2)}, ${finalPosition.z.toStringAsFixed(2)})');
      
      // Return feature positioned on the wall
      return feature.copyWith(
        position: finalPosition,
        label: '${feature.label} (wall-positioned)',
      );
    }).toList();
  }

  /// Project a point onto a line segment
  static Vector3 _projectPointOnLine(Vector3 point, Vector3 lineStart, Vector3 lineEnd) {
    final lineVector = lineEnd - lineStart;
    final pointVector = point - lineStart;
    
    final lineLength = lineVector.length;
    if (lineLength == 0) return lineStart;
    
    final projection = pointVector.dot(lineVector) / (lineLength * lineLength);
    final clampedProjection = projection.clamp(0.0, 1.0);
    
    return lineStart + lineVector * clampedProjection;
  }

  /// Calculate polygon area using shoelace formula
  static double _calculatePolygonArea(List<MeasurementPoint> points) {
    if (points.length < 3) return 0.0;

    double area = 0.0;
    for (int i = 0; i < points.length; i++) {
      final current = points[i].position;
      final next = points[(i + 1) % points.length].position;
      
      // For floor polygons, use Y coordinate (position.y) instead of Z
      // because floor corners store 2D coordinates as (X, Y, 0)
      final currentY = current.y != 0.0 ? current.y : current.z;
      final nextY = next.y != 0.0 ? next.y : next.z;
      
      area += current.x * nextY - next.x * currentY;
    }
    return (area / 2.0).abs();
  }

  /// Calculate perimeter
  static double _calculatePerimeter(List<MeasurementPoint> points) {
    if (points.length < 2) return 0.0;

    double perimeter = 0.0;
    for (int i = 0; i < points.length; i++) {
      final current = points[i].position;
      final next = points[(i + 1) % points.length].position;
      perimeter += current.distanceTo(next);
    }
    return perimeter;
  }

  /// Calculate centroid of polygon
  static Vector3 _calculateCentroid(List<MeasurementPoint> points) {
    if (points.isEmpty) return Vector3.zero();

    double x = 0, y = 0, z = 0;
    for (final point in points) {
      x += point.position.x;
      y += point.position.y;
      z += point.position.z;
    }
    
    final count = points.length.toDouble();
    return Vector3(x / count, y / count, z / count);
  }

  /// Create empty room fallback
  static Room _createEmptyRoom(String id, String name) {
    return Room(
      id: id,
      name: name,
      walls: [],
      doors: [],
      windows: [],
      openings: [],
      area: 0.0,
      perimeter: 0.0,
      center: Vector2.zero(),
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );
  }
}

