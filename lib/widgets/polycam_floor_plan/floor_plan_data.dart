import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Represents a 2D point in the floor plan coordinate system
class FloorPoint {
  final double x;
  final double y;

  const FloorPoint(this.x, this.y);

  Offset toOffset() => Offset(x, y);

  FloorPoint operator +(FloorPoint other) => FloorPoint(x + other.x, y + other.y);
  FloorPoint operator -(FloorPoint other) => FloorPoint(x - other.x, y - other.y);
  FloorPoint operator *(double factor) => FloorPoint(x * factor, y * factor);
  FloorPoint operator /(double factor) => FloorPoint(x / factor, y / factor);

  double get magnitude => math.sqrt(x * x + y * y);
  
  FloorPoint get normalized {
    final mag = magnitude;
    return mag > 0 ? FloorPoint(x / mag, y / mag) : const FloorPoint(0, 0);
  }

  double distanceTo(FloorPoint other) => (this - other).magnitude;

  double dot(FloorPoint other) => x * other.x + y * other.y;

  /// Rotate point around origin by angle in radians
  FloorPoint rotate(double angle) {
    final cos = math.cos(angle);
    final sin = math.sin(angle);
    return FloorPoint(x * cos - y * sin, x * sin + y * cos);
  }

  /// Get perpendicular vector (90 degrees counter-clockwise)
  FloorPoint get perpendicular => FloorPoint(-y, x);

  @override
  String toString() => 'FloorPoint($x, $y)';

  @override
  bool operator ==(Object other) =>
      other is FloorPoint && x == other.x && y == other.y;

  @override
  int get hashCode => Object.hash(x, y);
}

/// Represents a wall segment in the floor plan
class FloorWall {
  final String id;
  final FloorPoint start;
  final FloorPoint end;
  final double thickness;
  final bool isExterior;
  final List<WallFeature> features;

  const FloorWall({
    required this.id,
    required this.start,
    required this.end,
    this.thickness = 0.15, // meters
    this.isExterior = true,
    this.features = const [],
  });

  double get length => start.distanceTo(end);
  
  FloorPoint get midpoint => FloorPoint(
    (start.x + end.x) / 2,
    (start.y + end.y) / 2,
  );

  FloorPoint get direction => (end - start).normalized;
  
  double get angle => math.atan2(end.y - start.y, end.x - start.x);

  /// Get perpendicular direction (for placing features on wall)
  FloorPoint get normal => direction.perpendicular;

  /// Project a point onto this wall segment, returns position along wall (0-1)
  double projectPoint(FloorPoint point) {
    final wallVec = end - start;
    final pointVec = point - start;
    final lengthSquared = wallVec.dot(wallVec);
    if (lengthSquared == 0) return 0;
    return (pointVec.dot(wallVec) / lengthSquared).clamp(0.0, 1.0);
  }

  /// Get point at position along wall (0-1)
  FloorPoint pointAt(double t) {
    return FloorPoint(
      start.x + (end.x - start.x) * t,
      start.y + (end.y - start.y) * t,
    );
  }

  /// Distance from point to wall line
  double distanceToPoint(FloorPoint point) {
    final wallVec = end - start;
    final pointVec = point - start;
    final lengthSquared = wallVec.dot(wallVec);
    if (lengthSquared == 0) return point.distanceTo(start);
    
    final t = (pointVec.dot(wallVec) / lengthSquared).clamp(0.0, 1.0);
    final projection = pointAt(t);
    return point.distanceTo(projection);
  }
}

/// Types of features that can appear on walls
enum WallFeatureType {
  door,
  window,
  opening,
}

/// Door swing direction
enum DoorSwing {
  left,
  right,
  double_door, // ignore: constant_identifier_names
  sliding,
  none,
}

/// Represents a feature (door, window, opening) on a wall
class WallFeature {
  final String id;
  final WallFeatureType type;
  final FloorPoint position;
  final double width;
  final double height;
  final double angle;
  final bool isOpen;
  final DoorSwing doorSwing;
  final String? label;
  final String? parentWallId;

  const WallFeature({
    required this.id,
    required this.type,
    required this.position,
    required this.width,
    this.height = 2.1,
    this.angle = 0,
    this.isOpen = false,
    this.doorSwing = DoorSwing.right,
    this.label,
    this.parentWallId,
  });

  bool get isDoor => type == WallFeatureType.door;
  bool get isWindow => type == WallFeatureType.window;
  bool get isOpening => type == WallFeatureType.opening;
}

/// Represents a room in the floor plan
class FloorRoom {
  final String id;
  final String name;
  final List<FloorPoint> polygon;
  final List<FloorWall> walls;
  final List<WallFeature> doors;
  final List<WallFeature> windows;
  final List<WallFeature> openings;
  final double? area;
  final FloorPoint? labelPosition;

  const FloorRoom({
    required this.id,
    required this.name,
    required this.polygon,
    this.walls = const [],
    this.doors = const [],
    this.windows = const [],
    this.openings = const [],
    this.area,
    this.labelPosition,
  });

  /// Calculate room area using Shoelace formula
  double get calculatedArea {
    if (area != null) return area!;
    if (polygon.length < 3) return 0;
    
    double sum = 0;
    for (int i = 0; i < polygon.length; i++) {
      final j = (i + 1) % polygon.length;
      sum += polygon[i].x * polygon[j].y;
      sum -= polygon[j].x * polygon[i].y;
    }
    return (sum / 2).abs();
  }

  /// Calculate room centroid
  FloorPoint get centroid {
    if (labelPosition != null) {
      return labelPosition!;
    }
    if (polygon.isEmpty) return const FloorPoint(0, 0);
    
    double cx = 0, cy = 0;
    for (final point in polygon) {
      cx += point.x;
      cy += point.y;
    }
    return FloorPoint(cx / polygon.length, cy / polygon.length);
  }

  /// Get bounding box including all features (walls, doors, windows, openings)
  Rect get bounds {
    if (polygon.isEmpty) return Rect.zero;
    
    double minX = polygon.first.x;
    double maxX = polygon.first.x;
    double minY = polygon.first.y;
    double maxY = polygon.first.y;
    
    // Include polygon points
    for (final point in polygon) {
      minX = math.min(minX, point.x);
      maxX = math.max(maxX, point.x);
      minY = math.min(minY, point.y);
      maxY = math.max(maxY, point.y);
    }
    
    // Include walls (start and end points)
    for (final wall in walls) {
      minX = math.min(minX, math.min(wall.start.x, wall.end.x));
      maxX = math.max(maxX, math.max(wall.start.x, wall.end.x));
      minY = math.min(minY, math.min(wall.start.y, wall.end.y));
      maxY = math.max(maxY, math.max(wall.start.y, wall.end.y));
    }
    
    // Include doors, windows, and openings (position + half width in each direction)
    for (final feature in [...doors, ...windows, ...openings]) {
      final halfWidth = feature.width / 2;
      minX = math.min(minX, feature.position.x - halfWidth);
      maxX = math.max(maxX, feature.position.x + halfWidth);
      minY = math.min(minY, feature.position.y - halfWidth);
      maxY = math.max(maxY, feature.position.y + halfWidth);
    }
    
    return Rect.fromLTRB(minX, minY, maxX, maxY);
  }
}

/// Complete floor plan data structure
class FloorPlanData {
  final String id;
  final String name;
  final List<FloorRoom> rooms;
  final double totalArea;
  final DateTime? createdAt;
  final Map<String, dynamic>? metadata;

  const FloorPlanData({
    required this.id,
    required this.name,
    required this.rooms,
    this.totalArea = 0,
    this.createdAt,
    this.metadata,
  });

  /// Get all walls from all rooms
  List<FloorWall> get allWalls {
    return rooms.expand((room) => room.walls).toList();
  }

  /// Get all doors from all rooms
  List<WallFeature> get allDoors {
    return rooms.expand((room) => room.doors).toList();
  }

  /// Get all windows from all rooms
  List<WallFeature> get allWindows {
    return rooms.expand((room) => room.windows).toList();
  }

  /// Get all openings from all rooms
  List<WallFeature> get allOpenings {
    return rooms.expand((room) => room.openings).toList();
  }

  /// Get overall bounding box with padding to ensure edge elements are visible
  Rect get bounds {
    if (rooms.isEmpty) return Rect.zero;
    
    double minX = double.infinity;
    double maxX = double.negativeInfinity;
    double minY = double.infinity;
    double maxY = double.negativeInfinity;
    
    for (final room in rooms) {
      final roomBounds = room.bounds;
      minX = math.min(minX, roomBounds.left);
      maxX = math.max(maxX, roomBounds.right);
      minY = math.min(minY, roomBounds.top);
      maxY = math.max(maxY, roomBounds.bottom);
    }
    
    if (minX.isInfinite || maxX.isInfinite) return Rect.zero;
    
    // Add 0.5m padding on all sides to ensure edge elements are fully visible
    const padding = 0.5;
    return Rect.fromLTRB(minX - padding, minY - padding, maxX + padding, maxY + padding);
  }

  /// Calculate total area from all rooms
  double get calculatedTotalArea {
    if (totalArea > 0) return totalArea;
    return rooms.fold(0.0, (sum, room) => sum + room.calculatedArea);
  }
}

/// Measurement annotation for floor plan
class FloorMeasurement {
  final FloorPoint start;
  final FloorPoint end;
  final String? label;
  final bool showLine;

  const FloorMeasurement({
    required this.start,
    required this.end,
    this.label,
    this.showLine = true,
  });

  double get length => start.distanceTo(end);
  
  FloorPoint get midpoint => FloorPoint(
    (start.x + end.x) / 2,
    (start.y + end.y) / 2,
  );

  double get angle => math.atan2(end.y - start.y, end.x - start.x);
}

