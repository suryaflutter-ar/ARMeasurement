import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:path_provider/path_provider.dart';
import '../bloc/app_state_bloc.dart';
import '../bloc/app_state_state.dart';
import '../models/floor_plan.dart';
import '../models/measurement_point.dart';
import '../widgets/floor_plan_3d_widget.dart';
import '../widgets/floor_plan_3d_paint_widget.dart';
import '../widgets/polycam_floor_plan/polycam_floor_plan.dart';
import '../services/roomplan_service.dart';
import '../services/floor_plan_storage_service.dart';
import '../services/preferences_service.dart';
import '../utils/unit_converter.dart';
import 'dart:io';

class FloorPlanScreen extends StatefulWidget {
  const FloorPlanScreen({super.key});

  @override
  State<FloorPlanScreen> createState() => _FloorPlanScreenState();
}

class _FloorPlanScreenState extends State<FloorPlanScreen> {
  bool _showMeasurements = true;
  bool _showLabels = false; // Labels hidden by default - user can enable via settings
  bool _autoRotate = false; // Auto-rotate disabled by default - user can enable via settings
  bool _is3DView = false; // Start with 2D view
  bool _isPaintView = false; // Paint view for material customization
  MeasurementUnit _measurementUnit = MeasurementUnit.imperial; // Default to feet/inches
  
  // Cache the USDZ path future to prevent continuous rebuilds
  String? _lastFloorPlanId;
  Future<String?>? _usdzPathFuture;
  
  @override
  void initState() {
    super.initState();
    _loadPreferences();
  }
  
  Future<void> _loadPreferences() async {
    final unit = await PreferencesService.getMeasurementUnit();
    setState(() {
      _measurementUnit = unit;
    });
  }
  
  /// Get or create cached USDZ path future for a floor plan
  Future<String?> _getCachedUsdzPath(FloorPlan floorPlan) {
    // If floor plan changed, create new future
    if (_lastFloorPlanId != floorPlan.id || _usdzPathFuture == null) {
      debugPrint('🔍 USDZ Cache: Creating new future for ${floorPlan.id} (was: $_lastFloorPlanId)');
      _lastFloorPlanId = floorPlan.id;
      _usdzPathFuture = _getUsdzFilePath(floorPlan).then((result) {
        debugPrint('🔍 USDZ Cache: Result for ${floorPlan.id}: $result');
        // Run diagnostic check
        _runUsdzDiagnostic(floorPlan.id, result);
        return result;
      });
    }
    return _usdzPathFuture!;
  }
  
  /// Diagnostic function to check USDZ file status
  Future<void> _runUsdzDiagnostic(String planId, String? resolvedPath) async {
    debugPrint('');
    debugPrint('🔬 ========== USDZ DIAGNOSTIC FOR $planId ==========');
    
    try {
      final docsDir = await getApplicationDocumentsDirectory();
      final docsPath = docsDir.path;
      
      debugPrint('🔬 Documents directory: $docsPath');
      debugPrint('🔬 Resolved USDZ path: $resolvedPath');
      
      // Check if floor_plans directory exists
      final floorPlansDir = Directory('$docsPath/floor_plans');
      final floorPlansDirExists = await floorPlansDir.exists();
      debugPrint('🔬 floor_plans/ directory exists: $floorPlansDirExists');
      
      if (floorPlansDirExists) {
        // List all subdirectories in floor_plans
        final contents = await floorPlansDir.list().toList();
        debugPrint('🔬 Contents of floor_plans/ (${contents.length} items):');
        for (final item in contents) {
          final name = item.path.split('/').last;
          if (item is Directory) {
            debugPrint('🔬   📁 $name/');
            // List contents of each plan directory
            final planContents = await item.list().toList();
            for (final planItem in planContents) {
              final itemName = planItem.path.split('/').last;
              if (planItem is File) {
                final size = await planItem.length();
                debugPrint('🔬      📄 $itemName ($size bytes)');
              }
            }
          } else if (item is File) {
            debugPrint('🔬   📄 $name');
          }
        }
      }
      
      // Check specific plan directory
      final specificPlanDir = Directory('$docsPath/floor_plans/$planId');
      final specificPlanDirExists = await specificPlanDir.exists();
      debugPrint('🔬 floor_plans/$planId/ exists: $specificPlanDirExists');
      
      if (specificPlanDirExists) {
        final planContents = await specificPlanDir.list().toList();
        debugPrint('🔬 Contents of floor_plans/$planId/:');
        for (final item in planContents) {
          final name = item.path.split('/').last;
          if (item is File) {
            final size = await item.length();
            debugPrint('🔬   📄 $name ($size bytes)');
          }
        }
        
        // Check for model.usdz specifically
        final modelFile = File('$docsPath/floor_plans/$planId/model.usdz');
        final modelExists = await modelFile.exists();
        debugPrint('🔬 model.usdz exists: $modelExists');
        if (modelExists) {
          final size = await modelFile.length();
          debugPrint('🔬 model.usdz size: $size bytes');
          debugPrint('🔬 model.usdz full path: ${modelFile.path}');
        }
      }
      
      // Check resolved path
      if (resolvedPath != null && resolvedPath.isNotEmpty) {
        final resolvedFile = File(resolvedPath);
        final resolvedExists = await resolvedFile.exists();
        debugPrint('🔬 Resolved file exists: $resolvedExists');
        if (resolvedExists) {
          final size = await resolvedFile.length();
          debugPrint('🔬 Resolved file size: $size bytes');
        } else {
          debugPrint('🔬 ❌ RESOLVED FILE DOES NOT EXIST!');
        }
      } else {
        debugPrint('🔬 ❌ No resolved path provided');
      }
      
    } catch (e) {
      debugPrint('🔬 ❌ Diagnostic error: $e');
    }
    
    debugPrint('🔬 ========== END DIAGNOSTIC ==========');
    debugPrint('');
  }
  

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<AppStateBloc, AppState>(
      builder: (context, state) {
        final floorPlan = state.currentFloorPlan;
        
        if (floorPlan == null) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('2D Floor Plan'),
        ),
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(
                Icons.home_outlined,
                size: 64,
                color: Colors.grey,
              ),
              const SizedBox(height: 16),
              const Text(
                'No floor plan available',
                style: TextStyle(
                  fontSize: 18,
                  color: Colors.grey,
                ),
              ),
              const SizedBox(height: 24),
              const Text(
                'To generate a floor plan:',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                '1. Go to AR Measurement screen\n2. Start scanning\n3. Detect walls, floors, ceilings\n4. Click "Generate Floor Plan"',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 14,
                  color: Colors.grey,
                ),
              ),
              const SizedBox(height: 24),
              ElevatedButton.icon(
                onPressed: () {
                  Navigator.pop(context);
                },
                icon: const Icon(Icons.arrow_back),
                label: const Text('Back to AR Measurement'),
              ),
            ],
          ),
        ),
      );
    }

    return PopScope(
      canPop: false,
      onPopInvoked: (didPop) {
        if (!didPop) {
          Navigator.of(context).pop();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(_isPaintView ? 'Paint View' : (_is3DView ? '3D Floor Plan' : '2D Floor Plan')),
          leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            onPressed: () => Navigator.of(context).pop(),
            tooltip: 'Back to Home',
          ),
          actions: [
            IconButton(
              onPressed: () => _navigateToDetails(floorPlan),
              icon: const Icon(Icons.info_outline),
              tooltip: 'Details',
            ),
            IconButton(
              onPressed: _showViewOptions,
              icon: const Icon(Icons.settings),
              tooltip: 'Settings',
            ),
          ],
        ),
        body: _buildFloorPlanView(floorPlan),
      ),
    );
      },
    );
  }

  Widget _buildFloorPlanView(FloorPlan floorPlan) {
    return Column(
      children: [
        // 2D/3D Toggle Buttons
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                decoration: BoxDecoration(
                  color: Theme.of(context).cardColor,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.grey.shade300),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _buildToggleButton('2D', !_is3DView && !_isPaintView, () => _switchTo2D()),
                    _buildToggleButton('3D', _is3DView && !_isPaintView, () => _switchTo3D()),
                    _buildToggleButton('Paint', _isPaintView, () => _switchToPaint()),
                  ],
                ),
              ),
            ],
          ),
        ),
        
        // Floor plan view
        Expanded(
          child: _isPaintView
            ? _buildPaintView(floorPlan)
            : (_is3DView 
              ? _build3DView(floorPlan)
              : _build2DView(floorPlan)),
        ),
        
        // Stats bar
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Theme.of(context).cardColor,
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.1),
                blurRadius: 4,
                offset: const Offset(0, -2),
              ),
            ],
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _buildStatItem('Rooms', '${floorPlan.roomCount}', Icons.home),
              _buildStatItem('Area', UnitConverter.formatArea(floorPlan.totalArea, _measurementUnit), Icons.square_foot),
              _buildStatItem('Walls', '${floorPlan.wallCount}', Icons.border_outer),
              _buildStatItem('Doors', '${floorPlan.doorCount}', Icons.door_front_door),
              _buildStatItem('Windows', '${floorPlan.windowCount}', Icons.window),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildStatItem(String label, String value, IconData icon) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 24, color: Theme.of(context).primaryColor),
        const SizedBox(height: 4),
        Text(
          value,
          style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.bold,
          ),
        ),
        Text(
          label,
          style: TextStyle(
            fontSize: 12,
            color: Colors.grey.shade600,
          ),
        ),
      ],
    );
  }

  Widget _buildToggleButton(String label, bool isSelected, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
        decoration: BoxDecoration(
          color: isSelected ? Theme.of(context).primaryColor : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w500,
            color: isSelected ? Colors.white : Colors.grey.shade600,
          ),
        ),
      ),
    );
  }

  Widget _build2DView(FloorPlan floorPlan) {
    // Convert app FloorPlan to FloorPlanData for new Polycam widget
    final floorPlanData = FloorPlanConverter.convert(floorPlan);
    
    // Determine theme based on system brightness
    final brightness = MediaQuery.of(context).platformBrightness;
    final theme = brightness == Brightness.dark 
        ? FloorPlanTheme.dark 
        : FloorPlanTheme.light;
    
    return PolycamFloorPlanWidget(
      floorPlan: floorPlanData,
      theme: theme,
      showMeasurements: _showMeasurements,
      showLabels: _showLabels,
      showGrid: false,
      minScale: 0.5,
      maxScale: 5.0,
      padding: const EdgeInsets.all(16),
    );
  }

  Widget _build3DView(FloorPlan floorPlan) {
    return Container(
      padding: const EdgeInsets.all(16),
      child: FutureBuilder<String?>(
        // Use cached future to prevent continuous rebuilds
        key: ValueKey('3d_view_future_${floorPlan.id}'),
        future: _getCachedUsdzPath(floorPlan),
        builder: (context, snapshot) {
          // Show loading indicator while fetching USDZ path
          if (snapshot.connectionState == ConnectionState.waiting) {
            return SizedBox(
              height: 400,
              child: const Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    CircularProgressIndicator(),
                    SizedBox(height: 16),
                    Text(
                      'Locating 3D model file...',
                      style: TextStyle(fontSize: 16),
                    ),
                  ],
                ),
              ),
            );
          }
          
          // Pass the USDZ path to the 3D widget
          return FloorPlan3DWidget(
            key: ValueKey('3d_widget_${floorPlan.id}_${snapshot.data}'),
            floorPlan: floorPlan,
            usdzFilePath: snapshot.data,
          );
        },
      ),
    );
  }

  Widget _buildPaintView(FloorPlan floorPlan) {
    return FutureBuilder<String?>(
      // Use cached future to prevent continuous rebuilds
      key: ValueKey('paint_view_future_${floorPlan.id}'),
      future: _getCachedUsdzPath(floorPlan),
      builder: (context, snapshot) {
        // Show loading indicator while fetching USDZ path
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                CircularProgressIndicator(),
                SizedBox(height: 16),
                Text(
                  'Locating 3D model file...',
                  style: TextStyle(fontSize: 16),
                ),
              ],
            ),
          );
        }
        
        // Pass the USDZ path to the paint widget
        return FloorPlan3DPaintWidget(
          key: ValueKey('paint_widget_${floorPlan.id}_${snapshot.data}'),
          floorPlan: floorPlan,
          usdzFilePath: snapshot.data,
        );
      },
    );
  }

  void _switchTo2D() {
    setState(() {
      _is3DView = false;
      _isPaintView = false;
    });
  }

  void _switchTo3D() {
    setState(() {
      _is3DView = true;
      _isPaintView = false;
    });
  }

  void _switchToPaint() {
    setState(() {
      _is3DView = false;
      _isPaintView = true;
    });
  }

  Future<String?> _getUsdzFilePath(FloorPlan floorPlan) async {
    debugPrint('');
    debugPrint('🔍 ========== USDZ RESOLUTION DEBUG ==========');
    debugPrint('🔍 Floor Plan ID: ${floorPlan.id}');
    debugPrint('🔍 Floor Plan Name: ${floorPlan.name}');

    // PRIORITY 1: Try to find the stored USDZ path for THIS specific floor plan
    RecentFloorPlan? storedPlan;
    try {
      final recentPlans = await FloorPlanStorageService.getRecentFloorPlans();
      debugPrint('🔍 Total recent plans in storage: ${recentPlans.length}');
      
      // Log ALL plans to see what's stored
      for (int i = 0; i < recentPlans.length; i++) {
        final plan = recentPlans[i];
        debugPrint('🔍   Plan[$i]: ${plan.id}');
        debugPrint('🔍     Name: ${plan.name}');
        debugPrint('🔍     JSON: ${plan.jsonFilePath}');
        debugPrint('🔍     USDZ: ${plan.usdzFilePath}');
      }
      
      for (final plan in recentPlans) {
        if (plan.id == floorPlan.id) {
          storedPlan = plan;
          debugPrint('🔍 ✅ Found matching plan by ID');
          break;
        }
      }
      // Only match by name if we haven't found by ID
      if (storedPlan == null && recentPlans.isNotEmpty) {
        for (final plan in recentPlans) {
          if (plan.name == floorPlan.name) {
            storedPlan = plan;
            debugPrint('🔍 ✅ Found matching plan by NAME');
            break;
          }
        }
      }
    } catch (e) {
      debugPrint('🔍 ❌ Error getting recent plans: $e');
      storedPlan = null;
    }

    debugPrint('🔍 Stored plan found: ${storedPlan != null}');
    debugPrint('🔍 Stored USDZ path: "${storedPlan?.usdzFilePath ?? 'null'}"');

    // PRIORITY 2: Use the stored floor plan's USDZ path (from floor_plans/{id}/model.usdz)
    final metadataUsdz = floorPlan.metadata?['usdzFilePath'] as String?;
    debugPrint('🔍 Metadata USDZ path: "$metadataUsdz"');
    
    final candidatePaths = <String?>[
      storedPlan?.usdzFilePath,  // First: stored path from SharedPreferences
      metadataUsdz,              // Second: path from floor plan metadata
      'floor_plans/${floorPlan.id}/model.usdz',  // Third: standard location
    ];

    debugPrint('🔍 Checking candidate paths:');
    for (int i = 0; i < candidatePaths.length; i++) {
      final candidate = candidatePaths[i];
      debugPrint('🔍   [$i] "$candidate"');
      
      if (candidate == null || candidate.isEmpty) {
        debugPrint('🔍       -> Skipped (null/empty)');
        continue;
      }
      
      final resolved = await FloorPlanStorageService.resolveStoredPath(candidate);
      debugPrint('🔍       -> Resolved to: "$resolved"');
      
      if (resolved != null) {
        final exists = await File(resolved).exists();
        debugPrint('🔍       -> File exists: $exists');
        
        if (exists) {
          final file = File(resolved);
          final size = await file.length();
          debugPrint('🔍       -> File size: $size bytes');
          debugPrint('🔍 ========== USING THIS PATH ==========');
          debugPrint('🔍 ✅ Final USDZ path: $resolved');
          debugPrint('');
          
          if (storedPlan != null && storedPlan.usdzFilePath != resolved) {
            await FloorPlanStorageService.addUsdzPathToExistingScan(storedPlan.id, resolved);
          }
          return resolved;
        }
      }
    }

    // PRIORITY 3: Search for USDZ file alongside JSON file
    if (storedPlan != null && storedPlan.jsonFilePath.isNotEmpty) {
      final foundUsdz = await _searchForUsdzNearJson(storedPlan.jsonFilePath, storedPlan.id);
      if (foundUsdz != null) {
        debugPrint('🔍 USDZ Resolution: ✅ Found near JSON: $foundUsdz');
        await FloorPlanStorageService.addUsdzPathToExistingScan(storedPlan.id, foundUsdz);
        return foundUsdz;
      }
    }

    // PRIORITY 4: Fall back to RoomPlanService ONLY if this IS the current/latest scan
    // Check if the floor plan ID matches what RoomPlan has stored
    debugPrint('🔍 Checking RoomPlanService fallback...');
    try {
      final currentJsonPath = await RoomPlanService.getJsonFilePath();
      final roomPlanUsdzPath = await RoomPlanService.getUsdzFilePath();
      
      debugPrint('🔍 RoomPlanService currentJsonPath: "$currentJsonPath"');
      debugPrint('🔍 RoomPlanService usdzPath: "$roomPlanUsdzPath"');
      
      // Only use RoomPlanService path if this floor plan matches the current scan
      // Check by comparing timestamps in the ID or by matching JSON paths
      bool isCurrentScan = false;
      
      if (currentJsonPath != null) {
        // Extract timestamp from floor plan ID (e.g., "roomplan_1764786312987")
        final floorPlanTimestamp = RegExp(r'(\d{10,})').firstMatch(floorPlan.id)?.group(1);
        final currentJsonTimestamp = RegExp(r'(\d{10,})').firstMatch(currentJsonPath)?.group(1);
        
        debugPrint('🔍 FloorPlan timestamp: $floorPlanTimestamp');
        debugPrint('🔍 Current JSON timestamp: $currentJsonTimestamp');
        
        if (floorPlanTimestamp != null && currentJsonTimestamp != null) {
          // Consider it the same scan if timestamps are within 10 seconds
          final fpTs = int.tryParse(floorPlanTimestamp) ?? 0;
          final cjTs = int.tryParse(currentJsonTimestamp) ?? 0;
          final diff = (fpTs - cjTs).abs();
          isCurrentScan = diff < 10000; // 10 seconds tolerance
          debugPrint('🔍 Timestamp difference: $diff ms, isCurrentScan: $isCurrentScan');
        }
      }
      
      // If no stored plan found, this might be a newly created floor plan
      if (storedPlan == null) {
        debugPrint('🔍 No stored plan found - assuming current scan');
        isCurrentScan = true;
      }
      
      if (isCurrentScan &&
          roomPlanUsdzPath != null &&
          roomPlanUsdzPath.isNotEmpty &&
          await File(roomPlanUsdzPath).exists()) {
        debugPrint('🔍 ========== USING ROOMPLAN SERVICE ==========');
        debugPrint('🔍 ✅ Using RoomPlanService (IS current scan): $roomPlanUsdzPath');
        debugPrint('');
        return roomPlanUsdzPath;
      } else if (!isCurrentScan) {
        debugPrint('🔍 ⚠️ NOT using RoomPlanService - this is NOT the current scan!');
        debugPrint('🔍 ⚠️ Floor plan is from a previous scan, RoomPlanService has different model');
      }
    } catch (e) {
      debugPrint('🔍 ❌ Error from RoomPlanService: $e');
    }

    debugPrint('🔍 ========== NO USDZ FOUND ==========');
    debugPrint('🔍 ❌ No USDZ file found for floor plan: ${floorPlan.id}');
    debugPrint('');
    return null;
  }
  
  /// Search for USDZ file near the JSON file or in common locations
  Future<String?> _searchForUsdzNearJson(String jsonFilePath, String planId) async {
    try {
      // Resolve the JSON path first
      final resolvedJson = await FloorPlanStorageService.resolveStoredPath(jsonFilePath);
      if (resolvedJson == null) return null;
      
      final jsonFile = File(resolvedJson);
      if (!await jsonFile.exists()) return null;
      
      final jsonDir = jsonFile.parent;
      
      // Look for USDZ files in same directory as JSON
      final files = await jsonDir.list().toList();
      for (final entity in files) {
        if (entity is File && entity.path.toLowerCase().endsWith('.usdz')) {
          return entity.path;
        }
      }
      
      // Check parent directory
      final parentDir = jsonDir.parent;
      if (await parentDir.exists()) {
        final parentFiles = await parentDir.list().toList();
        for (final entity in parentFiles) {
          if (entity is File && entity.path.toLowerCase().endsWith('.usdz')) {
            return entity.path;
          }
        }
      }
      
      // Check the floor_plans/{planId} folder
      final docsDir = await getApplicationDocumentsDirectory();
      final planDir = Directory('${docsDir.path}/floor_plans/$planId');
      if (await planDir.exists()) {
        final planFiles = await planDir.list().toList();
        for (final entity in planFiles) {
          if (entity is File && entity.path.toLowerCase().endsWith('.usdz')) {
            return entity.path;
          }
        }
      }
      
      // Check RoomDataScans folder for matching timestamp
      final roomDataDir = Directory('${docsDir.path}/RoomDataScans');
      if (await roomDataDir.exists()) {
        final roomFiles = await roomDataDir.list().toList();
        
        // Try to find USDZ with similar name to JSON
        final jsonFileName = resolvedJson.split('/').last;
        final baseName = jsonFileName.replaceAll('.json', '');
        
        for (final entity in roomFiles) {
          if (entity is File && entity.path.toLowerCase().endsWith('.usdz')) {
            final usdzName = entity.path.split('/').last;
            if (usdzName.contains(baseName.replaceAll('floorplan', '').replaceAll('room_scan_', ''))) {
              return entity.path;
            }
          }
        }
        
        // Just return the first USDZ if only one exists
        final usdzFiles = roomFiles.where((f) => f is File && f.path.toLowerCase().endsWith('.usdz')).toList();
        if (usdzFiles.length == 1) {
          return usdzFiles.first.path;
        }
      }
      
      return null;
    } catch (e) {
      debugPrint('🔍 USDZ Search Error: $e');
      return null;
    }
  }

  // Removed unused _getBundlePath, _getIOSBundlePath, and _resolveFlutterAssetPath methods


  void _showViewOptions() {
    showModalBottomSheet(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (BuildContext context, StateSetter setModalState) {
          return Container(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'View Options',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 16),
                
                // Measurement Unit Toggle
                ListTile(
                  title: const Text('Measurement Unit'),
                  subtitle: Text(_measurementUnit.displayName),
                  trailing: SegmentedButton<MeasurementUnit>(
                    segments: const [
                      ButtonSegment(
                        value: MeasurementUnit.imperial,
                        label: Text('Feet'),
                        icon: Icon(Icons.straighten, size: 16),
                      ),
                      ButtonSegment(
                        value: MeasurementUnit.metric,
                        label: Text('Meters'),
                        icon: Icon(Icons.square_foot, size: 16),
                      ),
                    ],
                    selected: {_measurementUnit},
                    onSelectionChanged: (Set<MeasurementUnit> newSelection) async {
                      final newUnit = newSelection.first;
                      await PreferencesService.setMeasurementUnit(newUnit);
                      setState(() {
                        _measurementUnit = newUnit;
                      });
                      setModalState(() {
                        _measurementUnit = newUnit;
                      });
                    },
                  ),
                ),
                const Divider(),
                
                SwitchListTile(
                  title: const Text('Show Measurements'),
                  subtitle: const Text('Display dimension labels'),
                  value: _showMeasurements,
                  onChanged: (value) {
                    setState(() => _showMeasurements = value);
                    setModalState(() => _showMeasurements = value);
                  },
                ),
                SwitchListTile(
                  title: const Text('Show Labels'),
                  subtitle: const Text('Display room and feature labels'),
                  value: _showLabels,
                  onChanged: (value) {
                    setState(() => _showLabels = value);
                    setModalState(() => _showLabels = value);
                  },
                ),
                SwitchListTile(
                  title: const Text('Auto-Rotate'),
                  subtitle: const Text('Align floor plan with compass North'),
                  value: _autoRotate,
                  onChanged: (value) {
                    setState(() => _autoRotate = value);
                    setModalState(() => _autoRotate = value);
                  },
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Done'),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  void _navigateToDetails(FloorPlan floorPlan) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => _FloorPlanDetailsScreen(floorPlan: floorPlan),
      ),
    );
  }



}

class _FloorPlanDetailsScreen extends StatefulWidget {
  final FloorPlan floorPlan;

  const _FloorPlanDetailsScreen({required this.floorPlan});
  
  @override
  State<_FloorPlanDetailsScreen> createState() => _FloorPlanDetailsScreenState();
}

class _FloorPlanDetailsScreenState extends State<_FloorPlanDetailsScreen> {
  MeasurementUnit _measurementUnit = MeasurementUnit.imperial;
  
  @override
  void initState() {
    super.initState();
    _loadPreferences();
  }
  
  Future<void> _loadPreferences() async {
    final unit = await PreferencesService.getMeasurementUnit();
    setState(() {
      _measurementUnit = unit;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Floor Plan Details'),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildInfoCard(context, widget.floorPlan),
            const SizedBox(height: 16),
            _buildRoomsCard(context, widget.floorPlan),
            const SizedBox(height: 16),
            _buildMeasurementsCard(context, widget.floorPlan),
          ],
        ),
      ),
    );
  }

  Widget _buildInfoCard(BuildContext context, FloorPlan floorPlan) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.info_outline,
                  color: Theme.of(context).primaryColor,
                ),
                const SizedBox(width: 8),
                const Text(
                  'Floor Plan Information',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            _buildDetailRow('Name', floorPlan.name),
            _buildDetailRow('Total Area', UnitConverter.formatArea(floorPlan.totalArea, _measurementUnit)),
            _buildDetailRow('Source', _getSourceDisplayName(floorPlan.source)),
            _buildDetailRow('Created', _formatDate(floorPlan.createdAt)),
            _buildDetailRow('Updated', _formatDate(floorPlan.updatedAt)),
            _buildDetailRow('Rooms', '${floorPlan.roomCount}'),
            _buildDetailRow('Doors', '${floorPlan.doorCount}'),
            _buildDetailRow('Windows', '${floorPlan.windowCount}'),
          ],
        ),
      ),
    );
  }

  Widget _buildRoomsCard(BuildContext context, FloorPlan floorPlan) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.home,
                  color: Theme.of(context).primaryColor,
                ),
                const SizedBox(width: 8),
                const Text(
                  'Rooms',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            ...floorPlan.rooms.map((room) => _buildRoomItem(context, room)),
          ],
        ),
      ),
    );
  }

  Widget _buildRoomItem(BuildContext context, room) {
    final dimensions = room.getDimensions();
    
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).primaryColor.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                room.name,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const Spacer(),
              Text(
                '${room.area.toStringAsFixed(1)} m²',
                style: TextStyle(
                  fontSize: 14,
                  color: Theme.of(context).primaryColor,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              _buildDimensionChip(context, 'W: ${dimensions['width']?.toStringAsFixed(1)}m'),
              const SizedBox(width: 8),
              _buildDimensionChip(context, 'L: ${dimensions['length']?.toStringAsFixed(1)}m'),
              const SizedBox(width: 8),
              _buildDimensionChip(context, 'H: ${dimensions['height']?.toStringAsFixed(1)}m'),
            ],
          ),
          if (room.doors.isNotEmpty || room.windows.isNotEmpty || room.openings.isNotEmpty) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                if (room.doors.isNotEmpty)
                  Text(
                    '${room.doors.length} doors',
                    style: TextStyle(
                      fontSize: 12,
                      color: Colors.grey.shade600,
                    ),
                  ),
                if (room.doors.isNotEmpty && (room.windows.isNotEmpty || room.openings.isNotEmpty))
                  Text(
                    ' • ',
                    style: TextStyle(
                      fontSize: 12,
                      color: Colors.grey.shade600,
                    ),
                  ),
                if (room.windows.isNotEmpty)
                  Text(
                    '${room.windows.length} windows',
                    style: TextStyle(
                      fontSize: 12,
                      color: Colors.grey.shade600,
                    ),
                  ),
                if (room.windows.isNotEmpty && room.openings.isNotEmpty)
                  Text(
                    ' • ',
                    style: TextStyle(
                      fontSize: 12,
                      color: Colors.grey.shade600,
                    ),
                  ),
                if (room.openings.isNotEmpty)
                  Text(
                    '${room.openings.length} openings',
                    style: TextStyle(
                      fontSize: 12,
                      color: Colors.grey.shade600,
                    ),
                  ),
              ],
            ),
            // Show actual door measurements
            if (room.doors.isNotEmpty) ...[
              const SizedBox(height: 4),
              Wrap(
                spacing: 4,
                runSpacing: 2,
                children: room.doors.map((door) {
                  final dimensions = door.dimensions;
                  String doorText = 'Door';
                  if (dimensions != null && dimensions['width'] != null) {
                    doorText = '${dimensions['width']!.toStringAsFixed(1)}m';
                  }
                  return Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: Colors.blue.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(3),
                      border: Border.all(color: Colors.blue.withValues(alpha: 0.3)),
                    ),
                    child: Text(
                      doorText,
                      style: TextStyle(
                        fontSize: 10,
                        color: Colors.blue.shade700,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  );
                }).toList(),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildDimensionChip(BuildContext context, String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: Colors.grey.shade300),
      ),
      child: Text(
        text,
        style: const TextStyle(fontSize: 11),
      ),
    );
  }

  Widget _buildMeasurementsSection(BuildContext context, String title, List<MeasurementPoint> items) {
    // Determine colors based on title
    Color bgColor, borderColor, textColor;
    switch (title) {
      case 'Doors':
        bgColor = Colors.green.withValues(alpha: 0.1);
        borderColor = Colors.green.withValues(alpha: 0.3);
        textColor = Colors.green.shade700;
        break;
      case 'Windows':
        bgColor = Colors.orange.withValues(alpha: 0.1);
        borderColor = Colors.orange.withValues(alpha: 0.3);
        textColor = Colors.orange.shade700;
        break;
      case 'Openings':
        bgColor = Colors.purple.withValues(alpha: 0.1);
        borderColor = Colors.purple.withValues(alpha: 0.3);
        textColor = Colors.purple.shade700;
        break;
      default:
        bgColor = Colors.grey.withValues(alpha: 0.1);
        borderColor = Colors.grey.withValues(alpha: 0.3);
        textColor = Colors.grey.shade700;
    }
    
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '$title (${items.length})',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: Theme.of(context).primaryColor,
          ),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 4,
          children: items.map((item) {
            final dimensions = item.dimensions;
            String measurementText = item.label ?? 'Unknown';
            
            if (dimensions != null && dimensions['width'] != null) {
              final width = dimensions['width']!.toStringAsFixed(1);
              measurementText = '${width}m';
            }
            
            return Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: bgColor,
                borderRadius: BorderRadius.circular(4),
                border: Border.all(color: borderColor),
              ),
              child: Text(
                measurementText,
                style: TextStyle(
                  fontSize: 12,
                  color: textColor,
                  fontWeight: FontWeight.w500,
                ),
              ),
            );
          }).toList(),
        ),
      ],
    );
  }

  Widget _buildMeasurementsCard(BuildContext context, FloorPlan floorPlan) {
    final allPoints = floorPlan.getAllMeasurementPoints();
    
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.straighten,
                  color: Theme.of(context).primaryColor,
                ),
                const SizedBox(width: 8),
                const Text(
                  'Measurement Points',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              'Total Points: ${allPoints.length}',
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 12),
            
            // Show door measurements summary
            if (floorPlan.doorCount > 0) ...[
              _buildMeasurementsSection(context, 'Doors', floorPlan.getAllDoors()),
              const SizedBox(height: 12),
            ],
            
            // Show window measurements summary  
            if (floorPlan.windowCount > 0) ...[
              _buildMeasurementsSection(context, 'Windows', floorPlan.getAllWindows()),
              const SizedBox(height: 12),
            ],
            
            // Show opening measurements summary
            if (floorPlan.openingCount > 0) ...[
              _buildMeasurementsSection(context, 'Openings', floorPlan.getAllOpenings()),
              const SizedBox(height: 12),
            ],
            
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _buildMeasurementTypeChip(context, 'Walls', allPoints.where((p) => p.type.toString().contains('wall')).length, Colors.blue),
                _buildMeasurementTypeChip(context, 'Doors', allPoints.where((p) => p.type.toString().contains('door')).length, Colors.green),
                _buildMeasurementTypeChip(context, 'Windows', allPoints.where((p) => p.type.toString().contains('window')).length, Colors.orange),
                if (allPoints.where((p) => p.type.toString().contains('opening')).isNotEmpty)
                  _buildMeasurementTypeChip(context, 'Openings', allPoints.where((p) => p.type.toString().contains('opening')).length, Colors.purple),
                _buildMeasurementTypeChip(context, 'Corners', allPoints.where((p) => p.type.toString().contains('corner')).length, Colors.red),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMeasurementTypeChip(BuildContext context, String label, int count, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 6),
          Text(
            '$label ($count)',
            style: TextStyle(
              fontSize: 12,
              color: color.withValues(alpha: 0.8),
                fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDetailRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 100,
            child: Text(
              label,
              style: TextStyle(
                color: Colors.grey.shade600,
                fontSize: 14,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _getSourceDisplayName(FloorPlanSource source) {
    switch (source) {
      case FloorPlanSource.lidar:
        return 'LiDAR Scanning';
      case FloorPlanSource.photoProcessing:
        return 'Photo Processing';
      case FloorPlanSource.manual:
        return 'Manual Entry';
      case FloorPlanSource.imported:
        return 'Imported';
      case FloorPlanSource.roomPlan:
        return 'Apple RoomPlan';
    }
  }

  String _formatDate(DateTime date) {
    return '${date.day}/${date.month}/${date.year} ${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
  }
}
