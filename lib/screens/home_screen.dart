import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:path_provider/path_provider.dart';
import '../bloc/app_state_bloc.dart';
import '../bloc/app_state_state.dart';
import '../bloc/app_state_event.dart';
import '../models/device_capabilities.dart';
import '../models/floor_plan.dart';
import '../services/floor_plan_storage_service.dart';
import 'ar_measurement_screen.dart';
import 'roomplan_screen.dart';
import 'photo_capture_screen.dart';
import 'floor_plan_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  @override
  void initState() {
    super.initState();
    // Set current screen to home
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<AppStateBloc>().add(const SetCurrentScreen(AppScreen.home));
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildHeader(),
              const SizedBox(height: 32),
              BlocBuilder<AppStateBloc, AppState>(
                builder: (context, state) => _buildDeviceCapabilities(state),
              ),
              const SizedBox(height: 32),
              BlocBuilder<AppStateBloc, AppState>(
                builder: (context, state) => _buildMeasurementOptions(state),
              ),
              const SizedBox(height: 32),
              _buildRecentScansSection(),
            ],
          ),
        ),
      ),
      /*floatingActionButton: BlocBuilder<AppStateBloc, AppState>(
        builder: (context, state) => FloatingActionButton.extended(
          onPressed: () => _startARMeasurement(),
          icon: const Icon(Icons.speed),
          label: const Text('Quick Start'),
        ),
      ),*/
    );
  }

  Widget _buildHeader() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF6366F1), Color(0xFF8B5CF6)],
            ),
            borderRadius: BorderRadius.circular(12),
          ),
          child: const Icon(
            Icons.view_in_ar,
            color: Colors.white,
            size: 24,
          ),
        ),
        const SizedBox(height: 16),
        const Text(
          'Welcome back!',
          style: TextStyle(
            fontSize: 28,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'Ready to measure your space?',
          style: TextStyle(
            fontSize: 16,
            color: Colors.grey.shade600,
          ),
        ),
      ],
    );
  }

  Widget _buildDeviceCapabilities(AppState appState) {
    if (appState.isLoadingCapabilities) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Row(
            children: [
              CircularProgressIndicator(),
              SizedBox(width: 16),
              Text('Detecting device capabilities...'),
            ],
          ),
        ),
      );
    }
    
    if (appState.capabilitiesError != null) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              const Icon(Icons.error, color: Colors.red),
              const SizedBox(width: 16),
              Expanded(
                child: Text('Error: ${appState.capabilitiesError}'),
              ),
            ],
          ),
        ),
      );
    }
    
    final capabilities = appState.deviceCapabilities;
    if (capabilities == null) {
      return const SizedBox.shrink();
    }
    
    return Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    capabilities.hasLiDAR 
                        ? Icons.sensors 
                        : Icons.camera_alt,
                    color: Theme.of(context).primaryColor,
                  ),
                  const SizedBox(width: 12),
                  const Text(
                    'Device Capabilities',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              _buildCapabilityRow(
                'LiDAR Scanner',
                capabilities.hasLiDAR,
                'Advanced 3D scanning',
              ),
              _buildCapabilityRow(
                'Depth Camera',
                capabilities.hasDepthCamera,
                'Enhanced depth perception',
              ),
              _buildCapabilityRow(
                'AR Support',
                capabilities.supportsBasicAR,
                'Augmented reality features',
              ),
              _buildCapabilityRow(
                'Apple RoomPlan',
                capabilities.supportsRoomPlan,
                'Professional room scanning (iOS 16.0+ with LiDAR)',
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Theme.of(context).primaryColor.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.recommend,
                          size: 16,
                          color: Theme.of(context).primaryColor,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'Recommended: ${_getModeDisplayName(capabilities.recommendedMode)}',
                          style: TextStyle(
                            fontWeight: FontWeight.w500,
                            color: Theme.of(context).primaryColor,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Device: ${capabilities.deviceModel}',
                      style: TextStyle(
                        fontSize: 12,
                        color: Theme.of(context).primaryColor.withOpacity(0.7),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
    );
  }

  Widget _buildCapabilityRow(String title, bool available, String description) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Icon(
            available ? Icons.check_circle : Icons.cancel,
            size: 20,
            color: available ? Colors.green : Colors.grey,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(fontWeight: FontWeight.w500),
                ),
                Text(
                  description,
                  style: TextStyle(
                    fontSize: 12,
                    color: Colors.grey.shade600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMeasurementOptions(AppState appState) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Measurement Options',
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 16),
        appState.isLoadingCapabilities 
          ? const Center(child: CircularProgressIndicator())
          : appState.capabilitiesError != null
            ? const SizedBox.shrink()
            : appState.deviceCapabilities != null 
              ? Column(
            children: [
              // AR Measurement - Auto-detects best available sensors
              _buildMeasurementCard(
                'AR Measurement',
                _getARMeasurementDescription(appState.deviceCapabilities!),
                Icons.view_in_ar,
                const Color(0xFF6366F1),
                () => _startARMeasurement(), // Auto-detect best mode
                _getARMeasurementLabel(appState.deviceCapabilities!),
                isEnabled: true, // Always enabled - will auto-detect capabilities
              ),
              const SizedBox(height: 16),
              
              // Photo Processing - Always enabled
              _buildMeasurementCard(
                'Photo Processing',
                'Capture photos and let AI create your floor plan',
                Icons.photo_camera,
                const Color(0xFFF59E0B),
                () => _startPhotoCapture(),
                'UNIVERSAL',
                isEnabled: true, // Always enabled
              ),
            ],
          )
              : const SizedBox.shrink(),
      ],
    );
  }

  Widget _buildMeasurementCard(
    String title,
    String description,
    IconData icon,
    Color color,
    VoidCallback? onTap,
    String? badge, {
    bool isEnabled = true,
    String? disabledReason,
  }) {
    final effectiveColor = isEnabled ? color : Colors.grey;
    
    return Card(
      child: InkWell(
        onTap: isEnabled ? onTap : null,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: effectiveColor.withOpacity(isEnabled ? 0.1 : 0.05),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      icon, 
                      color: effectiveColor, 
                      size: 24,
                    ),
                  ),
                  const Spacer(),
                  if (badge != null)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: effectiveColor,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        badge,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                  if (!isEnabled)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.grey.shade400,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: const Text(
                        'NOT SUPPORTED',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              Text(
                title,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                  color: isEnabled ? null : Colors.grey.shade600,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                description,
                style: TextStyle(
                  color: isEnabled ? Colors.grey.shade600 : Colors.grey.shade500,
                  height: 1.4,
                ),
              ),
              if (!isEnabled && disabledReason != null) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.orange.shade50,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: Colors.orange.shade200),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.info_outline,
                        size: 16,
                        color: Colors.orange.shade700,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          disabledReason,
                          style: TextStyle(
                            fontSize: 12,
                            color: Colors.orange.shade700,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 16),
              Row(
                children: [
                  const Spacer(),
                  Icon(
                    isEnabled ? Icons.arrow_forward : Icons.block,
                    color: effectiveColor,
                    size: 20,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }


  String _getModeDisplayName(MeasurementMode mode) {
    switch (mode) {
      case MeasurementMode.roomPlan:
        return 'Apple RoomPlan';
      case MeasurementMode.lidar:
        return 'LiDAR Scanning';
      case MeasurementMode.depthCamera:
        return 'Depth Camera';
      case MeasurementMode.basicAR:
        return 'AR Measurement';
      case MeasurementMode.photoProcessing:
        return 'Photo Processing';
    }
  }

  void _addDebugLog(String message) {
    final timestamp = DateTime.now().toString().substring(11, 19);
    final logMessage = '[$timestamp] $message';
    print(logMessage); // Console log
  }

  void _startARMeasurement([MeasurementMode? mode]) {
    final capabilities = context.read<AppStateBloc>().state.deviceCapabilities;
    
    _addDebugLog('🔍 Device capabilities check:');
    _addDebugLog('  - RoomPlan: ${capabilities?.supportsRoomPlan ?? 'null'}');
    _addDebugLog('  - LiDAR: ${capabilities?.hasLiDAR ?? 'null'}');
    _addDebugLog('  - Device Model: ${capabilities?.deviceModel ?? 'null'}');
    
    if (capabilities == null) {
      // Fallback to basic AR if capabilities not loaded
      _addDebugLog('⚠️ Capabilities null - falling back to basic AR');
      _startARMeasurementScreen(MeasurementMode.basicAR);
      return;
    }
    
    // Professional devices (LiDAR + RoomPlan) → Direct RoomPlan flow
    if (capabilities.supportsRoomPlan && capabilities.hasLiDAR) {
      _addDebugLog('🚀 Professional device detected - routing to RoomPlan');
      _startRoomPlanDirect();
      return; // IMPORTANT: Return here to prevent fallback
    }
    
    // Basic devices → AR measurement screen with appropriate mode
    final detectedMode = mode ?? _detectBestMeasurementMode();
    _addDebugLog('📱 Basic device detected - routing to AR screen with mode: $detectedMode');
    _startARMeasurementScreen(detectedMode);
  }

  void _startRoomPlanDirect() {
    _addDebugLog('🚀 Starting direct RoomPlan flow for professional device');
    context.read<AppStateBloc>().add(SetMeasurementMode(MeasurementMode.roomPlan));
    
    // Navigate directly to RoomPlan screen (bypass AR measurement screen)
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => const RoomPlanScreen(), // Direct RoomPlan screen
      ),
    );
  }

  void _startARMeasurementScreen(MeasurementMode mode) {
    _addDebugLog('📱 Starting AR measurement screen for basic device');
    context.read<AppStateBloc>().add(SetMeasurementMode(mode));
    
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => const ARMeasurementScreen(),
      ),
    );
  }

  MeasurementMode _detectBestMeasurementMode() {
    final capabilities = context.read<AppStateBloc>().state.deviceCapabilities;
    if (capabilities == null) return MeasurementMode.basicAR;

    // This method is only called for basic devices (not professional devices)
    // Professional devices are handled by _startRoomPlanDirect() above
    
    // Priority order for basic devices: LiDAR > Depth Camera > Basic AR
    if (capabilities.hasLiDAR) {
      return MeasurementMode.lidar;
    } else if (capabilities.hasDepthCamera) {
      return MeasurementMode.depthCamera;
    } else {
      return MeasurementMode.basicAR;
    }
  }

  String _getARMeasurementDescription(DeviceCapabilities capabilities) {
    if (capabilities.supportsRoomPlan && capabilities.hasLiDAR) {
      return 'Professional-grade accuracy using RoomPlan + LiDAR + ARKit fusion';
    } else if (capabilities.supportsRoomPlan) {
      return 'Professional room scanning with Apple\'s RoomPlan technology';
    } else if (capabilities.hasLiDAR) {
      return 'Real-time 3D measurement with LiDAR technology';
    } else if (capabilities.hasDepthCamera) {
      return 'Enhanced AR measurement with depth camera';
    } else {
      return 'Use augmented reality for manual measurements';
    }
  }

  String _getARMeasurementLabel(DeviceCapabilities capabilities) {
    if (capabilities.supportsRoomPlan && capabilities.hasLiDAR) {
      return 'PROFESSIONAL';
    } else if (capabilities.supportsRoomPlan) {
      return 'ROOMPLAN';
    } else if (capabilities.hasLiDAR) {
      return 'LIDAR';
    } else if (capabilities.hasDepthCamera) {
      return 'ENHANCED';
    } else {
      return 'ARKIT';
    }
  }

  void _startPhotoCapture() {
    context.read<AppStateBloc>().add(const SetMeasurementMode(MeasurementMode.photoProcessing));
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => const PhotoCaptureScreen(),
      ),
    );
  }

  Widget _buildRecentScansSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text(
              'Recent Scans',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w600,
              ),
            ),
            Row(
              children: [
                TextButton.icon(
                  onPressed: () => _clearAllFloorPlans(),
                  icon: const Icon(Icons.clear_all, size: 16),
                  label: const Text('Clear Cache'),
                ),
                TextButton.icon(
                  onPressed: () => _showAllScans(),
                  icon: const Icon(Icons.arrow_forward, size: 16),
                  label: const Text('View All'),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 16),
        FutureBuilder<List<RecentFloorPlan>>(
          future: FloorPlanStorageService.getRecentFloorPlans(),
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: CircularProgressIndicator(),
                ),
              );
            }

            if (snapshot.hasError) {
              return Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    'Error loading recent scans: ${snapshot.error}',
                    style: TextStyle(color: Colors.red.shade700),
                  ),
                ),
              );
            }

            final recentPlans = snapshot.data ?? [];

            if (recentPlans.isEmpty) {
              return Card(
                color: Colors.grey.shade50,
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    children: [
                      Icon(
                        Icons.history,
                        size: 48,
                        color: Colors.grey.shade400,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'No recent scans',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w500,
                          color: Colors.grey.shade600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Start scanning to see your floor plans here',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 14,
                          color: Colors.grey.shade500,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }

            // Show only the 3 most recent scans
            final displayedPlans = recentPlans.take(3).toList();

            return Column(
              children: displayedPlans.map((plan) {
                return Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: _buildRecentScanCard(plan),
                );
              }).toList(),
            );
          },
        ),
      ],
    );
  }

  Widget _buildRecentScanCard(RecentFloorPlan plan) {
    final daysAgo = DateTime.now().difference(plan.createdAt).inDays;
    final timeAgo = daysAgo == 0
        ? 'Today'
        : daysAgo == 1
            ? 'Yesterday'
            : '$daysAgo days ago';

    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
      ),
      child: InkWell(
        onTap: () => _loadAndViewFloorPlan(plan.id),
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF6366F1), Color(0xFF8B5CF6)],
                  ),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(
                  Icons.apartment,
                  color: Colors.white,
                  size: 28,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      plan.name,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Icon(
                          Icons.access_time,
                          size: 14,
                          color: Colors.grey.shade600,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          timeAgo,
                          style: TextStyle(
                            fontSize: 14,
                            color: Colors.grey.shade600,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              PopupMenuButton<String>(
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
                child: Icon(
                  Icons.more_vert,
                  size: 16,
                  color: Colors.grey.shade400,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _loadAndViewFloorPlan(String floorPlanId) async {
    try {
      // Show loading indicator
      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (context) => const Center(
          child: CircularProgressIndicator(),
        ),
      );

      // Get the recent floor plan info to get the JSON file path
      final recentPlans = await FloorPlanStorageService.getRecentFloorPlans();
      final recentPlan = recentPlans.firstWhere(
        (plan) => plan.id == floorPlanId,
        orElse: () => throw Exception('Floor plan not found in recent plans'),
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

      // Always load from JSON file path (no cached version needed)
      String jsonFilePath = recentPlan.jsonFilePath;
      
      // If no JSON path stored, update existing record with iPad JSON path
      if (jsonFilePath.isEmpty) {
        _addDebugLog('📁 No JSON path stored - updating existing record with iPad JSON path');
        
        // Use the iPad JSON file path for this existing record
        final directory = await getApplicationDocumentsDirectory();
        jsonFilePath = '${directory.path}/RoomDataScans/room_scan_1759494769.json';
        final usdzFilePath = '${directory.path}/RoomDataScans/room_scan_1759494769.usdz';
        _addDebugLog('📁 Updated JSON path: $jsonFilePath');
        _addDebugLog('📁 Updated USDZ path: $usdzFilePath');
        
        // Update the existing record with the JSON and USDZ paths
        await FloorPlanStorageService.updateFloorPlanPaths(floorPlanId, jsonFilePath, usdzFilePath: usdzFilePath);
        _addDebugLog('✅ Updated existing floor plan record with JSON and USDZ paths');
      }
      
      _addDebugLog('🔄 ===== LOADING FLOOR PLAN FROM JSON =====');
      _addDebugLog('🔄 Floor Plan ID: $floorPlanId');
      _addDebugLog('🔄 Floor Plan Name: ${recentPlan.name}');
      _addDebugLog('🔄 JSON File Path: $jsonFilePath');
      _addDebugLog('🔄 Source: ${recentPlan.source}');
      _addDebugLog('🔄 Created: ${recentPlan.createdAt}');
      _addDebugLog('🔄 Processing JSON with current algorithms...');
      
      // Always process JSON with current algorithms (no cached version)
      floorPlan = await FloorPlanStorageService.loadFloorPlanFromJsonPath(jsonFilePath);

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
        );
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

  void _showAllScans() {
    // TODO: Navigate to a dedicated screen showing all scans
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('View all scans feature coming soon!'),
      ),
    );
  }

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
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Floor plan deleted successfully'),
                backgroundColor: Colors.green,
              ),
            );
            // Refresh the recent scans list
            setState(() {});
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

  Future<void> _clearAllFloorPlans() async {
    // Show confirmation dialog
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Clear All Floor Plans'),
        content: const Text('Are you sure you want to delete all cached floor plans? This will force regeneration from JSON data. This action cannot be undone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style: FilledButton.styleFrom(backgroundColor: Colors.orange),
            child: const Text('Clear All'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      try {
        final cleared = await FloorPlanStorageService.clearAllFloorPlans();
        
        if (cleared) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('All floor plans cleared successfully. Next scan will regenerate from JSON data.'),
                backgroundColor: Colors.green,
              ),
            );
            // Refresh the recent scans list
            setState(() {});
          }
        } else {
          throw Exception('Failed to clear floor plans');
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Error clearing floor plans: $e'),
              backgroundColor: Colors.red,
            ),
          );
        }
      }
    }
  }


}
