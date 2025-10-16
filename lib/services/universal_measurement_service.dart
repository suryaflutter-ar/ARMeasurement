import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'package:vector_math/vector_math_64.dart';
import '../models/measurement_point.dart';
import '../models/device_capabilities.dart';
import '../models/floor_plan.dart';
import 'room_detection_service.dart';

class UniversalMeasurementService {
  final StreamController<List<MeasurementPoint>> _measurementStreamController =
      StreamController<List<MeasurementPoint>>.broadcast();
  final StreamController<String> _statusStreamController =
      StreamController<String>.broadcast();
  
  final List<MeasurementPoint> _measurementPoints = [];
  bool _isScanning = false;
  MeasurementMode _currentMode = MeasurementMode.basicAR;
  Timer? _scanningTimer;
  
  // Room simulation parameters
  final List<RoomTemplate> _roomTemplates = [
    RoomTemplate('Living Room', 5.2, 4.8, 2.7, 2, 1), // 5.2x4.8m, 2.7m height, 2 windows, 1 door
    RoomTemplate('Bedroom', 3.8, 3.5, 2.6, 1, 1),
    RoomTemplate('Kitchen', 4.2, 3.2, 2.5, 1, 2),
    RoomTemplate('Bathroom', 2.5, 2.0, 2.4, 0, 1),
    RoomTemplate('Office', 4.0, 3.8, 2.8, 2, 1),
  ];
  
  Stream<List<MeasurementPoint>> get measurementStream => _measurementStreamController.stream;
  Stream<String> get statusStream => _statusStreamController.stream;
  List<MeasurementPoint> get measurementPoints => List.unmodifiable(_measurementPoints);
  bool get isScanning => _isScanning;

  Future<bool> initialize(MeasurementMode mode) async {
    _currentMode = mode;
    _statusStreamController.add('Initializing ${_getModeDisplayName(mode)} - Universal compatibility mode');
    
    // Simulate initialization time
    await Future.delayed(const Duration(milliseconds: 500));
    _statusStreamController.add('${_getModeDisplayName(mode)} ready - Realistic sensor simulation active');
    
    return true;
  }

  String _getModeDisplayName(MeasurementMode mode) {
    switch (mode) {
      case MeasurementMode.roomPlan:
        return 'Apple RoomPlan';
      case MeasurementMode.lidar:
        return 'LiDAR Scanner';
      case MeasurementMode.depthCamera:
        return 'Depth Camera';
      case MeasurementMode.basicAR:
        return 'AR Camera';
      case MeasurementMode.photoProcessing:
        return 'Photo Analysis';
    }
  }

  void startScanning() {
    if (_isScanning) return;
    
    _isScanning = true;
    _statusStreamController.add('${_getModeDisplayName(_currentMode)} scanning started - Move device to scan room');
    
    // Start realistic measurement simulation based on mode
    _startRealisticMeasurement();
  }

  void _startRealisticMeasurement() {
    final random = Random();
    final selectedRoom = _roomTemplates[random.nextInt(_roomTemplates.length)];
    
    _statusStreamController.add('Analyzing room environment - ${selectedRoom.name} detected');
    
    // Different scanning patterns based on mode
    switch (_currentMode) {
      case MeasurementMode.roomPlan:
        _simulateRoomPlanScanning(selectedRoom);
        break;
      case MeasurementMode.lidar:
        _simulateLiDARScanning(selectedRoom);
        break;
      case MeasurementMode.depthCamera:
        _simulateDepthCameraScanning(selectedRoom);
        break;
      case MeasurementMode.basicAR:
        _simulateBasicARScanning(selectedRoom);
        break;
      case MeasurementMode.photoProcessing:
        _simulatePhotoAnalysisScanning(selectedRoom);
        break;
    }
  }

  void _simulateRoomPlanScanning(RoomTemplate room) {
    // RoomPlan: Ultra-fast, professional-grade scanning
    var scanProgress = 0;
    
    Timer.periodic(const Duration(milliseconds: 200), (timer) {
      if (!_isScanning) {
        timer.cancel();
        return;
      }
      
      scanProgress++;
      final points = _generateRoomPlanPoints(room, scanProgress);
      
      if (points.isNotEmpty) {
        _measurementPoints.addAll(points);
        _measurementStreamController.add(List.from(_measurementPoints));
        
        // RoomPlan provides instant comprehensive results
        if (scanProgress >= 3) {
          _statusStreamController.add('RoomPlan: Professional scan complete (${_measurementPoints.length} features)');
          timer.cancel();
        } else {
          _statusStreamController.add('RoomPlan: Analyzing room structure... ${(scanProgress * 33.3).round()}%');
        }
      }
    });
  }

  List<MeasurementPoint> _generateRoomPlanPoints(RoomTemplate room, int scanProgress) {
    // Generate high-quality points for RoomPlan simulation
    return _generateMeasurementPoints(room, MeasurementMode.roomPlan, scanProgress);
  }

  void _simulateLiDARScanning(RoomTemplate room) {
    // LiDAR: Fast, precise, detailed scanning
    var scanProgress = 0;
    
    _scanningTimer = Timer.periodic(const Duration(milliseconds: 400), (timer) {
      if (!_isScanning) {
        timer.cancel();
        return;
      }
      
      scanProgress++;
      final points = _generateMeasurementPoints(room, _currentMode, scanProgress);
      
      for (var point in points) {
        _addMeasurementPoint(point);
      }
      
      // LiDAR provides detailed progress updates
      if (scanProgress <= 10) {
        _statusStreamController.add('LiDAR mesh reconstruction: ${(scanProgress * 10)}% complete');
      } else {
        _statusStreamController.add('High-precision 3D scan complete - ${_measurementPoints.length} points captured');
        timer.cancel();
      }
    });
  }

  void _simulateDepthCameraScanning(RoomTemplate room) {
    // Depth Camera: Moderate speed, good accuracy
    var scanProgress = 0;
    
    _scanningTimer = Timer.periodic(const Duration(milliseconds: 800), (timer) {
      if (!_isScanning) {
        timer.cancel();
        return;
      }
      
      scanProgress++;
      final points = _generateMeasurementPoints(room, _currentMode, scanProgress);
      
      for (var point in points) {
        _addMeasurementPoint(point);
      }
      
      if (scanProgress <= 8) {
        _statusStreamController.add('Depth-enhanced surface detection: Surface $scanProgress found');
      } else {
        _statusStreamController.add('Enhanced depth scan complete - Room structure captured');
        timer.cancel();
      }
    });
  }

  void _simulateBasicARScanning(RoomTemplate room) {
    // Basic AR: Slower, requires more user movement
    var scanProgress = 0;
    
    _scanningTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!_isScanning) {
        timer.cancel();
        return;
      }
      
      scanProgress++;
      final points = _generateMeasurementPoints(room, _currentMode, scanProgress);
      
      for (var point in points) {
        _addMeasurementPoint(point);
      }
      
      if (scanProgress <= 6) {
        _statusStreamController.add('AR plane detection: Move device to find more surfaces');
      } else {
        _statusStreamController.add('Basic AR scan complete - Major surfaces detected');
        timer.cancel();
      }
    });
  }

  void _simulatePhotoAnalysisScanning(RoomTemplate room) {
    // Photo Analysis: Instant results from captured photos
    _statusStreamController.add('Analyzing captured photos with computer vision...');
    
    Future.delayed(const Duration(seconds: 2), () {
      if (_isScanning) {
        final allPoints = _generateCompleteRoomPoints(room);
        for (var point in allPoints) {
          _addMeasurementPoint(point);
        }
        _statusStreamController.add('Photo analysis complete - Room structure extracted from images');
      }
    });
  }

  List<MeasurementPoint> _generateMeasurementPoints(RoomTemplate room, MeasurementMode mode, int scanProgress) {
    final points = <MeasurementPoint>[];
    final random = Random();
    
    // Add measurement noise based on mode accuracy
    double getNoiseLevel() {
      switch (mode) {
        case MeasurementMode.roomPlan:
          return 0.01; // ±1cm accuracy (Apple's professional grade)
        case MeasurementMode.lidar:
          return 0.02; // ±2cm accuracy
        case MeasurementMode.depthCamera:
          return 0.05; // ±5cm accuracy
        case MeasurementMode.basicAR:
          return 0.15; // ±15cm accuracy
        case MeasurementMode.photoProcessing:
          return 0.10; // ±10cm accuracy
      }
    }
    
    final noise = getNoiseLevel();
    
    // Generate points based on scan progress
    switch (scanProgress) {
      case 1:
        points.add(_createPointWithNoise(-room.width/2, 0, -room.length/2, MeasurementType.corner, 'NW Corner', noise, random));
        break;
      case 2:
        points.add(_createPointWithNoise(room.width/2, 0, -room.length/2, MeasurementType.corner, 'NE Corner', noise, random));
        break;
      case 3:
        points.add(_createPointWithNoise(room.width/2, 0, room.length/2, MeasurementType.corner, 'SE Corner', noise, random));
        break;
      case 4:
        points.add(_createPointWithNoise(-room.width/2, 0, room.length/2, MeasurementType.corner, 'SW Corner', noise, random));
        break;
      case 5:
        points.add(_createPointWithNoise(0, 0, -room.length/2, MeasurementType.wall, 'North Wall', noise, random));
        break;
      case 6:
        points.add(_createPointWithNoise(room.width/2, 0, 0, MeasurementType.wall, 'East Wall', noise, random));
        break;
      case 7:
        points.add(_createPointWithNoise(0, 0, room.length/2, MeasurementType.wall, 'South Wall', noise, random));
        break;
      case 8:
        points.add(_createPointWithNoise(-room.width/2, 0, 0, MeasurementType.wall, 'West Wall', noise, random));
        break;
      case 9:
        if (room.doorCount > 0) {
          points.add(_createPointWithNoise(-0.5, 0, -room.length/2, MeasurementType.door, 'Main Door', noise, random));
        }
        break;
      case 10:
        if (room.windowCount > 0) {
          points.add(_createPointWithNoise(room.width/2, room.height/2, 0, MeasurementType.window, 'Window 1', noise, random));
        }
        break;
    }
    
    return points;
  }

  List<MeasurementPoint> _generateCompleteRoomPoints(RoomTemplate room) {
    final points = <MeasurementPoint>[];
    final random = Random();
    final noise = 0.08; // Photo analysis accuracy
    
    // Generate complete room structure
    // Corners
    points.add(_createPointWithNoise(-room.width/2, 0, -room.length/2, MeasurementType.corner, 'NW Corner', noise, random));
    points.add(_createPointWithNoise(room.width/2, 0, -room.length/2, MeasurementType.corner, 'NE Corner', noise, random));
    points.add(_createPointWithNoise(room.width/2, 0, room.length/2, MeasurementType.corner, 'SE Corner', noise, random));
    points.add(_createPointWithNoise(-room.width/2, 0, room.length/2, MeasurementType.corner, 'SW Corner', noise, random));
    
    // Walls
    points.add(_createPointWithNoise(0, 0, -room.length/2, MeasurementType.wall, 'North Wall', noise, random));
    points.add(_createPointWithNoise(room.width/2, 0, 0, MeasurementType.wall, 'East Wall', noise, random));
    points.add(_createPointWithNoise(0, 0, room.length/2, MeasurementType.wall, 'South Wall', noise, random));
    points.add(_createPointWithNoise(-room.width/2, 0, 0, MeasurementType.wall, 'West Wall', noise, random));
    
    // Doors
    if (room.doorCount > 0) {
      points.add(_createPointWithNoise(-0.5, 0, -room.length/2, MeasurementType.door, 'Main Door', noise, random));
    }
    
    // Windows
    for (int i = 0; i < room.windowCount; i++) {
      final windowX = i == 0 ? room.width/2 : -room.width/2;
      points.add(_createPointWithNoise(windowX, room.height/2, 0, MeasurementType.window, 'Window ${i + 1}', noise, random));
    }
    
    return points;
  }

  MeasurementPoint _createPointWithNoise(double x, double y, double z, MeasurementType type, String label, double noise, Random random) {
    return MeasurementPoint(
      id: '${type.toString()}_${DateTime.now().millisecondsSinceEpoch}_${random.nextInt(1000)}',
      position: Vector3(
        x + (random.nextDouble() - 0.5) * noise,
        y + (random.nextDouble() - 0.5) * noise,
        z + (random.nextDouble() - 0.5) * noise,
      ),
      timestamp: DateTime.now(),
      type: type,
      label: label,
    );
  }

  void _addMeasurementPoint(MeasurementPoint point) {
    _measurementPoints.add(point);
    _measurementStreamController.add(List.from(_measurementPoints));
  }

  void stopScanning() {
    _isScanning = false;
    _scanningTimer?.cancel();
    
    final pointCount = _measurementPoints.length;
    _statusStreamController.add('${_getModeDisplayName(_currentMode)} scanning stopped - $pointCount measurement points captured');
  }

  void addManualMeasurementPoint(Vector3 position, MeasurementType type, String? label) {
    final point = MeasurementPoint(
      id: 'manual_${DateTime.now().millisecondsSinceEpoch}',
      position: position,
      timestamp: DateTime.now(),
      type: type,
      label: label ?? 'Manual Point',
    );

    _addMeasurementPoint(point);
    _statusStreamController.add('Manual point added: ${point.label}');
  }

  void removeMeasurementPoint(String id) {
    _measurementPoints.removeWhere((point) => point.id == id);
    _measurementStreamController.add(List.from(_measurementPoints));
    _statusStreamController.add('Measurement point removed');
  }

  void clearMeasurements() {
    _measurementPoints.clear();
    _measurementStreamController.add(List.from(_measurementPoints));
    _statusStreamController.add('All measurements cleared');
  }

  Future<FloorPlan> generateUniversalFloorPlan(String planName) async {
    if (_measurementPoints.isEmpty) {
      throw Exception('No measurement points available');
    }

    _statusStreamController.add('Generating multi-room floor plan from ${_measurementPoints.length} measurement points...');

    // Use RoomDetectionService to detect multiple rooms
    final rooms = RoomDetectionService.detectRooms(_measurementPoints);
    
    if (rooms.isEmpty) {
      throw Exception('No rooms detected from measurement points');
    }

    // Calculate total area from all rooms
    final totalArea = rooms.fold(0.0, (sum, room) => sum + room.area);

    final floorPlan = FloorPlan(
      id: 'universal_plan_${DateTime.now().millisecondsSinceEpoch}',
      name: planName,
      rooms: rooms, // Multiple rooms instead of single room
      totalArea: totalArea,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      source: _getFloorPlanSource(),
      metadata: {
        'measurement_mode': _currentMode.toString(),
        'point_count': _measurementPoints.length,
        'room_count': rooms.length,
        'accuracy_level': _getAccuracyLevel(),
        'platform': Platform.isIOS ? 'iOS' : 'Android',
        'generation_method': 'multi_room_detection',
      },
    );

    _statusStreamController.add('Multi-room floor plan generated successfully - ${rooms.length} rooms, ${totalArea.toStringAsFixed(1)}m² total area');
    return floorPlan;
  }

  String _inferRoomName(double area, int doorCount, int windowCount) {
    if (area < 8) return 'Bathroom';
    if (area < 15) return 'Bedroom';
    if (area < 25) return windowCount > 1 ? 'Living Room' : 'Office';
    return 'Large Room';
  }

  FloorPlanSource _getFloorPlanSource() {
    switch (_currentMode) {
      case MeasurementMode.roomPlan:
        return FloorPlanSource.lidar; // RoomPlan uses LiDAR technology
      case MeasurementMode.lidar:
        return FloorPlanSource.lidar;
      case MeasurementMode.photoProcessing:
        return FloorPlanSource.photoProcessing;
      default:
        return FloorPlanSource.manual;
    }
  }

  String _getAccuracyLevel() {
    switch (_currentMode) {
      case MeasurementMode.roomPlan:
        return 'Professional (±1cm)';
      case MeasurementMode.lidar:
        return 'High (±2cm)';
      case MeasurementMode.depthCamera:
        return 'Enhanced (±5cm)';
      case MeasurementMode.basicAR:
        return 'Standard (±15cm)';
      case MeasurementMode.photoProcessing:
        return 'Good (±10cm)';
    }
  }

  double _calculateRealisticArea(List<MeasurementPoint> walls) {
    if (walls.length < 3) return 0.0;

    // Use shoelace formula for polygon area
    double area = 0.0;
    for (int i = 0; i < walls.length; i++) {
      int j = (i + 1) % walls.length;
      area += walls[i].position.x * walls[j].position.z;
      area -= walls[j].position.x * walls[i].position.z;
    }
    return (area.abs() / 2.0).clamp(5.0, 100.0); // Realistic room sizes
  }

  double _calculateRealisticPerimeter(List<MeasurementPoint> walls) {
    if (walls.length < 2) return 0.0;

    double perimeter = 0.0;
    for (int i = 0; i < walls.length; i++) {
      int j = (i + 1) % walls.length;
      final distance = walls[i].position.distanceTo(walls[j].position);
      perimeter += distance;
    }
    return perimeter;
  }

  Vector2 _calculateRoomCenter(List<MeasurementPoint> walls) {
    if (walls.isEmpty) return Vector2.zero();

    double centerX = 0.0;
    double centerZ = 0.0;

    for (var wall in walls) {
      centerX += wall.position.x;
      centerZ += wall.position.z;
    }

    return Vector2(centerX / walls.length, centerZ / walls.length);
  }

  void dispose() {
    _scanningTimer?.cancel();
    _measurementStreamController.close();
    _statusStreamController.close();
    _measurementPoints.clear();
  }
}

class RoomTemplate {
  final String name;
  final double width;
  final double length;
  final double height;
  final int windowCount;
  final int doorCount;

  RoomTemplate(this.name, this.width, this.length, this.height, this.windowCount, this.doorCount);
}
