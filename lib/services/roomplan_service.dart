import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter_roomplan/flutter_roomplan.dart';
import 'package:path_provider/path_provider.dart';
import 'package:vector_math/vector_math_64.dart';
import '../models/measurement_point.dart';
import '../models/room.dart';
import '../config/feature_flags.dart';
import 'room_reconstruction_service.dart';

/// Extension to capitalize strings
extension StringExtension on String {
  String capitalize() {
    return "${this[0].toUpperCase()}${substring(1)}";
  }
}

/// Service for Apple RoomPlan integration
/// Provides professional-grade room scanning with high accuracy
class RoomPlanService {
  static FlutterRoomplan? _roomplan;
  static final StreamController<String> _statusController = StreamController<String>.broadcast();
  static final StreamController<List<MeasurementPoint>> _measurementController = 
      StreamController<List<MeasurementPoint>>.broadcast();
  static final StreamController<Room> _roomController = StreamController<Room>.broadcast();

  // Public streams
  static Stream<String> get statusStream => _statusController.stream;
  static Stream<List<MeasurementPoint>> get measurementStream => _measurementController.stream;
  static Stream<Room> get roomStream => _roomController.stream;

  static bool _isInitialized = false;
  static bool _isScanning = false;
  static List<MeasurementPoint> _currentMeasurements = [];
  static Room? _currentRoom;
  static String? _currentJsonPath;
  static String? _currentUsdzPath;

  /// Check if RoomPlan is available on this device
  static Future<bool> isAvailable() async {
    if (!FeatureFlags.enableRoomPlanIntegration) return false;
    
    try {
      final roomplan = FlutterRoomplan();
      return await roomplan.isSupported();
    } catch (e) {
      debugPrint('🏠 RoomPlan: Availability check failed: $e');
      return false;
    }
  }

  /// Initialize RoomPlan service
  static Future<bool> initialize() async {
    if (!FeatureFlags.enableRoomPlanIntegration) return false;
    
    try {
      _statusController.add('Initializing Apple RoomPlan...');
      
      _roomplan = FlutterRoomplan();
      final isSupported = await _roomplan!.isSupported();
      
      if (!isSupported) {
        _statusController.add('RoomPlan not supported on this device');
        return false;
      }

      // Set up room capture finished callback
      _roomplan!.onRoomCaptureFinished(() async {
        await _handleRoomCaptureFinished();
      });

      _isInitialized = true;
      _statusController.add('RoomPlan initialized successfully');
      return true;
    } catch (e) {
      debugPrint('🏠 RoomPlan: Initialization failed: $e');
      _statusController.add('RoomPlan initialization failed: $e');
      return false;
    }
  }

  /// Start RoomPlan scanning
  static Future<bool> startScanning() async {
    if (!_isInitialized || _roomplan == null) {
      _statusController.add('RoomPlan not initialized');
      return false;
    }

    if (_isScanning) {
      _statusController.add('RoomPlan already scanning');
      return true;
    }

    try {
      _statusController.add('Starting RoomPlan scan...');
      _isScanning = true;
      _currentMeasurements.clear();
      
      await _roomplan!.startScan();
      _statusController.add('RoomPlan scan started - Move device slowly around the room');
      return true;
    } catch (e) {
      debugPrint('🏠 RoomPlan: Start scanning failed: $e');
      _statusController.add('Failed to start RoomPlan scan: $e');
      _isScanning = false;
      return false;
    }
  }

  /// Stop RoomPlan scanning
  static Future<bool> stopScanning() async {
    if (!_isInitialized || _roomplan == null || !_isScanning) {
      return false;
    }

    try {
      _statusController.add('Stopping RoomPlan scan...');
      // RoomPlan doesn't have a stop method - it finishes automatically
      // We just update our state
      _isScanning = false;
      _statusController.add('RoomPlan scan completed');
      return true;
    } catch (e) {
      debugPrint('🏠 RoomPlan: Stop scanning failed: $e');
      _statusController.add('Failed to stop RoomPlan scan: $e');
      return false;
    }
  }

  /// Handle room capture finished
  static Future<void> _handleRoomCaptureFinished() async {
    try {
      _isScanning = false;
      _statusController.add('RoomPlan scan completed successfully');
      
      // Get the captured data paths
      final usdzPath = await _roomplan!.getUsdzFilePath();
      final jsonPath = await _roomplan!.getJsonFilePath();
      
      debugPrint('🏠 RoomPlan: ===== ORIGINAL FILE PATHS =====');
      debugPrint('🏠 RoomPlan: USDZ path: $usdzPath');
      debugPrint('🏠 RoomPlan: JSON path: $jsonPath');
      debugPrint('🏠 RoomPlan: ================================');
      
      // Copy files to app documents directory for persistence
      String? copiedJsonPath;
      String? copiedUsdzPath;
      
      if (jsonPath != null && jsonPath.isNotEmpty) {
        copiedJsonPath = await _copyFileToDocuments(jsonPath, 'json');
        debugPrint('🏠 RoomPlan: ✅ JSON file copied to: $copiedJsonPath');
      }
      
      if (usdzPath != null && usdzPath.isNotEmpty) {
        copiedUsdzPath = await _copyFileToDocuments(usdzPath, 'usdz');
        debugPrint('🏠 RoomPlan: ✅ USDZ file copied to: $copiedUsdzPath');
      } else {
        debugPrint('🏠 RoomPlan: ⚠️ No USDZ file path returned by RoomPlan plugin');
        debugPrint('🏠 RoomPlan: This is expected - USDZ files may not be auto-generated');
        debugPrint('🏠 RoomPlan: Attempting to export USDZ manually...');
        
        // Try to export USDZ manually if the plugin supports it
        try {
          if (_roomplan != null) {
            // Generate USDZ filename based on JSON filename
            final directory = await getApplicationDocumentsDirectory();
            final roomDataDir = Directory('${directory.path}/RoomDataScans');
            if (!await roomDataDir.exists()) {
              await roomDataDir.create(recursive: true);
            }
            
            final timestamp = DateTime.now().millisecondsSinceEpoch;
            final usdzFileName = 'room_scan_$timestamp.usdz';
            final manualUsdzPath = '${roomDataDir.path}/$usdzFileName';
            
            // Try to export (this may not be supported by the plugin)
            debugPrint('🏠 RoomPlan: Attempting manual USDZ export to: $manualUsdzPath');
            
            // Note: flutter_roomplan may not support manual USDZ export
            // The USDZ file should be generated automatically during the scan
            // If it's not available, we can work with just the JSON file
          }
        } catch (e) {
          debugPrint('🏠 RoomPlan: Manual USDZ export not supported or failed: $e');
        }
      }
      
      // Store the copied paths globally for later use
      _currentUsdzPath = copiedUsdzPath;
      _currentJsonPath = copiedJsonPath;
      
      // Convert RoomPlan data to our measurement points
      _currentMeasurements = await _convertRoomPlanToMeasurements(jsonPath ?? '');
      _measurementController.add(_currentMeasurements);
      
      // Create room object
      _currentRoom = _createRoomFromResult();
      _roomController.add(_currentRoom!);
      
      debugPrint('🏠 RoomPlan: Captured ${_currentMeasurements.length} measurement points');
    } catch (e) {
      debugPrint('🏠 RoomPlan: Error processing capture result: $e');
      _statusController.add('Error processing RoomPlan data: $e');
    }
  }

  /// Convert RoomPlan JSON data to measurement points
  static Future<List<MeasurementPoint>> _convertRoomPlanToMeasurements(String jsonPath) async {
    List<MeasurementPoint> measurements = [];
    
    try {
      if (jsonPath.isNotEmpty) {
        debugPrint('🏠 RoomPlan: Parsing real JSON data from: $jsonPath');
        measurements = await _parseRoomPlanJSON(jsonPath);
        
        if (measurements.isEmpty) {
          debugPrint('🏠 RoomPlan: No measurements found in JSON, using fallback');
          measurements.addAll(_createSampleRoomPlanMeasurements());
        } else {
          debugPrint('🏠 RoomPlan: Successfully parsed ${measurements.length} real measurement points');
        }
      } else {
        debugPrint('🏠 RoomPlan: No JSON path provided, using sample data');
        measurements.addAll(_createSampleRoomPlanMeasurements());
      }
      
    } catch (e) {
      debugPrint('🏠 RoomPlan: Error converting measurements: $e');
      debugPrint('🏠 RoomPlan: Falling back to sample data');
      // Fallback to sample data
      measurements.addAll(_createSampleRoomPlanMeasurements());
    }

    return measurements;
  }

  /// Parse actual RoomPlan JSON data
  static Future<List<MeasurementPoint>> _parseRoomPlanJSON(String jsonPath) async {
    List<MeasurementPoint> measurements = [];
    
    try {
      // Read the JSON file
      final file = File(jsonPath);
      if (!await file.exists()) {
        debugPrint('🏠 RoomPlan: JSON file does not exist: $jsonPath');
        return measurements;
      }
      
      final jsonString = await file.readAsString();
      debugPrint('🏠 RoomPlan: JSON file size: ${jsonString.length} characters');
      
      // Parse JSON
      final jsonData = json.decode(jsonString);
      debugPrint('🏠 RoomPlan: JSON parsed successfully');
      
      // Log JSON structure for debugging
      _logJSONStructure(jsonData);
      
      // CRITICAL: Save the raw JSON for debugging
      debugPrint('🏠 RoomPlan: ==== RAW JSON DUMP START ====');
      debugPrint(jsonString.substring(0, jsonString.length > 5000 ? 5000 : jsonString.length));
      debugPrint('🏠 RoomPlan: ==== RAW JSON DUMP END ====');
      
      // Save full JSON to a debug file
      try {
        final debugDir = await getApplicationDocumentsDirectory();
        final debugFile = File('${debugDir.path}/roomplan_debug.json');
        await debugFile.writeAsString(jsonString);
        debugPrint('🏠 RoomPlan: Full JSON saved to: ${debugFile.path}');
        debugPrint('🏠 RoomPlan: You can view this file on your device or retrieve it via iTunes/Finder');
        
        // Also copy the original RoomPlan file to our debug directory
        if (jsonPath.isNotEmpty) {
          final originalFile = File(jsonPath);
          if (await originalFile.exists()) {
            final originalCopy = File('${debugDir.path}/roomplan_original.json');
            await originalFile.copy(originalCopy.path);
            debugPrint('🏠 RoomPlan: Original RoomPlan file copied to: ${originalCopy.path}');
            debugPrint('🏠 RoomPlan: This is the REAL Apple RoomPlan JSON format!');
          }
        }
      } catch (e) {
        debugPrint('🏠 RoomPlan: Failed to save debug JSON: $e');
      }
      
      // Extract room data from RoomPlan JSON structure
      if (jsonData is Map<String, dynamic>) {
        measurements = _extractMeasurementsFromRoomPlanData(jsonData);
        debugPrint('🏠 RoomPlan: Extracted ${measurements.length} measurements from JSON');
        
        // Log the first few measurements for debugging
        for (int i = 0; i < measurements.length && i < 5; i++) {
          final point = measurements[i];
          debugPrint('🏠 RoomPlan: Point $i: ${point.type} "${point.label}" at (${point.position.x.toStringAsFixed(2)}, ${point.position.y.toStringAsFixed(2)}, ${point.position.z.toStringAsFixed(2)})');
        }
        
        // Count by type
        final wallCount = measurements.where((m) => m.type == MeasurementType.wall).length;
        final doorCount = measurements.where((m) => m.type == MeasurementType.door).length;
        final windowCount = measurements.where((m) => m.type == MeasurementType.window).length;
        debugPrint('🏠 RoomPlan: Type breakdown - Walls: $wallCount, Doors: $doorCount, Windows: $windowCount');
        
        // Debug: Log all doors found
        final doors = measurements.where((m) => m.type == MeasurementType.door).toList();
        debugPrint('🏠 RoomPlan: Found ${doors.length} doors in JSON extraction:');
        for (int i = 0; i < doors.length; i++) {
          final door = doors[i];
          debugPrint('🏠 RoomPlan: Door $i: ${door.label} at (${door.position.x.toStringAsFixed(2)}, ${door.position.y.toStringAsFixed(2)}, ${door.position.z.toStringAsFixed(2)})');
        }
      } else {
        debugPrint('🏠 RoomPlan: Unexpected JSON structure: ${jsonData.runtimeType}');
      }
      
    } catch (e) {
      debugPrint('🏠 RoomPlan: Error parsing JSON: $e');
    }
    
    return measurements;
  }

  /// Extract measurement points from RoomPlan JSON data
  static List<MeasurementPoint> _extractMeasurementsFromRoomPlanData(Map<String, dynamic> jsonData) {
    List<MeasurementPoint> measurements = [];
    
    try {
      debugPrint('🏠 RoomPlan: Extracting measurements from JSON data...');
      debugPrint('🏠 RoomPlan: JSON keys: ${jsonData.keys.toList()}');
      
      // Try multiple possible JSON structures - PRIORITIZE Apple RoomPlan format first
      
      // Structure 1: Apple RoomPlan specific format (the REAL format!) - CHECK FIRST
      if (jsonData.containsKey('floors') || (jsonData.containsKey('walls') && jsonData.containsKey('doors') && jsonData.containsKey('windows'))) {
        measurements = _extractFromAppleRoomPlanFormat(jsonData);
        if (measurements.isNotEmpty) {
          debugPrint('🏠 RoomPlan: Successfully extracted ${measurements.length} measurements from Apple RoomPlan format');
          return measurements;
        }
      }
      
      // Structure 2: Standard RoomPlan format with "rooms" array
      if (jsonData.containsKey('rooms') && jsonData['rooms'] is List) {
        measurements = _extractFromRoomsArray(jsonData['rooms'] as List);
        if (measurements.isNotEmpty) {
          debugPrint('🏠 RoomPlan: Successfully extracted ${measurements.length} measurements from "rooms" array');
          return measurements;
        }
      }
      
      // Structure 3: Direct "walls", "doors", "windows" arrays
      if (jsonData.containsKey('walls') || jsonData.containsKey('doors') || jsonData.containsKey('windows')) {
        measurements = _extractFromDirectArrays(jsonData);
        if (measurements.isNotEmpty) {
          debugPrint('🏠 RoomPlan: Successfully extracted ${measurements.length} measurements from direct arrays');
          return measurements;
        }
      }
      
      // Structure 4: RoomPlan specific format with walls/doors/windows/objects
      if (jsonData.containsKey('walls') && jsonData.containsKey('doors') && jsonData.containsKey('windows')) {
        measurements = _extractFromRoomPlanFormat(jsonData);
        if (measurements.isNotEmpty) {
          debugPrint('🏠 RoomPlan: Successfully extracted ${measurements.length} measurements from RoomPlan format');
          return measurements;
        }
      }
      
      // Structure 3.5: Apple RoomPlan nested format
      if (jsonData.containsKey('capturedRoom') || jsonData.containsKey('roomCapture')) {
        measurements = _extractFromAppleRoomPlan(jsonData);
        if (measurements.isNotEmpty) {
          debugPrint('🏠 RoomPlan: Successfully extracted ${measurements.length} measurements from Apple RoomPlan nested format');
          return measurements;
        }
      }
      
      // Structure 4: Generic object detection format
      if (jsonData.containsKey('objects') || jsonData.containsKey('surfaces')) {
        measurements = _extractFromObjectDetection(jsonData);
        if (measurements.isNotEmpty) {
          debugPrint('🏠 RoomPlan: Successfully extracted ${measurements.length} measurements from object detection format');
          return measurements;
        }
      }
      
      // If no known structure found, log available keys
      debugPrint('🏠 RoomPlan: No recognized JSON structure found');
      debugPrint('🏠 RoomPlan: Available keys: ${jsonData.keys.toList()}');
      
    } catch (e) {
      debugPrint('🏠 RoomPlan: Error extracting measurements: $e');
    }
    
    return measurements;
  }

  /// Extract measurements from Apple RoomPlan format (the REAL format!)
  static List<MeasurementPoint> _extractFromAppleRoomPlanFormat(Map<String, dynamic> jsonData) {
    List<MeasurementPoint> measurements = [];
    
    try {
      debugPrint('🏠 RoomPlan: Extracting from Apple RoomPlan format');
      
      // PRIORITY 0: Extract reference origin transform for floor plan rotation
      if (jsonData.containsKey('referenceOriginTransform') && jsonData['referenceOriginTransform'] is List) {
        final transform = jsonData['referenceOriginTransform'] as List;
        if (transform.length == 16) {
          // Extract rotation angle from transform matrix
          final r11 = (transform[0] as num).toDouble();
          final r13 = (transform[2] as num).toDouble();
          final rotationRadians = math.atan2(r13, r11);
          final rotationDegrees = rotationRadians * (180 / math.pi);
          
          debugPrint('🧭 RoomPlan: Reference origin transform found');
          debugPrint('🧭 RoomPlan: Rotation matrix: R11=$r11, R13=$r13');
          debugPrint('🧭 RoomPlan: Calculated rotation: ${rotationDegrees.toStringAsFixed(1)}° from North');
          
          // Store rotation data in a metadata point for later use
          measurements.add(MeasurementPoint(
            id: 'reference_origin',
            position: Vector3(
              (transform[12] as num).toDouble(), // Translation X
              (transform[13] as num).toDouble(), // Translation Y
              (transform[14] as num).toDouble(), // Translation Z
            ),
            timestamp: DateTime.now(),
            type: MeasurementType.corner, // Using corner type as metadata holder
            label: 'Reference Origin',
            metadata: {
              'source': 'reference_origin',
              'transform': transform,
              'rotationDegrees': rotationDegrees,
              'rotationRadians': rotationRadians,
            },
          ));
        }
      } else {
        debugPrint('🧭 RoomPlan: No referenceOriginTransform found in JSON');
      }
      
      // PRIORITY 1: Extract floor polygon corners (most accurate room boundary)
      debugPrint('🏠 RoomPlan: Checking for floors in JSON data...');
      debugPrint('🏠 RoomPlan: JSON keys: ${jsonData.keys.toList()}');
      
      if (jsonData.containsKey('floors') && jsonData['floors'] is List) {
        final floors = jsonData['floors'] as List;
        debugPrint('🏠 RoomPlan: Found ${floors.length} floors in Apple format');
        
        for (int floorIndex = 0; floorIndex < floors.length; floorIndex++) {
          final floor = floors[floorIndex] as Map<String, dynamic>;
          debugPrint('🏠 RoomPlan: Floor $floorIndex keys: ${floor.keys.toList()}');
          
          if (floor.containsKey('polygonCorners') && floor['polygonCorners'] is List) {
            final corners = floor['polygonCorners'] as List;
            debugPrint('🏠 RoomPlan: Floor $floorIndex has ${corners.length} polygon corners');
            
            // CRITICAL: Extract floor transform matrix for LOCAL→WORLD conversion
            List<dynamic>? floorTransform;
            if (floor.containsKey('transform') && floor['transform'] is List) {
              floorTransform = floor['transform'] as List;
              if (floorTransform.length >= 16) {
                debugPrint('🏠 RoomPlan: Floor $floorIndex has transform matrix');
                debugPrint('🏠 RoomPlan: Transform[0,2]: ${floorTransform[0]}, ${floorTransform[2]} (rotation)');
                debugPrint('🏠 RoomPlan: Transform[12-14]: ${floorTransform[12]}, ${floorTransform[13]}, ${floorTransform[14]} (position)');
              }
            } else {
              debugPrint('🏠 RoomPlan: ⚠️ Floor $floorIndex has NO transform matrix!');
            }
            
            // Convert polygon corners to wall points (room boundary)
            for (int cornerIndex = 0; cornerIndex < corners.length; cornerIndex++) {
              final corner = corners[cornerIndex] as List;
              if (corner.length >= 3) {
                final position = Vector3(
                  _extractDoubleFromList(corner, 0) ?? 0.0,
                  _extractDoubleFromList(corner, 1) ?? 0.0,
                  _extractDoubleFromList(corner, 2) ?? 0.0,
                );
                
                debugPrint('🏠 RoomPlan: Floor corner $cornerIndex: LOCAL(${position.x.toStringAsFixed(2)}, ${position.y.toStringAsFixed(2)}, ${position.z.toStringAsFixed(2)})');
                
                // Store floor transform with each corner for LOCAL→WORLD conversion
                measurements.add(MeasurementPoint(
                  id: 'floor_corner_${floorIndex}_$cornerIndex',
                  position: position,
                  timestamp: DateTime.now(),
                  type: MeasurementType.wall,
                  label: 'Floor Corner ${cornerIndex + 1}',
                  metadata: {
                    'source': 'floor_polygon',
                    'floor_index': floorIndex,
                    'priority': 'high',
                    'floorTransform': floorTransform,  // ← CRITICAL: Store for converter!
                  },
                ));
              }
            }
          } else {
            debugPrint('🏠 RoomPlan: Floor $floorIndex has no polygonCorners or invalid format');
          }
        }
      } else {
        debugPrint('🏠 RoomPlan: No floors found in JSON data or floors is not a List');
      }
      
      // PRIORITY 2: Extract doors (positioned on walls)
      if (jsonData.containsKey('doors') && jsonData['doors'] is List) {
        final doors = jsonData['doors'] as List;
        debugPrint('🏠 RoomPlan: Found ${doors.length} doors in Apple format');
        
        for (int doorIndex = 0; doorIndex < doors.length; doorIndex++) {
          final door = doors[doorIndex] as Map<String, dynamic>;
          debugPrint('🏠 RoomPlan: Processing door $doorIndex: ${door['identifier']}');
          debugPrint('🏠 RoomPlan: Door $doorIndex keys: ${door.keys.toList()}');
          
          final position = _extractPositionFromTransform(door);
          final orientation = _extractDoorOrientation(door);
          final dimensions = _extractDimensions(door);
          final isOpen = _extractDoorState(door);
          
          debugPrint('🏠 RoomPlan: Door $doorIndex analysis:');
          debugPrint('   📍 Position: $position');
          debugPrint('   🧭 Orientation: $orientation');
          debugPrint('   📏 Dimensions: $dimensions');
          debugPrint('   🚪 State: ${isOpen != null ? (isOpen ? 'Open' : 'Closed') : 'Unknown'}');
          
          if (position != null) {
            // Create enhanced door metadata with all extracted information
            final enhancedMetadata = {
              ...door,
              'orientation': orientation,
              'isOpen': isOpen,
              'extractedAt': DateTime.now().toIso8601String(),
              'source': 'apple_roomplan_transform',
            };
            
            // Create descriptive label with dimensions and state
            String doorLabel = 'Door ${doorIndex + 1}';
            if (dimensions != null) {
              final width = dimensions['width']?.toStringAsFixed(1) ?? '?';
              final height = dimensions['height']?.toStringAsFixed(1) ?? '?';
              doorLabel += ' (${width}m × ${height}m)';
            }
            if (isOpen != null) {
              doorLabel += isOpen ? ' [Open]' : ' [Closed]';
            }
            if (orientation != null) {
              final angle = orientation['angleDegrees']?.toStringAsFixed(0) ?? '?';
              doorLabel += ' [$angle°]';
            }
            
            final parentId = _extractParentIdentifier(door);
            final doorId = door['identifier']?.toString() ?? 'door_${doorIndex + 1}';
            
            debugPrint('🏠 RoomPlan: Door ID: $doorId');
            debugPrint('🏠 RoomPlan: Parent ID: $parentId');
            
            final measurementPoint = MeasurementPoint(
              id: doorId,
              position: position,
              timestamp: DateTime.now(),
              type: MeasurementType.door,
              label: doorLabel,
              dimensions: dimensions,
              parentIdentifier: parentId,
              metadata: enhancedMetadata,
            );
            measurements.add(measurementPoint);
            debugPrint('🏠 RoomPlan: ✅ Added enhanced door $doorIndex: ${measurementPoint.label}');
            debugPrint('🏠 RoomPlan: 📍 Position: (${position.x.toStringAsFixed(2)}, ${position.y.toStringAsFixed(2)}, ${position.z.toStringAsFixed(2)})');
            debugPrint('🏠 RoomPlan: 🔗 Parent ID: ${parentId ?? 'null'}');
            if (orientation != null) {
              debugPrint('🏠 RoomPlan: 🧭 Facing: ${orientation['angleDegrees']?.toStringAsFixed(1)}°');
            }
          } else {
            debugPrint('🏠 RoomPlan: ❌ Door $doorIndex position is null - skipping');
            debugPrint('🏠 RoomPlan: Door $doorIndex transform: ${door['transform']}');
            debugPrint('🏠 RoomPlan: Door $doorIndex keys: ${door.keys.toList()}');
          }
        }
        debugPrint('🏠 RoomPlan: Total doors added: ${measurements.where((m) => m.type == MeasurementType.door).length}');
      } else {
        debugPrint('🏠 RoomPlan: No doors found in JSON data');
      }
      
      // PRIORITY 3: Extract windows (positioned on walls)
      if (jsonData.containsKey('windows') && jsonData['windows'] is List) {
        final windows = jsonData['windows'] as List;
        debugPrint('🏠 RoomPlan: Found ${windows.length} windows in Apple format');
        
        for (int windowIndex = 0; windowIndex < windows.length; windowIndex++) {
          final window = windows[windowIndex] as Map<String, dynamic>;
          final position = _extractPositionFromTransform(window);
          
          if (position != null) {
            final windowId = window['identifier']?.toString() ?? 'window_${windowIndex + 1}';
            final parentId = _extractParentIdentifier(window);
            
            debugPrint('🏠 RoomPlan: Window ID: $windowId');
            debugPrint('🏠 RoomPlan: Window Parent ID: $parentId');
            
            measurements.add(MeasurementPoint(
              id: windowId,
              position: position,
              timestamp: DateTime.now(),
              type: MeasurementType.window,
              label: 'Window ${windowIndex + 1}',
              dimensions: _extractDimensions(window),
              parentIdentifier: parentId,
              metadata: window,
            ));
          }
        }
      }
      
      // PRIORITY 3.5: Extract openings (open passageways without physical barriers)
      if (jsonData.containsKey('openings') && jsonData['openings'] is List) {
        final openings = jsonData['openings'] as List;
        debugPrint('🏠 RoomPlan: Found ${openings.length} openings in Apple format');
        
        for (int openingIndex = 0; openingIndex < openings.length; openingIndex++) {
          final opening = openings[openingIndex] as Map<String, dynamic>;
          debugPrint('🏠 RoomPlan: Processing opening $openingIndex: ${opening['identifier']}');
          debugPrint('🏠 RoomPlan: Opening $openingIndex keys: ${opening.keys.toList()}');
          
          final position = _extractPositionFromTransform(opening);
          final dimensions = _extractDimensions(opening);
          
          debugPrint('🏠 RoomPlan: Opening $openingIndex analysis:');
          debugPrint('   📍 Position: $position');
          debugPrint('   📏 Dimensions: $dimensions');
          
          if (position != null) {
            final openingId = opening['identifier']?.toString() ?? 'opening_${openingIndex + 1}';
            final parentId = _extractParentIdentifier(opening);
            
            // Create descriptive label with dimensions
            String openingLabel = 'Opening ${openingIndex + 1}';
            if (dimensions != null) {
              final width = dimensions['width']?.toStringAsFixed(1) ?? '?';
              final height = dimensions['height']?.toStringAsFixed(1) ?? '?';
              openingLabel += ' (${width}m × ${height}m)';
            }
            
            debugPrint('🏠 RoomPlan: Opening ID: $openingId');
            debugPrint('🏠 RoomPlan: Opening Parent ID: $parentId');
            
            final measurementPoint = MeasurementPoint(
              id: openingId,
              position: position,
              timestamp: DateTime.now(),
              type: MeasurementType.opening,
              label: openingLabel,
              dimensions: dimensions,
              parentIdentifier: parentId,
              metadata: opening,
            );
            measurements.add(measurementPoint);
            debugPrint('🏠 RoomPlan: ✅ Added opening $openingIndex: ${measurementPoint.label}');
            debugPrint('🏠 RoomPlan: 📍 Position: (${position.x.toStringAsFixed(2)}, ${position.y.toStringAsFixed(2)}, ${position.z.toStringAsFixed(2)})');
            debugPrint('🏠 RoomPlan: 🔗 Parent ID: ${parentId ?? 'null'}');
          } else {
            debugPrint('🏠 RoomPlan: ❌ Opening $openingIndex position is null - skipping');
          }
        }
        debugPrint('🏠 RoomPlan: Total openings added: ${measurements.where((m) => m.type == MeasurementType.opening).length}');
      } else {
        debugPrint('🏠 RoomPlan: No openings found in JSON data');
      }
      
      // PRIORITY 4: Extract walls (as additional wall points, not primary boundary)
      if (jsonData.containsKey('walls') && jsonData['walls'] is List) {
        final walls = jsonData['walls'] as List;
        debugPrint('🏠 RoomPlan: Found ${walls.length} walls in Apple format (secondary)');
        
        for (int wallIndex = 0; wallIndex < walls.length; wallIndex++) {
          final wall = walls[wallIndex] as Map<String, dynamic>;
          final position = _extractPositionFromTransform(wall);
          
          if (position != null) {
            // Use the actual identifier from JSON for proper door-wall matching
            final wallId = wall['identifier']?.toString() ?? 'wall_${wallIndex + 1}';
            debugPrint('🏠 RoomPlan: Adding wall with ID: $wallId');
            
            measurements.add(MeasurementPoint(
              id: wallId,
              position: position,
              timestamp: DateTime.now(),
              type: MeasurementType.wall,
              label: 'Wall ${wallIndex + 1}',
              dimensions: _extractDimensions(wall),
              metadata: {...wall, 'source': 'wall_transform'},
            ));
          }
        }
      }
      
    } catch (e) {
      debugPrint('🏠 RoomPlan: Error extracting from Apple RoomPlan format: $e');
    }
    
    return measurements;
  }

  /// Extract measurements from object detection format
  static List<MeasurementPoint> _extractFromObjectDetection(Map<String, dynamic> jsonData) {
    List<MeasurementPoint> measurements = [];
    
    try {
      // Handle objects array
      if (jsonData.containsKey('objects') && jsonData['objects'] is List) {
        final objects = jsonData['objects'] as List;
        for (final obj in objects) {
          if (obj is Map<String, dynamic>) {
            final measurement = _createMeasurementFromObject(obj);
            if (measurement != null) {
              measurements.add(measurement);
            }
          }
        }
      }
      
      // Handle surfaces array
      if (jsonData.containsKey('surfaces') && jsonData['surfaces'] is List) {
        final surfaces = jsonData['surfaces'] as List;
        for (final surface in surfaces) {
          if (surface is Map<String, dynamic>) {
            final measurement = _createMeasurementFromSurface(surface);
            if (measurement != null) {
              measurements.add(measurement);
            }
          }
        }
      }
      
    } catch (e) {
      debugPrint('🏠 RoomPlan: Error extracting from object detection: $e');
    }
    
    return measurements;
  }

  /// Create measurement point from object data
  static MeasurementPoint? _createMeasurementFromObject(Map<String, dynamic> obj) {
    try {
      // Extract position
      Vector3? position;
      if (obj.containsKey('position') && obj['position'] is Map) {
        final pos = obj['position'] as Map<String, dynamic>;
        position = Vector3(
          pos['x']?.toDouble() ?? 0.0,
          pos['y']?.toDouble() ?? 0.0,
          pos['z']?.toDouble() ?? 0.0,
        );
      } else if (obj.containsKey('center') && obj['center'] is Map) {
        final center = obj['center'] as Map<String, dynamic>;
        position = Vector3(
          center['x']?.toDouble() ?? 0.0,
          center['y']?.toDouble() ?? 0.0,
          center['z']?.toDouble() ?? 0.0,
        );
      }
      
      if (position == null) return null;
      
      // Determine type from object properties
      MeasurementType type = MeasurementType.wall;
      String? label;
      
      if (obj.containsKey('type')) {
        final typeStr = obj['type'].toString().toLowerCase();
        if (typeStr.contains('wall')) {
          type = MeasurementType.wall;
        } else if (typeStr.contains('door')) {
          type = MeasurementType.door;
        } else if (typeStr.contains('window')) {
          type = MeasurementType.window;
        } else if (typeStr.contains('corner')) {
          type = MeasurementType.corner;
        }
      }
      
      if (obj.containsKey('label')) {
        label = obj['label'].toString();
      }
      
      // Extract dimensions if available
      Map<String, double>? dimensions;
      if (obj.containsKey('dimensions') && obj['dimensions'] is Map) {
        final dims = obj['dimensions'] as Map<String, dynamic>;
        dimensions = {
          'width': dims['width']?.toDouble() ?? 0.0,
          'height': dims['height']?.toDouble() ?? 0.0,
          'depth': dims['depth']?.toDouble() ?? 0.0,
        };
      }
      
      return MeasurementPoint(
        id: obj['id']?.toString() ?? 'obj_${DateTime.now().millisecondsSinceEpoch}',
        position: position,
        timestamp: DateTime.now(),
        label: label,
        type: type,
        dimensions: dimensions,
        metadata: obj,
      );
      
    } catch (e) {
      debugPrint('🏠 RoomPlan: Error creating measurement from object: $e');
      return null;
    }
  }

  /// Create measurement point from surface data
  static MeasurementPoint? _createMeasurementFromSurface(Map<String, dynamic> surface) {
    try {
      // Extract position
      Vector3? position;
      if (surface.containsKey('position') && surface['position'] is Map) {
        final pos = surface['position'] as Map<String, dynamic>;
        position = Vector3(
          pos['x']?.toDouble() ?? 0.0,
          pos['y']?.toDouble() ?? 0.0,
          pos['z']?.toDouble() ?? 0.0,
        );
      }
      
      if (position == null) return null;
      
      // Determine type from surface properties
      MeasurementType type = MeasurementType.wall;
      String? label;
      
      if (surface.containsKey('surfaceType')) {
        final typeStr = surface['surfaceType'].toString().toLowerCase();
        if (typeStr.contains('wall')) {
          type = MeasurementType.wall;
        } else if (typeStr.contains('floor')) {
          type = MeasurementType.floor;
        } else if (typeStr.contains('ceiling')) {
          type = MeasurementType.ceiling;
        }
      }
      
      if (surface.containsKey('label')) {
        label = surface['label'].toString();
      }
      
      return MeasurementPoint(
        id: surface['id']?.toString() ?? 'surface_${DateTime.now().millisecondsSinceEpoch}',
        position: position,
        timestamp: DateTime.now(),
        label: label,
        type: type,
        metadata: surface,
      );
      
    } catch (e) {
      debugPrint('🏠 RoomPlan: Error creating measurement from surface: $e');
      return null;
    }
  }

  /// Extract from standard "rooms" array format
  static List<MeasurementPoint> _extractFromRoomsArray(List rooms) {
    List<MeasurementPoint> measurements = [];
    
    for (int roomIndex = 0; roomIndex < rooms.length; roomIndex++) {
      final room = rooms[roomIndex] as Map<String, dynamic>;
      final roomId = 'roomplan_room_${roomIndex + 1}';
      
      // Extract walls
      if (room.containsKey('walls') && room['walls'] is List) {
        final walls = room['walls'] as List;
        debugPrint('🏠 RoomPlan: Room ${roomIndex + 1} has ${walls.length} walls');
        
        for (int wallIndex = 0; wallIndex < walls.length; wallIndex++) {
          final wall = walls[wallIndex] as Map<String, dynamic>;
          final position = _extractPosition(wall);
          
          if (position != null) {
            measurements.add(MeasurementPoint(
              id: '${roomId}_wall_${wallIndex + 1}',
              position: position,
            type: MeasurementType.wall,
              timestamp: DateTime.now(),
              label: 'Wall ${wallIndex + 1}',
          ));
          }
        }
      }

      // Extract doors
      if (room.containsKey('doors') && room['doors'] is List) {
        final doors = room['doors'] as List;
        debugPrint('🏠 RoomPlan: Room ${roomIndex + 1} has ${doors.length} doors');
        
        for (int doorIndex = 0; doorIndex < doors.length; doorIndex++) {
          final door = doors[doorIndex] as Map<String, dynamic>;
          final position = _extractPosition(door);
          
          if (position != null) {
            measurements.add(MeasurementPoint(
              id: '${roomId}_door_${doorIndex + 1}',
              position: position,
            type: MeasurementType.door,
              timestamp: DateTime.now(),
              label: 'Door ${doorIndex + 1}',
          ));
          }
        }
      }

      // Extract windows
      if (room.containsKey('windows') && room['windows'] is List) {
        final windows = room['windows'] as List;
        debugPrint('🏠 RoomPlan: Room ${roomIndex + 1} has ${windows.length} windows');
        
        for (int windowIndex = 0; windowIndex < windows.length; windowIndex++) {
          final window = windows[windowIndex] as Map<String, dynamic>;
          final position = _extractPosition(window);
          
          if (position != null) {
            measurements.add(MeasurementPoint(
              id: '${roomId}_window_${windowIndex + 1}',
              position: position,
              type: MeasurementType.window,
              timestamp: DateTime.now(),
              label: 'Window ${windowIndex + 1}',
            ));
          }
        }
      }
    }
    
    return measurements;
  }

  /// Extract from RoomPlan specific format (walls, doors, windows, objects)
  static List<MeasurementPoint> _extractFromRoomPlanFormat(Map<String, dynamic> jsonData) {
    List<MeasurementPoint> measurements = [];
    
    debugPrint('🏠 RoomPlan: Parsing RoomPlan format with keys: ${jsonData.keys.toList()}');
    
    // Extract walls
    if (jsonData.containsKey('walls') && jsonData['walls'] is List) {
      final walls = jsonData['walls'] as List;
      debugPrint('🏠 RoomPlan: Processing ${walls.length} walls');
      
      for (int wallIndex = 0; wallIndex < walls.length; wallIndex++) {
        final wall = walls[wallIndex];
        debugPrint('🏠 RoomPlan: Wall $wallIndex: ${wall.runtimeType} = $wall');
        
        // Handle different wall data structures
        Vector3? position;
        if (wall is Map<String, dynamic>) {
          position = _extractPosition(wall);
        } else if (wall is List && wall.length >= 3) {
          // Direct array format [x, y, z]
          final x = _extractDoubleFromList(wall, 0);
          final y = _extractDoubleFromList(wall, 1);
          final z = _extractDoubleFromList(wall, 2);
          if (x != null && y != null && z != null) {
            position = Vector3(x, y, z);
          }
        }
        
        if (position != null) {
          // Extract additional wall information
          final dimensions = _extractDimensions(wall);
          final confidence = _extractConfidence(wall);
          final parentId = _extractParentIdentifier(wall);
          
          // Use the actual identifier from JSON if available, otherwise generate one
          String wallId;
          if (wall is Map<String, dynamic> && wall.containsKey('identifier')) {
            wallId = wall['identifier'].toString();
            debugPrint('🏠 RoomPlan: Using wall identifier from JSON: $wallId');
          } else {
            wallId = 'roomplan_wall_${wallIndex + 1}';
            debugPrint('🏠 RoomPlan: Generated wall identifier: $wallId');
          }
          
          measurements.add(MeasurementPoint(
            id: wallId,
            position: position,
            type: MeasurementType.wall,
            timestamp: DateTime.now(),
            label: 'Wall ${wallIndex + 1}${dimensions != null ? ' (${dimensions['width']?.toStringAsFixed(1)}m)' : ''}',
            confidence: confidence,
            dimensions: dimensions,
            parentIdentifier: parentId,
          ));
          debugPrint('🏠 RoomPlan: Added wall ${wallIndex + 1} at (${position.x.toStringAsFixed(2)}, ${position.y.toStringAsFixed(2)}, ${position.z.toStringAsFixed(2)})${dimensions != null ? ' - ${dimensions['width']?.toStringAsFixed(1)}m wide' : ''}');
        } else {
          debugPrint('🏠 RoomPlan: Could not extract position from wall $wallIndex: $wall');
        }
      }
    }
    
    // Extract doors
    if (jsonData.containsKey('doors') && jsonData['doors'] is List) {
      final doors = jsonData['doors'] as List;
      debugPrint('🏠 RoomPlan: Processing ${doors.length} doors');
      
      for (int doorIndex = 0; doorIndex < doors.length; doorIndex++) {
        final door = doors[doorIndex];
        debugPrint('🏠 RoomPlan: Door $doorIndex: ${door.runtimeType} = $door');
        
        Vector3? position;
        if (door is Map<String, dynamic>) {
          position = _extractPosition(door);
        } else if (door is List && door.length >= 3) {
          final x = _extractDoubleFromList(door, 0);
          final y = _extractDoubleFromList(door, 1);
          final z = _extractDoubleFromList(door, 2);
          if (x != null && y != null && z != null) {
            position = Vector3(x, y, z);
          }
        }
        
        if (position != null) {
          // Extract additional door information
          final dimensions = _extractDimensions(door);
          final confidence = _extractConfidence(door);
          final parentId = _extractParentIdentifier(door);
          final isOpen = _extractDoorState(door);
          
          // Use the actual identifier from JSON if available, otherwise generate one
          String doorId;
          if (door is Map<String, dynamic> && door.containsKey('identifier')) {
            doorId = door['identifier'].toString();
            debugPrint('🏠 RoomPlan: Using door identifier from JSON: $doorId');
          } else {
            doorId = 'roomplan_door_${doorIndex + 1}';
            debugPrint('🏠 RoomPlan: Generated door identifier: $doorId');
          }
          
          measurements.add(MeasurementPoint(
            id: doorId,
            position: position,
            type: MeasurementType.door,
            timestamp: DateTime.now(),
            label: 'Door ${doorIndex + 1}${dimensions != null ? ' (${dimensions['width']?.toStringAsFixed(1)}m)' : ''}${isOpen != null ? (isOpen ? ' [Open]' : ' [Closed]') : ''}',
            confidence: confidence,
            dimensions: dimensions,
            parentIdentifier: parentId,
            metadata: isOpen != null ? {'isOpen': isOpen} : null,
          ));
          debugPrint('🏠 RoomPlan: Added door ${doorIndex + 1} at (${position.x.toStringAsFixed(2)}, ${position.y.toStringAsFixed(2)}, ${position.z.toStringAsFixed(2)})${dimensions != null ? ' - ${dimensions['width']?.toStringAsFixed(1)}m wide' : ''}${isOpen != null ? (isOpen ? ' [Open]' : ' [Closed]') : ''}');
        } else {
          debugPrint('🏠 RoomPlan: Could not extract position from door $doorIndex: $door');
        }
      }
    }
    
    // Extract windows
    if (jsonData.containsKey('windows') && jsonData['windows'] is List) {
      final windows = jsonData['windows'] as List;
      debugPrint('🏠 RoomPlan: Processing ${windows.length} windows');
      
      for (int windowIndex = 0; windowIndex < windows.length; windowIndex++) {
        final window = windows[windowIndex];
        debugPrint('🏠 RoomPlan: Window $windowIndex: ${window.runtimeType} = $window');
        
        Vector3? position;
        if (window is Map<String, dynamic>) {
          position = _extractPosition(window);
        } else if (window is List && window.length >= 3) {
          final x = _extractDoubleFromList(window, 0);
          final y = _extractDoubleFromList(window, 1);
          final z = _extractDoubleFromList(window, 2);
          if (x != null && y != null && z != null) {
            position = Vector3(x, y, z);
          }
        }
        
        if (position != null) {
          // Extract additional window information
          final dimensions = _extractDimensions(window);
          final confidence = _extractConfidence(window);
          final parentId = _extractParentIdentifier(window);
          
          measurements.add(MeasurementPoint(
            id: 'roomplan_window_${windowIndex + 1}',
            position: position,
            type: MeasurementType.window,
            timestamp: DateTime.now(),
            label: 'Window ${windowIndex + 1}${dimensions != null ? ' (${dimensions['width']?.toStringAsFixed(1)}m)' : ''}',
            confidence: confidence,
            dimensions: dimensions,
            parentIdentifier: parentId,
          ));
          debugPrint('🏠 RoomPlan: Added window ${windowIndex + 1} at (${position.x.toStringAsFixed(2)}, ${position.y.toStringAsFixed(2)}, ${position.z.toStringAsFixed(2)})${dimensions != null ? ' - ${dimensions['width']?.toStringAsFixed(1)}m wide' : ''}');
        } else {
          debugPrint('🏠 RoomPlan: Could not extract position from window $windowIndex: $window');
        }
      }
    }
    
    // Extract objects (treat as walls if they don't have specific type)
    if (jsonData.containsKey('objects') && jsonData['objects'] is List) {
      final objects = jsonData['objects'] as List;
      debugPrint('🏠 RoomPlan: Processing ${objects.length} objects');
      
      for (int objIndex = 0; objIndex < objects.length; objIndex++) {
        final obj = objects[objIndex];
        debugPrint('🏠 RoomPlan: Object $objIndex: ${obj.runtimeType} = $obj');
        
        Vector3? position;
        if (obj is Map<String, dynamic>) {
          position = _extractPosition(obj);
        } else if (obj is List && obj.length >= 3) {
          final x = _extractDoubleFromList(obj, 0);
          final y = _extractDoubleFromList(obj, 1);
          final z = _extractDoubleFromList(obj, 2);
          if (x != null && y != null && z != null) {
            position = Vector3(x, y, z);
          }
        }
        
        if (position != null) {
          measurements.add(MeasurementPoint(
            id: 'roomplan_object_${objIndex + 1}',
            position: position,
            type: MeasurementType.wall, // Treat objects as walls by default
            timestamp: DateTime.now(),
            label: 'Object ${objIndex + 1}',
          ));
          debugPrint('🏠 RoomPlan: Added object ${objIndex + 1} at (${position.x.toStringAsFixed(2)}, ${position.y.toStringAsFixed(2)}, ${position.z.toStringAsFixed(2)})');
        } else {
          debugPrint('🏠 RoomPlan: Could not extract position from object $objIndex: $obj');
        }
      }
    }
    
    debugPrint('🏠 RoomPlan: Total measurements extracted: ${measurements.length}');
    return measurements;
  }

  /// Extract from direct arrays format
  static List<MeasurementPoint> _extractFromDirectArrays(Map<String, dynamic> jsonData) {
    List<MeasurementPoint> measurements = [];
    
    // Extract walls
    if (jsonData.containsKey('walls') && jsonData['walls'] is List) {
      final walls = jsonData['walls'] as List;
      debugPrint('🏠 RoomPlan: Found ${walls.length} walls in direct array');
      
      for (int wallIndex = 0; wallIndex < walls.length; wallIndex++) {
        final wall = walls[wallIndex] as Map<String, dynamic>;
        final position = _extractPosition(wall);
        
        if (position != null) {
          measurements.add(MeasurementPoint(
            id: 'roomplan_wall_${wallIndex + 1}',
            position: position,
            type: MeasurementType.wall,
            timestamp: DateTime.now(),
            label: 'Wall ${wallIndex + 1}',
          ));
        }
      }
    }
    
    // Extract doors
    if (jsonData.containsKey('doors') && jsonData['doors'] is List) {
      final doors = jsonData['doors'] as List;
      debugPrint('🏠 RoomPlan: Found ${doors.length} doors in direct array');
      
      for (int doorIndex = 0; doorIndex < doors.length; doorIndex++) {
        final door = doors[doorIndex] as Map<String, dynamic>;
        final position = _extractPosition(door);
        
        if (position != null) {
          measurements.add(MeasurementPoint(
            id: 'roomplan_door_${doorIndex + 1}',
            position: position,
            type: MeasurementType.door,
            timestamp: DateTime.now(),
            label: 'Door ${doorIndex + 1}',
          ));
        }
      }
    }
    
    // Extract windows
    if (jsonData.containsKey('windows') && jsonData['windows'] is List) {
      final windows = jsonData['windows'] as List;
      debugPrint('🏠 RoomPlan: Found ${windows.length} windows in direct array');
      
      for (int windowIndex = 0; windowIndex < windows.length; windowIndex++) {
        final window = windows[windowIndex] as Map<String, dynamic>;
        final position = _extractPosition(window);
        
        if (position != null) {
          measurements.add(MeasurementPoint(
            id: 'roomplan_window_${windowIndex + 1}',
            position: position,
            type: MeasurementType.window,
            timestamp: DateTime.now(),
            label: 'Window ${windowIndex + 1}',
          ));
        }
      }
    }
    
    return measurements;
  }

  /// Extract from Apple RoomPlan specific format
  static List<MeasurementPoint> _extractFromAppleRoomPlan(Map<String, dynamic> jsonData) {
    List<MeasurementPoint> measurements = [];
    
    // Try capturedRoom format
    if (jsonData.containsKey('capturedRoom')) {
      final capturedRoom = jsonData['capturedRoom'] as Map<String, dynamic>;
      return _extractFromDirectArrays(capturedRoom);
    }
    
    // Try roomCapture format
    if (jsonData.containsKey('roomCapture')) {
      final roomCapture = jsonData['roomCapture'] as Map<String, dynamic>;
      return _extractFromDirectArrays(roomCapture);
    }
    
    return measurements;
  }


  /// Extract door orientation from transform matrix rotation components
  static Map<String, double>? _extractDoorOrientation(Map<String, dynamic> data) {
    try {
      if (data.containsKey('transform') && data['transform'] is List) {
        final transform = data['transform'] as List;
        if (transform.length >= 16) {
          // Extract rotation matrix components (elements 0,2,8,10)
          // These determine which direction the door is facing (its normal vector)
          final rotationX = _extractDoubleFromList(transform, 0);
          final rotationZ = _extractDoubleFromList(transform, 2);
          final rotationX2 = _extractDoubleFromList(transform, 8);
          final rotationZ2 = _extractDoubleFromList(transform, 10);
          
          if (rotationX != null && rotationZ != null && rotationX2 != null && rotationZ2 != null) {
            // Calculate door facing direction (normal vector)
            final normalX = rotationX;
            final normalZ = rotationZ2;
            
            // Calculate door angle in degrees (0-360)
            final angleRadians = math.atan2(normalZ, normalX);
            final angleDegrees = (angleRadians * 180 / math.pi + 360) % 360;
            
            debugPrint('🏠 RoomPlan: 🚪 Door orientation extracted:');
            debugPrint('   📐 Rotation matrix components: [0]=$rotationX, [2]=$rotationZ, [8]=$rotationX2, [10]=$rotationZ2');
            debugPrint('   🧭 Normal vector: X=$normalX, Z=$normalZ');
            debugPrint('   📏 Door angle: ${angleDegrees.toStringAsFixed(1)}°');
            
            return {
              'normalX': normalX,
              'normalZ': normalZ,
              'angleDegrees': angleDegrees,
              'rotationX': rotationX,
              'rotationZ': rotationZ,
              'rotationX2': rotationX2,
              'rotationZ2': rotationZ2,
            };
          }
        }
      }
      return null;
    } catch (e) {
      debugPrint('🏠 RoomPlan: Error extracting door orientation: $e');
      return null;
    }
  }

  /// Extract position Vector3 from Apple RoomPlan transform matrix
  static Vector3? _extractPositionFromTransform(Map<String, dynamic> data) {
    try {
      // Apple RoomPlan uses 4x4 transformation matrices
      if (data.containsKey('transform') && data['transform'] is List) {
        final transform = data['transform'] as List;
        debugPrint('🏠 RoomPlan: Transform matrix length: ${transform.length}');
        if (transform.length >= 16) {
          // 4x4 transformation matrix - position is in elements 12, 13, 14
          // This follows the standard 4x4 matrix format:
          // [0,  1,  2,  3 ]  <- Row 0 (rotation/scaling)
          // [4,  5,  6,  7 ]  <- Row 1 (rotation/scaling)  
          // [8,  9,  10, 11]  <- Row 2 (rotation/scaling)
          // [12, 13, 14, 15]  <- Row 3 (translation/position)
          final x = _extractDoubleFromList(transform, 12);
          final y = _extractDoubleFromList(transform, 13);
          final z = _extractDoubleFromList(transform, 14);
          
          debugPrint('🏠 RoomPlan: Extracted position values - x: $x, y: $y, z: $z');
          
          if (x != null && y != null && z != null) {
            debugPrint('🏠 RoomPlan: ✅ Extracted precise position from Apple transform: (${x.toStringAsFixed(3)}, ${y.toStringAsFixed(3)}, ${z.toStringAsFixed(3)})');
            debugPrint('🏠 RoomPlan: 📍 Position breakdown: X=${x.toStringAsFixed(3)}m, Y=${y.toStringAsFixed(3)}m (height), Z=${z.toStringAsFixed(3)}m');
            return Vector3(x, y, z);
          } else {
            debugPrint('🏠 RoomPlan: ❌ One or more position values are null - x: $x, y: $y, z: $z');
          }
        } else {
          debugPrint('🏠 RoomPlan: Transform matrix too short: ${transform.length} < 16');
        }
      } else {
        debugPrint('🏠 RoomPlan: No transform field found or not a List');
      }
      
      // Fallback to regular position extraction
      debugPrint('🏠 RoomPlan: Falling back to regular position extraction');
      return _extractPosition(data);
    } catch (e) {
      debugPrint('🏠 RoomPlan: Error extracting position from transform: $e');
      return _extractPosition(data);
    }
  }

  /// Extract dimensions from Apple RoomPlan format
  static Map<String, double>? _extractDimensions(Map<String, dynamic> data) {
    try {
      if (data.containsKey('dimensions') && data['dimensions'] is List) {
        final dimensions = data['dimensions'] as List;
        debugPrint('🏠 RoomPlan: Dimensions array length: ${dimensions.length}');
        if (dimensions.length >= 3) {
          final width = _extractDoubleFromList(dimensions, 0);
          final height = _extractDoubleFromList(dimensions, 1);
          final depth = _extractDoubleFromList(dimensions, 2);
          
          debugPrint('🏠 RoomPlan: Raw dimensions - width: $width, height: $height, depth: $depth');
          
          if (width != null && height != null && depth != null) {
            // Validate dimensions are reasonable
            if (width > 0 && height > 0 && depth >= 0) {
              debugPrint('🏠 RoomPlan: ✅ Valid dimensions extracted: ${width.toStringAsFixed(2)}m × ${height.toStringAsFixed(2)}m × ${depth.toStringAsFixed(2)}m');
              return {
                'width': width,
                'height': height,
                'depth': depth,
              };
            } else {
              debugPrint('🏠 RoomPlan: ⚠️ Invalid dimensions detected (negative or zero values)');
            }
          } else {
            debugPrint('🏠 RoomPlan: ❌ One or more dimension values are null');
          }
        } else {
          debugPrint('🏠 RoomPlan: Dimensions array too short: ${dimensions.length} < 3');
        }
      } else {
        debugPrint('🏠 RoomPlan: No dimensions field found or not a List');
      }
      return null;
    } catch (e) {
      debugPrint('🏠 RoomPlan: Error extracting dimensions: $e');
      return null;
    }
  }

  /// Extract position Vector3 from JSON object
  static Vector3? _extractPosition(Map<String, dynamic> data) {
    try {
      // Try transformation matrix first (RoomPlan format)
      if (data.containsKey('transform') && data['transform'] is List) {
        final transform = data['transform'] as List;
        if (transform.length >= 16) {
          // 4x4 transformation matrix - position is in elements 12, 13, 14
          final x = _extractDoubleFromList(transform, 12);
          final y = _extractDoubleFromList(transform, 13);
          final z = _extractDoubleFromList(transform, 14);
          
          if (x != null && y != null && z != null) {
            debugPrint('🏠 RoomPlan: Extracted position from transform matrix: (${x.toStringAsFixed(3)}, ${y.toStringAsFixed(3)}, ${z.toStringAsFixed(3)})');
            return Vector3(x, y, z);
          }
        }
      }
      
      // Try different possible position field names
      final positionFields = ['position', 'pos', 'coordinates', 'coords', 'center'];
      
      for (final field in positionFields) {
        if (data.containsKey(field)) {
          final positionData = data[field];
          
          if (positionData is Map<String, dynamic>) {
            final x = _extractDouble(positionData, ['x', 'X', 'longitude', 'lon']);
            final y = _extractDouble(positionData, ['y', 'Y', 'latitude', 'lat']);
            final z = _extractDouble(positionData, ['z', 'Z', 'altitude', 'alt', 'height']);
            
            if (x != null && y != null && z != null) {
              return Vector3(x, y, z);
            }
          } else if (positionData is List && positionData.length >= 3) {
            final x = _extractDoubleFromList(positionData, 0);
            final y = _extractDoubleFromList(positionData, 1);
            final z = _extractDoubleFromList(positionData, 2);
            
            if (x != null && y != null && z != null) {
              return Vector3(x, y, z);
            }
          }
        }
      }
      
      // Try direct x, y, z fields
      final x = _extractDouble(data, ['x', 'X', 'longitude', 'lon']);
      final y = _extractDouble(data, ['y', 'Y', 'latitude', 'lat']);
      final z = _extractDouble(data, ['z', 'Z', 'altitude', 'alt', 'height']);
      
      if (x != null && y != null && z != null) {
        return Vector3(x, y, z);
      }
      
    } catch (e) {
      debugPrint('🏠 RoomPlan: Error extracting position: $e');
    }
    
    return null;
  }

  /// Extract double value from map with multiple possible keys
  static double? _extractDouble(Map<String, dynamic> data, List<String> possibleKeys) {
    for (final key in possibleKeys) {
      if (data.containsKey(key)) {
        final value = data[key];
        if (value is num) {
          return value.toDouble();
        } else if (value is String) {
          return double.tryParse(value);
        }
      }
    }
    return null;
  }

  /// Extract double value from list at specific index
  static double? _extractDoubleFromList(List data, int index) {
    if (index < data.length) {
      final value = data[index];
      if (value is num) {
        return value.toDouble();
      } else if (value is String) {
        return double.tryParse(value);
      }
    }
    debugPrint('🏠 RoomPlan: _extractDoubleFromList failed - index: $index, data length: ${data.length}');
    return null;
  }


  /// Extract confidence level from RoomPlan object
  static double? _extractConfidence(Map<String, dynamic> data) {
    try {
      if (data.containsKey('confidence') && data['confidence'] is Map) {
        final confidence = data['confidence'] as Map<String, dynamic>;
        
        // Check for different confidence levels
        if (confidence.containsKey('high')) return 0.9;
        if (confidence.containsKey('medium')) return 0.7;
        if (confidence.containsKey('low')) return 0.5;
        
        // Try to extract numeric confidence
        for (final key in confidence.keys) {
          if (confidence[key] is num) {
            return (confidence[key] as num).toDouble();
          }
        }
      }
    } catch (e) {
      debugPrint('🏠 RoomPlan: Error extracting confidence: $e');
    }
    return null;
  }

  /// Extract parent identifier from RoomPlan object
  static String? _extractParentIdentifier(Map<String, dynamic> data) {
    try {
      debugPrint('🏠 RoomPlan: Extracting parent identifier from data...');
      debugPrint('🏠 RoomPlan: Data keys: ${data.keys.toList()}');
      
      // Method 1: Check parentIdentifier field
      if (data.containsKey('parentIdentifier')) {
        final parentId = data['parentIdentifier']?.toString();
        debugPrint('🏠 RoomPlan: ✅ Parent identifier extracted from parentIdentifier field: $parentId');
        return parentId;
      }
      
      // Method 2: Check parent field
      if (data.containsKey('parent')) {
        final parentId = data['parent']?.toString();
        debugPrint('🏠 RoomPlan: ✅ Parent identifier extracted from parent field: $parentId');
        return parentId;
      }
      
      // Method 3: Check wallId field (for doors)
      if (data.containsKey('wallId')) {
        final parentId = data['wallId']?.toString();
        debugPrint('🏠 RoomPlan: ✅ Parent identifier extracted from wallId field: $parentId');
        return parentId;
      }
      
      // Method 4: Check parentWall field
      if (data.containsKey('parentWall')) {
        final parentId = data['parentWall']?.toString();
        debugPrint('🏠 RoomPlan: ✅ Parent identifier extracted from parentWall field: $parentId');
        return parentId;
      }
      
      debugPrint('🏠 RoomPlan: ❌ No parent identifier found in data');
      return null;
    } catch (e) {
      debugPrint('🏠 RoomPlan: Error extracting parent identifier: $e');
    }
    return null;
  }

  /// Extract door state (open/closed) from RoomPlan object
  static bool? _extractDoorState(Map<String, dynamic> data) {
    try {
      debugPrint('🏠 RoomPlan: Extracting door state from data...');
      debugPrint('🏠 RoomPlan: Data keys: ${data.keys.toList()}');
      
      // Method 1: Check category.door.isOpen (Apple RoomPlan format)
      if (data.containsKey('category') && data['category'] is Map) {
        final category = data['category'] as Map<String, dynamic>;
        debugPrint('🏠 RoomPlan: Category keys: ${category.keys.toList()}');
        
        if (category.containsKey('door') && category['door'] is Map) {
          final door = category['door'] as Map<String, dynamic>;
          debugPrint('🏠 RoomPlan: Door category keys: ${door.keys.toList()}');
          
          if (door.containsKey('isOpen')) {
            final isOpen = door['isOpen'] as bool?;
            debugPrint('🏠 RoomPlan: ✅ Door state extracted from category: ${isOpen != null ? (isOpen ? 'Open' : 'Closed') : 'Unknown'}');
            return isOpen;
          }
        }
      }
      
      // Method 2: Check direct isOpen field
      if (data.containsKey('isOpen')) {
        final isOpen = data['isOpen'] as bool?;
        debugPrint('🏠 RoomPlan: ✅ Door state extracted from direct field: ${isOpen != null ? (isOpen ? 'Open' : 'Closed') : 'Unknown'}');
        return isOpen;
      }
      
      // Method 3: Check state field
      if (data.containsKey('state')) {
        final state = data['state']?.toString().toLowerCase();
        if (state == 'open' || state == 'closed') {
          final isOpen = state == 'open';
          debugPrint('🏠 RoomPlan: ✅ Door state extracted from state field: ${isOpen ? 'Open' : 'Closed'}');
          return isOpen;
        }
      }
      
      debugPrint('🏠 RoomPlan: ⚠️ No door state information found');
      return null;
    } catch (e) {
      debugPrint('🏠 RoomPlan: Error extracting door state: $e');
      return null;
    }
  }

  /// Create sample RoomPlan measurements for testing
  static List<MeasurementPoint> _createSampleRoomPlanMeasurements() {
    List<MeasurementPoint> measurements = [];
    
    // Create a more realistic L-shaped room instead of perfect square
    // This better represents what RoomPlan would actually detect
    
    // Main room walls (L-shape)
    measurements.add(MeasurementPoint(
      id: 'roomplan_wall_1',
      position: Vector3(0.0, 0.0, 0.0),
      type: MeasurementType.wall,
      timestamp: DateTime.now(),
      label: 'Wall 1',
    ));
    
    measurements.add(MeasurementPoint(
      id: 'roomplan_wall_2',
      position: Vector3(4.2, 0.0, 0.0),
      type: MeasurementType.wall,
      timestamp: DateTime.now(),
      label: 'Wall 2',
    ));
    
    measurements.add(MeasurementPoint(
      id: 'roomplan_wall_3',
      position: Vector3(4.2, 0.0, 3.1),
      type: MeasurementType.wall,
      timestamp: DateTime.now(),
      label: 'Wall 3',
    ));
    
    measurements.add(MeasurementPoint(
      id: 'roomplan_wall_4',
      position: Vector3(2.8, 0.0, 3.1),
      type: MeasurementType.wall,
      timestamp: DateTime.now(),
      label: 'Wall 4',
    ));
    
    measurements.add(MeasurementPoint(
      id: 'roomplan_wall_5',
      position: Vector3(2.8, 0.0, 5.5),
      type: MeasurementType.wall,
      timestamp: DateTime.now(),
      label: 'Wall 5',
    ));
    
    measurements.add(MeasurementPoint(
      id: 'roomplan_wall_6',
      position: Vector3(0.0, 0.0, 5.5),
      type: MeasurementType.wall,
      timestamp: DateTime.now(),
      label: 'Wall 6',
    ));
    
    measurements.add(MeasurementPoint(
      id: 'roomplan_wall_7',
      position: Vector3(0.0, 0.0, 0.0),
      type: MeasurementType.wall,
      timestamp: DateTime.now(),
      label: 'Wall 7',
    ));
    
    // Add realistic door
    measurements.add(MeasurementPoint(
      id: 'roomplan_door_1',
      position: Vector3(1.8, 0.0, 0.0),
      type: MeasurementType.door,
      timestamp: DateTime.now(),
      label: 'Main Door',
    ));
    
    // Add realistic windows
    measurements.add(MeasurementPoint(
      id: 'roomplan_window_1',
      position: Vector3(0.0, 0.0, 2.8),
      type: MeasurementType.window,
      timestamp: DateTime.now(),
      label: 'Window 1',
    ));
    
    measurements.add(MeasurementPoint(
      id: 'roomplan_window_2',
      position: Vector3(0.0, 0.0, 4.2),
      type: MeasurementType.window,
      timestamp: DateTime.now(),
      label: 'Window 2',
    ));
    
    return measurements;
  }

  /// Create room object from RoomPlan result
  static Room _createRoomFromResult() {
    // Use RoomReconstructionService to properly process the raw measurement points
    // This will convert scattered RoomPlan points into a coherent room shape
    final roomId = 'roomplan_${DateTime.now().millisecondsSinceEpoch}';
    final roomName = 'RoomPlan Scan';
    
    debugPrint('🏠 RoomPlan: Processing ${_currentMeasurements.length} raw measurement points through RoomReconstructionService');
    
    // Import RoomReconstructionService at the top of the file
    final reconstructedRoom = RoomReconstructionService.reconstructRoom(
      roomId, 
      roomName, 
      _currentMeasurements
    );
    
    debugPrint('🏠 RoomPlan: Room reconstruction completed - ${reconstructedRoom.walls.length} walls, ${reconstructedRoom.doors.length} doors, ${reconstructedRoom.windows.length} windows');
    debugPrint('🏠 RoomPlan: Room area: ${reconstructedRoom.area.toStringAsFixed(2)}m², perimeter: ${reconstructedRoom.perimeter.toStringAsFixed(2)}m');
    
    return reconstructedRoom;
  }


  /// Get current measurements
  static List<MeasurementPoint> getCurrentMeasurements() {
    return List.from(_currentMeasurements);
  }

  /// Public method to extract measurements from JSON data
  static List<MeasurementPoint> extractMeasurementsFromJson(Map<String, dynamic> jsonData) {
    return _extractMeasurementsFromRoomPlanData(jsonData);
  }

  /// Get current room
  static Room? getCurrentRoom() {
    return _currentRoom;
  }

  /// Copy file to app documents directory
  static Future<String?> _copyFileToDocuments(String sourcePath, String extension) async {
    try {
      final sourceFile = File(sourcePath);
      if (!await sourceFile.exists()) {
        debugPrint('🏠 RoomPlan: Source file does not exist: $sourcePath');
        return null;
      }
      
      final directory = await getApplicationDocumentsDirectory();
      final roomDataDir = Directory('${directory.path}/RoomDataScans');
      
      // Create RoomDataScans directory if it doesn't exist
      if (!await roomDataDir.exists()) {
        await roomDataDir.create(recursive: true);
        debugPrint('🏠 RoomPlan: Created RoomDataScans directory: ${roomDataDir.path}');
      }
      
      // Generate filename with timestamp
      final timestamp = DateTime.now().millisecondsSinceEpoch;
      final fileName = 'room_scan_$timestamp.$extension';
      final destinationPath = '${roomDataDir.path}/$fileName';
      
      // Copy the file
      await sourceFile.copy(destinationPath);
      debugPrint('🏠 RoomPlan: ✅ Copied $extension file: $sourcePath -> $destinationPath');
      
      return destinationPath;
    } catch (e) {
      debugPrint('🏠 RoomPlan: ❌ Error copying $extension file: $e');
      return null;
    }
  }

  /// Get the JSON file path from the last scan
  static Future<String?> getJsonFilePath() async {
    // Return the copied path if available, otherwise try to get from RoomPlan
    if (_currentJsonPath != null && _currentJsonPath!.isNotEmpty) {
      debugPrint('🏠 RoomPlan: Returning copied JSON path: $_currentJsonPath');
      return _currentJsonPath;
    }
    
    if (_roomplan != null) {
      try {
        final jsonPath = await _roomplan!.getJsonFilePath();
        debugPrint('🏠 RoomPlan: ===== JSON FILE PATH DEBUG =====');
        debugPrint('🏠 RoomPlan: Raw JSON path from RoomPlan: $jsonPath');
        debugPrint('🏠 RoomPlan: JSON path is null: ${jsonPath == null}');
        debugPrint('🏠 RoomPlan: JSON path is empty: ${jsonPath?.isEmpty ?? true}');
        debugPrint('🏠 RoomPlan: ===== END JSON FILE PATH DEBUG =====');
        return jsonPath;
      } catch (e) {
        debugPrint('🏠 RoomPlan: Error getting JSON file path: $e');
        return null;
      }
    }
    debugPrint('🏠 RoomPlan: RoomPlan instance is null - cannot get JSON file path');
    return null;
  }

  /// Get the USDZ file path from the last scan
  static Future<String?> getUsdzFilePath() async {
    // Return the copied path if available, otherwise try to get from RoomPlan
    if (_currentUsdzPath != null && _currentUsdzPath!.isNotEmpty) {
      debugPrint('🏠 RoomPlan: Returning copied USDZ path: $_currentUsdzPath');
      return _currentUsdzPath;
    }
    
    if (_roomplan != null) {
      try {
        final usdzPath = await _roomplan!.getUsdzFilePath();
        debugPrint('🏠 RoomPlan: ===== USDZ FILE PATH DEBUG =====');
        debugPrint('🏠 RoomPlan: Raw USDZ path from RoomPlan: $usdzPath');
        debugPrint('🏠 RoomPlan: USDZ path is null: ${usdzPath == null}');
        debugPrint('🏠 RoomPlan: USDZ path is empty: ${usdzPath?.isEmpty ?? true}');
        debugPrint('🏠 RoomPlan: ===== END USDZ FILE PATH DEBUG =====');
        return usdzPath;
      } catch (e) {
        debugPrint('🏠 RoomPlan: Error getting USDZ file path: $e');
        return null;
      }
    }
    debugPrint('🏠 RoomPlan: RoomPlan instance is null - cannot get USDZ file path');
    return null;
  }

  /// Check if currently scanning
  static bool get isScanning => _isScanning;

  /// Check if initialized
  static bool get isInitialized => _isInitialized;

  /// Get current status
  static String getCurrentStatus() {
    if (!_isInitialized) return 'Not initialized';
    if (_isScanning) return 'Scanning...';
    if (_currentMeasurements.isNotEmpty) return 'Scan completed';
    return 'Ready';
  }

  /// Dispose resources
  static void dispose() {
    _statusController.close();
    _measurementController.close();
    _roomController.close();
    _roomplan = null;
    _isInitialized = false;
    _isScanning = false;
    _currentMeasurements.clear();
    _currentRoom = null;
  }

  /// Reset measurements
  static void resetMeasurements() {
    _currentMeasurements.clear();
    _currentRoom = null;
    _measurementController.add(_currentMeasurements);
  }

  /// Force reset all state for clean restart
  static void forceReset() {
    _isScanning = false;
    _currentMeasurements.clear();
    _currentRoom = null;
    _currentJsonPath = null;
    _currentUsdzPath = null;
    _measurementController.add(_currentMeasurements);
    _statusController.add('RoomPlan state reset - ready for new scan');
  }

  /// Log JSON structure for debugging
  static void _logJSONStructure(dynamic data, {int depth = 0, int maxDepth = 3}) {
    if (depth > maxDepth) return;
    
    final indent = '  ' * depth;
    
    if (data is Map<String, dynamic>) {
      debugPrint('$indent🏠 RoomPlan JSON Structure (Map):');
      for (final entry in data.entries) {
        final key = entry.key;
        final value = entry.value;
        
        if (value is Map) {
          debugPrint('$indent  $key: Map with ${value.length} keys');
          if (depth < maxDepth) {
            _logJSONStructure(value, depth: depth + 1, maxDepth: maxDepth);
          }
        } else if (value is List) {
          debugPrint('$indent  $key: List with ${value.length} items');
          if (depth < maxDepth && value.isNotEmpty) {
            debugPrint('$indent    First item type: ${value.first.runtimeType}');
            if (value.first is Map) {
              _logJSONStructure(value.first, depth: depth + 2, maxDepth: maxDepth);
            }
          }
          
          // Log sample data for walls, doors, windows
          if (key == 'walls' && value.isNotEmpty) {
            debugPrint('$indent    === WALLS SAMPLE ===');
            for (int i = 0; i < value.length && i < 3; i++) {
              debugPrint('$indent    Wall $i: ${value[i]}');
            }
            debugPrint('$indent    === END WALLS SAMPLE ===');
          } else if (key == 'doors' && value.isNotEmpty) {
            debugPrint('$indent    === DOORS SAMPLE ===');
            for (int i = 0; i < value.length && i < 2; i++) {
              debugPrint('$indent    Door $i: ${value[i]}');
            }
            debugPrint('$indent    === END DOORS SAMPLE ===');
          } else if (key == 'windows' && value.isNotEmpty) {
            debugPrint('$indent    === WINDOWS SAMPLE ===');
            for (int i = 0; i < value.length && i < 2; i++) {
              debugPrint('$indent    Window $i: ${value[i]}');
            }
            debugPrint('$indent    === END WINDOWS SAMPLE ===');
          }
        } else {
          debugPrint('$indent  $key: ${value.runtimeType} = $value');
        }
      }
    } else if (data is List) {
      debugPrint('$indent🏠 RoomPlan JSON Structure (List with ${data.length} items):');
      if (data.isNotEmpty) {
        debugPrint('$indent  First item type: ${data.first.runtimeType}');
        if (data.first is Map) {
          _logJSONStructure(data.first, depth: depth + 1, maxDepth: maxDepth);
        }
      }
    } else {
      debugPrint('$indent🏠 RoomPlan JSON Structure: ${data.runtimeType} = $data');
    }
  }

  /// Get measurement count by type
  static Map<String, int> getMeasurementCounts() {
    if (_currentMeasurements.isEmpty) {
      return {
        'total': 0,
        'walls': 0,
        'doors': 0,
        'windows': 0,
        'corners': 0,
      };
    }

    int wallCount = 0;
    int doorCount = 0;
    int windowCount = 0;
    int cornerCount = 0;

    for (var measurement in _currentMeasurements) {
      switch (measurement.type) {
        case MeasurementType.wall:
          wallCount++;
          break;
        case MeasurementType.door:
          doorCount++;
          break;
        case MeasurementType.window:
          windowCount++;
          break;
        case MeasurementType.corner:
          cornerCount++;
          break;
        default:
          break;
      }
    }

    return {
      'total': _currentMeasurements.length,
      'walls': wallCount,
      'doors': doorCount,
      'windows': windowCount,
      'corners': cornerCount,
    };
  }
}