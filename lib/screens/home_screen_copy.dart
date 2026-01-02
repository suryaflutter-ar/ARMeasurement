import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:path_provider/path_provider.dart';
import '../bloc/app_state_bloc.dart';
import '../bloc/app_state_event.dart';
import '../bloc/recent_floor_plans_bloc.dart';
import '../bloc/recent_floor_plans_event.dart';
import '../bloc/recent_floor_plans_state.dart';
import '../models/device_capabilities.dart';
import '../models/floor_plan.dart';
import '../services/roomplan_service.dart';
import '../services/floor_plan_storage_service.dart';
import 'roomplan_screen.dart';
import 'floor_plan_screen.dart';
import '../features/lidar_room_scan/screens/lidar_room_scanner_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

enum FloorPlanCategory {
  lidar,
  floorPlan,
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  FloorPlanCategory _selectedCategory = FloorPlanCategory.lidar;
  bool _shouldLoadModels = false; // Control when to start loading 3D models

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Set current screen to home
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<AppStateBloc>().add(const SetCurrentScreen(AppScreen.home));
      // Load recent floor plans when screen initializes
      context.read<RecentFloorPlansBloc>().add(const LoadRecentFloorPlans());
      
      // Start loading 3D models after UI is rendered (prevents initial freeze)
      Future.delayed(const Duration(milliseconds: 300), () {
        if (mounted) {
          setState(() {
            _shouldLoadModels = true;
          });
        }
      });
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Refresh recent scans when returning to home screen
    context.read<RecentFloorPlansBloc>().add(const RefreshRecentFloorPlans());
  }

  @override
  void didUpdateWidget(HomeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Refresh when widget is updated
    context.read<RecentFloorPlansBloc>().add(const RefreshRecentFloorPlans());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }


  void _showErrorDialog(String message) {
    if (!mounted) return;
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Error'),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  void _showFABDialog(BuildContext context) {
    // Detect device type (iPad vs iPhone)
    final shortestSide = MediaQuery.of(context).size.shortestSide;
    final isTablet = shortestSide >= 600;
    
    showDialog(
      context: context,
      builder: (context) => Dialog(
        backgroundColor: const Color(0xFFF5F5F5), // Same as screen background
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(6),
        ),
        child: Container(
          width: isTablet 
              ? MediaQuery.of(context).size.width * 0.65  // iPad: 65% width
              : MediaQuery.of(context).size.width * 0.85, // iPhone: 85% width (increased)
          constraints: BoxConstraints(
            minHeight: isTablet ? 700 : 500,  // Increased for 4 options
            maxHeight: isTablet ? 900 : 700,  // Increased for 4 options
          ),
          padding: EdgeInsets.all(isTablet ? 24 : 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Create Project',
                style: TextStyle(
                  fontSize: isTablet ? 24 : 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
              SizedBox(height: isTablet ? 24 : 20),
              // 1. Instant Floor Plan
              ListTile(
                contentPadding: EdgeInsets.symmetric(
                  horizontal: isTablet ? 16 : 12,
                  vertical: isTablet ? 12 : 10,
                ),
                leading: Image.asset(
                  'assets/icons/floor_plan.png',
                  width: isTablet ? 32 : 28,
                  height: isTablet ? 32 : 28,
                  fit: BoxFit.contain,
                ),
                title: Text(
                  'Instant Floor Plan',
                  style: TextStyle(
                    fontSize: isTablet ? 16 : 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(
                  'Generate a clean 2D floor layout from a single scan pass with automatic room boundary detection.',
                  style: TextStyle(fontSize: isTablet ? 12 : 11),
                ),
                trailing: Icon(
                  Icons.arrow_forward_ios,
                  size: isTablet ? 18 : 16,
                  color: Colors.grey.shade600,
                ),
                onTap: () {
                  Navigator.pop(context);
                  _startQuickScan();
                },
              ),
              SizedBox(height: isTablet ? 8 : 6),
              // 2. Photogrammetry + LiDAR Space
              ListTile(
                contentPadding: EdgeInsets.symmetric(
                  horizontal: isTablet ? 16 : 12,
                  vertical: isTablet ? 12 : 10,
                ),
                leading: Image.asset(
                  'assets/icons/3d_mesh.png',
                  width: isTablet ? 32 : 28,
                  height: isTablet ? 32 : 28,
                  fit: BoxFit.contain,
                ),
                title: Text(
                  'Photogrammetry + LiDAR Space',
                  style: TextStyle(
                    fontSize: isTablet ? 16 : 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(
                  'Capture high-resolution spatial data by blending LiDAR depth with photogrammetry textures for realistic detail.',
                  style: TextStyle(fontSize: isTablet ? 12 : 11),
                ),
                trailing: Icon(
                  Icons.arrow_forward_ios,
                  size: isTablet ? 18 : 16,
                  color: Colors.grey.shade600,
                ),
                onTap: () {
                  Navigator.pop(context);
                  _startLiDARRoomScan(scanMode: ScanMode.photogrammetry);
                },
              ),
              SizedBox(height: isTablet ? 8 : 6),
              // 3. Metal TSDF + LiDAR Reconstruction
              ListTile(
                contentPadding: EdgeInsets.symmetric(
                  horizontal: isTablet ? 16 : 12,
                  vertical: isTablet ? 12 : 10,
                ),
                leading: Image.asset(
                  'assets/icons/3d_reconstruction.png',
                  width: isTablet ? 32 : 28,
                  height: isTablet ? 32 : 28,
                  fit: BoxFit.contain,
                ),
                title: Text(
                  'Metal TSDF + LiDAR Reconstruction',
                  style: TextStyle(
                    fontSize: isTablet ? 16 : 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(
                  'Reconstruct accurate 3D rooms using GPU-accelerated TSDF fusion combined with LiDAR depth frames.',
                  style: TextStyle(fontSize: isTablet ? 12 : 11),
                ),
                trailing: Icon(
                  Icons.arrow_forward_ios,
                  size: isTablet ? 18 : 16,
                  color: Colors.grey.shade600,
                ),
                onTap: () {
                  Navigator.pop(context);
                  _startLiDARRoomScan(scanMode: ScanMode.metalTSDF);
                },
              ),
              SizedBox(height: isTablet ? 8 : 6),
              // 4. Floor Plan + 3D Mesh
              ListTile(
                contentPadding: EdgeInsets.symmetric(
                  horizontal: isTablet ? 16 : 12,
                  vertical: isTablet ? 12 : 10,
                ),
                leading: Image.asset(
                  'assets/icons/3dandfloorplan.png',
                  width: isTablet ? 32 : 28,
                  height: isTablet ? 32 : 28,
                  fit: BoxFit.contain,
                ),
                title: Text(
                  'Floor Plan + 3D Mesh',
                  style: TextStyle(
                    fontSize: isTablet ? 16 : 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(
                  'Produce a complete deliverable containing both the 2D floor plan and the textured 3D mesh model.',
                  style: TextStyle(fontSize: isTablet ? 12 : 11),
                ),
                trailing: Icon(
                  Icons.arrow_forward_ios,
                  size: isTablet ? 18 : 16,
                  color: Colors.grey.shade600,
                ),
                onTap: () {
                  Navigator.pop(context);
                  _startLiDARRoomScan(); // Using LiDAR Room Scan for now
                },
              ),
            ],
          ),
        ),
      ),
    );
  }



  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    
    // Reset RoomPlan state when app goes to background or becomes inactive
    if (state == AppLifecycleState.paused || state == AppLifecycleState.inactive) {
      RoomPlanService.forceReset();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5F5F5), // Different white (off-white)
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final screenHeight = constraints.maxHeight;
            // Detect device type (iPad vs iPhone)
            final shortestSide = MediaQuery.of(context).size.shortestSide;
            final isTablet = shortestSide >= 600;
            
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Fixed header at top
                Padding(
                  padding: EdgeInsets.only(
                    left: 24,
                    right: 24,
                    top: isTablet ? 24 : 0,
                    bottom: 16,
                  ),
                  child: _buildHeader(),
                ),
                // Category filter
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
                  child: _buildCategoryFilter(),
                ),
                // Scrollable content
                Expanded(
                  child: SingleChildScrollView(
                    padding: EdgeInsets.only(
                      left: 24,
                      right: 24,
                      bottom: isTablet ? 24 : 0,
                    ),
                    child: _buildRecentScansSection(screenHeight: screenHeight),
                  ),
                ),
              ],
            );
          },
        ),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _showFABDialog(context),
        backgroundColor: Colors.black,
        child: const Icon(
          Icons.add,
          color: Colors.white,
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Row(
      children: [
        // Logo in black color with left margin
        Padding(
          padding: const EdgeInsets.only(right: 12),
          child: ColorFiltered(
            colorFilter: const ColorFilter.mode(
              Colors.black,
              BlendMode.srcIn,
            ),
            child: Image.asset(
              'assets/icons/logo_home.png',
              width: 50,
              height: 50,
              fit: BoxFit.contain,
            ),
          ),
        ),
        // AR FLOOR PLAN text
        const Text(
          'CA ROOM SCAN',
          style: TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.bold,
            color: Colors.black,
            letterSpacing: 1.2,
          ),
        ),
      ],
    );
  }

  Widget _buildCategoryFilter() {
    return Row(
      children: [
        _buildCategoryButton(
          category: FloorPlanCategory.lidar,
          label: 'LiDAR',
        ),
        const SizedBox(width: 12),
        _buildCategoryButton(
          category: FloorPlanCategory.floorPlan,
          label: 'Floor Plan',
        ),
      ],
    );
  }

  Widget _buildCategoryButton({
    required FloorPlanCategory category,
    required String label,
  }) {
    final isSelected = _selectedCategory == category;
    return Expanded(
      child: InkWell(
        onTap: () {
          setState(() {
            _selectedCategory = category;
          });
        },
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
          decoration: BoxDecoration(
            color: isSelected ? Colors.black : Colors.white,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: isSelected ? Colors.black : Colors.grey.shade300,
              width: 1,
            ),
          ),
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 16,
                fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                color: isSelected ? Colors.white : Colors.black,
              ),
            ),
          ),
        ),
      ),
    );
  }

  // Removed _buildDeviceCapabilities, _buildCapabilityRow, _buildScanningOptions, and _buildScanButton methods

  void _startQuickScan() async {
    try {
      // Force stop any existing scanning and reset state
      await RoomPlanService.stopScanning();
      RoomPlanService.forceReset();
      
      // Set measurement mode
      context.read<AppStateBloc>().add(const SetMeasurementMode(MeasurementMode.roomPlan));
      
      // Check if already initialized, if not initialize
      if (!RoomPlanService.isInitialized) {
        final initialized = await RoomPlanService.initialize();
        if (!initialized) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('RoomPlan initialization failed'),
                backgroundColor: Colors.red,
              ),
            );
          }
          return;
        }
      }
      
      // Start scanning directly
      final scanStarted = await RoomPlanService.startScanning();
      if (!scanStarted) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Failed to start scanning - try again'),
              backgroundColor: Colors.red,
            ),
          );
        }
        return;
      }
      
      // Listen for scan completion and cancellation
      RoomPlanService.statusStream.listen((status) {
        debugPrint('🔍 RoomPlan Status: $status');
        if (status.contains('completed') || status.contains('finished')) {
          Future.delayed(const Duration(seconds: 2), () {
            if (mounted) {
              _generateFloorPlanFromRoomPlan();
            }
          });
        } else if (status.contains('cancelled') || status.contains('stopped') || status.contains('failed')) {
          // Handle cancellation - reset state for next scan
          RoomPlanService.forceReset();
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Scan cancelled - ready for next scan'),
                backgroundColor: Colors.orange,
              ),
            );
          }
        }
      });
      
    } catch (e) {
      // Reset state on error
      await RoomPlanService.stopScanning();
      RoomPlanService.forceReset();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error starting scan: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  void _startLiDARRoomScan({ScanMode? scanMode}) async {
    try {
      // Check if device has LiDAR
      final capabilities = context.read<AppStateBloc>().state.deviceCapabilities;
      if (capabilities == null || !capabilities.hasLiDAR) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('LiDAR Room Scan requires a device with LiDAR sensor (iPhone 12 Pro or later)'),
              backgroundColor: Colors.orange,
            ),
          );
        }
        return;
      }

      // Navigate to LiDAR Room Scanner screen
      if (mounted) {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) => LiDARRoomScannerScreen(scanMode: scanMode),
            settings: const RouteSettings(name: '/lidar-room-scanner'),
          ),
        );
      }
      
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error starting LiDAR scan: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  Future<void> _generateFloorPlanFromRoomPlan() async {
    try {
      // Show loading indicator
      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (context) => const Center(
          child: CircularProgressIndicator(),
        ),
      );

      // Get the room data from RoomPlan service
      final room = RoomPlanService.getCurrentRoom();
      
      if (room == null) {
        throw Exception('No room detected from RoomPlan scan');
      }
      
      // Create a floor plan with the detected room
      final floorPlan = FloorPlan(
        id: 'roomplan_${DateTime.now().millisecondsSinceEpoch}',
        name: 'Quick Scan ${DateTime.now().day}/${DateTime.now().month}/${DateTime.now().year}',
        rooms: [room],
        totalArea: room.area,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
        source: FloorPlanSource.roomPlan,
        metadata: {
          'jsonFilePath': await RoomPlanService.getJsonFilePath() ?? '',
          'usdzFilePath': await RoomPlanService.getUsdzFilePath() ?? '',
        },
      );
      
      // Update app state with the floor plan
      context.read<AppStateBloc>().add(SetCurrentFloorPlan(floorPlan));
      
      // Save to recent scans storage
      final jsonPath = floorPlan.metadata?['jsonFilePath'] as String? ?? '';
      final usdzPath = floorPlan.metadata?['usdzFilePath'] as String? ?? '';
      final saved = await FloorPlanStorageService.saveFloorPlan(
        floorPlan,
        jsonFilePath: jsonPath,
        usdzFilePath: usdzPath,
      );
      
      // Refresh recent floor plans bloc to update home screen
      if (saved && mounted) {
        context.read<RecentFloorPlansBloc>().add(const RefreshRecentFloorPlans());
      }
      
      // Hide loading indicator
      if (mounted) {
        Navigator.of(context).pop();
        
        // Navigate to floor plan screen with proper back navigation
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) => const FloorPlanScreen(),
            settings: const RouteSettings(name: '/floor-plan'),
          ),
        ).then((_) {
          // Refresh recent floor plans when returning from floor plan screen
          if (mounted) {
            context.read<RecentFloorPlansBloc>().add(const RefreshRecentFloorPlans());
          }
        });
      }
    } catch (e) {
      // Hide loading indicator
      if (mounted) {
        Navigator.of(context).pop();
        
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error generating floor plan: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }





  // Removed _getModeDisplayName method

  List<RecentFloorPlan> _filterPlansByCategory(List<RecentFloorPlan> plans) {
    return plans.where((plan) {
      switch (_selectedCategory) {
        case FloorPlanCategory.lidar:
          return plan.source == FloorPlanSource.lidar;
        case FloorPlanCategory.floorPlan:
          return plan.source == FloorPlanSource.roomPlan;
      }
    }).toList();
  }

  void _addDebugLog(String message) {
    final timestamp = DateTime.now().toString().substring(11, 19);
    final logMessage = '[$timestamp] $message';
    debugPrint(logMessage); // Console log
  }


  Widget _buildRecentScansSection({double? screenHeight}) {
    return BlocBuilder<RecentFloorPlansBloc, RecentFloorPlansState>(
      builder: (context, state) {
        if (state is RecentFloorPlansLoading) {
          return const Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: CircularProgressIndicator(),
            ),
          );
        }

        if (state is RecentFloorPlansError) {
          return Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                'Error loading recent scans: ${state.message}',
                style: TextStyle(color: Colors.red.shade700),
              ),
            ),
          );
        }

        final allRecentPlans = state is RecentFloorPlansLoaded ? state.plans : <RecentFloorPlan>[];
        
        // Filter plans based on selected category
        final recentPlans = _filterPlansByCategory(allRecentPlans);

            if (recentPlans.isEmpty) {
              // Responsive sizing: less on mobile, more on tablet
              final shortestSide = MediaQuery.of(context).size.shortestSide;
              final isTablet = shortestSide >= 600;
              
              // Calculate available height for centering
              final headerHeight = 80.0; // Approximate header height
              final topPadding = 24.0; // Top padding
              final headerSpacing = 32.0; // Spacing between header and content
              final bottomPadding = 24.0; // Bottom padding
              final availableHeight = (screenHeight ?? MediaQuery.of(context).size.height) - 
                                      headerHeight - 
                                      topPadding - 
                                      headerSpacing - 
                                      bottomPadding;
              
              return SizedBox(
                height: availableHeight > 0 ? availableHeight : 400,
                width: double.infinity,
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: isTablet ? 120 : 100,
                          height: isTablet ? 120 : 100,
                          decoration: BoxDecoration(
                            color: Colors.grey.shade100,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            Icons.home,
                            size: isTablet ? 64 : 56,
                            color: Colors.grey.shade400,
                          ),
                        ),
                        //SizedBox(height: isTablet ? 12 : 8),
                        Text(
                          _selectedCategory == FloorPlanCategory.lidar
                              ? 'No LiDAR Scans Yet'
                              : 'No Floor Plan Scans Yet',
                          style: TextStyle(
                            fontSize: isTablet ? 20 : 18,
                            fontWeight: FontWeight.w600,
                            color: Colors.grey.shade700,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Tap the + button to start your first scan',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: isTablet ? 14 : 13,
                            color: Colors.grey.shade500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }

            // Calculate crossAxisCount based on screen size (responsive for iPad/iPhone)
            final shortestSide = MediaQuery.of(context).size.shortestSide;
            // Tablet: 3 items, Mobile: 2 items
            final crossAxisCount = shortestSide >= 600 ? 3 : 2;

            return GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: crossAxisCount,
                crossAxisSpacing: 12,
                mainAxisSpacing: 12,
                childAspectRatio: 0.85,
              ),
              itemCount: recentPlans.length,
              itemBuilder: (context, index) {
                final plan = recentPlans[index];
                // Only start loading models after _shouldLoadModels is true
                // Then load progressively with increasing delays
                final delayMs = _shouldLoadModels ? (100 + (index * 100)) : 999999; // Large delay if not ready
                return _buildRecentScanCard(plan, loadDelay: delayMs);
              },
            );
      },
    );
  }

  Widget _buildRecentScanCard(RecentFloorPlan plan, {int loadDelay = 0}) {
    // Format date as "Date Month Year" (e.g., "15 Jun 2024" or "5 Nov 2024")
    final monthNames = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
    ];
    final date = plan.createdAt;
    final monthName = monthNames[date.month - 1];
    final timeAgo = '${date.day} $monthName ${date.year}';

    return Card(
      color: Colors.white.withValues(alpha: 0.9),
      elevation: 0.1,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
      ),
      child: InkWell(
        onTap: () => _loadAndViewFloorPlan(plan.id),
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.center,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              // 3D Model Preview in center
              Expanded(
                child: Center(
                  child: SizedBox(
                    //height: 280,
                    width: double.infinity,
                    child: IgnorePointer(
                      child: _build3DPreview(plan, loadDelay: loadDelay),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.access_time,
                          size: 16,
                          color: Colors.grey.shade600,
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            timeAgo,
                            style: TextStyle(
                              fontSize: 14,
                              color: Colors.grey.shade600,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                  PopupMenuButton<String>(
                    color: Colors.white,
                    onSelected: (value) {
                      if (value == 'view') {
                        _loadAndViewFloorPlan(plan.id);
                      } else if (value == 'regenerate') {
                        _regenerateFloorPlan(plan.id);
                      } else if (value == 'delete') {
                        _deleteFloorPlan(plan.id);
                      }
                    },
                    itemBuilder: (context) => [
                      const PopupMenuItem(
                        value: 'view',
                        child: Row(
                          children: [
                            Icon(Icons.visibility, size: 16),
                            SizedBox(width: 8),
                            Text('View'),
                          ],
                        ),
                      ),
                      const PopupMenuItem(
                        value: 'regenerate',
                        child: Row(
                          children: [
                            Icon(Icons.refresh, size: 16),
                            SizedBox(width: 8),
                            Text('Regenerate'),
                          ],
                        ),
                      ),
                      const PopupMenuItem(
                        value: 'delete',
                        child: Row(
                          children: [
                            Icon(Icons.delete, size: 16, color: Colors.red),
                            SizedBox(width: 8),
                            Text('Delete', style: TextStyle(color: Colors.red)),
                          ],
                        ),
                      ),
                    ],
                    icon: Icon(
                      Icons.more_vert,
                      size: 18,
                      color: Colors.black,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _build3DPreview(RecentFloorPlan plan, {int loadDelay = 0}) {
    // For non-LiDAR sources, if path is empty, show Processing immediately
    if (plan.source != FloorPlanSource.lidar && plan.usdzFilePath.isEmpty) {
      return Container(
        decoration: BoxDecoration(
          color: Colors.grey.shade100,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.view_in_ar,
              size: 32,
              color: Colors.black,
            ),
            const SizedBox(height: 8),
            Text(
              'Processing',
              style: TextStyle(
                fontSize: 12,
                color: Colors.black,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      );
    }

    // If delay is very large (models not ready to load), show placeholder immediately
    if (loadDelay > 10000) {
      return Container(
        decoration: BoxDecoration(
          color: Colors.grey.shade100,
          borderRadius: BorderRadius.circular(8),
        ),
        child: const Center(
          child: SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }

    // Load model with progressive delay to prevent initial freeze
    // All items use delayed loading to spread the load over time
    // Use a cached future key to prevent rebuilding
    return FutureBuilder<String?>(
      key: ValueKey('usdz_preview_${plan.id}_$loadDelay'),
      future: Future.delayed(Duration(milliseconds: loadDelay), () => _resolveUsdzPath(plan)),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return Container(
            decoration: BoxDecoration(
              color: Colors.grey.shade100,
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Center(
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          );
        }

        final usdzPath = snapshot.data;
        if (usdzPath == null || usdzPath.isEmpty) {
          // Show Processing state if model is not available
          return Container(
            decoration: BoxDecoration(
              color: Colors.grey.shade100,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.view_in_ar,
                  size: 32,
                  color: Colors.black,
                ),
                const SizedBox(height: 8),
                Text(
                  'Processing',
                  style: TextStyle(
                    fontSize: 12,
                    color: Colors.black,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          );
        }

        // Check if file exists
        final file = File(usdzPath);
        if (!file.existsSync()) {
          // Show Processing state if file doesn't exist
          return Container(
            decoration: BoxDecoration(
              color: Colors.grey.shade100,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.view_in_ar,
                  size: 32,
                  color: Colors.black,
                ),
                const SizedBox(height: 8),
                Text(
                  'Processing',
                  style: TextStyle(
                    fontSize: 12,
                    color: Colors.black,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          );
        }

        // Display 3D model using UiKitView for iOS
        if (Platform.isIOS) {
          return ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Container(
              color: Colors.grey.shade100,
              child: UiKitView(
                key: ValueKey('usdz_${plan.id}_$usdzPath'),
                viewType: 'usdz-viewer',
                creationParams: {
                  'usdzFilePath': usdzPath,
                  'zoomFactor': 1, // Moderate zoom for card preview
                },
                creationParamsCodec: const StandardMessageCodec(),
              ),
            ),
          );
        }

        // Fallback for non-iOS
        return Container(
          decoration: BoxDecoration(
            color: Colors.grey.shade100,
            borderRadius: BorderRadius.circular(8),
          ),
          child: const Center(
            child: Text('3D Preview\n(iOS only)'),
          ),
        );
      },
    );
  }

  Future<String?> _resolveUsdzPath(RecentFloorPlan plan) async {
    try {
      // For LiDAR scans, always check Documents/LiDAR/ directory (even if stored path is empty)
      if (plan.source == FloorPlanSource.lidar) {
        // First, try the stored path if it's not empty
        if (plan.usdzFilePath.isNotEmpty) {
          // Check if it's already an absolute path
          final file = File(plan.usdzFilePath);
          if (await file.exists()) {
            return file.path;
          }
          
          // Try resolving as relative path
          final resolvedPath = await FloorPlanStorageService.resolveStoredPath(plan.usdzFilePath);
          if (resolvedPath != null && await File(resolvedPath).exists()) {
            return resolvedPath;
          }
        }
        
        // Always check Documents/LiDAR/ directory for LiDAR scans (even if stored path was empty)
        // Extract scan ID from JSON path (e.g., scan_1764816150 from scan_1764816150.zip)
        String? scanId;
        if (plan.jsonFilePath.isNotEmpty) {
          final jsonPath = plan.jsonFilePath;
          if (jsonPath.endsWith('.zip')) {
            final zipFileName = jsonPath.split('/').last;
            scanId = zipFileName.substring(0, zipFileName.length - 4);
          } else {
            scanId = jsonPath.split('/').last;
          }
        }
        
        if (scanId != null) {
          try {
            final documentsDir = await getApplicationDocumentsDirectory();
            final lidarDir = Directory('${documentsDir.path}/LiDAR');
            
            if (await lidarDir.exists()) {
              // Try exact match: scan_<timestamp>.usdz
              final usdzFile = File('${lidarDir.path}/$scanId.usdz');
              if (await usdzFile.exists()) {
                return usdzFile.path;
              }
              
              // Try to find any USDZ file with matching scan ID
              final files = await lidarDir.list().toList();
              for (final entity in files) {
                if (entity is File && entity.path.toLowerCase().endsWith('.usdz')) {
                  final fileName = entity.path.split('/').last;
                  if (fileName.contains(scanId)) {
                    return entity.path;
                  }
                }
              }
              
              // Fallback: Get most recent USDZ file
              final usdzFiles = <File>[];
              for (final entity in files) {
                if (entity is File && entity.path.toLowerCase().endsWith('.usdz')) {
                  usdzFiles.add(entity);
                }
              }
              
              if (usdzFiles.isNotEmpty) {
                usdzFiles.sort((a, b) {
                  final aStat = a.statSync();
                  final bStat = b.statSync();
                  return bStat.modified.compareTo(aStat.modified);
                });
                
                return usdzFiles.first.path;
              }
            }
          } catch (e) {
            // Silently handle errors to avoid performance impact
          }
        }
        
        return null;
      }
      
      // For non-LiDAR sources, if path is empty, return null
      if (plan.usdzFilePath.isEmpty) {
        return null;
      }
      
      // For non-LiDAR sources (RoomPlan, etc.), use the stored path and fallback
      // Resolve the stored path
      final resolvedPath = await FloorPlanStorageService.resolveStoredPath(plan.usdzFilePath);
      if (resolvedPath != null && await File(resolvedPath).exists()) {
        return resolvedPath;
      }
      
      // Try fallback path only for non-LiDAR sources (legacy RoomPlan data)
      final fallbackPath = 'floor_plans/${plan.id}/model.usdz';
      final resolvedFallback = await FloorPlanStorageService.resolveStoredPath(fallbackPath);
      if (resolvedFallback != null && await File(resolvedFallback).exists()) {
        return resolvedFallback;
      }
      
      return null;
    } catch (e) {
      // Silently handle errors to avoid performance impact
      return null;
    }
  }

  Future<void> _loadAndViewFloorPlan(String floorPlanId) async {
    // Navigate immediately without waiting for any operations
    // This prevents blocking when background model loading is happening
    try {
      // Get the recent floor plan info synchronously if possible, otherwise navigate immediately
      final recentPlans = await FloorPlanStorageService.getRecentFloorPlans();
      final recentPlan = recentPlans.firstWhere(
        (plan) => plan.id == floorPlanId,
        orElse: () => throw Exception('Floor plan not found in recent plans'),
      );

      // For LiDAR scans, navigate immediately without waiting for file checks
      if (recentPlan.source == FloorPlanSource.lidar) {
        // Create minimal floor plan immediately and navigate
        final minimalFloorPlan = FloorPlan(
          id: recentPlan.id,
          name: recentPlan.name,
          rooms: [], // Will be populated if JSON exists
          totalArea: 0.0,
          createdAt: recentPlan.createdAt,
          updatedAt: recentPlan.createdAt,
          source: recentPlan.source,
          metadata: {
            'jsonFilePath': recentPlan.jsonFilePath,
            'usdzFilePath': recentPlan.usdzFilePath,
            'hasJson': false, // Will be updated if JSON is found
          },
        );
        
        // Update app state and navigate immediately
        if (mounted) {
          context.read<AppStateBloc>().add(SetCurrentFloorPlan(minimalFloorPlan));
          
          // Navigate immediately - don't wait for anything
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (context) => const FloorPlanScreen(),
            ),
          );
        }
        
        // Now check for JSON in the background and update if found
        // This happens after navigation, so it doesn't block
        _loadJsonInBackground(floorPlanId, recentPlan);
        return;
      }

      // For non-LiDAR scans, show loading and check for JSON
      // Show loading indicator
      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (context) => const Center(
          child: CircularProgressIndicator(),
        ),
      );

      _addDebugLog('🔍 ===== RECENT PLAN DEBUG INFO =====');
      _addDebugLog('🔍 Recent Plan ID: ${recentPlan.id}');
      _addDebugLog('🔍 Recent Plan Name: ${recentPlan.name}');
      _addDebugLog('🔍 Recent Plan JSON Path: "${recentPlan.jsonFilePath}"');
      _addDebugLog('🔍 Recent Plan JSON Path Length: ${recentPlan.jsonFilePath.length}');
      _addDebugLog('🔍 Recent Plan JSON Path Is Empty: ${recentPlan.jsonFilePath.isEmpty}');
      _addDebugLog('🔍 Recent Plan Source: ${recentPlan.source}');
      _addDebugLog('🔍 Recent Plan Created: ${recentPlan.createdAt}');
      _addDebugLog('🔍 ===== END RECENT PLAN DEBUG =====');

      FloorPlan? floorPlan;

      // Resolve JSON path to absolute location
      String? jsonFilePath = recentPlan.jsonFilePath.isNotEmpty
          ? await FloorPlanStorageService.resolveStoredPath(recentPlan.jsonFilePath)
          : null;

      // Check if resolved path exists (could be ZIP or JSON file)
      bool jsonFileExists = jsonFilePath != null && await File(jsonFilePath).exists();
      
      // Also check fallback location
      if (!jsonFileExists) {
        _addDebugLog('📁 Stored JSON path missing or invalid, attempting fallback resolution…');
        final fallbackRelative = 'floor_plans/$floorPlanId/floorplan.json';
        final fallbackResolved = await FloorPlanStorageService.resolveStoredPath(fallbackRelative);
        if (fallbackResolved != null && await File(fallbackResolved).exists()) {
          jsonFilePath = fallbackResolved;
          jsonFileExists = true;
          await FloorPlanStorageService.updateFloorPlanPaths(
            floorPlanId,
            fallbackResolved,
          );
          _addDebugLog('✅ Fallback JSON path resolved and stored.');
        }
      }

      // For non-LiDAR scans, check if JSON exists
      if (!jsonFileExists) {
        // For non-LiDAR scans without JSON, show error
        if (mounted) {
          Navigator.of(context).pop();
          _showErrorDialog('Floor plan JSON file could not be found. Please rescan or regenerate.');
        }
        return;
      }

      // Ensure jsonFilePath is not null before loading
      if (jsonFilePath == null) {
        if (mounted) {
          Navigator.of(context).pop();
          _showErrorDialog('Floor plan JSON file path is invalid.');
        }
        return;
      }

      _addDebugLog('🔄 ===== LOADING FLOOR PLAN FROM JSON =====');
      _addDebugLog('🔄 Floor Plan ID: $floorPlanId');
      _addDebugLog('🔄 Floor Plan Name: ${recentPlan.name}');
      _addDebugLog('🔄 JSON File Path: $jsonFilePath');
      _addDebugLog('🔄 USDZ File Path: ${recentPlan.usdzFilePath}');
      _addDebugLog('🔄 Source: ${recentPlan.source}');
      _addDebugLog('🔄 Created: ${recentPlan.createdAt}');
      _addDebugLog('🔄 Processing JSON with current algorithms...');
      
      // Always process JSON with current algorithms (no cached version)
      // IMPORTANT: Pass original ID so USDZ path lookup works correctly!
      floorPlan = await FloorPlanStorageService.loadFloorPlanFromJsonPath(
        jsonFilePath,
        originalId: recentPlan.id,  // ← Preserve original ID for USDZ lookup
        originalName: recentPlan.name,
        originalCreatedAt: recentPlan.createdAt,
        originalSource: recentPlan.source,
        usdzFilePath: recentPlan.usdzFilePath,  // ← Pass USDZ path to metadata
      );

      // Hide loading indicator
      if (mounted) {
        Navigator.of(context).pop();
      }

      if (floorPlan == null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Failed to load floor plan'),
              backgroundColor: Colors.red,
            ),
          );
        }
        return;
      }

      // Update app state with the loaded floor plan
      if (mounted) {
        context.read<AppStateBloc>().add(SetCurrentFloorPlan(floorPlan));

        // Navigate to floor plan screen
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) => const FloorPlanScreen(),
          ),
        ).then((_) {
          // Refresh recent floor plans when returning from floor plan screen
          if (mounted) {
            context.read<RecentFloorPlansBloc>().add(const RefreshRecentFloorPlans());
          }
        });
      }
    } catch (e) {
      // Hide loading indicator
      if (mounted) {
        Navigator.of(context).pop();

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error loading floor plan: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  // Load JSON in background after navigation (for LiDAR scans)
  Future<void> _loadJsonInBackground(String floorPlanId, RecentFloorPlan recentPlan) async {
    try {
      // Resolve JSON path to absolute location
      String? jsonFilePath = recentPlan.jsonFilePath.isNotEmpty
          ? await FloorPlanStorageService.resolveStoredPath(recentPlan.jsonFilePath)
          : null;

      // Check if resolved path exists (could be ZIP or JSON file)
      bool jsonFileExists = jsonFilePath != null && await File(jsonFilePath).exists();
      
      // Also check fallback location
      if (!jsonFileExists) {
        final fallbackRelative = 'floor_plans/$floorPlanId/floorplan.json';
        final fallbackResolved = await FloorPlanStorageService.resolveStoredPath(fallbackRelative);
        if (fallbackResolved != null && await File(fallbackResolved).exists()) {
          jsonFilePath = fallbackResolved;
          jsonFileExists = true;
        }
      }

      // If JSON exists, load it and update the floor plan
      if (jsonFileExists && jsonFilePath != null && !jsonFilePath.endsWith('.zip')) {
        final floorPlan = await FloorPlanStorageService.loadFloorPlanFromJsonPath(
          jsonFilePath,
          originalId: recentPlan.id,
          originalName: recentPlan.name,
          originalCreatedAt: recentPlan.createdAt,
          originalSource: recentPlan.source,
          usdzFilePath: recentPlan.usdzFilePath,
        );
        
        if (floorPlan != null && mounted) {
          // Update app state with the loaded floor plan
          context.read<AppStateBloc>().add(SetCurrentFloorPlan(floorPlan));
        }
      }
    } catch (e) {
      // Silently handle errors - navigation already happened
      debugPrint('Error loading JSON in background: $e');
    }
  }

  // Removed _showAllScans method

  Future<void> _regenerateFloorPlan(String floorPlanId) async {
    try {
      // Show loading indicator
      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (context) => const Center(
          child: CircularProgressIndicator(),
        ),
      );

      _addDebugLog('🔄 Regenerating floor plan: $floorPlanId');
      
      // Delete the cached floor plan
      await FloorPlanStorageService.deleteFloorPlan(floorPlanId);
      _addDebugLog('🗑️ Deleted cached floor plan');
      
      // Refresh recent floor plans BLoC
      if (mounted) {
        context.read<RecentFloorPlansBloc>().add(const RefreshRecentFloorPlans());
      }
      
      // Navigate to RoomPlan screen to regenerate
      if (mounted) {
        Navigator.of(context).pop(); // Hide loading indicator
        
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) => const RoomPlanScreen(),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        Navigator.of(context).pop(); // Hide loading indicator
        
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error regenerating floor plan: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  Future<void> _deleteFloorPlan(String floorPlanId) async {
    // Show confirmation dialog
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete Floor Plan'),
        content: const Text('Are you sure you want to delete this floor plan? This action cannot be undone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      try {
        final deleted = await FloorPlanStorageService.deleteFloorPlan(floorPlanId);
        
        if (deleted) {
          // Refresh recent floor plans BLoC
          if (mounted) {
            context.read<RecentFloorPlansBloc>().add(const RefreshRecentFloorPlans());
            
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Floor plan deleted successfully'),
                backgroundColor: Colors.green,
              ),
            );
          }
        } else {
          throw Exception('Failed to delete floor plan');
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Error deleting floor plan: $e'),
              backgroundColor: Colors.red,
            ),
          );
        }
      }
    }
  }

  // Removed _clearAllFloorPlans method


}
