import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/floor_plan.dart';
import '../models/measurement_point.dart';
import 'roomplan_service.dart';
import 'room_reconstruction_service.dart';

/// Service for storing and retrieving floor plans locally
class FloorPlanStorageService {
  static const String _recentPlansKey = 'recent_floor_plans';
  static const int _maxRecentPlans = 10;

  /// Save a floor plan to local storage
  static Future<bool> saveFloorPlan(FloorPlan floorPlan, {String? jsonFilePath, String? usdzFilePath}) async {
    try {
      print('💾 FloorPlanStorage: ===== SAVING FLOOR PLAN =====');
      print('💾 FloorPlanStorage: Floor Plan ID: ${floorPlan.id}');
      print('💾 FloorPlanStorage: Floor Plan Name: ${floorPlan.name}');
      print('💾 FloorPlanStorage: JSON File Path: $jsonFilePath');
      print('💾 FloorPlanStorage: USDZ File Path: $usdzFilePath');
      print('💾 FloorPlanStorage: JSON Path is null: ${jsonFilePath == null}');
      print('💾 FloorPlanStorage: JSON Path is empty: ${jsonFilePath?.isEmpty ?? true}');
      print('💾 FloorPlanStorage: USDZ Path is null: ${usdzFilePath == null}');
      print('💾 FloorPlanStorage: USDZ Path is empty: ${usdzFilePath?.isEmpty ?? true}');
      
      // Get the application documents directory
      final directory = await getApplicationDocumentsDirectory();
      final floorPlansDir = Directory('${directory.path}/floor_plans');
      
      // Create floor plans directory if it doesn't exist
      if (!await floorPlansDir.exists()) {
        await floorPlansDir.create(recursive: true);
      }
      
      // No need to save processed floor plan - we always load from JSON
      print('💾 FloorPlanStorage: Skipping processed floor plan save - will always load from JSON');
      
      // Store full absolute paths (no conversion needed)
      String? finalJsonPath = jsonFilePath;
      String? finalUsdzPath = usdzFilePath;
      
      // Validate paths
      if (finalJsonPath == null || finalJsonPath.isEmpty) {
        print('💾 FloorPlanStorage: ❌ No JSON file path provided - cannot save floor plan');
        return false;
      }
      
      print('💾 FloorPlanStorage: Storing full JSON path: $finalJsonPath');
      print('💾 FloorPlanStorage: Storing full USDZ path: $finalUsdzPath');
      
      await _addToRecentPlans(
        floorPlan.id, 
        floorPlan.name, 
        floorPlan.createdAt,
        finalJsonPath, // Store full absolute path
        finalUsdzPath ?? '', // Store full absolute USDZ path or empty string
        floorPlan.source,
      );
      
      print('💾 FloorPlanStorage: ===== END SAVING FLOOR PLAN =====');
      return true;
    } catch (e) {
      print('💾 FloorPlanStorage: Error saving floor plan: $e');
      return false;
    }
  }

  /// Load a floor plan from local storage
  static Future<FloorPlan?> loadFloorPlan(String floorPlanId) async {
    try {
      print('💾 FloorPlanStorage: Loading floor plan: $floorPlanId');
      
      final directory = await getApplicationDocumentsDirectory();
      final file = File('${directory.path}/floor_plans/$floorPlanId.json');
      
      if (!await file.exists()) {
        print('💾 FloorPlanStorage: Floor plan file not found: ${file.path}');
        return null;
      }
      
      final jsonString = await file.readAsString();
      final jsonData = jsonDecode(jsonString) as Map<String, dynamic>;
      final floorPlan = FloorPlan.fromJson(jsonData);
      
      print('💾 FloorPlanStorage: Floor plan loaded successfully');
      return floorPlan;
    } catch (e) {
      print('💾 FloorPlanStorage: Error loading floor plan: $e');
      return null;
    }
  }

  /// Load a floor plan from iPad JSON file path (regenerates from original data)
  static Future<FloorPlan?> loadFloorPlanFromJsonPath(String jsonFilePath) async {
    try {
      print('💾 FloorPlanStorage: ===== LOADING FROM IPAD JSON FILE PATH =====');
      print('💾 FloorPlanStorage: Original JSON file path: $jsonFilePath');
      
      // Try to resolve the file path - handle both absolute and relative paths
      String resolvedPath = jsonFilePath;
      
      // NEW: If path is just a filename (no slashes), search for it in RoomDataScans
      if (!jsonFilePath.contains('/')) {
        print('💾 FloorPlanStorage: Path is just a filename, searching in RoomDataScans...');
        final directory = await getApplicationDocumentsDirectory();
        final roomDataDir = Directory('${directory.path}/RoomDataScans');
        
        if (await roomDataDir.exists()) {
          final searchPath = '${roomDataDir.path}/$jsonFilePath';
          if (await File(searchPath).exists()) {
            resolvedPath = searchPath;
            print('💾 FloorPlanStorage: ✅ Found file at: $resolvedPath');
          } else {
            print('💾 FloorPlanStorage: ❌ File not found in RoomDataScans: $searchPath');
          }
        }
      }
      
      // If it's an absolute path that doesn't exist, try to find the file by name
      if (jsonFilePath.startsWith('/var/mobile/Containers/')) {
        final fileName = jsonFilePath.split('/').last;
        print('💾 FloorPlanStorage: Detected absolute path, extracting filename: $fileName');
        
        // Try to find the file in the current application directory
        try {
          final directory = await getApplicationDocumentsDirectory();
          final roomDataDir = Directory('${directory.path}/RoomDataScans');
          if (await roomDataDir.exists()) {
            final files = await roomDataDir.list().toList();
            final jsonFiles = files.where((f) => f.path.endsWith('.json')).toList();
            print('💾 FloorPlanStorage: Available JSON files: ${jsonFiles.map((f) => f.path.split('/').last).join(', ')}');
            
            // Find the file with the same name
            final matchingFile = jsonFiles.firstWhere(
              (f) => f.path.split('/').last == fileName,
              orElse: () => jsonFiles.isNotEmpty ? jsonFiles.first : File(''),
            );
            
            if (matchingFile.path.isNotEmpty) {
              resolvedPath = matchingFile.path;
              print('💾 FloorPlanStorage: ✅ Found matching file: $resolvedPath');
            }
          }
        } catch (e) {
          print('💾 FloorPlanStorage: Error finding file by name: $e');
        }
      }
      
      print('💾 FloorPlanStorage: Resolved JSON file path: $resolvedPath');
      print('💾 FloorPlanStorage: File exists: ${await File(resolvedPath).exists()}');
      
      final file = File(resolvedPath);
      if (!await file.exists()) {
        print('💾 FloorPlanStorage: ❌ JSON file not found: $resolvedPath');
        return null;
      }
      
      print('💾 FloorPlanStorage: ✅ iPad file found, proceeding with processing...');
      
      // Read the original RoomPlan JSON from iPad storage
      final jsonString = await file.readAsString();
      final jsonData = jsonDecode(jsonString) as Map<String, dynamic>;
      
      print('💾 FloorPlanStorage: JSON file loaded, processing with current algorithms...');
      print('💾 FloorPlanStorage: JSON data keys: ${jsonData.keys.toList()}');
      
      // Process the JSON with RoomPlanService to get proper room data
      // This will use the current (fixed) algorithms for door detection
      final measurements = RoomPlanService.extractMeasurementsFromJson(jsonData);
      print('💾 FloorPlanStorage: Extracted ${measurements.length} measurement points from JSON');
      
      // Count doors and windows
      final doorCount = measurements.where((m) => m.type == MeasurementType.door).length;
      final windowCount = measurements.where((m) => m.type == MeasurementType.window).length;
      print('💾 FloorPlanStorage: Found $doorCount doors and $windowCount windows in JSON');
      
      // Create room from measurements using RoomReconstructionService
      final room = RoomReconstructionService.reconstructRoom(
        'regenerated_room_${DateTime.now().millisecondsSinceEpoch}',
        'Regenerated Room',
        measurements,
      );
      print('💾 FloorPlanStorage: Reconstructed room successfully');
      
      // Create floor plan with processed data
      final floorPlan = FloorPlan(
        id: 'regenerated_${DateTime.now().millisecondsSinceEpoch}',
        name: 'Regenerated Floor Plan ${DateTime.now().day}/${DateTime.now().month}/${DateTime.now().year}',
        rooms: [room],
        totalArea: room.area,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
        source: FloorPlanSource.lidar,
        metadata: {
          'jsonFilePath': jsonFilePath,
          'regeneratedFromJson': true,
          'originalDoorCount': doorCount,
          'originalWindowCount': windowCount,
        },
      );
      
      print('💾 FloorPlanStorage: ✅ Floor plan regenerated successfully from iPad JSON');
      print('💾 FloorPlanStorage: Final: 1 room, ${floorPlan.doorCount} doors, ${floorPlan.windowCount} windows');
      print('💾 FloorPlanStorage: ===== END IPAD JSON FILE PATH LOADING =====');
      return floorPlan;
    } catch (e) {
      print('💾 FloorPlanStorage: ❌ Error loading floor plan from iPad JSON: $e');
      print('💾 FloorPlanStorage: ===== END IPAD JSON FILE PATH LOADING (ERROR) =====');
      return null;
    }
  }

  /// Get list of recent floor plans
  static Future<List<RecentFloorPlan>> getRecentFloorPlans() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final recentPlansJson = prefs.getString(_recentPlansKey);
      
      if (recentPlansJson == null) {
        return [];
      }
      
      final List<dynamic> recentPlansList = jsonDecode(recentPlansJson);
      final recentPlans = recentPlansList
          .map((json) => RecentFloorPlan.fromJson(json))
          .toList();
      
      // Sort by date (newest first)
      recentPlans.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      
      print('💾 FloorPlanStorage: Found ${recentPlans.length} recent floor plans');
      for (int i = 0; i < recentPlans.length; i++) {
        final plan = recentPlans[i];
        print('💾 FloorPlanStorage: Plan $i - ID: ${plan.id}, Name: ${plan.name}, JSON Path: "${plan.jsonFilePath}", Source: ${plan.source}');
      }
      return recentPlans;
    } catch (e) {
      print('💾 FloorPlanStorage: Error getting recent floor plans: $e');
      return [];
    }
  }

  /// Add a floor plan to recent plans list
  static Future<void> _addToRecentPlans(
    String id,
    String name,
    DateTime createdAt,
    String jsonFilePath,
    String usdzFilePath,
    FloorPlanSource source,
  ) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final recentPlansJson = prefs.getString(_recentPlansKey);
      
      List<RecentFloorPlan> recentPlans = [];
      if (recentPlansJson != null) {
        final List<dynamic> recentPlansList = jsonDecode(recentPlansJson);
        recentPlans = recentPlansList
            .map((json) => RecentFloorPlan.fromJson(json))
            .toList();
      }
      
      // Remove existing entry if present (to update it)
      recentPlans.removeWhere((plan) => plan.id == id);
      
      // Add new entry at the beginning
      recentPlans.insert(
        0,
        RecentFloorPlan(
          id: id,
          name: name,
          createdAt: createdAt,
          jsonFilePath: jsonFilePath,
          usdzFilePath: usdzFilePath,
          source: source,
        ),
      );
      
      // Keep only the most recent plans
      if (recentPlans.length > _maxRecentPlans) {
        recentPlans = recentPlans.sublist(0, _maxRecentPlans);
      }
      
      // Save updated list
      final updatedJson = jsonEncode(
        recentPlans.map((plan) => plan.toJson()).toList(),
      );
      await prefs.setString(_recentPlansKey, updatedJson);
      
      print('💾 FloorPlanStorage: Added to recent plans: $name');
    } catch (e) {
      print('💾 FloorPlanStorage: Error adding to recent plans: $e');
    }
  }

  /// Delete a floor plan from storage
  static Future<bool> deleteFloorPlan(String floorPlanId) async {
    try {
      print('💾 FloorPlanStorage: Deleting floor plan: $floorPlanId');
      
      final directory = await getApplicationDocumentsDirectory();
      final file = File('${directory.path}/floor_plans/$floorPlanId.json');
      
      if (await file.exists()) {
        await file.delete();
      }
      
      // Remove from recent plans
      final prefs = await SharedPreferences.getInstance();
      final recentPlansJson = prefs.getString(_recentPlansKey);
      
      if (recentPlansJson != null) {
        final List<dynamic> recentPlansList = jsonDecode(recentPlansJson);
        final recentPlans = recentPlansList
            .map((json) => RecentFloorPlan.fromJson(json))
            .toList();
        
        recentPlans.removeWhere((plan) => plan.id == floorPlanId);
        
        final updatedJson = jsonEncode(
          recentPlans.map((plan) => plan.toJson()).toList(),
        );
        await prefs.setString(_recentPlansKey, updatedJson);
      }
      
      print('💾 FloorPlanStorage: Floor plan deleted successfully');
      return true;
    } catch (e) {
      print('💾 FloorPlanStorage: Error deleting floor plan: $e');
      return false;
    }
  }

  /// Update existing floor plan record with JSON and USDZ file paths
  static Future<bool> updateFloorPlanPaths(String floorPlanId, String jsonFilePath, {String? usdzFilePath}) async {
    try {
      print('💾 FloorPlanStorage: ===== UPDATING FLOOR PLAN JSON PATH =====');
      print('💾 FloorPlanStorage: Floor Plan ID: $floorPlanId');
      print('💾 FloorPlanStorage: New JSON Path: $jsonFilePath');
      print('💾 FloorPlanStorage: New USDZ Path: $usdzFilePath');
      
      final prefs = await SharedPreferences.getInstance();
      final recentPlansJson = prefs.getString(_recentPlansKey);
      
      if (recentPlansJson == null) {
        print('💾 FloorPlanStorage: ❌ No recent plans found to update');
        return false;
      }
      
      final List<dynamic> recentPlansList = jsonDecode(recentPlansJson);
      final recentPlans = recentPlansList
          .map((json) => RecentFloorPlan.fromJson(json))
          .toList();
      
      // Find and update the specific floor plan
      bool found = false;
      for (int i = 0; i < recentPlans.length; i++) {
        if (recentPlans[i].id == floorPlanId) {
          // Update the JSON path
          recentPlans[i] = RecentFloorPlan(
            id: recentPlans[i].id,
            name: recentPlans[i].name,
            createdAt: recentPlans[i].createdAt,
            jsonFilePath: jsonFilePath,
            usdzFilePath: usdzFilePath ?? recentPlans[i].usdzFilePath,
            source: recentPlans[i].source,
          );
          found = true;
          print('💾 FloorPlanStorage: ✅ Updated floor plan ${i + 1} with JSON path');
          break;
        }
      }
      
      if (!found) {
        print('💾 FloorPlanStorage: ❌ Floor plan not found: $floorPlanId');
        return false;
      }
      
      // Save updated list
      final updatedJson = jsonEncode(
        recentPlans.map((plan) => plan.toJson()).toList(),
      );
      await prefs.setString(_recentPlansKey, updatedJson);
      
      print('💾 FloorPlanStorage: ✅ Floor plan JSON path updated successfully');
      print('💾 FloorPlanStorage: ===== END UPDATING FLOOR PLAN JSON PATH =====');
      return true;
    } catch (e) {
      print('💾 FloorPlanStorage: ❌ Error updating floor plan JSON path: $e');
      return false;
    }
  }

  /// Add USDZ path to existing scan manually
  static Future<bool> addUsdzPathToExistingScan(String floorPlanId, String usdzFilePath) async {
    try {
      print('💾 FloorPlanStorage: ===== ADDING USDZ PATH TO EXISTING SCAN =====');
      print('💾 FloorPlanStorage: Floor Plan ID: $floorPlanId');
      print('💾 FloorPlanStorage: USDZ Path: $usdzFilePath');
      
      final prefs = await SharedPreferences.getInstance();
      final recentPlansJson = prefs.getString(_recentPlansKey);
      
      if (recentPlansJson == null) {
        print('💾 FloorPlanStorage: ❌ No recent plans found to update');
        return false;
      }
      
      final List<dynamic> recentPlansList = jsonDecode(recentPlansJson);
      final recentPlans = recentPlansList
          .map((json) => RecentFloorPlan.fromJson(json))
          .toList();
      
      // Find and update the specific floor plan
      bool found = false;
      for (int i = 0; i < recentPlans.length; i++) {
        if (recentPlans[i].id == floorPlanId) {
          // Update the USDZ path
          recentPlans[i] = RecentFloorPlan(
            id: recentPlans[i].id,
            name: recentPlans[i].name,
            createdAt: recentPlans[i].createdAt,
            jsonFilePath: recentPlans[i].jsonFilePath,
            usdzFilePath: usdzFilePath,
            source: recentPlans[i].source,
          );
          found = true;
          print('💾 FloorPlanStorage: ✅ Updated floor plan ${i + 1} with USDZ path');
          break;
        }
      }
      
      if (!found) {
        print('💾 FloorPlanStorage: ❌ Floor plan not found: $floorPlanId');
        return false;
      }
      
      // Save updated list
      final updatedJson = jsonEncode(
        recentPlans.map((plan) => plan.toJson()).toList(),
      );
      await prefs.setString(_recentPlansKey, updatedJson);
      
      print('💾 FloorPlanStorage: ✅ Floor plan USDZ path updated successfully');
      print('💾 FloorPlanStorage: ===== END ADDING USDZ PATH TO EXISTING SCAN =====');
      return true;
    } catch (e) {
      print('💾 FloorPlanStorage: ❌ Error adding USDZ path to existing scan: $e');
      return false;
    }
  }

  /// Clear all floor plans
  static Future<bool> clearAllFloorPlans() async {
    try {
      print('💾 FloorPlanStorage: Clearing all floor plans');
      
      final directory = await getApplicationDocumentsDirectory();
      final floorPlansDir = Directory('${directory.path}/floor_plans');
      
      if (await floorPlansDir.exists()) {
        await floorPlansDir.delete(recursive: true);
      }
      
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_recentPlansKey);
      
      print('💾 FloorPlanStorage: All floor plans cleared');
      return true;
    } catch (e) {
      print('💾 FloorPlanStorage: Error clearing floor plans: $e');
      return false;
    }
  }
}

/// Model for recent floor plan metadata
class RecentFloorPlan {
  final String id;
  final String name;
  final DateTime createdAt;
  final String jsonFilePath; // Path to the original JSON file
  final String usdzFilePath; // Path to the original USDZ file
  final FloorPlanSource source;

  RecentFloorPlan({
    required this.id,
    required this.name,
    required this.createdAt,
    required this.jsonFilePath,
    required this.usdzFilePath,
    required this.source,
  });

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'createdAt': createdAt.toIso8601String(),
      'jsonFilePath': jsonFilePath,
      'usdzFilePath': usdzFilePath,
      'source': source.toString(),
    };
  }

  factory RecentFloorPlan.fromJson(Map<String, dynamic> json) {
    return RecentFloorPlan(
      id: json['id'] as String,
      name: json['name'] as String,
      createdAt: DateTime.parse(json['createdAt'] as String),
      jsonFilePath: json['jsonFilePath'] as String? ?? '',
      usdzFilePath: json['usdzFilePath'] as String? ?? '',
      source: FloorPlanSource.values.firstWhere(
        (e) => e.toString() == json['source'],
        orElse: () => FloorPlanSource.manual,
      ),
    );
  }
}

