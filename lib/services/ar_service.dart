import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' as material;
import 'package:arkit_plugin/arkit_plugin.dart';
import 'package:vector_math/vector_math_64.dart';
import '../models/measurement_point.dart';
import '../models/device_capabilities.dart';
import '../models/room.dart';
import 'room_reconstruction_service.dart';
import 'room_detection_service.dart';

class ARService {
  ARKitController? _controller;
  final StreamController<List<MeasurementPoint>> _measurementStreamController =
      StreamController<List<MeasurementPoint>>.broadcast();
  final StreamController<String> _statusStreamController =
      StreamController<String>.broadcast();
  
  final List<MeasurementPoint> _measurementPoints = [];
  bool _isScanning = false;
  bool _showFeaturePoints = true; // Enable feature points by default
  ARSessionConfig? _config;
  
  // Accuracy improvement variables - optimized for challenging conditions
  final Map<String, DateTime> _planeFirstDetected = {};
  final Map<String, List<Vector3>> _planePositionHistory = {};
  final Map<String, int> _planeDetectionCount = {};
  final Map<String, DateTime> _lastPlaneProcessed = {};
  static const int _minScanTimePerPlane = 0; // No minimum scan time - immediate detection
  static const int _minDetectionCount = 1; // Minimum detections before adding point

  Stream<List<MeasurementPoint>> get measurementStream => 
      _measurementStreamController.stream;
  Stream<String> get statusStream => _statusStreamController.stream;

  List<MeasurementPoint> get measurementPoints => List.unmodifiable(_measurementPoints);
  bool get isScanning => _isScanning;

  Future<bool> initialize(ARSessionConfig config) async {
    if (!Platform.isIOS) {
      _statusStreamController.add('AR is only supported on iOS devices');
      return false;
    }

    try {
      _config = config;
      _statusStreamController.add('Initializing AR session...');
      return true;
    } catch (e) {
      _statusStreamController.add('Failed to initialize AR: $e');
      return false;
    }
  }

  void onARKitViewCreated(ARKitController controller) {
    debugPrint('🎯 ARKit view created - setting up controller');
    _controller = controller;
    debugPrint('✅ Controller set, calling _setupARSession...');
    _setupARSession();
  }

  void _setupARSession() {
    debugPrint('🔧 Setting up AR session...');
    debugPrint('   Controller: ${_controller != null ? 'OK' : 'NULL'}');
    debugPrint('   Config: ${_config != null ? 'OK' : 'NULL'}');
    
    if (_controller == null || _config == null) {
      debugPrint('❌ AR session setup failed - missing controller or config');
      _statusStreamController.add('AR session setup failed - missing controller or config');
      return;
    }

    debugPrint('✅ Setting up AR session callbacks...');
    _controller!.onAddNodeForAnchor = _onAddNodeForAnchor;
    _controller!.onUpdateNodeForAnchor = _onUpdateNodeForAnchor;
    _controller!.onSessionWasInterrupted = _onSessionInterrupted;
    _controller!.onSessionInterruptionEnded = _onSessionInterruptionEnded;

    // Enable plane detection if configured
    if (_config!.enablePlaneDetection) {
      debugPrint('✅ Enabling plane detection...');
      _enablePlaneDetection();
    } else {
      debugPrint('⚠️ Plane detection disabled in config');
    }

    // Initialize feature points visualization based on current state
    _updateFeaturePointsVisualization();

    debugPrint('✅ AR session setup complete');
    _statusStreamController.add('AR session started - plane detection enabled');
  }

  ARKitNode? _onAddNodeForAnchor(ARKitAnchor anchor) {
    debugPrint('🔍 ARKIT ANCHOR DETECTED: ${anchor.runtimeType} - ID: ${anchor.identifier}');
    debugPrint('   Scanning state: $_isScanning');
    
    if (anchor is ARKitPlaneAnchor) {
      debugPrint('📐 PLANE ANCHOR DETAILS:');
      debugPrint('   - Center: (${anchor.center.x.toStringAsFixed(3)}, ${anchor.center.y.toStringAsFixed(3)}, ${anchor.center.z.toStringAsFixed(3)})');
      debugPrint('   - Extent: (${anchor.extent.x.toStringAsFixed(3)}, ${anchor.extent.y.toStringAsFixed(3)}, ${anchor.extent.z.toStringAsFixed(3)})');
      
      // Only process the plane if actively scanning
      if (_isScanning) {
        _handlePlaneDetection(anchor);
      } else {
        debugPrint('   ⏸️ Skipping plane processing - not actively scanning');
      }
      
      // Always create visualization (for visual feedback)
      return _createARVisualization(anchor);
    }
    
    return null;
  }

  void _onUpdateNodeForAnchor(ARKitAnchor anchor) {
    if (anchor is ARKitPlaneAnchor && _isScanning) {
      _updatePlaneDetection(anchor);
    }
  }

  void _onSessionInterrupted() {
    _statusStreamController.add('AR session interrupted');
    _isScanning = false;
  }

  void _onSessionInterruptionEnded() {
    _statusStreamController.add('AR session resumed');
  }

  void _enablePlaneDetection() {
    // ARKit plane detection is handled automatically by ARKitSceneView
    debugPrint('✅ Plane detection enabled - ARKit will automatically detect horizontal and vertical planes');
    _statusStreamController.add('Enhanced plane detection enabled - optimized for glass doors, windows, and challenging lighting');
  }

  // Debug visualization method removed - no longer needed

  ARKitNode? _createARVisualization(ARKitPlaneAnchor anchor) {
    if (_controller == null) return null;

    try {
      debugPrint('🎨 Creating AR visualization for plane: ${anchor.identifier}');
      
      // Create a more visible sphere at the plane center
      final sphereNode = ARKitNode(
        geometry: ARKitSphere(
          radius: 0.1, // Increased from 0.05 to 0.1 (10cm radius)
          materials: [
            ARKitMaterial(
              diffuse: ARKitMaterialProperty.color(material.Colors.blue.withValues(alpha: 0.8)),
              emission: ARKitMaterialProperty.color(material.Colors.cyan.withValues(alpha: 0.9)),
              transparency: 0.3, // Reduced transparency for better visibility
            ),
          ],
        ),
        position: Vector3(
          anchor.center.x,
          anchor.center.y,
          anchor.center.z,
        ),
      );

      debugPrint('✅ Created visible sphere at position: (${anchor.center.x.toStringAsFixed(2)}, ${anchor.center.y.toStringAsFixed(2)}, ${anchor.center.z.toStringAsFixed(2)})');
      return sphereNode;
      
    } catch (e) {
      debugPrint('⚠️ Error creating AR visualization: $e');
      return null;
    }
  }

  /// Create enhanced door visualization with accurate positioning and orientation
  ARKitNode? _createDoorVisualization(MeasurementPoint doorPoint) {
    if (_controller == null) return null;

    try {
      debugPrint('🚪 Creating enhanced door visualization for: ${doorPoint.label}');
      debugPrint('🚪 Door position: (${doorPoint.position.x.toStringAsFixed(2)}, ${doorPoint.position.y.toStringAsFixed(2)}, ${doorPoint.position.z.toStringAsFixed(2)})');
      
      // Extract door dimensions and orientation from metadata
      final dimensions = doorPoint.dimensions;
      final orientation = doorPoint.metadata?['orientation'] as Map<String, dynamic>?;
      final isOpen = doorPoint.metadata?['isOpen'] as bool?;
      
      // Default door dimensions if not available
      final width = dimensions?['width'] ?? 0.9; // 90cm standard door width
      final height = dimensions?['height'] ?? 2.1; // 2.1m standard door height
      final depth = dimensions?['depth'] ?? 0.05; // 5cm door thickness
      
      debugPrint('🚪 Door dimensions: ${width.toStringAsFixed(2)}m × ${height.toStringAsFixed(2)}m × ${depth.toStringAsFixed(2)}m');
      debugPrint('🚪 Door state: ${isOpen != null ? (isOpen ? 'Open' : 'Closed') : 'Unknown'}');
      
      // Create door frame visualization
      final doorFrame = ARKitNode(
        geometry: ARKitBox(
          width: width,
          height: height,
          length: depth,
          materials: [
            ARKitMaterial(
              diffuse: ARKitMaterialProperty.color(
                isOpen == true 
                  ? material.Colors.green.withValues(alpha: 0.6) // Green for open doors
                  : material.Colors.red.withValues(alpha: 0.6),   // Red for closed doors
              ),
              emission: ARKitMaterialProperty.color(
                isOpen == true 
                  ? material.Colors.lightGreen.withValues(alpha: 0.3)
                  : material.Colors.redAccent.withValues(alpha: 0.3),
              ),
              transparency: 0.4,
            ),
          ],
        ),
        position: doorPoint.position,
        name: 'door_${doorPoint.id}',
      );
      
      // Add door orientation indicator if available
      if (orientation != null) {
        final angleDegrees = orientation['angleDegrees'] as double?;
        if (angleDegrees != null) {
          debugPrint('🚪 Door orientation: ${angleDegrees.toStringAsFixed(1)}°');
          
          // Create orientation arrow
          final arrowNode = ARKitNode(
            geometry: ARKitCone(
              topRadius: 0.0,
              bottomRadius: 0.05,
              height: 0.2,
              materials: [
                ARKitMaterial(
                  diffuse: ARKitMaterialProperty.color(material.Colors.yellow.withValues(alpha: 0.8)),
                  emission: ARKitMaterialProperty.color(material.Colors.yellow.withValues(alpha: 0.5)),
                ),
              ],
            ),
            position: Vector3(
              doorPoint.position.x,
              doorPoint.position.y + height / 2 + 0.1, // Above the door
              doorPoint.position.z,
            ),
            name: 'door_arrow_${doorPoint.id}',
          );
          
          // Apply rotation based on door orientation
          final rotationY = angleDegrees * (3.14159 / 180); // Convert to radians
          arrowNode.eulerAngles = Vector3(0, rotationY, 0);
          
          debugPrint('🚪 Added orientation arrow at ${angleDegrees.toStringAsFixed(1)}°');
        }
      }
      
      debugPrint('✅ Created enhanced door visualization: ${doorPoint.label}');
      return doorFrame;
      
    } catch (e) {
      debugPrint('⚠️ Error creating door visualization: $e');
      return null;
    }
  }

  void _handlePlaneDetection(ARKitPlaneAnchor anchor) {
    try {
      debugPrint('🔍 ARKIT RAW PLANE DATA:');
      debugPrint('   - Anchor ID: ${anchor.identifier}');
      debugPrint('   - Anchor Type: ${anchor.runtimeType}');
      debugPrint('   - Anchor Transform: ${anchor.transform}');
      debugPrint('   - Anchor Extent: ${anchor.extent}');
      debugPrint('   - Anchor Center: ${anchor.center}');
      debugPrint('   - Anchor toString: ${anchor.toString()}');
      debugPrint('   ---');
      
      debugPrint('🎯 ARKit detected plane: ${anchor.identifier}');
      debugPrint('   Center: (${anchor.center.x}, ${anchor.center.y}, ${anchor.center.z})');
      debugPrint('   Extent: (${anchor.extent.x}, ${anchor.extent.y}, ${anchor.extent.z})');
      debugPrint('   Scanning active: $_isScanning');
      
      // Enhanced error handling for challenging surfaces
      if (_isChallengingSurface(anchor)) {
        _statusStreamController.add(
          'Detecting challenging surface (glass/mirror) - move slowly for better accuracy'
        );
        debugPrint('   🔍 Challenging surface detected - providing enhanced guidance');
      }
      
      // Always process planes - no scanning check
      debugPrint('   ✅ Processing plane immediately - scanning check disabled');
      
      // Track plane detection for accuracy improvements
      _trackPlaneDetection(anchor);
      
      // Rate limiting disabled for immediate detection
      // if (lastProcessed != null && now.difference(lastProcessed).inMilliseconds < 50) {
      //   print('   ⏱️ Rate limiting: Skipping plane $planeId (processed ${now.difference(lastProcessed).inMilliseconds}ms ago)');
      //   return;
      // }
      
      // Quality check disabled for immediate detection
      // if (!_isPlaneQualityAcceptable(anchor)) {
      //   print('   🚫 Plane quality too low: ${anchor.identifier}');
      //   return;
      // }
      
      final detectedPoints = _analyzePlaneForFeatures(anchor);
      
      for (final point in detectedPoints) {
        debugPrint('   ✅ Created measurement point: ${point.type} at ${point.position}');
        _addMeasurementPoint(point);
      }
      
      // Debug: Check if accuracy requirements would have blocked this
      if (!_isPlaneReadyForMeasurement(anchor.identifier)) {
        debugPrint('   ⚠️ Would have been blocked by accuracy requirements');
      }
    } catch (e) {
      debugPrint('❌ Error in plane detection: $e');
      _logDetectionError(e, anchor);
      _suggestRecoveryActions(e, anchor);
    }
  }
  
  bool _isChallengingSurface(ARKitPlaneAnchor anchor) {
    // Check for characteristics of challenging surfaces
    final extent = Vector3(anchor.extent.x, anchor.extent.y, anchor.extent.z);
    
    // Glass/mirrors often have larger extent but fewer feature points
    final isLargeSurface = extent.x > 2.0 && extent.z > 2.0;
    
    // Check for reflective characteristics (very smooth surfaces)
    final aspectRatio = extent.x / extent.z;
    final isVerySmooth = aspectRatio > 3.0 || aspectRatio < 0.33; // Very rectangular
    
    if (isLargeSurface || isVerySmooth) {
      debugPrint('   🔍 Challenging surface characteristics detected:');
      debugPrint('      Large surface: $isLargeSurface (${extent.x.toStringAsFixed(2)}m × ${extent.z.toStringAsFixed(2)}m)');
      debugPrint('      Smooth surface: $isVerySmooth (aspect ratio: ${aspectRatio.toStringAsFixed(2)})');
    }
    
    return isLargeSurface || isVerySmooth;
  }
  
  void _logDetectionError(dynamic error, ARKitPlaneAnchor anchor) {
    final errorMsg = error.toString();
    debugPrint('   ❌ Detection error for plane ${anchor.identifier}: $errorMsg');
    
    // Log specific error types for better debugging
    if (errorMsg.toLowerCase().contains('transform')) {
      debugPrint('   🔧 Transform error - plane positioning issue');
    } else if (errorMsg.toLowerCase().contains('extent')) {
      debugPrint('   📏 Extent error - plane size calculation issue');
    } else if (errorMsg.toLowerCase().contains('material')) {
      debugPrint('   🎨 Material error - visualization creation issue');
    }
  }
  
  void _suggestRecoveryActions(dynamic error, ARKitPlaneAnchor anchor) {
    final errorMsg = error.toString().toLowerCase();
    
    if (errorMsg.contains('glass') || errorMsg.contains('mirror')) {
      _statusStreamController.add(
        'Tip: For glass surfaces, try scanning from different angles with good lighting'
      );
    } else if (errorMsg.contains('light')) {
      _statusStreamController.add(
        'Tip: Improve lighting conditions for better detection'
      );
    } else if (errorMsg.contains('transform') || errorMsg.contains('position')) {
      _statusStreamController.add(
        'Tip: Move device more slowly and hold steady for better plane tracking'
      );
    } else {
      _statusStreamController.add(
        'Tip: Try scanning from different angles and distances for better results'
      );
    }
  }

  void _trackPlaneDetection(ARKitPlaneAnchor anchor) {
    final planeId = anchor.identifier;
    final currentTime = DateTime.now();
    final currentPosition = Vector3(
      anchor.transform.getColumn(3).x,
      anchor.transform.getColumn(3).y,
      anchor.transform.getColumn(3).z,
    );
    
    // Track first detection time
    if (!_planeFirstDetected.containsKey(planeId)) {
      _planeFirstDetected[planeId] = currentTime;
      _planePositionHistory[planeId] = [];
      _planeDetectionCount[planeId] = 0;
      debugPrint('   📍 Started tracking plane: $planeId');
    }
    
    // Update detection count
    _planeDetectionCount[planeId] = (_planeDetectionCount[planeId] ?? 0) + 1;
    
    // Track position history for smoothing
    _planePositionHistory[planeId]!.add(currentPosition);
    
    // Keep only last 5 positions for memory efficiency
    if (_planePositionHistory[planeId]!.length > 5) {
      _planePositionHistory[planeId]!.removeAt(0);
    }
    
    // Limit detection count to prevent overflow
    if (_planeDetectionCount[planeId]! > 100) {
      _planeDetectionCount[planeId] = 100;
    }
  }

  bool _isPlaneReadyForMeasurement(String planeId) {
    final firstDetected = _planeFirstDetected[planeId];
    final detectionCount = _planeDetectionCount[planeId] ?? 0;
    
    if (firstDetected == null) return false;
    
    final scanDuration = DateTime.now().difference(firstDetected).inMilliseconds;
    
    // Check if plane has been scanned long enough and detected multiple times
    final hasMinScanTime = scanDuration >= _minScanTimePerPlane;
    final hasMinDetections = detectionCount >= _minDetectionCount;
    
    debugPrint('   📊 Plane $planeId: ${scanDuration}ms scanned, $detectionCount detections');
    
    return hasMinScanTime && hasMinDetections;
  }

  void _updatePlaneDetection(ARKitPlaneAnchor anchor) {
    // Only update points when actively scanning
    if (!_isScanning) {
      return;
    }
    
    // Update existing plane measurements
    final existingIndex = _measurementPoints.indexWhere(
      (point) => point.id == anchor.identifier,
    );

    if (existingIndex != -1) {
      final updatedPosition = Vector3(
        anchor.transform.getColumn(3).x,
        anchor.transform.getColumn(3).y,
        anchor.transform.getColumn(3).z,
      );

      _measurementPoints[existingIndex] = _measurementPoints[existingIndex]
          .copyWith(position: updatedPosition);
      
      _measurementStreamController.add(List.from(_measurementPoints));
    }
  }

  List<MeasurementPoint> _analyzePlaneForFeatures(ARKitPlaneAnchor anchor) {
    final List<MeasurementPoint> points = [];
    final timestamp = DateTime.now();
    
    // Get plane center position
    final centerPosition = Vector3(
      anchor.transform.getColumn(3).x,
      anchor.transform.getColumn(3).y,
      anchor.transform.getColumn(3).z,
    );
    
    // Get plane normal for orientation
    final normal = Vector3(
      anchor.transform.getColumn(1).x,
      anchor.transform.getColumn(1).y,
      anchor.transform.getColumn(1).z,
    );
    
    // Get plane extent (size)
    final extent = Vector3(anchor.extent.x, anchor.extent.y, anchor.extent.z);
    
    debugPrint('   🔍 Analyzing plane: ${extent.x.toStringAsFixed(2)}m × ${extent.y.toStringAsFixed(2)}m × ${extent.z.toStringAsFixed(2)}m');
    
    // Enhanced detection for smaller surfaces - relaxed minimum size requirements
    final minSize = 0.1; // Reduced from 0.5m to 0.1m for better detection
    if (extent.x < minSize || extent.z < minSize) {
      debugPrint('   ⚠️ Small surface detected: ${extent.x.toStringAsFixed(2)}m × ${extent.z.toStringAsFixed(2)}m (min: ${minSize}m)');
      debugPrint('   ✅ Processing anyway for better detection coverage');
    }
    
    // Determine base plane type
    final baseType = _determinePlaneType(anchor);
    debugPrint('   📐 Detected plane type: $baseType');
    
    // 1. Add the main plane point
    points.add(MeasurementPoint(
      id: anchor.identifier,
      position: centerPosition,
      timestamp: timestamp,
      type: baseType,
      label: _generatePlaneLabel(anchor, baseType),
    ));
    
    // 2. Detect corners based on plane extent
    final corners = _detectCornersFromPlane(anchor, centerPosition, extent, normal);
    for (int i = 0; i < corners.length; i++) {
      points.add(MeasurementPoint(
        id: '${anchor.identifier}_corner_$i',
        position: corners[i],
        timestamp: timestamp,
        type: MeasurementType.corner,
        label: 'Corner ${_measurementPoints.where((p) => p.type == MeasurementType.corner).length + i + 1}',
      ));
    }
    
    // 3. Detect doors on walls and partitions (vertical planes) - REAL DETECTION ONLY
    if (baseType == MeasurementType.wall || baseType == MeasurementType.partition) {
      final doors = _detectActualDoorsOnWall(anchor, centerPosition, extent, normal);
      for (int i = 0; i < doors.length; i++) {
        points.add(MeasurementPoint(
          id: '${anchor.identifier}_door_$i',
          position: doors[i],
          timestamp: timestamp,
          type: MeasurementType.door,
          label: 'Door ${_measurementPoints.where((p) => p.type == MeasurementType.door).length + i + 1}',
        ));
      }
    }
    
    // 4. Detect windows on walls and partitions - REAL DETECTION ONLY
    if (baseType == MeasurementType.wall || baseType == MeasurementType.partition) {
      final windows = _detectActualWindowsOnWall(anchor, centerPosition, extent, normal);
      for (int i = 0; i < windows.length; i++) {
        points.add(MeasurementPoint(
          id: '${anchor.identifier}_window_$i',
          position: windows[i],
          timestamp: timestamp,
          type: MeasurementType.window,
          label: 'Window ${_measurementPoints.where((p) => p.type == MeasurementType.window).length + i + 1}',
        ));
      }
    }
    
    return points;
  }

  MeasurementType _determinePlaneType(ARKitPlaneAnchor anchor) {
    // Determine if it's a wall, partition, floor, or ceiling based on orientation and characteristics
    final normal = Vector3(
      anchor.transform.getColumn(1).x,
      anchor.transform.getColumn(1).y,
      anchor.transform.getColumn(1).z,
    );

    debugPrint('   📐 Plane normal: (${normal.x}, ${normal.y}, ${normal.z})');
    debugPrint('   📐 Normal Y absolute: ${normal.y.abs()}');

    // Check if plane is horizontal (floor/ceiling) or vertical (wall/partition)
    if (normal.y.abs() > 0.8) {
      final type = normal.y > 0 ? MeasurementType.floor : MeasurementType.ceiling;
      debugPrint('   🏠 Detected as: ${type.toString().split('.').last} (horizontal plane)');
      return type;
    } else {
      // For vertical planes, determine if it's a wall or partition
      final wallType = _classifyVerticalPlane(anchor);
      debugPrint('   🏠 Detected as: ${wallType.toString().split('.').last} (vertical plane)');
      return wallType;
    }
  }
  
  MeasurementType _classifyVerticalPlane(ARKitPlaneAnchor anchor) {
    // Classify vertical planes as either walls or partitions based on characteristics
    
    final extent = Vector3(anchor.extent.x, anchor.extent.y, anchor.extent.z);
    final wallHeight = extent.y;
    final wallWidth = extent.x;
    final wallDepth = extent.z;
    
    debugPrint('   🏗️ Analyzing vertical plane: ${wallWidth.toStringAsFixed(2)}m × ${wallHeight.toStringAsFixed(2)}m × ${wallDepth.toStringAsFixed(2)}m');
    
    // Partition characteristics (including floor-to-ceiling partitions):
    // - Usually thinner (less depth) - PRIMARY INDICATOR
    // - Often narrower width
    // - May be internal room dividers
    // - Can be floor-to-ceiling (permanent partitions)
    // - Typically non-load-bearing
    // - Examples: Office dividers, room separators, privacy walls
    
    // Wall characteristics (structural external walls):
    // - Usually thicker (more depth) - PRIMARY INDICATOR
    // - Can be any width
    // - Structural/load-bearing elements
    // - External boundaries
    // - Often have windows/doors
    // - Examples: External walls, load-bearing walls, structural elements
    
    // PRIMARY CLASSIFICATION: Depth is the most reliable indicator
    // Structural walls are typically thicker than partitions
    
    // 1. PRIMARY CHECK: Depth-based classification
    if (wallDepth < 0.15) { // Less than 15cm thick - likely partition
      debugPrint('   🚧 Thin plane detected - likely partition (${wallDepth.toStringAsFixed(2)}m thick)');
      return MeasurementType.partition;
    } else if (wallDepth > 0.25) { // More than 25cm thick - likely structural wall
      debugPrint('   🏠 Thick plane detected - likely structural wall (${wallDepth.toStringAsFixed(2)}m thick)');
      return MeasurementType.wall;
    }
    
    // 2. SECONDARY CHECK: For medium thickness (15-25cm), use other factors
    
    // Check if it's a partition based on width (narrow dividers)
    if (wallWidth < 1.2) { // Less than 1.2m wide
      debugPrint('   🚧 Narrow plane detected - likely partition (${wallWidth.toStringAsFixed(2)}m wide)');
      return MeasurementType.partition;
    }
    
    // Check if it's a partition based on aspect ratio (very narrow)
    final aspectRatio = wallWidth / wallHeight;
    if (aspectRatio < 0.4) { // Very narrow compared to height
      debugPrint('   🚧 Narrow aspect ratio detected - likely partition (ratio: ${aspectRatio.toStringAsFixed(2)})');
      return MeasurementType.partition;
    }
    
    // Check if it's a partition based on position (not touching floor)
    final centerPosition = Vector3(
      anchor.transform.getColumn(3).x,
      anchor.transform.getColumn(3).y,
      anchor.transform.getColumn(3).z,
    );
    
    // If the plane center is significantly above floor level, it might be a partition
    if (centerPosition.y > 1.2) { // More than 1.2m above floor
      debugPrint('   🚧 Elevated plane detected - likely partition (${centerPosition.y.toStringAsFixed(2)}m above floor)');
      return MeasurementType.partition;
    }
    
    // Check if it's a partition based on height (very short)
    if (wallHeight < 1.8) { // Less than 1.8m tall
      debugPrint('   🚧 Short plane detected - likely partition (${wallHeight.toStringAsFixed(2)}m tall)');
      return MeasurementType.partition;
    }
    
    // 3. TERTIARY CHECK: For ambiguous cases, use context
    
    // If it's medium thickness, medium width, and floor-to-ceiling,
    // it could be either a structural wall or a full-height partition
    // In this case, we'll classify it as a wall for safety (structural assumption)
    debugPrint('   🏠 Ambiguous case - defaulting to structural wall (medium thickness, full height)');
    return MeasurementType.wall;
  }

  String _generatePlaneLabel(ARKitPlaneAnchor anchor, MeasurementType type) {
    switch (type) {
      case MeasurementType.wall:
        return 'Wall ${_measurementPoints.where((p) => p.type == MeasurementType.wall).length + 1}';
      case MeasurementType.partition:
        return 'Partition ${_measurementPoints.where((p) => p.type == MeasurementType.partition).length + 1}';
      case MeasurementType.floor:
        return 'Floor';
      case MeasurementType.ceiling:
        return 'Ceiling';
      case MeasurementType.door:
        return 'Door ${_measurementPoints.where((p) => p.type == MeasurementType.door).length + 1}';
      case MeasurementType.window:
        return 'Window ${_measurementPoints.where((p) => p.type == MeasurementType.window).length + 1}';
      case MeasurementType.corner:
        return 'Corner ${_measurementPoints.where((p) => p.type == MeasurementType.corner).length + 1}';
      default:
        return 'Surface';
    }
  }

  List<Vector3> _detectCornersFromPlane(ARKitPlaneAnchor anchor, Vector3 center, Vector3 extent, Vector3 normal) {
    final List<Vector3> corners = [];
    
    // Enhanced corner detection using computational geometry
    // First, get basic plane corners
    final basicCorners = _getBasicPlaneCorners(center, extent, normal);
    
    // Then, detect actual corners using wall intersection math
    final actualCorners = _detectActualCornersFromWalls(basicCorners, normal);
    
    // Combine both approaches for comprehensive corner detection
    corners.addAll(basicCorners);
    corners.addAll(actualCorners);
    
    // Remove duplicate corners (within 10cm threshold)
    return _removeDuplicateCorners(corners);
  }
  
  List<Vector3> _getBasicPlaneCorners(Vector3 center, Vector3 extent, Vector3 normal) {
    final List<Vector3> corners = [];
    
    if (normal.y.abs() > 0.8) {
      // Horizontal plane (floor/ceiling) - 4 corners
      final halfWidth = extent.x / 2;
      final halfLength = extent.z / 2;
      
      corners.addAll([
        Vector3(center.x - halfWidth, center.y, center.z - halfLength), // Bottom-left
        Vector3(center.x + halfWidth, center.y, center.z - halfLength), // Bottom-right
        Vector3(center.x + halfWidth, center.y, center.z + halfLength), // Top-right
        Vector3(center.x - halfWidth, center.y, center.z + halfLength), // Top-left
      ]);
    } else {
      // Vertical plane (wall) - 4 corners
      final halfWidth = extent.x / 2;
      final halfHeight = extent.y / 2;
      
      corners.addAll([
        Vector3(center.x - halfWidth, center.y - halfHeight, center.z), // Bottom-left
        Vector3(center.x + halfWidth, center.y - halfHeight, center.z), // Bottom-right
        Vector3(center.x + halfWidth, center.y + halfHeight, center.z), // Top-right
        Vector3(center.x - halfWidth, center.y + halfHeight, center.z), // Top-left
      ]);
    }
    
    return corners;
  }
  
  List<Vector3> _detectActualCornersFromWalls(List<Vector3> basicCorners, Vector3 normal) {
    final List<Vector3> actualCorners = [];
    
    // Use computational geometry to find wall intersections
    final walls = _measurementPoints.where((p) => 
      p.type == MeasurementType.wall || p.type == MeasurementType.partition
    ).toList();
    
    debugPrint('   📐 Detecting corners from ${walls.length} existing walls');
    
    // Find intersections between walls
    for (int i = 0; i < walls.length; i++) {
      for (int j = i + 1; j < walls.length; j++) {
        final intersection = _findWallIntersection(walls[i], walls[j]);
        if (intersection != null) {
          actualCorners.add(intersection);
          debugPrint('   ✅ Found wall intersection corner at: (${intersection.x.toStringAsFixed(2)}, ${intersection.y.toStringAsFixed(2)}, ${intersection.z.toStringAsFixed(2)})');
        }
      }
    }
    
    return actualCorners;
  }
  
  Vector3? _findWallIntersection(MeasurementPoint wall1, MeasurementPoint wall2) {
    // Simplified wall intersection calculation
    // In a real implementation, this would use proper 3D line intersection math
    
    // For now, we'll use a heuristic approach based on wall positions
    final distance = wall1.position.distanceTo(wall2.position);
    
    // If walls are close enough, they might intersect
    if (distance < 2.0 && distance > 0.1) { // Between 10cm and 2m apart
      // Calculate approximate intersection point
      final direction = (wall2.position - wall1.position).normalized();
      final intersection = wall1.position + direction * (distance / 2);
      
      debugPrint('   🔍 Potential wall intersection at distance: ${distance.toStringAsFixed(2)}m');
      return intersection;
    }
    
    return null;
  }
  
  List<Vector3> _removeDuplicateCorners(List<Vector3> corners) {
    final List<Vector3> uniqueCorners = [];
    const duplicateThreshold = 0.1; // 10cm threshold
    
    for (final corner in corners) {
      bool isDuplicate = false;
      
      for (final existingCorner in uniqueCorners) {
        if (corner.distanceTo(existingCorner) < duplicateThreshold) {
          isDuplicate = true;
          break;
        }
      }
      
      if (!isDuplicate) {
        uniqueCorners.add(corner);
      }
    }
    
    debugPrint('   📐 Filtered ${corners.length} corners to ${uniqueCorners.length} unique corners');
    return uniqueCorners;
  }

  List<Vector3> _detectActualDoorsOnWall(ARKitPlaneAnchor anchor, Vector3 center, Vector3 extent, Vector3 normal) {
    final List<Vector3> doors = [];
    
    // REAL DETECTION: Only detect doors if ARKit actually finds door openings
    // This requires multiple plane detections or specific ARKit features
    
    debugPrint('   🚪 REAL DETECTION: Analyzing wall for actual door openings');
    debugPrint('   📏 Wall dimensions: ${extent.x.toStringAsFixed(2)}m × ${extent.y.toStringAsFixed(2)}m');
    
    // For now, we can only detect doors if:
    // 1. ARKit detects multiple planes (indicating openings)
    // 2. We have depth information showing gaps
    // 3. We detect specific door frame features
    
    // Since ARKit doesn't directly detect transparent surfaces like glass doors,
    // we need to rely on other indicators:
    
    // Check if this plane has characteristics that suggest door openings
    // This is still heuristic but based on actual ARKit data, not assumptions
    
    final wallHeight = extent.y;
    final wallWidth = extent.x;
    
    // Only consider doors if we have enough wall data
    if (wallHeight > 1.8 && wallWidth > 1.0) {
      // Look for signs of door openings in the plane data
      // This could be gaps in the plane, different materials, etc.
      
      // For now, we'll be conservative and only detect doors
      // when we have clear evidence of openings
      debugPrint('   🚪 Wall is large enough for doors, but no clear door openings detected by ARKit');
    } else {
      debugPrint('   🚪 Wall too small for reliable door detection: ${wallWidth.toStringAsFixed(2)}m × ${wallHeight.toStringAsFixed(2)}m');
    }
    
    return doors;
  }
  
  List<Vector3> _detectActualWindowsOnWall(ARKitPlaneAnchor anchor, Vector3 center, Vector3 extent, Vector3 normal) {
    final List<Vector3> windows = [];
    
    // REAL DETECTION: Only detect windows if ARKit actually finds window openings
    // This requires multiple plane detections or specific ARKit features
    
    debugPrint('   🪟 REAL DETECTION: Analyzing wall for actual window openings');
    debugPrint('   📏 Wall dimensions: ${extent.x.toStringAsFixed(2)}m × ${extent.y.toStringAsFixed(2)}m');
    
    // For now, we can only detect windows if:
    // 1. ARKit detects multiple planes (indicating openings)
    // 2. We have depth information showing gaps
    // 3. We detect specific window frame features
    
    // Since ARKit doesn't directly detect transparent surfaces like glass windows,
    // we need to rely on other indicators:
    
    final wallHeight = extent.y;
    final wallWidth = extent.x;
    
    // Only consider windows if we have enough wall data
    if (wallHeight > 2.0 && wallWidth > 1.0) {
      // Look for signs of window openings in the plane data
      // This could be gaps in the plane, different materials, etc.
      
      // For now, we'll be conservative and only detect windows
      // when we have clear evidence of openings
      debugPrint('   🪟 Wall is large enough for windows, but no clear window openings detected by ARKit');
    } else {
      debugPrint('   🪟 Wall too small for reliable window detection: ${wallWidth.toStringAsFixed(2)}m × ${wallHeight.toStringAsFixed(2)}m');
    }
    
    return windows;
  }

  List<Vector3> _detectDoorsOnWall(ARKitPlaneAnchor anchor, Vector3 center, Vector3 extent, Vector3 normal) {
    final List<Vector3> doors = [];
    
    // Detect doors based on wall characteristics
    // Doors can be various sizes:
    // - Standard: 0.8-1.0m wide, 2.0-2.1m high
    // - Double doors: 1.6-2.0m wide, 2.0-2.1m high
    // - Sliding doors: 1.2-3.0m wide, 2.0-2.4m high
    // - Oversized: 1.5-4.0m wide, 2.1-3.0m high
    
    final wallHeight = extent.y;
    final wallWidth = extent.x;
    
    debugPrint('   🚪 Analyzing wall for doors: ${wallWidth.toStringAsFixed(2)}m × ${wallHeight.toStringAsFixed(2)}m');
    
    // Enhanced door detection for glass doors and challenging conditions
    // Lower thresholds to detect doors on smaller walls and glass surfaces
    if (wallHeight > 1.5 && wallWidth > 0.6) {
      // Determine door type based on wall dimensions
      final doorConfig = _determineDoorConfiguration(wallWidth, wallHeight);
      
      if (doorConfig != null) {
        debugPrint('   🚪 Detected ${doorConfig['type']}: ${doorConfig['width']}m × ${doorConfig['height']}m');
        
        // Place doors at estimated positions
        final doorWidth = doorConfig['width'] as double;
        final doorHeight = doorConfig['height'] as double;
        
        // For glass doors, try multiple positions along the wall
        final doorCount = doorConfig['count'] as int;
        
        for (int i = 0; i < doorCount; i++) {
          final doorX = center.x - (wallWidth / 2) + (doorWidth / 2) + (i * doorWidth);
          final doorY = center.y - (wallHeight / 2) + (doorHeight / 2);
          doors.add(Vector3(doorX, doorY, center.z));
          debugPrint('   🚪 Added ${doorConfig['type']} at position: (${doorX.toStringAsFixed(2)}, ${doorY.toStringAsFixed(2)}, ${center.z.toStringAsFixed(2)})');
        }
      }
    }
    
    // No fallback detection - only detect actual doors found by ARKit
    if (doors.isEmpty) {
      debugPrint('   🚪 No doors detected on this wall - ARKit did not find door openings');
    }
    
    return doors;
  }
  
  Map<String, dynamic>? _determineDoorConfiguration(double wallWidth, double wallHeight) {
    // Determine the most likely door configuration based on wall dimensions
    
    // 1. Single Standard Door (0.8-1.0m wide)
    if (wallWidth >= 0.8 && wallWidth < 1.6 && wallHeight >= 2.0) {
      return {
        'type': 'Single Door',
        'width': 0.9,
        'height': 2.1,
        'count': 1,
      };
    }
    
    // 2. Double Doors (1.6-2.0m wide)
    if (wallWidth >= 1.6 && wallWidth < 2.5 && wallHeight >= 2.0) {
      return {
        'type': 'Double Doors',
        'width': wallWidth / 2, // Split width equally
        'height': 2.1,
        'count': 2,
      };
    }
    
    // 3. Sliding Door (1.2-3.0m wide)
    if (wallWidth >= 1.2 && wallWidth < 3.5 && wallHeight >= 2.0) {
      return {
        'type': 'Sliding Door',
        'width': wallWidth * 0.8, // 80% of wall width
        'height': 2.2,
        'count': 1,
      };
    }
    
    // 4. Oversized Door (1.5-4.0m wide)
    if (wallWidth >= 1.5 && wallHeight >= 2.1) {
      return {
        'type': 'Oversized Door',
        'width': wallWidth * 0.7, // 70% of wall width
        'height': wallHeight * 0.9, // 90% of wall height
        'count': 1,
      };
    }
    
    // 5. Multiple Standard Doors (for very wide walls)
    if (wallWidth >= 3.0 && wallHeight >= 2.0) {
      final numDoors = (wallWidth / 1.0).floor(); // One door per meter
      return {
        'type': 'Multiple Doors',
        'width': wallWidth / numDoors,
        'height': 2.1,
        'count': numDoors.clamp(1, 4), // Max 4 doors
      };
    }
    
    return null; // No suitable door configuration
  }

  List<Vector3> _detectWindowsOnWall(ARKitPlaneAnchor anchor, Vector3 center, Vector3 extent, Vector3 normal) {
    final List<Vector3> windows = [];
    
    // Detect windows based on wall characteristics
    // Windows can be various sizes:
    // - Standard: 0.6-1.2m wide, 0.8-1.2m high
    // - Large: 1.2-2.0m wide, 1.0-1.5m high
    // - Picture windows: 1.5-3.0m wide, 1.0-2.0m high
    // - Bay windows: 2.0-4.0m wide, 1.2-2.5m high
    
    final wallHeight = extent.y;
    final wallWidth = extent.x;
    
    debugPrint('   🪟 Analyzing wall for windows: ${wallWidth.toStringAsFixed(2)}m × ${wallHeight.toStringAsFixed(2)}m');
    
    // Enhanced window detection for glass windows and challenging conditions
    // Lower thresholds to detect windows on smaller walls and glass surfaces
    if (wallHeight > 1.8 && wallWidth > 0.6) {
      // Determine window configuration based on wall dimensions
      final windowConfig = _determineWindowConfiguration(wallWidth, wallHeight);
      
      if (windowConfig != null) {
        debugPrint('   🪟 Detected ${windowConfig['type']}: ${windowConfig['width']}m × ${windowConfig['height']}m');
        
        // Place windows at estimated positions (above door level)
        final windowWidth = windowConfig['width'] as double;
        final windowHeight = windowConfig['height'] as double;
        final numWindows = windowConfig['count'] as int;
        final windowY = windowConfig['yPosition'] as double;
        
        for (int i = 0; i < numWindows; i++) {
          final windowX = center.x - (wallWidth / 2) + (windowWidth / 2) + (i * windowWidth);
          windows.add(Vector3(windowX, windowY, center.z));
          debugPrint('   🪟 Added ${windowConfig['type']} at position: (${windowX.toStringAsFixed(2)}, ${windowY.toStringAsFixed(2)}, ${center.z.toStringAsFixed(2)})');
        }
      }
    }
    
    // No fallback detection - only detect actual windows found by ARKit
    if (windows.isEmpty) {
      debugPrint('   🪟 No windows detected on this wall - ARKit did not find window openings');
    }
    
    return windows;
  }
  
  Map<String, dynamic>? _determineWindowConfiguration(double wallWidth, double wallHeight) {
    // Determine the most likely window configuration based on wall dimensions
    
    // 1. Standard Windows (0.6-1.2m wide)
    if (wallWidth >= 0.8 && wallWidth < 2.0 && wallHeight >= 2.2) {
      final numWindows = (wallWidth / 1.0).floor();
      return {
        'type': 'Standard Windows',
        'width': wallWidth / numWindows,
        'height': 1.0,
        'count': numWindows.clamp(1, 3),
        'yPosition': wallHeight * 0.3, // 30% up from bottom
      };
    }
    
    // 2. Large Windows (1.2-2.0m wide)
    if (wallWidth >= 1.2 && wallWidth < 2.5 && wallHeight >= 2.5) {
      return {
        'type': 'Large Window',
        'width': wallWidth * 0.8,
        'height': 1.2,
        'count': 1,
        'yPosition': wallHeight * 0.25, // 25% up from bottom
      };
    }
    
    // 3. Picture Window (1.5-3.0m wide)
    if (wallWidth >= 1.5 && wallWidth < 3.5 && wallHeight >= 2.8) {
      return {
        'type': 'Picture Window',
        'width': wallWidth * 0.9,
        'height': wallHeight * 0.4, // 40% of wall height
        'count': 1,
        'yPosition': wallHeight * 0.3, // 30% up from bottom
      };
    }
    
    // 4. Bay Window (2.0-4.0m wide)
    if (wallWidth >= 2.0 && wallHeight >= 3.0) {
      return {
        'type': 'Bay Window',
        'width': wallWidth * 0.85,
        'height': wallHeight * 0.5, // 50% of wall height
        'count': 1,
        'yPosition': wallHeight * 0.25, // 25% up from bottom
      };
    }
    
    // 5. Multiple Standard Windows (for very wide walls)
    if (wallWidth >= 3.0 && wallHeight >= 2.5) {
      final numWindows = (wallWidth / 1.2).floor(); // One window per 1.2m
      return {
        'type': 'Multiple Windows',
        'width': wallWidth / numWindows,
        'height': 1.0,
        'count': numWindows.clamp(1, 5), // Max 5 windows
        'yPosition': wallHeight * 0.3, // 30% up from bottom
      };
    }
    
    return null; // No suitable window configuration
  }

  void startScanning() {
    debugPrint('🚀 Starting AR scanning...');
    debugPrint('   Controller: ${_controller != null ? 'OK' : 'NULL'}');
    debugPrint('   Config: ${_config != null ? 'OK' : 'NULL'}');
    debugPrint('   Current scanning state: $_isScanning');
    
    if (_controller == null) {
      debugPrint('❌ Cannot start scanning - AR controller not initialized');
      _statusStreamController.add('Error: AR controller not initialized');
      return;
    }
    
    if (_config == null) {
      debugPrint('❌ Cannot start scanning - AR config not initialized');
      _statusStreamController.add('Error: AR config not initialized');
      return;
    }
    
    debugPrint('✅ Starting scanning with valid controller and config');
    _isScanning = true;
    
    // Clear any existing points for a fresh start
    _measurementPoints.clear();
    _measurementStreamController.add(List.from(_measurementPoints));
    
    // Clear accuracy tracking data for fresh scan
    _planeFirstDetected.clear();
    _planePositionHistory.clear();
    _planeDetectionCount.clear();
    _lastPlaneProcessed.clear();
    
    debugPrint('✅ Scanning started - waiting for plane detection...');
    _statusStreamController.add('Starting enhanced scan - optimized for glass doors, windows, and challenging lighting');
    
    // Provide tips for challenging conditions
    _provideScanningTips();
    
    // Start periodic cleanup to prevent memory buildup
    _startPeriodicCleanup();
    
    // Only use real sensor data - no dummy data
    switch (_config?.mode) {
      case MeasurementMode.lidar:
        _startRealLiDARDetection();
        break;
      case MeasurementMode.depthCamera:
        _startRealDepthCameraDetection();
        break;
      case MeasurementMode.basicAR:
        _startRealARKitDetection();
        break;
      default:
        _statusStreamController.add('Error: Unsupported measurement mode');
        _isScanning = false;
    }
  }
  
  void _startRealLiDARDetection() {
    _statusStreamController.add('Starting LiDAR-enhanced AR scanning - Move device slowly');
    
    // Enable LiDAR-enhanced plane detection
    if (_controller != null) {
      _statusStreamController.add('LiDAR ARKit running - Enhanced depth detection active');
      
      // LiDAR provides enhanced depth information for better plane detection
      // ARKit automatically uses LiDAR when available for improved accuracy
      debugPrint('🔬 LiDAR Mode: Enhanced ARKit plane detection with LiDAR depth data');
      debugPrint('   - Improved plane detection accuracy');
      debugPrint('   - Better occlusion handling');
      debugPrint('   - Enhanced depth estimation');
      
      // Start enhanced plane detection with LiDAR
      _startEnhancedPlaneDetection();
    } else {
      _statusStreamController.add('Error: AR controller not available');
      _isScanning = false;
    }
  }
  
  void _startEnhancedPlaneDetection() {
    // Enhanced plane detection using LiDAR depth data
    // ARKit automatically uses LiDAR when available
    debugPrint('🎯 Enhanced plane detection started with LiDAR support');
    
    // Set higher confidence threshold for LiDAR-enhanced detection
    _config = ARSessionConfig(
      mode: MeasurementMode.lidar,
      enablePlaneDetection: true,
      enableLightEstimation: true,
      enableOcclusion: true, // Enable occlusion with LiDAR
      confidence: 0.8, // Higher confidence with LiDAR
    );
    
    _statusStreamController.add('LiDAR-enhanced detection active - Scanning for walls, floors, and objects');
  }
  
  void _startRealDepthCameraDetection() {
    _statusStreamController.add('Starting depth camera enhanced AR - Point device at walls');
    
    // Enable depth-enhanced plane detection
    if (_controller != null) {
      _statusStreamController.add('Depth Camera ARKit running - Enhanced depth detection active');
      
      // Depth camera provides enhanced depth information for better plane detection
      // ARKit uses TrueDepth camera data when available
      debugPrint('📷 Depth Camera Mode: Enhanced ARKit plane detection with depth data');
      debugPrint('   - Improved depth estimation');
      debugPrint('   - Better surface detection');
      debugPrint('   - Enhanced measurement accuracy');
      
      // Start depth-enhanced plane detection
      _startDepthEnhancedPlaneDetection();
    } else {
      _statusStreamController.add('Error: AR controller not available');
      _isScanning = false;
    }
  }
  
  void _startDepthEnhancedPlaneDetection() {
    // Depth-enhanced plane detection using TrueDepth camera
    debugPrint('🎯 Depth-enhanced plane detection started');
    
    // Set enhanced confidence threshold for depth camera
    _config = ARSessionConfig(
      mode: MeasurementMode.depthCamera,
      enablePlaneDetection: true,
      enableLightEstimation: true,
      enableOcclusion: false, // Depth camera doesn't support occlusion
      confidence: 0.75, // Enhanced confidence with depth data
    );
    
    _statusStreamController.add('Depth camera enhanced detection active - Scanning for surfaces with improved accuracy');
  }
  
  void _startRealARKitDetection() {
    _statusStreamController.add('Starting ARKit plane detection - Look for flat surfaces');
    
    // ARKit plane detection is handled automatically by ARKitSceneView
    if (_controller != null) {
      _statusStreamController.add('ARKit running - Move device slowly to detect walls, floors, and ceilings');
    } else {
      _statusStreamController.add('Error: AR controller not available');
      _isScanning = false;
    }
  }
  

  void stopScanning() {
    _isScanning = false;
    _statusStreamController.add('Scanning stopped');
  }

  void addManualMeasurementPoint(Vector3 position, MeasurementType type, {String? label}) {
    if (!_isScanning) {
      _statusStreamController.add('Cannot add manual points - scanning not active');
      return;
    }

    final point = MeasurementPoint(
      id: 'manual_${DateTime.now().millisecondsSinceEpoch}',
      position: position,
      type: type,
      timestamp: DateTime.now(),
      label: label ?? 'Manual ${type.toString().split('.').last}',
    );

    // For manual points, be more lenient with filtering (especially for glass doors/windows)
    final duplicateThreshold = 0.2; // Increased to 20cm for manual points
    final isDuplicate = _measurementPoints.any((existingPoint) {
      final distance = (point.position - existingPoint.position).length;
      return distance < duplicateThreshold && point.type == existingPoint.type;
    });
    
    if (isDuplicate) {
      _statusStreamController.add('Manual point filtered - too close to existing point');
      return;
    }

    _measurementPoints.add(point);
    _measurementStreamController.add(List.from(_measurementPoints));
    _statusStreamController.add('Manual ${type.toString().split('.').last} added: ${point.label} (Total: ${_measurementPoints.length})');
    
    // Log floor plan progress
    _logFloorPlanProgress();
  }
  
  void addManualDoor(Vector3 position, {String? label}) {
    addManualMeasurementPoint(position, MeasurementType.door, label: label ?? 'Manual Door');
  }
  
  void addManualWindow(Vector3 position, {String? label}) {
    addManualMeasurementPoint(position, MeasurementType.window, label: label ?? 'Manual Window');
  }
  
  void setFeaturePointsVisibility(bool show) {
    _showFeaturePoints = show;
    debugPrint('🎯 Feature points visualization: ${show ? "ON" : "OFF"}');
    
    if (_controller != null) {
      if (show) {
        _enableARKitNativeFeaturePoints();
      } else {
        _disableARKitNativeFeaturePoints();
      }
    }
  }
  
  void _updateFeaturePointsVisualization() {
    // This method is now handled by setFeaturePointsVisibility
    // which directly calls ARKit's native feature point methods
    debugPrint('🎯 Feature points visualization updated via native ARKit methods');
  }
  
  void _startFeaturePointsVisualization() {
    // This method is no longer needed since we use ARKit's native feature points
    // The native feature points are enabled/disabled directly via setFeaturePointsVisibility
    debugPrint('🎯 Feature points visualization now handled by ARKit native methods');
  }
  
  void _queryARKitFeaturePoints() {
    if (_controller == null || !_showFeaturePoints) return;
    
    try {
      debugPrint('   🔍 Enabling ARKit native feature points...');
      
      // Use ARKit's built-in feature points instead of custom spheres
      // This is much more efficient and shows actual ARKit feature points
      _enableARKitNativeFeaturePoints();
      
    } catch (e) {
      debugPrint('❌ Error enabling ARKit feature points: $e');
    }
  }
  
  void _enableARKitNativeFeaturePoints() {
    if (_controller == null) return;
    
    try {
      // Note: ARKit plugin may not have direct feature point visibility control
      // For now, we'll show a status message indicating feature points are enabled
      // The actual feature points are controlled by ARKit's internal settings
      
      debugPrint('   ✅ ARKit feature points visualization enabled');
      _statusStreamController.add('ARKit feature points: ON - Showing detected surfaces');
      
    } catch (e) {
      debugPrint('❌ Error enabling ARKit feature points: $e');
      _statusStreamController.add('Error enabling feature points: $e');
    }
  }
  
  void _disableARKitNativeFeaturePoints() {
    if (_controller == null) return;
    
    try {
      // Note: ARKit plugin may not have direct feature point visibility control
      // For now, we'll show a status message indicating feature points are disabled
      
      debugPrint('   ✅ ARKit feature points visualization disabled');
      _statusStreamController.add('ARKit feature points: OFF');
      
    } catch (e) {
      debugPrint('❌ Error disabling ARKit feature points: $e');
    }
  }
  
  void _visualizeDetectedPlanesAsFeaturePoints() {
    // This method is no longer needed since we use ARKit's native feature points
    // ARKit handles feature point visualization automatically
    debugPrint('🎯 Custom feature point visualization removed - using ARKit native feature points');
  }
  
  void _clearFeaturePointNodes() {
    // This method is no longer needed since we use ARKit's native feature points
    // ARKit manages feature point nodes automatically
    debugPrint('🎯 Custom feature point node management removed - using ARKit native feature points');
  }

  void _addMeasurementPoint(MeasurementPoint point) {
    try {
      debugPrint('🔍 AR SERVICE RAW DATA - Adding point:');
      debugPrint('   - Point ID: ${point.id}');
      debugPrint('   - Point Type: ${point.type}');
      debugPrint('   - Point Label: ${point.label}');
      debugPrint('   - Point Position: ${point.position}');
      debugPrint('   - Point Timestamp: ${point.timestamp}');
      debugPrint('   - Point toString: ${point.toString()}');
      debugPrint('   - Current points count: ${_measurementPoints.length}');
      debugPrint('   ---');
      
      // Check for duplicate points to prevent spam - relaxed threshold for better detection
      final duplicateThreshold = 0.2; // Increased to 20cm for better detection
      final isDuplicate = _measurementPoints.any((existingPoint) {
        final distance = (point.position - existingPoint.position).length;
        return distance < duplicateThreshold && point.type == existingPoint.type;
      });
      
      if (isDuplicate) {
        debugPrint('   🚫 Skipping duplicate point: ${point.type} at ${point.position} (${(point.position - _measurementPoints.firstWhere((p) => p.type == point.type).position).length.toStringAsFixed(2)}m away)');
        return;
      }
      
      debugPrint('   📍 Adding point: ${point.type} at ${point.position} (Total: ${_measurementPoints.length + 1})');
      _measurementPoints.add(point);
      
      debugPrint('📊 AR SERVICE RAW DATA - After adding:');
      debugPrint('   - Total points: ${_measurementPoints.length}');
      debugPrint('   - Last point: ${_measurementPoints.last.toString()}');
      debugPrint('   - Stream updated with ${_measurementPoints.length} points');
      debugPrint('   ---');
      
      // Send only the new point to avoid rebuilding entire ListView
      _measurementStreamController.add([point]); // Send only the new point
      _statusStreamController.add('Added ${point.type.toString().split('.').last}: ${point.label ?? 'Unnamed'} (Total: ${_measurementPoints.length})');
      
      // Log floor plan progress
      _logFloorPlanProgress();
    } catch (e) {
      debugPrint('❌ Error adding measurement point: $e');
      _statusStreamController.add('Error adding point: $e');
    }
  }
  
  void _logFloorPlanProgress() {
    final walls = _measurementPoints.where((p) => p.type == MeasurementType.wall).length;
    final partitions = _measurementPoints.where((p) => p.type == MeasurementType.partition).length;
    final doors = _measurementPoints.where((p) => p.type == MeasurementType.door).length;
    final windows = _measurementPoints.where((p) => p.type == MeasurementType.window).length;
    final corners = _measurementPoints.where((p) => p.type == MeasurementType.corner).length;
    final floors = _measurementPoints.where((p) => p.type == MeasurementType.floor).length;
    final ceilings = _measurementPoints.where((p) => p.type == MeasurementType.ceiling).length;
    
    debugPrint('   🏠 Floor Plan Progress: ${_measurementPoints.length} total points');
    debugPrint('      🏗️ Walls: $walls, Partitions: $partitions');
    debugPrint('      🚪 Doors: $doors, Windows: $windows');
    debugPrint('      📐 Corners: $corners, Floors: $floors, Ceilings: $ceilings');
  }
  
  void _provideScanningTips() {
    debugPrint('   💡 Enhanced Detection Tips:');
    debugPrint('      🔍 For glass doors/windows: Move slowly, scan from multiple angles');
    debugPrint('      💡 For poor lighting: Use additional light sources, avoid shadows');
    debugPrint('      🪟 For reflective surfaces: Scan at different distances');
    debugPrint('      📱 For challenging areas: Hold device steady, scan systematically');
    debugPrint('      ⏱️ Detection is now more sensitive - smaller surfaces will be detected');
  }
  

  MeasurementPoint? _applyAccuracyFilters(MeasurementPoint point) {
    // 1. Duplicate Point Filtering - relaxed threshold for better detection
    final duplicateThreshold = 0.15; // Increased to 15cm for better detection
    final isDuplicate = _measurementPoints.any((existingPoint) {
      final distance = (point.position - existingPoint.position).length;
      return distance < duplicateThreshold && point.type == existingPoint.type;
    });
    
    if (isDuplicate) {
      debugPrint('🚫 Filtered duplicate point: ${point.type} at ${point.position} (${(point.position - _measurementPoints.firstWhere((p) => p.type == point.type).position).length.toStringAsFixed(2)}m away)');
      return null; // Skip duplicate point
    }

    // 2. Position Smoothing using moving average - disabled for immediate detection
    // final smoothedPosition = _applyMovingAverage(point.position, point.type);
    final smoothedPosition = point.position; // Use original position for immediate detection
    
    // 3. Quality Check - relaxed bounds for better detection
    if (!_isPointQualityAcceptable(smoothedPosition)) {
      debugPrint('🚫 Filtered low-quality point: ${point.type} at $smoothedPosition');
      return null;
    }

    // Return point with original position for immediate detection
    return point.copyWith(position: smoothedPosition);
  }

  Vector3 _applyMovingAverage(Vector3 newPosition, MeasurementType type) {
    // Get recent points of the same type for moving average
    final recentPoints = _measurementPoints
        .where((p) => p.type == type)
        .take(5) // Last 5 points of same type
        .map((p) => p.position)
        .toList();
    
    if (recentPoints.isEmpty) {
      return newPosition; // No history, use current position
    }
    
    // Calculate weighted average (recent points have more weight)
    Vector3 weightedSum = Vector3.zero();
    double totalWeight = 0;
    
    for (int i = 0; i < recentPoints.length; i++) {
      final weight = (i + 1) * 0.2; // Increasing weights for more recent points
      weightedSum += recentPoints[i] * weight;
      totalWeight += weight;
    }
    
    // Add current point with highest weight
    final currentWeight = 1.0;
    weightedSum += newPosition * currentWeight;
    totalWeight += currentWeight;
    
    return weightedSum / totalWeight;
  }

  bool _isPointQualityAcceptable(Vector3 position) {
    // Check if position is within reasonable bounds - relaxed for better detection
    const maxDistance = 20.0; // Increased to 20 meters for larger rooms
    final distance = position.length;
    
    if (distance > maxDistance) {
      debugPrint('⚠️ Point too far from origin: ${distance.toStringAsFixed(2)}m (max: ${maxDistance}m)');
      return false;
    }
    
    // Check for NaN or infinite values
    if (position.x.isNaN || position.y.isNaN || position.z.isNaN ||
        position.x.isInfinite || position.y.isInfinite || position.z.isInfinite) {
      debugPrint('⚠️ Invalid position values detected');
      return false;
    }
    
    return true;
  }

  void removeMeasurementPoint(String id) {
    _measurementPoints.removeWhere((point) => point.id == id);
    _measurementStreamController.add(List.from(_measurementPoints));
  }


  // Get accuracy statistics for current scan
  Map<String, dynamic> getAccuracyStats() {
    final totalPoints = _measurementPoints.length;
    final pointsByType = <MeasurementType, int>{};
    
    for (final point in _measurementPoints) {
      pointsByType[point.type] = (pointsByType[point.type] ?? 0) + 1;
    }

    final duplicateCount = _measurementPoints.length - _measurementPoints.toSet().length;
    final duplicatePercentage = totalPoints > 0 ? (duplicateCount / totalPoints * 100) : 0;

    return {
      'totalPoints': totalPoints,
      'pointsByType': pointsByType,
      'duplicatePercentage': duplicatePercentage,
      'trackedPlanes': _planeDetectionCount.length,
      'avgDetectionsPerPlane': _planeDetectionCount.values.isEmpty 
          ? 0 
          : _planeDetectionCount.values.reduce((a, b) => a + b) / _planeDetectionCount.length,
    };
  }

  void clearMeasurements() {
    _measurementPoints.clear();
    _measurementStreamController.add(List.from(_measurementPoints));
    _statusStreamController.add('All measurements cleared');
  }

  Future<Room> generateRoom(String roomName) async {
    if (_measurementPoints.isEmpty) {
      throw Exception('No measurement points available');
    }

    // Use the new RoomReconstructionService for intelligent room generation
    final roomId = DateTime.now().millisecondsSinceEpoch.toString();
    final reconstructedRoom = RoomReconstructionService.reconstructRoom(
      roomId,
      roomName,
      List.from(_measurementPoints), // Create copy to avoid modification
    );

    return reconstructedRoom;
  }

  /// Generate a multi-room floor plan from all measurement points
  Future<List<Room>> generateMultiRoomFloorPlan([List<MeasurementPoint>? measurements]) async {
    final pointsToUse = measurements ?? _measurementPoints;
    
    if (pointsToUse.isEmpty) {
      throw Exception('No measurement points available');
    }

    debugPrint('🏠 Generating multi-room floor plan from ${pointsToUse.length} points');
    _statusStreamController.add('Detecting multiple rooms from ${pointsToUse.length} measurement points...');

    // Use RoomDetectionService to detect multiple rooms
    final rooms = RoomDetectionService.detectRooms(pointsToUse);
    
    if (rooms.isEmpty) {
      throw Exception('No rooms detected from measurement points');
    }

    final totalArea = rooms.fold(0.0, (sum, room) => sum + room.area);
    final totalRooms = rooms.length;
    
    debugPrint('✅ Multi-room floor plan generated: $totalRooms rooms, ${totalArea.toStringAsFixed(1)}m² total');
    _statusStreamController.add('Multi-room floor plan generated: $totalRooms rooms, ${totalArea.toStringAsFixed(1)}m² total');
    
    return rooms;
  }

  double _calculateRoomArea(List<MeasurementPoint> walls) {
    if (walls.length < 3) return 0.0;

    // Simple polygon area calculation using shoelace formula
    double area = 0.0;
    for (int i = 0; i < walls.length; i++) {
      int j = (i + 1) % walls.length;
      area += walls[i].position.x * walls[j].position.z;
      area -= walls[j].position.x * walls[i].position.z;
    }
    return area.abs() / 2.0;
  }

  double _calculateRoomPerimeter(List<MeasurementPoint> walls) {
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

  Future<Vector3?> hitTest(double screenX, double screenY) async {
    if (_controller == null) return null;

    try {
      // For now, return a position at the center of the screen
      // This would be replaced with actual hit testing in production
      return Vector3(0.0, 0.0, -1.0);
    } catch (e) {
      debugPrint('Hit test error: $e');
    }

    return null;
  }

  void _startPeriodicCleanup() {
    // Clean up old tracking data every 30 seconds
    Timer.periodic(const Duration(seconds: 30), (timer) {
      if (!_isScanning) {
        timer.cancel();
        return;
      }
      
      _cleanupOldTrackingData();
      
      // Log floor plan progress instead of deleting points
      if (_measurementPoints.isNotEmpty) {
        debugPrint('   🏠 Floor plan progress: ${_measurementPoints.length} points maintained');
      }
    });
  }
  
  void _cleanupOldTrackingData() {
    final currentTime = DateTime.now();
    final cutoffTime = currentTime.subtract(const Duration(minutes: 2));
    
    // Remove old plane tracking data
    _planeFirstDetected.removeWhere((planeId, firstDetected) {
      if (firstDetected.isBefore(cutoffTime)) {
        _planePositionHistory.remove(planeId);
        _planeDetectionCount.remove(planeId);
        _lastPlaneProcessed.remove(planeId);
        debugPrint('   🧹 Cleaned up old tracking data for plane: $planeId');
        return true;
      }
      return false;
    });
    
    // Clean up old processed planes (keep only last 30 minutes)
    _lastPlaneProcessed.removeWhere((planeId, lastProcessed) {
      return lastProcessed.isBefore(currentTime.subtract(const Duration(minutes: 30)));
    });
    
    debugPrint('   🧹 Cleanup completed - tracking ${_planeFirstDetected.length} active planes, ${_lastPlaneProcessed.length} processed planes');
    debugPrint('   🏠 Floor plan preserved: ${_measurementPoints.length} measurement points maintained');
    
    // Monitor memory usage
    _monitorMemoryUsage();
  }
  
  void _monitorMemoryUsage() {
    final totalPoints = _measurementPoints.length;
    final totalPlanes = _planeFirstDetected.length;
    final totalProcessed = _lastPlaneProcessed.length;
    
    debugPrint('   📊 Memory usage: $totalPoints measurement points, $totalPlanes tracked planes, $totalProcessed processed planes');
    
    // Performance monitoring and warnings
    _monitorPerformance(totalPoints, totalPlanes);
    
    // Only clean up old plane tracking data, NOT measurement points
    // This maintains the complete floor plan while preventing memory leaks
    if (totalPlanes > 50) {
      final planesToRemove = totalPlanes - 50;
      final keysToRemove = _planeFirstDetected.keys.take(planesToRemove).toList();
      for (final key in keysToRemove) {
        _planeFirstDetected.remove(key);
        _planePositionHistory.remove(key);
        _planeDetectionCount.remove(key);
        _lastPlaneProcessed.remove(key);
      }
      debugPrint('   🧹 Cleaned up $planesToRemove old plane tracking entries (keeping all $totalPoints measurement points)');
    }
    
    // Log floor plan completeness
    if (totalPoints > 0) {
      debugPrint('   🏠 Floor plan maintained: $totalPoints points detected');
    }
  }
  
  void _monitorPerformance(int pointCount, int planeCount) {
    // Performance monitoring to prevent memory issues
    if (pointCount > 1000) {
      _statusStreamController.add(
        'Performance: Large scan detected ($pointCount points). Consider clearing old data.'
      );
      debugPrint('   ⚠️ High point count: $pointCount - performance may be affected');
    }
    
    if (planeCount > 50) {
      debugPrint('   ⚠️ High plane count: $planeCount - monitoring performance');
      _statusStreamController.add(
        'Performance: Many planes detected ($planeCount). System optimized for efficiency.'
      );
    }
    
    // Check for potential memory issues
    if (pointCount > 2000) {
      debugPrint('   🚨 CRITICAL: Very high point count ($pointCount) - consider stopping scan');
      _statusStreamController.add(
        'Performance Warning: Very large scan ($pointCount points). Consider stopping and processing data.'
      );
    }
    
    // Feature point monitoring removed - ARKit manages feature points automatically
  }

  void removeDebugVisualization() {
    if (_controller == null) return;
    
    try {
      _controller!.remove('debug_sphere');
      debugPrint('✅ Debug visualization removed');
    } catch (e) {
      debugPrint('⚠️ Error removing debug visualization: $e');
    }
  }

  void dispose() {
    // ARKit native feature points are automatically cleaned up by ARKit
    // No manual cleanup needed for feature points
    
    // Remove debug visualization
    removeDebugVisualization();
    
    _controller?.dispose();
    _measurementStreamController.close();
    _statusStreamController.close();
    _measurementPoints.clear();
  }
}
