import 'package:vector_math/vector_math_64.dart';

class MeasurementPoint {
  final String id;
  final Vector3 position;
  final DateTime timestamp;
  final String? label;
  final MeasurementType type;
  final double? confidence;
  final Map<String, double>? dimensions;
  final String? parentIdentifier;
  final Map<String, dynamic>? metadata;

  MeasurementPoint({
    required this.id,
    required this.position,
    required this.timestamp,
    this.label,
    required this.type,
    this.confidence,
    this.dimensions,
    this.parentIdentifier,
    this.metadata,
  });

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'position': {
        'x': position.x,
        'y': position.y,
        'z': position.z,
      },
      'timestamp': timestamp.toIso8601String(),
      'label': label,
      'type': type.toString(),
      'confidence': confidence,
      'dimensions': dimensions,
      'parentIdentifier': parentIdentifier,
      'metadata': metadata,
    };
  }

  factory MeasurementPoint.fromJson(Map<String, dynamic> json) {
    return MeasurementPoint(
      id: json['id'],
      position: Vector3(
        json['position']['x'].toDouble(),
        json['position']['y'].toDouble(),
        json['position']['z'].toDouble(),
      ),
      timestamp: DateTime.parse(json['timestamp']),
      label: json['label'],
      type: MeasurementType.values.firstWhere(
        (e) => e.toString() == json['type'],
        orElse: () => MeasurementType.wall,
      ),
      confidence: json['confidence']?.toDouble(),
      dimensions: json['dimensions'] != null ? Map<String, double>.from(json['dimensions']) : null,
      parentIdentifier: json['parentIdentifier'],
      metadata: json['metadata'] != null ? Map<String, dynamic>.from(json['metadata']) : null,
    );
  }

  MeasurementPoint copyWith({
    String? id,
    Vector3? position,
    DateTime? timestamp,
    String? label,
    MeasurementType? type,
    double? confidence,
    Map<String, double>? dimensions,
    String? parentIdentifier,
    Map<String, dynamic>? metadata,
  }) {
    return MeasurementPoint(
      id: id ?? this.id,
      position: position ?? this.position,
      timestamp: timestamp ?? this.timestamp,
      label: label ?? this.label,
      type: type ?? this.type,
      confidence: confidence ?? this.confidence,
      dimensions: dimensions ?? this.dimensions,
      parentIdentifier: parentIdentifier ?? this.parentIdentifier,
      metadata: metadata ?? this.metadata,
    );
  }
}

enum MeasurementType {
  wall,
  partition,
  door,
  window,
  opening,
  corner,
  floor,
  ceiling,
}
