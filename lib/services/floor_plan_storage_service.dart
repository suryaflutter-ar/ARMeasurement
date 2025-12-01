import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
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

  static Future<({String? jsonPath, String? usdzPath})> _persistPlanAssets({
    required String planId,
    String? jsonSourcePath,
    String? usdzSourcePath,
  }) async {
    final docsDir = await getApplicationDocumentsDirectory();
    final docsPath = docsDir.path;
    final planDir = Directory('$docsPath/floor_plans/$planId');
    await planDir.create(recursive: true);

    String? jsonRelative;
    String? usdzRelative;

    if (jsonSourcePath != null && jsonSourcePath.isNotEmpty) {
      final resolvedJson = await _resolveStoredPath(jsonSourcePath);
      if (resolvedJson != null) {
        final jsonSourceFile = File(resolvedJson);
        if (await jsonSourceFile.exists()) {
          final jsonDest = File('${planDir.path}/floorplan.json');
          await jsonSourceFile.copy(jsonDest.path);
          jsonRelative = _relativePathFromDocuments(docsPath, jsonDest.path);
        }
      }
    }

    if (usdzSourcePath != null && usdzSourcePath.isNotEmpty) {
      final resolvedUsdz = await _resolveStoredPath(usdzSourcePath);
      if (resolvedUsdz != null) {
        final usdzSourceFile = File(resolvedUsdz);
        if (await usdzSourceFile.exists()) {
          final usdzDest = File('${planDir.path}/model.usdz');
          await usdzSourceFile.copy(usdzDest.path);
          usdzRelative = _relativePathFromDocuments(docsPath, usdzDest.path);
        }
      }
    }

    return (jsonPath: jsonRelative, usdzPath: usdzRelative);
  }

  static String _relativePathFromDocuments(String documentsPath, String absolutePath) {
    if (absolutePath.startsWith(documentsPath)) {
      final relative = absolutePath.substring(documentsPath.length);
      if (relative.startsWith('/')) {
        return relative.substring(1);
      }
      return relative;
    }
    return absolutePath;
  }

  static Future<String?> _resolveStoredPath(String? storedPath) async {
    if (storedPath == null || storedPath.isEmpty) {
      return null;
    }

    final docsDir = await getApplicationDocumentsDirectory();
    final docsPath = docsDir.path;

    Future<String?> searchByFileName(String fileName) async {
      final searchDirs = [
        Directory('$docsPath/floor_plans'),
        Directory('$docsPath/RoomDataScans'),
      ];
      for (final dir in searchDirs) {
        if (await dir.exists()) {
          final entities = dir.listSync(recursive: true, followLinks: false);
          for (final entity in entities) {
            if (entity is File && entity.path.split('/').last == fileName) {
              return entity.path;
            }
          }
        }
      }
      return null;
    }

    // Already absolute path
    if (storedPath.startsWith('/')) {
      final candidate = File(storedPath);
      if (await candidate.exists()) {
        return candidate.path;
      }

      if (storedPath.contains('/Documents/')) {
        final suffix = storedPath.split('/Documents/').last;
        final reconstructed = '$docsPath/$suffix';
        if (await File(reconstructed).exists()) {
          return reconstructed;
        }
      }

      final fileName = storedPath.split('/').last;
      final resolved = await searchByFileName(fileName);
      if (resolved != null) {
        return resolved;
      }

      return storedPath;
    }

    final absoluteCandidate = '$docsPath/$storedPath';
    if (await File(absoluteCandidate).exists()) {
      return absoluteCandidate;
    }

    final fileName = storedPath.split('/').last;
    final resolved = await searchByFileName(fileName);
    return resolved ?? absoluteCandidate;
  }

  static Future<String?> resolveStoredPath(String? storedPath) => _resolveStoredPath(storedPath);

  /// Save a floor plan to local storage
  static Future<bool> saveFloorPlan(FloorPlan floorPlan, {String? jsonFilePath, String? usdzFilePath}) async {
    try {
      debugPrint('💾 FloorPlanStorage: ===== SAVING FLOOR PLAN =====');
      debugPrint('💾 FloorPlanStorage: Floor Plan ID: ${floorPlan.id}');
      debugPrint('💾 FloorPlanStorage: Floor Plan Name: ${floorPlan.name}');
      debugPrint('💾 FloorPlanStorage: JSON File Path: $jsonFilePath');
      debugPrint('💾 FloorPlanStorage: USDZ File Path: $usdzFilePath');
      debugPrint('💾 FloorPlanStorage: JSON Path is null: ${jsonFilePath == null}');
      debugPrint('💾 FloorPlanStorage: JSON Path is empty: ${jsonFilePath?.isEmpty ?? true}');
      debugPrint('💾 FloorPlanStorage: USDZ Path is null: ${usdzFilePath == null}');
      debugPrint('💾 FloorPlanStorage: USDZ Path is empty: ${usdzFilePath?.isEmpty ?? true}');
      
      // Get the application documents directory
      // Persist assets into app sandbox structure to ensure stability across launches
      final persistedPaths = await _persistPlanAssets(
        planId: floorPlan.id,
        jsonSourcePath: jsonFilePath,
        usdzSourcePath: usdzFilePath,
      );

      final finalJsonPath = persistedPaths.jsonPath;
      final finalUsdzPath = persistedPaths.usdzPath;

      if (finalJsonPath == null || finalJsonPath.isEmpty) {
        debugPrint('💾 FloorPlanStorage: ❌ Unable to persist JSON file - cannot save floor plan');
        return false;
      }

      debugPrint('💾 FloorPlanStorage: Stored JSON at: $finalJsonPath');
      debugPrint('💾 FloorPlanStorage: Stored USDZ at: $finalUsdzPath');

      await _addToRecentPlans(
        floorPlan.id, 
        floorPlan.name, 
        floorPlan.createdAt,
        finalJsonPath,
        finalUsdzPath ?? '',
        floorPlan.source,
      );
      
      debugPrint('💾 FloorPlanStorage: ===== END SAVING FLOOR PLAN =====');
      return true;
    } catch (e) {
      debugPrint('💾 FloorPlanStorage: Error saving floor plan: $e');
      return false;
    }
  }

  /// Load a floor plan from local storage
  static Future<FloorPlan?> loadFloorPlan(String floorPlanId) async {
    try {
      debugPrint('💾 FloorPlanStorage: Loading floor plan: $floorPlanId');
      
      final directory = await getApplicationDocumentsDirectory();
      final file = File('${directory.path}/floor_plans/$floorPlanId.json');
      
      if (!await file.exists()) {
        debugPrint('💾 FloorPlanStorage: Floor plan file not found: ${file.path}');
        return null;
      }
      
      final jsonString = await file.readAsString();
      final jsonData = jsonDecode(jsonString) as Map<String, dynamic>;
      final floorPlan = FloorPlan.fromJson(jsonData);
      
      debugPrint('💾 FloorPlanStorage: Floor plan loaded successfully');
      return floorPlan;
    } catch (e) {
      debugPrint('💾 FloorPlanStorage: Error loading floor plan: $e');
      return null;
    }
  }

  /// Load a floor plan from iPad JSON file path (regenerates from original data)
  static Future<FloorPlan?> loadFloorPlanFromJsonPath(String jsonFilePath) async {
    try {
      debugPrint('💾 FloorPlanStorage: ===== LOADING FROM IPAD JSON FILE PATH =====');
      debugPrint('💾 FloorPlanStorage: Original JSON file path: $jsonFilePath');
      
      final resolvedPath = await _resolveStoredPath(jsonFilePath) ?? jsonFilePath;
      
      debugPrint('💾 FloorPlanStorage: Resolved JSON file path: $resolvedPath');
      debugPrint('💾 FloorPlanStorage: File exists: ${await File(resolvedPath).exists()}');
      
      final file = File(resolvedPath);
      if (!await file.exists()) {
        debugPrint('💾 FloorPlanStorage: ❌ JSON file not found: $resolvedPath');
        return null;
      }
      
      debugPrint('💾 FloorPlanStorage: ✅ iPad file found, proceeding with processing...');
      
      // Read the original RoomPlan JSON from iPad storage
      final jsonString = await file.readAsString();
      final jsonData = jsonDecode(jsonString) as Map<String, dynamic>;
      
      debugPrint('💾 FloorPlanStorage: JSON file loaded, processing with current algorithms...');
      debugPrint('💾 FloorPlanStorage: JSON data keys: ${jsonData.keys.toList()}');
      
      // Process the JSON with RoomPlanService to get proper room data
      // This will use the current (fixed) algorithms for door detection
      final measurements = RoomPlanService.extractMeasurementsFromJson(jsonData);
      debugPrint('💾 FloorPlanStorage: Extracted ${measurements.length} measurement points from JSON');
      
      // Count doors and windows
      final doorCount = measurements.where((m) => m.type == MeasurementType.door).length;
      final windowCount = measurements.where((m) => m.type == MeasurementType.window).length;
      debugPrint('💾 FloorPlanStorage: Found $doorCount doors and $windowCount windows in JSON');
      
      // Create room from measurements using RoomReconstructionService
      final room = RoomReconstructionService.reconstructRoom(
        'regenerated_room_${DateTime.now().millisecondsSinceEpoch}',
        'Regenerated Room',
        measurements,
      );
      debugPrint('💾 FloorPlanStorage: Reconstructed room successfully');
      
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
      
      debugPrint('💾 FloorPlanStorage: ✅ Floor plan regenerated successfully from iPad JSON');
      debugPrint('💾 FloorPlanStorage: Final: 1 room, ${floorPlan.doorCount} doors, ${floorPlan.windowCount} windows');
      debugPrint('💾 FloorPlanStorage: ===== END IPAD JSON FILE PATH LOADING =====');
      return floorPlan;
    } catch (e) {
      debugPrint('💾 FloorPlanStorage: ❌ Error loading floor plan from iPad JSON: $e');
      debugPrint('💾 FloorPlanStorage: ===== END IPAD JSON FILE PATH LOADING (ERROR) =====');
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
      
      debugPrint('💾 FloorPlanStorage: Found ${recentPlans.length} recent floor plans');
      for (int i = 0; i < recentPlans.length; i++) {
        final plan = recentPlans[i];
        debugPrint('💾 FloorPlanStorage: Plan $i - ID: ${plan.id}, Name: ${plan.name}, JSON Path: "${plan.jsonFilePath}", Source: ${plan.source}');
      }
      return recentPlans;
    } catch (e) {
      debugPrint('💾 FloorPlanStorage: Error getting recent floor plans: $e');
      return [];
    }
  }

  /// Add a recent plan to the list (public method for adding scans without full floor plan)
  static Future<void> addRecentPlan({
    required String id,
    required String name,
    required DateTime createdAt,
    String jsonFilePath = '',
    String usdzFilePath = '',
    FloorPlanSource source = FloorPlanSource.manual,
  }) async {
    await _addToRecentPlans(
      id,
      name,
      createdAt,
      jsonFilePath,
      usdzFilePath,
      source,
    );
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
      
      debugPrint('💾 FloorPlanStorage: Added to recent plans: $name');
    } catch (e) {
      debugPrint('💾 FloorPlanStorage: Error adding to recent plans: $e');
    }
  }

  /// Delete a floor plan from storage
  static Future<bool> deleteFloorPlan(String floorPlanId) async {
    try {
      debugPrint('💾 FloorPlanStorage: Deleting floor plan: $floorPlanId');
      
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
      
      debugPrint('💾 FloorPlanStorage: Floor plan deleted successfully');
      return true;
    } catch (e) {
      debugPrint('💾 FloorPlanStorage: Error deleting floor plan: $e');
      return false;
    }
  }

  /// Update existing floor plan record with JSON and USDZ file paths
  static Future<bool> updateFloorPlanPaths(String floorPlanId, String jsonFilePath, {String? usdzFilePath}) async {
    try {
      debugPrint('💾 FloorPlanStorage: ===== UPDATING FLOOR PLAN JSON PATH =====');
      debugPrint('💾 FloorPlanStorage: Floor Plan ID: $floorPlanId');
      debugPrint('💾 FloorPlanStorage: New JSON Path: $jsonFilePath');
      debugPrint('💾 FloorPlanStorage: New USDZ Path: $usdzFilePath');
      
      final persisted = await _persistPlanAssets(
        planId: floorPlanId,
        jsonSourcePath: jsonFilePath,
        usdzSourcePath: usdzFilePath,
      );

      if (persisted.jsonPath == null || persisted.jsonPath!.isEmpty) {
        debugPrint('💾 FloorPlanStorage: ❌ Unable to persist JSON file for plan $floorPlanId');
        return false;
      }

      final prefs = await SharedPreferences.getInstance();
      final recentPlansJson = prefs.getString(_recentPlansKey);
      
      if (recentPlansJson == null) {
        debugPrint('💾 FloorPlanStorage: ❌ No recent plans found to update');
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
            jsonFilePath: persisted.jsonPath!,
            usdzFilePath: persisted.usdzPath ?? recentPlans[i].usdzFilePath,
            source: recentPlans[i].source,
          );
          found = true;
          debugPrint('💾 FloorPlanStorage: ✅ Updated floor plan ${i + 1} with JSON path');
          break;
        }
      }
      
      if (!found) {
        debugPrint('💾 FloorPlanStorage: ❌ Floor plan not found: $floorPlanId');
        return false;
      }
      
      // Save updated list
      final updatedJson = jsonEncode(
        recentPlans.map((plan) => plan.toJson()).toList(),
      );
      await prefs.setString(_recentPlansKey, updatedJson);
      
      debugPrint('💾 FloorPlanStorage: ✅ Floor plan JSON path updated successfully');
      debugPrint('💾 FloorPlanStorage: ===== END UPDATING FLOOR PLAN JSON PATH =====');
      return true;
    } catch (e) {
      debugPrint('💾 FloorPlanStorage: ❌ Error updating floor plan JSON path: $e');
      return false;
    }
  }

  /// Add USDZ path to existing scan manually
  static Future<bool> addUsdzPathToExistingScan(String floorPlanId, String usdzFilePath) async {
    try {
      debugPrint('💾 FloorPlanStorage: ===== ADDING USDZ PATH TO EXISTING SCAN =====');
      debugPrint('💾 FloorPlanStorage: Floor Plan ID: $floorPlanId');
      debugPrint('💾 FloorPlanStorage: USDZ Path: $usdzFilePath');

      final persistedUsdz = await _persistPlanAssets(
        planId: floorPlanId,
        usdzSourcePath: usdzFilePath,
      );

      if (persistedUsdz.usdzPath == null || persistedUsdz.usdzPath!.isEmpty) {
        debugPrint('💾 FloorPlanStorage: ❌ Unable to persist USDZ file for plan $floorPlanId');
        return false;
      }
      
      final prefs = await SharedPreferences.getInstance();
      final recentPlansJson = prefs.getString(_recentPlansKey);
      
      if (recentPlansJson == null) {
        debugPrint('💾 FloorPlanStorage: ❌ No recent plans found to update');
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
            usdzFilePath: persistedUsdz.usdzPath!,
            source: recentPlans[i].source,
          );
          found = true;
          debugPrint('💾 FloorPlanStorage: ✅ Updated floor plan ${i + 1} with USDZ path');
          break;
        }
      }
      
      if (!found) {
        debugPrint('💾 FloorPlanStorage: ❌ Floor plan not found: $floorPlanId');
        return false;
      }
      
      // Save updated list
      final updatedJson = jsonEncode(
        recentPlans.map((plan) => plan.toJson()).toList(),
      );
      await prefs.setString(_recentPlansKey, updatedJson);
      
      debugPrint('💾 FloorPlanStorage: ✅ Floor plan USDZ path updated successfully');
      debugPrint('💾 FloorPlanStorage: ===== END ADDING USDZ PATH TO EXISTING SCAN =====');
      return true;
    } catch (e) {
      debugPrint('💾 FloorPlanStorage: ❌ Error adding USDZ path to existing scan: $e');
      return false;
    }
  }

  /// Clear all floor plans
  static Future<bool> clearAllFloorPlans() async {
    try {
      debugPrint('💾 FloorPlanStorage: Clearing all floor plans');
      
      final directory = await getApplicationDocumentsDirectory();
      final floorPlansDir = Directory('${directory.path}/floor_plans');
      
      if (await floorPlansDir.exists()) {
        await floorPlansDir.delete(recursive: true);
      }
      
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_recentPlansKey);
      
      debugPrint('💾 FloorPlanStorage: All floor plans cleared');
      return true;
    } catch (e) {
      debugPrint('💾 FloorPlanStorage: Error clearing floor plans: $e');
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

