import 'package:vector_math/vector_math_64.dart';
import 'measurement_point.dart';

class Room {
  final String id;
  final String name;
  final List<MeasurementPoint> walls;
  final List<MeasurementPoint> doors;
  final List<MeasurementPoint> windows;
  final List<MeasurementPoint> openings;
  final double area;
  final double perimeter;
  final Vector2 center;
  final DateTime createdAt;
  final DateTime updatedAt;
  final Map<String, dynamic>? meshData;

  Room({
    required this.id,
    required this.name,
    required this.walls,
    required this.doors,
    required this.windows,
    this.openings = const [],
    required this.area,
    required this.perimeter,
    required this.center,
    required this.createdAt,
    required this.updatedAt,
    this.meshData,
  });

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'walls': walls.map((w) => w.toJson()).toList(),
      'doors': doors.map((d) => d.toJson()).toList(),
      'windows': windows.map((w) => w.toJson()).toList(),
      'openings': openings.map((o) => o.toJson()).toList(),
      'area': area,
      'perimeter': perimeter,
      'center': {
        'x': center.x,
        'y': center.y,
      },
      'createdAt': createdAt.toIso8601String(),
      'updatedAt': updatedAt.toIso8601String(),
      'meshData': meshData,
    };
  }

  factory Room.fromJson(Map<String, dynamic> json) {
    return Room(
      id: json['id'],
      name: json['name'],
      walls: (json['walls'] as List)
          .map((w) => MeasurementPoint.fromJson(w))
          .toList(),
      doors: (json['doors'] as List)
          .map((d) => MeasurementPoint.fromJson(d))
          .toList(),
      windows: (json['windows'] as List)
          .map((w) => MeasurementPoint.fromJson(w))
          .toList(),
      openings: (json['openings'] as List? ?? [])
          .map((o) => MeasurementPoint.fromJson(o))
          .toList(),
      area: json['area'].toDouble(),
      perimeter: json['perimeter'].toDouble(),
      center: Vector2(
        json['center']['x'].toDouble(),
        json['center']['y'].toDouble(),
      ),
      createdAt: DateTime.parse(json['createdAt']),
      updatedAt: DateTime.parse(json['updatedAt']),
      meshData: json['meshData'],
    );
  }

  Room copyWith({
    String? id,
    String? name,
    List<MeasurementPoint>? walls,
    List<MeasurementPoint>? doors,
    List<MeasurementPoint>? windows,
    List<MeasurementPoint>? openings,
    double? area,
    double? perimeter,
    Vector2? center,
    DateTime? createdAt,
    DateTime? updatedAt,
    Map<String, dynamic>? meshData,
  }) {
    return Room(
      id: id ?? this.id,
      name: name ?? this.name,
      walls: walls ?? this.walls,
      doors: doors ?? this.doors,
      windows: windows ?? this.windows,
      openings: openings ?? this.openings,
      area: area ?? this.area,
      perimeter: perimeter ?? this.perimeter,
      center: center ?? this.center,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      meshData: meshData ?? this.meshData,
    );
  }

  // Calculate room dimensions
  Map<String, double> getDimensions() {
    if (walls.length < 3) return {'width': 0.0, 'height': 0.0, 'length': 0.0};

    double minX = walls.first.position.x;
    double maxX = walls.first.position.x;
    double minZ = walls.first.position.z;
    double maxZ = walls.first.position.z;

    for (var wall in walls) {
      minX = minX < wall.position.x ? minX : wall.position.x;
      maxX = maxX > wall.position.x ? maxX : wall.position.x;
      minZ = minZ < wall.position.z ? minZ : wall.position.z;
      maxZ = maxZ > wall.position.z ? maxZ : wall.position.z;
    }

    return {
      'width': maxX - minX,
      'length': maxZ - minZ,
      'height': walls.isNotEmpty ? walls.first.position.y : 0.0,
    };
  }
}
