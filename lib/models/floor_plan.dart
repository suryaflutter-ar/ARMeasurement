import 'room.dart';
import 'measurement_point.dart';

class FloorPlan {
  final String id;
  final String name;
  final List<Room> rooms;
  final double totalArea;
  final DateTime createdAt;
  final DateTime updatedAt;
  final FloorPlanSource source;
  final Map<String, dynamic>? metadata;

  FloorPlan({
    required this.id,
    required this.name,
    required this.rooms,
    required this.totalArea,
    required this.createdAt,
    required this.updatedAt,
    required this.source,
    this.metadata,
  });
  
  // Get reference rotation angle from metadata (if available)
  double? get referenceRotationDegrees {
    if (metadata != null && metadata!.containsKey('rotationDegrees')) {
      return metadata!['rotationDegrees'] as double?;
    }
    return null;
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'rooms': rooms.map((r) => r.toJson()).toList(),
      'totalArea': totalArea,
      'createdAt': createdAt.toIso8601String(),
      'updatedAt': updatedAt.toIso8601String(),
      'source': source.toString(),
      'metadata': metadata,
    };
  }

  factory FloorPlan.fromJson(Map<String, dynamic> json) {
    return FloorPlan(
      id: json['id'],
      name: json['name'],
      rooms: (json['rooms'] as List)
          .map((r) => Room.fromJson(r))
          .toList(),
      totalArea: json['totalArea'].toDouble(),
      createdAt: DateTime.parse(json['createdAt']),
      updatedAt: DateTime.parse(json['updatedAt']),
      source: FloorPlanSource.values.firstWhere(
        (e) => e.toString() == json['source'],
        orElse: () => FloorPlanSource.manual,
      ),
      metadata: json['metadata'],
    );
  }

  FloorPlan copyWith({
    String? id,
    String? name,
    List<Room>? rooms,
    double? totalArea,
    DateTime? createdAt,
    DateTime? updatedAt,
    FloorPlanSource? source,
    Map<String, dynamic>? metadata,
  }) {
    return FloorPlan(
      id: id ?? this.id,
      name: name ?? this.name,
      rooms: rooms ?? this.rooms,
      totalArea: totalArea ?? this.totalArea,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      source: source ?? this.source,
      metadata: metadata ?? this.metadata,
    );
  }

  // Get all measurement points from all rooms
  List<MeasurementPoint> getAllMeasurementPoints() {
    List<MeasurementPoint> allPoints = [];
    for (var room in rooms) {
      allPoints.addAll(room.walls);
      allPoints.addAll(room.doors);
      allPoints.addAll(room.windows);
      allPoints.addAll(room.openings);
    }
    return allPoints;
  }

  // Get room count
  int get roomCount => rooms.length;

  // Get wall count (only actual walls from JSON, not floor polygon corners)
  int get wallCount => rooms.fold(0, (sum, room) {
    // Count only actual walls with 'wall_transform' source
    final actualWalls = room.walls.where((wall) => 
      wall.metadata?['source'] == 'wall_transform'
    ).toList();
    return sum + actualWalls.length;
  });

  // Get door count
  int get doorCount => rooms.fold(0, (sum, room) => sum + room.doors.length);

  // Get window count
  int get windowCount => rooms.fold(0, (sum, room) => sum + room.windows.length);

  // Get opening count
  int get openingCount => rooms.fold(0, (sum, room) => sum + room.openings.length);

  // Get all doors from all rooms
  List<MeasurementPoint> getAllDoors() {
    List<MeasurementPoint> allDoors = [];
    for (var room in rooms) {
      allDoors.addAll(room.doors);
    }
    return allDoors;
  }

  // Get all windows from all rooms
  List<MeasurementPoint> getAllWindows() {
    List<MeasurementPoint> allWindows = [];
    for (var room in rooms) {
      allWindows.addAll(room.windows);
    }
    return allWindows;
  }

  // Get all openings from all rooms
  List<MeasurementPoint> getAllOpenings() {
    List<MeasurementPoint> allOpenings = [];
    for (var room in rooms) {
      allOpenings.addAll(room.openings);
    }
    return allOpenings;
  }
}

enum FloorPlanSource {
  lidar,
  photoProcessing,
  manual,
  imported,
  roomPlan,
}

class ProcessingResult {
  final bool success;
  final String? error;
  final FloorPlan? floorPlan;
  final double processingTime;
  final Map<String, dynamic>? debugInfo;

  ProcessingResult({
    required this.success,
    this.error,
    this.floorPlan,
    required this.processingTime,
    this.debugInfo,
  });

  Map<String, dynamic> toJson() {
    return {
      'success': success,
      'error': error,
      'floorPlan': floorPlan?.toJson(),
      'processingTime': processingTime,
      'debugInfo': debugInfo,
    };
  }

  factory ProcessingResult.fromJson(Map<String, dynamic> json) {
    return ProcessingResult(
      success: json['success'],
      error: json['error'],
      floorPlan: json['floorPlan'] != null 
          ? FloorPlan.fromJson(json['floorPlan']) 
          : null,
      processingTime: json['processingTime'].toDouble(),
      debugInfo: json['debugInfo'],
    );
  }
}
