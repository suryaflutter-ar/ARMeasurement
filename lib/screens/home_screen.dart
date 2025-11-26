import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:open_filex/open_filex.dart';
import '../bloc/app_state_bloc.dart';
import '../bloc/app_state_state.dart';
import '../bloc/app_state_event.dart';
import '../models/device_capabilities.dart';
import '../models/floor_plan.dart';
import '../services/roomplan_service.dart';
import '../services/floor_plan_storage_service.dart';
import 'ar_measurement_screen.dart';
import 'roomplan_screen.dart';
import 'photo_capture_screen.dart';
import 'floor_plan_screen.dart';
import '../lidar_scanner.dart';
import 'usdz_file_viewer.dart';
import '../services/metal_texture_scan_service.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  StreamSubscription<dynamic>? _lidarEventSubscription;
  bool _isLidarScanActive = false;
  

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _listenForLidarEvents();
    // Set current screen to home
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<AppStateBloc>().add(const SetCurrentScreen(AppScreen.home));
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Refresh recent scans when returning to home screen
    setState(() {});
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _lidarEventSubscription?.cancel();
    super.dispose();
  }

  void _listenForLidarEvents() {
    _lidarEventSubscription?.cancel();
    _lidarEventSubscription = LidarScanner.scanningEvents.listen(
      _handleLidarEvent,
      onError: (error) {
        if (!mounted) return;
        setState(() {
          _isLidarScanActive = false;
        });
        _showSnack('LiDAR event error: $error', background: Colors.red);
      },
    );
  }

  void _handleLidarEvent(dynamic event) {
    if (!mounted) {
      return;
    }

    if (event is Map) {
      final type = event['type']?.toString() ?? '';
      final mode = event['mode']?.toString() ?? 'normal';
      switch (type) {
        case 'scanStarted':
          setState(() {
            _isLidarScanActive = true;
          });
          _showSnack(
            'LiDAR scan started',
            background: Colors.black87,
          );
          break;
        case 'exportCompleted':
          setState(() {
            _isLidarScanActive = false;
          });
          final path = event['path']?.toString() ?? '';
          unawaited(_handleExportedFile(path, mode: mode));
          break;
        case 'exportFailed':
          setState(() {
            _isLidarScanActive = false;
          });
          final message = event['message']?.toString() ?? 'Unknown error';
          _showSnack('Export failed: $message', background: Colors.red);
          break;
        case 'exportUnknown':
          setState(() {
            _isLidarScanActive = false;
          });
          _showSnack('Scan finished with unknown result', background: Colors.orange);
          break;
        default:
          break;
      }
    } else if (event is String) {
      if (event == 'stopped') {
        setState(() {
          _isLidarScanActive = false;
        });
      } else if (event == 'started') {
        setState(() {
          _isLidarScanActive = true;
        });
      }
    }
  }

  Future<void> _handleExportedFile(String path, {required String mode}) async {
    if (!mounted) return;

    if (path.isEmpty) {
      _showSnack('Export failed: empty path', background: Colors.red);
      return;
    }

    final fileName = path.split('/').isNotEmpty ? path.split('/').last : path;
    final lowerPath = path.toLowerCase();

    if (lowerPath.endsWith('.usdz')) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => USDZFileViewer(
            usdzFilePath: path,
            fileName: fileName,
          ),
        ),
      );
    } else if (lowerPath.endsWith('.zip')) {
      try {
        await OpenFilex.open(path);
        _showSnack('Advanced package saved: $fileName', background: Colors.green);
      } catch (e) {
        _showSnack('Could not open package: $e', background: Colors.orange);
      }
    } else {
      _showSnack('Export completed: $fileName', background: Colors.green);
    }
  }

  void _showSnack(String message, {Color background = Colors.black87}) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: background,
      ),
    );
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


  Future<void> _launchLiDARScan({required bool advanced}) async {
    if (_isLidarScanActive) {
      _showSnack(
        'A LiDAR scan is already in progress',
        background: Colors.orange,
      );
      return;
    }

    try {
      // Advanced mode is no longer used (replaced by Metal Texture Scan)
      // Keep parameter for backward compatibility but always set to false
      await LidarScanner.setAdvancedMode(false);
      await LidarScanner.setFusionMode(true);
      await LidarScanner.startScan();
      if (!mounted) return;
      setState(() {
        _isLidarScanActive = true;
      });
      _showSnack(
        'Launching LiDAR scan...',
        background: Colors.black87,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLidarScanActive = false;
      });
      _showSnack('Error starting LiDAR scan: $e', background: Colors.red);
    }
  }

  /// Start Metal World Texture Scan using MetalWorldTextureScanModule
  Future<void> _startMetalWorldTextureScan() async {
    if (_isLidarScanActive) {
      _showSnack(
        'A scan is already in progress',
        background: Colors.orange,
      );
      return;
    }

    try {
      if (!mounted) return;
      _showSnack(
        '🎨 Starting Metal World Texture Scan...',
        background: const Color(0xFF8B5CF6),
      );
      
      final result = await MetalTextureScanService.startScan();
      
      if (!mounted) return;
      
      // The scan is presented modally, so we don't need to track state
      // The result will contain export paths when scan completes
      final status = result['status'] as String? ?? 'unknown';
      
      if (status == 'completed') {
        final meshPath = result['meshPath'] as String?;
        final texturePath = result['texturePath'] as String?;
        final usdzPath = result['usdzPath'] as String?;
        
        // Show completion message
        _showSnack(
          '✅ Scan completed!\nMesh: ${meshPath != null ? "✓" : "✗"}\nTexture: ${texturePath != null ? "✓" : "✗"}\nUSDZ: ${usdzPath != null ? "✓" : "✗"}',
          background: Colors.green,
        );
        
        // Automatically navigate to USDZ viewer if USDZ file was generated
        if (usdzPath != null && usdzPath.isNotEmpty) {
          // Wait a moment for the scan view to dismiss
          await Future.delayed(const Duration(milliseconds: 500));
          
          if (!mounted) return;
          
          final fileName = usdzPath.split('/').isNotEmpty 
              ? usdzPath.split('/').last 
              : 'Metal World Texture Scan';
          
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (context) => USDZFileViewer(
                usdzFilePath: usdzPath,
                fileName: fileName,
              ),
            ),
          );
        } else if (meshPath != null && meshPath.isNotEmpty) {
          // If no USDZ but OBJ exists, show message
          _showSnack(
            '✅ OBJ mesh exported: ${meshPath.split('/').last}\nUSDZ export may be in progress...',
            background: Colors.blue,
          );
        }
      } else {
        _showSnack(
          '✅ Metal World Texture Scan started\nMove your device slowly around the room',
          background: Colors.green,
        );
      }
    } catch (e) {
      if (!mounted) return;
      _showSnack('❌ Error starting Metal World Texture Scan: $e', background: Colors.red);
    }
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
              _buildScanningOptions(),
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

  Widget _buildScanningOptions() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Scanning Options',
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 16),
        LayoutBuilder(
          builder: (context, constraints) {
            final isWide = constraints.maxWidth >= 768;
            final buttons = [
              _buildScanButton(
                title: 'Quick Scan',
                description: 'Fast 3D room model\nClean USDZ + JSON\n2-3 minutes',
                icon: Icons.speed,
                color: const Color(0xFF10B981),
                onTap: () => _startQuickScan(),
              ),
              _buildScanButton(
                title: 'Detailed Scan',
                description: 'Real-time mesh model\nEnhanced USDZ + JSON\n5-7 minutes',
                icon: Icons.precision_manufacturing,
                color: const Color(0xFF6366F1),
                onTap: () => _startDetailedScan(),
              ),
            ];

            if (isWide) {
              return Row(
                children: [
                  Expanded(child: buttons[0]),
                  const SizedBox(width: 16),
                  Expanded(child: buttons[1]),
                ],
              );
            }

            return Column(
              children: [
                buttons[0],
                const SizedBox(height: 16),
                buttons[1],
              ],
            );
          },
        ),
        
        const SizedBox(height: 24),
        
      ],
    );
  }

  Widget _buildScanButton({
    required String title,
    required String description,
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
  }) {
    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
      ),
      child: InkWell(
        onTap: onTap,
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
                      color: color.withOpacity(0.1),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      icon,
                      color: color,
                      size: 24,
                    ),
                  ),
                  const Spacer(),
                  Icon(
                    Icons.arrow_forward,
                    color: color,
                    size: 20,
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Text(
                title,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                description,
                style: TextStyle(
                  color: Colors.grey.shade600,
                  height: 1.4,
                  fontSize: 14,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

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
        print('🔍 RoomPlan Status: $status');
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
      await FloorPlanStorageService.saveFloorPlan(
        floorPlan,
        jsonFilePath: jsonPath,
        usdzFilePath: usdzPath,
      );
      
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
        );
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




  void _startDetailedScan() async {
    if (!mounted) return;

    final selection = await showModalBottomSheet<String>(
      context: context,
      builder: (context) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.view_in_ar),
                title: const Text('Normal scan'),
                subtitle: const Text('Export USDZ locally on device'),
                onTap: () => Navigator.of(context).pop('normal'),
              ),
              ListTile(
                leading: const Icon(Icons.texture),
                title: const Text('Advanced Scan'),
                subtitle: const Text('Generate OBJ/MTL + Textures Zip For Server'),
                onTap: () => Navigator.of(context).pop('metal_texture'),
              ),
            ],
          ),
        );
      },
    );

    if (selection == null) {
      return;
    }

    // Handle Metal Texture Scan (Advanced Scan)
    if (selection == 'metal_texture') {
      await _startMetalWorldTextureScan();
      return;
    }

    // Handle Normal scan (advanced is always false now)
    await _launchLiDARScan(advanced: false);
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
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Expanded(
              child: Text(
                'Recent Scans',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Flexible(
              child: Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 4,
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
            ),
          ],
        ),
        const SizedBox(height: 16),
        FutureBuilder<List<RecentFloorPlan>>(
          future: FloorPlanStorageService.getRecentFloorPlans(),
          builder: (context, snapshot) {
            print('🔍 Recent Scans Debug: Connection state: ${snapshot.connectionState}');
            print('🔍 Recent Scans Debug: Has data: ${snapshot.hasData}');
            print('🔍 Recent Scans Debug: Has error: ${snapshot.hasError}');
            if (snapshot.hasError) {
              print('🔍 Recent Scans Debug: Error: ${snapshot.error}');
            }
            if (snapshot.hasData) {
              print('🔍 Recent Scans Debug: Data count: ${snapshot.data?.length ?? 0}');
            }
            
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

      // Resolve JSON path to absolute location
      String? jsonFilePath = recentPlan.jsonFilePath.isNotEmpty
          ? await FloorPlanStorageService.resolveStoredPath(recentPlan.jsonFilePath)
          : null;

      if (jsonFilePath == null || !await File(jsonFilePath).exists()) {
        _addDebugLog('📁 Stored JSON path missing or invalid, attempting fallback resolution…');
        final fallbackRelative = 'floor_plans/$floorPlanId/floorplan.json';
        final fallbackResolved = await FloorPlanStorageService.resolveStoredPath(fallbackRelative);
        if (fallbackResolved != null && await File(fallbackResolved).exists()) {
          jsonFilePath = fallbackResolved;
          await FloorPlanStorageService.updateFloorPlanPaths(
            floorPlanId,
            fallbackResolved,
          );
          _addDebugLog('✅ Fallback JSON path resolved and stored.');
        }
      }

      if (jsonFilePath == null || !await File(jsonFilePath).exists()) {
        Navigator.of(context).pop();
        _showErrorDialog('Floor plan JSON file could not be found. Please rescan or regenerate.');
        return;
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
