import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:path_provider/path_provider.dart';
import '../bloc/app_state_bloc.dart';
import '../bloc/app_state_state.dart';
import '../models/floor_plan.dart';
import '../models/measurement_point.dart';
import '../widgets/floor_plan_widget.dart';
import '../widgets/floor_plan_3d_widget.dart';
import '../widgets/floor_plan_3d_paint_widget.dart';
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
  final double _scale = 1.0;
  bool _is3DView = false; // Start with 2D view
  bool _isPaintView = false; // Paint view for material customization
  MeasurementUnit _measurementUnit = MeasurementUnit.imperial; // Default to feet/inches
  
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

    return Scaffold(
      appBar: AppBar(
        title: Text(_isPaintView ? 'Paint View' : (_is3DView ? '3D Floor Plan' : '2D Floor Plan')),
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
                color: Colors.black.withOpacity(0.1),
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
    return InteractiveViewer(
      minScale: 0.5,
      maxScale: 5.0,
      child: Center(
        child: Container(
          padding: const EdgeInsets.all(24),
          child: FloorPlanWidget(
            floorPlan: floorPlan,
            showMeasurements: _showMeasurements,
            showLabels: _showLabels,
            autoRotate: _autoRotate,
            scale: _scale,
            measurementUnit: _measurementUnit,
          ),
        ),
      ),
    );
  }

  Widget _build3DView(FloorPlan floorPlan) {
    return Container(
      padding: const EdgeInsets.all(16),
      child: FutureBuilder<String?>(
        future: _getUsdzFilePath(floorPlan),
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
            floorPlan: floorPlan,
            usdzFilePath: snapshot.data,
          );
        },
      ),
    );
  }

  Widget _buildPaintView(FloorPlan floorPlan) {
    return FutureBuilder<String?>(
      future: _getUsdzFilePath(floorPlan),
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
    print('🔍 DEBUG: Starting USDZ file path resolution for floor plan: ${floorPlan.id}');
    
    // First, try to get USDZ path from RoomPlan service (for current scan)
    try {
      final roomPlanUsdzPath = await RoomPlanService.getUsdzFilePath();
      if (roomPlanUsdzPath != null && roomPlanUsdzPath.isNotEmpty) {
        print('🏠 FloorPlan: Using USDZ path from RoomPlan service: $roomPlanUsdzPath');
        print('🔍 DEBUG: Checking if file exists: ${await File(roomPlanUsdzPath).exists()}');
        return roomPlanUsdzPath;
      } else {
        print('🔍 DEBUG: RoomPlan service returned null/empty USDZ path');
      }
    } catch (e) {
      print('🏠 FloorPlan: Error getting USDZ path from RoomPlan service: $e');
    }
    
    // Check if USDZ path is stored in recent plans
    try {
      final recentPlans = await FloorPlanStorageService.getRecentFloorPlans();
      for (final plan in recentPlans) {
        if (plan.id == floorPlan.id && plan.usdzFilePath.isNotEmpty) {
          print('🏠 FloorPlan: Found stored USDZ path: ${plan.usdzFilePath}');
          return plan.usdzFilePath;
        }
      }
    } catch (e) {
      print('🏠 FloorPlan: Error checking stored USDZ paths: $e');
    }
    
    // For existing scans, try to find corresponding USDZ file based on JSON file path
    try {
      // Try to get JSON file path from recent plans
      final recentPlans = await FloorPlanStorageService.getRecentFloorPlans();
      String? jsonFilePath;
      String? storedFloorPlanId;
      
      // First, try to match by floor plan ID
      for (final plan in recentPlans) {
        if (plan.id == floorPlan.id && plan.jsonFilePath.isNotEmpty) {
          jsonFilePath = plan.jsonFilePath;
          storedFloorPlanId = plan.id;
          break;
        }
      }
      
      // If not found by ID, try to match by JSON file name (for regenerated floor plans)
      if (jsonFilePath == null && floorPlan.metadata != null) {
        final metadataJsonPath = floorPlan.metadata!['jsonFilePath'] as String?;
        if (metadataJsonPath != null) {
          final metadataFileName = metadataJsonPath.split('/').last;
          
          // Find the stored plan with matching JSON file name
          for (final plan in recentPlans) {
            if (plan.jsonFilePath.isNotEmpty) {
              final planFileName = plan.jsonFilePath.split('/').last;
              if (planFileName == metadataFileName) {
                jsonFilePath = plan.jsonFilePath;
                storedFloorPlanId = plan.id;
                print('🏠 FloorPlan: Found stored plan by JSON filename match: ${plan.id}');
                break;
              }
            }
          }
          
          // If still not found, use metadata path
          jsonFilePath ??= metadataJsonPath;
        }
      }
      
      if (jsonFilePath != null && jsonFilePath.isNotEmpty) {
        // Resolve JSON path if it's just a filename
        String resolvedJsonPath = jsonFilePath;
        if (!jsonFilePath.contains('/')) {
          // It's just a filename, search in RoomDataScans
          final directory = await getApplicationDocumentsDirectory();
          resolvedJsonPath = '${directory.path}/RoomDataScans/$jsonFilePath';
          print('🏠 FloorPlan: Resolved JSON filename to full path: $resolvedJsonPath');
        }
        
        // Try to find corresponding USDZ file in the same directory as JSON
        final jsonFileName = resolvedJsonPath.split('/').last;
        final usdzFileName = jsonFileName.replaceAll('.json', '.usdz');
        final jsonFileDir = resolvedJsonPath.substring(0, resolvedJsonPath.lastIndexOf('/'));
        final usdzFilePath = '$jsonFileDir/$usdzFileName';
        
        print('🏠 FloorPlan: Looking for USDZ file: $usdzFilePath');
        
        // Check if USDZ file exists in the same directory as JSON
        print('🏠 FloorPlan: Checking if USDZ exists at: $usdzFilePath');
        final usdzFile = File(usdzFilePath);
        final exists = await usdzFile.exists();
        print('🏠 FloorPlan: USDZ file exists: $exists');
        
        if (exists) {
          print('🏠 FloorPlan: ✅ Found USDZ file in same directory as JSON: $usdzFilePath');
          
          // Automatically update the stored USDZ path (use stored ID if available)
          if (storedFloorPlanId != null) {
            try {
              await FloorPlanStorageService.addUsdzPathToExistingScan(
                storedFloorPlanId,
                usdzFilePath,
              );
              print('🏠 FloorPlan: ✅ Automatically saved USDZ path to database (ID: $storedFloorPlanId)');
            } catch (e) {
              print('🏠 FloorPlan: ⚠️ Could not save USDZ path: $e');
            }
          }
          
          return usdzFilePath;
        } else {
          print('🏠 FloorPlan: ❌ USDZ file not found at: $usdzFilePath');
        }
        
        // FALLBACK: Try direct access to known USDZ files
        print('🔍 DEBUG: Trying fallback USDZ file access...');
        final knownUsdzFiles = [
          'assets/json/room_scan_1759473320.usdz',
          'assets/json/floor/room_scan_1759477656.usdz',
        ];
        
        for (final usdzPath in knownUsdzFiles) {
          try {
            // Get the bundle path
            final bundlePath = await _getBundlePath(usdzPath);
            if (bundlePath != null && await File(bundlePath).exists()) {
              print('🔍 DEBUG: Found fallback USDZ file: $bundlePath');
              return bundlePath;
            }
          } catch (e) {
            print('🔍 DEBUG: Error checking fallback file $usdzPath: $e');
          }
        }
        print('🔍 DEBUG: No fallback USDZ files found');
        
        // Try searching in RoomDataScans directory
        final appDocDir = await getApplicationDocumentsDirectory();
        final roomDataDir = Directory('${appDocDir.path}/RoomDataScans');
        if (await roomDataDir.exists()) {
          final usdzFiles = roomDataDir
              .listSync()
              .where((file) => file.path.endsWith('.usdz'))
              .map((file) => file.path)
              .toList();
          
          print('🏠 FloorPlan: Found ${usdzFiles.length} USDZ files in RoomDataScans');
          
          // Try to find exact match first
          String? matchedUsdzFile;
          for (final usdzFile in usdzFiles) {
            if (usdzFile.endsWith(usdzFileName)) {
              matchedUsdzFile = usdzFile;
              print('🏠 FloorPlan: ✅ Found exact matching USDZ file: $usdzFile');
              break;
            }
          }
          
          // If no exact match, try fuzzy matching based on timestamp prefix
          if (matchedUsdzFile == null && usdzFiles.isNotEmpty) {
            print('🏠 FloorPlan: No exact match, trying fuzzy match...');
            final jsonTimestamp = jsonFileName.replaceAll('room_scan_', '').replaceAll('.json', '');
            print('🏠 FloorPlan: JSON timestamp: $jsonTimestamp');
            
            // Try to find USDZ with similar timestamp (first 10 digits match)
            final timestampPrefix = jsonTimestamp.length >= 10 ? jsonTimestamp.substring(0, 10) : jsonTimestamp;
            
            for (final usdzFile in usdzFiles) {
              final usdzName = usdzFile.split('/').last;
              final usdzTimestamp = usdzName.replaceAll('room_scan_', '').replaceAll('.usdz', '');
              print('🏠 FloorPlan: Checking USDZ timestamp: $usdzTimestamp');
              
              if (usdzTimestamp.startsWith(timestampPrefix)) {
                matchedUsdzFile = usdzFile;
                print('🏠 FloorPlan: ✅ Found fuzzy matching USDZ file: $usdzFile');
                print('🏠 FloorPlan: Timestamp match: JSON=$jsonTimestamp, USDZ=$usdzTimestamp');
                break;
              }
            }
          }
          
          if (matchedUsdzFile != null) {
            print('🏠 FloorPlan: Using USDZ file: $matchedUsdzFile');
            
            // Also update the JSON path to the current app directory
            final currentJsonPath = matchedUsdzFile.replaceAll('.usdz', '.json');
            
            // Automatically update both JSON and USDZ paths (use stored ID if available)
            if (storedFloorPlanId != null) {
              try {
                await FloorPlanStorageService.updateFloorPlanPaths(
                  storedFloorPlanId,
                  currentJsonPath,
                  usdzFilePath: matchedUsdzFile,
                );
                print('🏠 FloorPlan: ✅ Automatically saved JSON and USDZ paths to database (ID: $storedFloorPlanId)');
                print('🏠 FloorPlan:    JSON: $currentJsonPath');
                print('🏠 FloorPlan:    USDZ: $matchedUsdzFile');
              } catch (e) {
                print('🏠 FloorPlan: ⚠️ Could not save paths: $e');
              }
            } else {
              print('🏠 FloorPlan: ⚠️ No stored floor plan ID found, cannot save paths');
            }
            
            return matchedUsdzFile;
          }
          
          // If no match found, log available files for debugging
          if (usdzFiles.isNotEmpty) {
            print('🏠 FloorPlan: No matching USDZ file found');
            print('🏠 FloorPlan: Available USDZ files:');
            for (final file in usdzFiles) {
              print('  - ${file.split('/').last}');
            }
          }
        }
      }
    } catch (e) {
      print('🏠 FloorPlan: Error searching for USDZ file: $e');
    }
    
    print('🏠 FloorPlan: No USDZ file found for floor plan: ${floorPlan.name}');
    return null;
  }

  Future<String?> _getBundlePath(String assetPath) async {
    try {
      // For iOS, try to get the bundle path
      if (Platform.isIOS) {
        final bundlePath = await _getIOSBundlePath(assetPath);
        return bundlePath;
      }
      return null;
    } catch (e) {
      print('🔍 DEBUG: Error getting bundle path for $assetPath: $e');
      return null;
    }
  }

  Future<String?> _getIOSBundlePath(String assetPath) async {
    try {
      // Use path_provider to get the bundle path
      final appDocDir = await getApplicationDocumentsDirectory();
      final bundlePath = assetPath.replaceFirst('assets/', '');
      final fullPath = '${appDocDir.path}/$bundlePath';
      
      print('🔍 DEBUG: Trying iOS bundle path: $fullPath');
      
      // Also try the Flutter asset path resolution
      final flutterAssetPath = await _resolveFlutterAssetPath(assetPath);
      if (flutterAssetPath != null) {
        print('🔍 DEBUG: Flutter asset path resolved: $flutterAssetPath');
        return flutterAssetPath;
      }
      
      return fullPath;
    } catch (e) {
      print('🔍 DEBUG: Error resolving iOS bundle path: $e');
      return null;
    }
  }

  Future<String?> _resolveFlutterAssetPath(String assetPath) async {
    try {
      // This is a simplified approach - in a real app you might need
      // to use platform channels to get the actual bundle path
      return null; // Placeholder - implement based on your needs
    } catch (e) {
      print('🔍 DEBUG: Error resolving Flutter asset path: $e');
      return null;
    }
  }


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
        color: Theme.of(context).primaryColor.withOpacity(0.1),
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
                      color: Colors.blue.withOpacity(0.1),
                      borderRadius: BorderRadius.circular(3),
                      border: Border.all(color: Colors.blue.withOpacity(0.3)),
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
        bgColor = Colors.green.withOpacity(0.1);
        borderColor = Colors.green.withOpacity(0.3);
        textColor = Colors.green.shade700;
        break;
      case 'Windows':
        bgColor = Colors.orange.withOpacity(0.1);
        borderColor = Colors.orange.withOpacity(0.3);
        textColor = Colors.orange.shade700;
        break;
      case 'Openings':
        bgColor = Colors.purple.withOpacity(0.1);
        borderColor = Colors.purple.withOpacity(0.3);
        textColor = Colors.purple.shade700;
        break;
      default:
        bgColor = Colors.grey.withOpacity(0.1);
        borderColor = Colors.grey.withOpacity(0.3);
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
        color: color.withOpacity(0.1),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withOpacity(0.3)),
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
              color: color.withOpacity(0.8),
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
    }
  }

  String _formatDate(DateTime date) {
    return '${date.day}/${date.month}/${date.year} ${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
  }
}
