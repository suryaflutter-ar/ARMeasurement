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

  static Future<({String? jsonPath, String? usdzPath})> _persistPlanAssets({
    required String planId,
    String? jsonSourcePath,
    String? usdzSourcePath,
    bool shouldSearchForUsdz = true,
  }) async {
    debugPrint('💾 PersistAssets: Starting for plan $planId');
    debugPrint('💾 PersistAssets: JSON source: "$jsonSourcePath"');
    debugPrint('💾 PersistAssets: USDZ source: "$usdzSourcePath"');
    
    final docsDir = await getApplicationDocumentsDirectory();
    final docsPath = docsDir.path;
    final planDir = Directory('$docsPath/floor_plans/$planId');
    await planDir.create(recursive: true);
    
    debugPrint('💾 PersistAssets: Plan directory: ${planDir.path}');

    String? jsonRelative;
    String? usdzRelative;

    if (jsonSourcePath != null && jsonSourcePath.isNotEmpty) {
      final resolvedJson = await _resolveStoredPath(jsonSourcePath);
      debugPrint('💾 PersistAssets: Resolved JSON: "$resolvedJson"');
      if (resolvedJson != null) {
        final jsonSourceFile = File(resolvedJson);
        final jsonExists = await jsonSourceFile.exists();
        debugPrint('💾 PersistAssets: JSON file exists: $jsonExists');
        if (jsonExists) {
          final jsonDest = File('${planDir.path}/floorplan.json');
          await jsonSourceFile.copy(jsonDest.path);
          jsonRelative = _relativePathFromDocuments(docsPath, jsonDest.path);
          debugPrint('💾 PersistAssets: ✅ JSON copied to: $jsonRelative');
        }
      }
    } else {
      debugPrint('💾 PersistAssets: ⚠️ JSON source path is null/empty');
    }

    if (usdzSourcePath != null && usdzSourcePath.isNotEmpty) {
      final resolvedUsdz = await _resolveStoredPath(usdzSourcePath);
      debugPrint('💾 PersistAssets: Resolved USDZ: "$resolvedUsdz"');
      if (resolvedUsdz != null) {
        final usdzSourceFile = File(resolvedUsdz);
        final usdzExists = await usdzSourceFile.exists();
        debugPrint('💾 PersistAssets: USDZ file exists: $usdzExists');
        if (usdzExists) {
          final usdzDest = File('${planDir.path}/model.usdz');
          await usdzSourceFile.copy(usdzDest.path);
          usdzRelative = _relativePathFromDocuments(docsPath, usdzDest.path);
          debugPrint('💾 PersistAssets: ✅ USDZ copied to: $usdzRelative');
        } else {
          debugPrint('💾 PersistAssets: ❌ USDZ source file does NOT exist!');
      }
      } else {
        debugPrint('💾 PersistAssets: ❌ Could not resolve USDZ path');
      }
    } else {
      debugPrint('💾 PersistAssets: ⚠️ USDZ source path is null/empty');
      
      // Only search for USDZ file if allowed (not for LiDAR scans with empty path)
      if (shouldSearchForUsdz) {
        debugPrint('💾 PersistAssets: Searching for USDZ file...');
        // Try to find USDZ file near the JSON file
        if (jsonSourcePath != null && jsonSourcePath.isNotEmpty) {
          final foundUsdz = await _searchForUsdzFile(jsonSourcePath, planDir.path);
          if (foundUsdz != null) {
            usdzRelative = _relativePathFromDocuments(docsPath, foundUsdz);
            debugPrint('💾 PersistAssets: ✅ Found and copied USDZ: $usdzRelative');
          }
        }
      } else {
        debugPrint('💾 PersistAssets: ⚠️ Skipping USDZ search (LiDAR scan with empty path - processing)');
      }
    }
    
    debugPrint('💾 PersistAssets: Final JSON path: "$jsonRelative"');
    debugPrint('💾 PersistAssets: Final USDZ path: "$usdzRelative"');

    return (jsonPath: jsonRelative, usdzPath: usdzRelative);
  }
  
  /// Search for USDZ file when source path is not provided
  static Future<String?> _searchForUsdzFile(String jsonSourcePath, String destDir) async {
    try {
      final resolvedJson = await _resolveStoredPath(jsonSourcePath);
      if (resolvedJson == null) return null;
      
      final jsonFile = File(resolvedJson);
      if (!await jsonFile.exists()) return null;
      
      final jsonDir = jsonFile.parent;
      final jsonFileName = jsonFile.path.split('/').last;
      
      // Extract timestamp from JSON filename (e.g., room_scan_1764786312987.json)
      final timestampMatch = RegExp(r'(\d{10,})').firstMatch(jsonFileName);
      final timestamp = timestampMatch?.group(1);
      debugPrint('💾 SearchUSDZ: Looking for USDZ, JSON timestamp: $timestamp');
      
      // Look for USDZ files in same directory as JSON
      final files = await jsonDir.list().toList();
      for (final entity in files) {
        if (entity is File && entity.path.toLowerCase().endsWith('.usdz')) {
          debugPrint('💾 SearchUSDZ: Found USDZ in same dir: ${entity.path}');
          final usdzDest = File('$destDir/model.usdz');
          await entity.copy(usdzDest.path);
          return usdzDest.path;
        }
      }
      
      // Check parent directory
      final parentFiles = await jsonDir.parent.list().toList();
      for (final entity in parentFiles) {
        if (entity is File && entity.path.toLowerCase().endsWith('.usdz')) {
          debugPrint('💾 SearchUSDZ: Found USDZ in parent: ${entity.path}');
          final usdzDest = File('$destDir/model.usdz');
          await entity.copy(usdzDest.path);
          return usdzDest.path;
        }
      }
      
      // Check RoomDataScans folder
      final docsDir = await getApplicationDocumentsDirectory();
      final roomDataDir = Directory('${docsDir.path}/RoomDataScans');
      if (await roomDataDir.exists()) {
        final roomFiles = await roomDataDir.list().toList();
        debugPrint('💾 SearchUSDZ: Checking RoomDataScans (${roomFiles.length} files)');
        
        // First try to find USDZ with matching timestamp
        if (timestamp != null) {
          for (final entity in roomFiles) {
            if (entity is File && entity.path.toLowerCase().endsWith('.usdz')) {
              if (entity.path.contains(timestamp)) {
                debugPrint('💾 SearchUSDZ: Found matching USDZ: ${entity.path}');
                final usdzDest = File('$destDir/model.usdz');
                await entity.copy(usdzDest.path);
                return usdzDest.path;
              }
            }
          }
        }
        
        // Get all USDZ files sorted by modification time (newest first)
        final usdzFiles = <File>[];
        for (final entity in roomFiles) {
          if (entity is File && entity.path.toLowerCase().endsWith('.usdz')) {
            usdzFiles.add(entity);
          }
        }
        
        if (usdzFiles.isNotEmpty) {
          // Sort by modification time, newest first
          usdzFiles.sort((a, b) {
            final aStat = a.statSync();
            final bStat = b.statSync();
            return bStat.modified.compareTo(aStat.modified);
          });
          
          debugPrint('💾 SearchUSDZ: Using newest USDZ: ${usdzFiles.first.path}');
          final usdzDest = File('$destDir/model.usdz');
          await usdzFiles.first.copy(usdzDest.path);
          return usdzDest.path;
        }
      }
      
      debugPrint('💾 SearchUSDZ: No USDZ file found anywhere');
      return null;
    } catch (e) {
      debugPrint('💾 SearchUSDZ: Error: $e');
      return null;
    }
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

    // IMPORTANT: Do NOT search by filename alone for model.usdz files
    // as this can return a file from a DIFFERENT floor plan!
    // Only use searchByFileName for unique files like JSON with timestamps
    Future<String?> searchByFileName(String fileName, {bool allowModelUsdz = false}) async {
      // Never search generically for model.usdz - it exists in multiple folders!
      if (fileName == 'model.usdz' && !allowModelUsdz) {
        debugPrint('💾 ResolveStoredPath: ⚠️ NOT searching for generic model.usdz - would return wrong file!');
        return null;
      }
      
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
      // Don't search for model.usdz by filename - it's not unique!
      if (fileName != 'model.usdz') {
      final resolved = await searchByFileName(fileName);
      if (resolved != null) {
        return resolved;
        }
      }

      // For model.usdz, return null if the exact path doesn't exist
      // This prevents returning a DIFFERENT plan's model!
      debugPrint('💾 ResolveStoredPath: ❌ File not found: $storedPath');
      return null;
    }

    // Relative path - try to make it absolute
    final absoluteCandidate = '$docsPath/$storedPath';
    if (await File(absoluteCandidate).exists()) {
      return absoluteCandidate;
    }

    final fileName = storedPath.split('/').last;
    // Don't search for model.usdz by filename - it's not unique!
    if (fileName != 'model.usdz') {
    final resolved = await searchByFileName(fileName);
      if (resolved != null) {
        return resolved;
      }
    }
    
    // Return null if path doesn't exist, don't return a wrong file!
    debugPrint('💾 ResolveStoredPath: ❌ File not found: $storedPath (absolute: $absoluteCandidate)');
    return null;
  }

  static Future<String?> resolveStoredPath(String? storedPath) => _resolveStoredPath(storedPath);

  /// Save a floor plan to local storage
  static Future<bool> saveFloorPlan(FloorPlan floorPlan, {String? jsonFilePath, String? usdzFilePath}) async {
    try {
      debugPrint('💾 FloorPlanStorage: ===== SAVING FLOOR PLAN =====');
      debugPrint('💾 FloorPlanStorage: Floor Plan ID: ${floorPlan.id}');
      debugPrint('💾 FloorPlanStorage: Floor Plan Name: ${floorPlan.name}');
      debugPrint('💾 FloorPlanStorage: Floor Plan Source: ${floorPlan.source}');
      debugPrint('💾 FloorPlanStorage: JSON File Path: $jsonFilePath');
      debugPrint('💾 FloorPlanStorage: USDZ File Path: $usdzFilePath');
      debugPrint('💾 FloorPlanStorage: JSON Path is null: ${jsonFilePath == null}');
      debugPrint('💾 FloorPlanStorage: JSON Path is empty: ${jsonFilePath?.isEmpty ?? true}');
      debugPrint('💾 FloorPlanStorage: USDZ Path is null: ${usdzFilePath == null}');
      debugPrint('💾 FloorPlanStorage: USDZ Path is empty: ${usdzFilePath?.isEmpty ?? true}');
      
      // For LiDAR scans, don't search for USDZ files if the path is empty (means processing)
      // Only use the provided usdzFilePath if it's not empty
      final shouldSearchForUsdz = floorPlan.source != FloorPlanSource.lidar || (usdzFilePath != null && usdzFilePath.isNotEmpty);
      
      // Get the application documents directory
      // Persist assets into app sandbox structure to ensure stability across launches
      final persistedPaths = await _persistPlanAssets(
        planId: floorPlan.id,
        jsonSourcePath: jsonFilePath,
        usdzSourcePath: usdzFilePath,
        shouldSearchForUsdz: shouldSearchForUsdz,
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
  /// [originalId] - If provided, preserves the original floor plan ID (important for USDZ lookup!)
  /// [originalName] - If provided, preserves the original floor plan name
  /// [originalCreatedAt] - If provided, preserves the original creation date
  /// [originalSource] - If provided, preserves the original source
  /// [usdzFilePath] - If provided, stores the USDZ path in metadata for lookup
  static Future<FloorPlan?> loadFloorPlanFromJsonPath(
    String jsonFilePath, {
    String? originalId,
    String? originalName,
    DateTime? originalCreatedAt,
    FloorPlanSource? originalSource,
    String? usdzFilePath,
  }) async {
    try {
      debugPrint('💾 FloorPlanStorage: ===== LOADING FROM IPAD JSON FILE PATH =====');
      debugPrint('💾 FloorPlanStorage: Original JSON file path: $jsonFilePath');
      debugPrint('💾 FloorPlanStorage: Original ID provided: $originalId');
      debugPrint('💾 FloorPlanStorage: Original Name provided: $originalName');
      debugPrint('💾 FloorPlanStorage: USDZ path provided: $usdzFilePath');
      
      final resolvedPath = await _resolveStoredPath(jsonFilePath) ?? jsonFilePath;
      
      debugPrint('💾 FloorPlanStorage: Resolved JSON file path: $resolvedPath');
      debugPrint('💾 FloorPlanStorage: File exists: ${await File(resolvedPath).exists()}');
      
      final file = File(resolvedPath);
      if (!await file.exists()) {
        debugPrint('💾 FloorPlanStorage: ❌ JSON file not found: $resolvedPath');
        return null;
      }
      
      debugPrint('💾 FloorPlanStorage: ✅ iPad file found, proceeding with processing...');
      
      // Check file size first
      final fileSize = await file.length();
      debugPrint('💾 FloorPlanStorage: File size: $fileSize bytes');
      
      if (fileSize == 0) {
        debugPrint('💾 FloorPlanStorage: ❌ File is empty');
        return null;
      }
      
      // Read the original RoomPlan JSON from iPad storage
      // Try reading as bytes first to handle encoding issues
      String jsonString;
      try {
        // First try reading as UTF-8 string
        jsonString = await file.readAsString();
        debugPrint('💾 FloorPlanStorage: ✅ Successfully read file as UTF-8 string');
      } catch (e) {
        debugPrint('💾 FloorPlanStorage: ⚠️ Failed to read as UTF-8: $e');
        debugPrint('💾 FloorPlanStorage: Trying bytes with encoding detection...');
        
        // If UTF-8 fails, read as bytes and try to decode
        final bytes = await file.readAsBytes();
        debugPrint('💾 FloorPlanStorage: Read ${bytes.length} bytes from file');
        
        // Check if file might be binary (ZIP, etc.) - JSON should start with { or [
        if (bytes.isNotEmpty && bytes[0] != 0x7B && bytes[0] != 0x5B) {
          // Not starting with { or [, might be binary
          debugPrint('💾 FloorPlanStorage: ⚠️ File does not start with {{ or [, might be binary');
          debugPrint('💾 FloorPlanStorage: First few bytes: ${bytes.take(10).toList()}');
        }
        
        // Try UTF-8 first
        try {
          jsonString = utf8.decode(bytes);
          debugPrint('💾 FloorPlanStorage: ✅ Successfully decoded as UTF-8 from bytes');
        } catch (utf8Error) {
          debugPrint('💾 FloorPlanStorage: ⚠️ UTF-8 decode failed: $utf8Error');
          
          // Try to detect encoding from BOM
          if (bytes.length >= 3 && bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF) {
            // UTF-8 BOM detected, skip first 3 bytes
            try {
              jsonString = utf8.decode(bytes.sublist(3));
              debugPrint('💾 FloorPlanStorage: ✅ Successfully decoded as UTF-8 with BOM');
            } catch (_) {
              // Last resort: try UTF-8 with allowMalformed
              jsonString = utf8.decode(bytes.sublist(3), allowMalformed: true);
              debugPrint('💾 FloorPlanStorage: ⚠️ Using UTF-8 with allowMalformed (may have errors)');
            }
          } else {
            // Last resort: try UTF-8 with allowMalformed
            try {
              jsonString = utf8.decode(bytes, allowMalformed: true);
              debugPrint('💾 FloorPlanStorage: ⚠️ Using UTF-8 with allowMalformed (may have errors)');
            } catch (finalError) {
              debugPrint('💾 FloorPlanStorage: ❌ All decoding attempts failed: $finalError');
              rethrow;
            }
          }
        }
      }
      
      // Validate that we got a string
      if (jsonString.isEmpty) {
        debugPrint('💾 FloorPlanStorage: ❌ Decoded string is empty');
        return null;
      }
      
      debugPrint('💾 FloorPlanStorage: Decoded string length: ${jsonString.length}');
      debugPrint('💾 FloorPlanStorage: First 100 chars: ${jsonString.substring(0, jsonString.length > 100 ? 100 : jsonString.length)}');
      
      // Parse JSON
      Map<String, dynamic> jsonData;
      try {
        jsonData = jsonDecode(jsonString) as Map<String, dynamic>;
        debugPrint('💾 FloorPlanStorage: ✅ Successfully parsed JSON');
      } catch (jsonError) {
        debugPrint('💾 FloorPlanStorage: ❌ Failed to parse JSON: $jsonError');
        debugPrint('💾 FloorPlanStorage: JSON string preview: ${jsonString.substring(0, jsonString.length > 200 ? 200 : jsonString.length)}');
        rethrow;
      }
      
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
      
      // Use original ID if provided, otherwise generate new one
      final floorPlanId = originalId ?? 'regenerated_${DateTime.now().millisecondsSinceEpoch}';
      final floorPlanName = originalName ?? 'Regenerated Floor Plan ${DateTime.now().day}/${DateTime.now().month}/${DateTime.now().year}';
      final createdAt = originalCreatedAt ?? DateTime.now();
      final source = originalSource ?? FloorPlanSource.lidar;
      
      debugPrint('💾 FloorPlanStorage: Using ID: $floorPlanId');
      debugPrint('💾 FloorPlanStorage: Using Name: $floorPlanName');
      
      // Create room from measurements using RoomReconstructionService
      final room = RoomReconstructionService.reconstructRoom(
        'room_$floorPlanId',
        'Regenerated Room',
        measurements,
      );
      debugPrint('💾 FloorPlanStorage: Reconstructed room successfully');
      
      // Create floor plan with processed data - PRESERVE ORIGINAL ID!
      final floorPlan = FloorPlan(
        id: floorPlanId,  // ← Use original ID so USDZ lookup works!
        name: floorPlanName,
        rooms: [room],
        totalArea: room.area,
        createdAt: createdAt,
        updatedAt: DateTime.now(),
        source: source,
        metadata: {
          'jsonFilePath': jsonFilePath,
          'usdzFilePath': usdzFilePath ?? '',  // ← Store USDZ path in metadata!
          'regeneratedFromJson': true,
          'originalDoorCount': doorCount,
          'originalWindowCount': windowCount,
        },
      );
      
      debugPrint('💾 FloorPlanStorage: ✅ Floor plan regenerated successfully from iPad JSON');
      debugPrint('💾 FloorPlanStorage: Final ID: ${floorPlan.id}');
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
        debugPrint('💾 FloorPlanStorage: Plan $i - ID: ${plan.id}, Name: ${plan.name}, JSON Path: "${plan.jsonFilePath}", USDZ Path: "${plan.usdzFilePath}", Source: ${plan.source}');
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
      
      // Add new entry at the beginning (newest first)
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

