import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:arkit_plugin/arkit_plugin.dart';
import 'package:permission_handler/permission_handler.dart';
import '../bloc/app_state_bloc.dart';
import '../bloc/app_state_event.dart';
import '../services/ar_service.dart';
import '../services/roomplan_service.dart';
import '../services/sensor_fusion_service.dart';
import '../config/feature_flags.dart';
import '../models/measurement_point.dart';
import '../models/device_capabilities.dart';
import '../models/floor_plan.dart';
import 'floor_plan_screen.dart';
import 'photo_capture_screen.dart';

class ARMeasurementScreen extends StatefulWidget {
  const ARMeasurementScreen({super.key});

  @override
  State<ARMeasurementScreen> createState() => _ARMeasurementScreenState();
}

class _ARMeasurementScreenState extends State<ARMeasurementScreen> {
  late ARService _arService;
  bool _isScanning = false;
  String _statusMessage = 'Initializing AR...';
  List<MeasurementPoint> _measurementPoints = [];
  final List<String> _debugLogs = [];
  bool _showDebugConsole = false;
  // Removed auto-timeout - scanning continues until user stops manually
  
  // Lazy loading optimization for ListView
  static const int _lazyLoadBatchSize = 50; // Load 50 items at a time
  int _visibleItemCount = 50; // Start with 50 visible items
  final ScrollController _measurementsScrollController = ScrollController();
  
  // Performance optimization - throttle UI updates
  DateTime? _lastUIUpdate;
  static const int _uiUpdateThrottleMs = 2000; // Update UI max once every 2 seconds
  bool _isUsingRoomPlan = false; // Track if we're using RoomPlan mode
  String? _lastError; // Track last error message
  
  // Stream subscriptions for proper disposal
  StreamSubscription<String>? _sensorFusionStatusSubscription;
  StreamSubscription<List<MeasurementPoint>>? _sensorFusionMeasurementSubscription;
  StreamSubscription<AccuracyMetrics>? _sensorFusionAccuracySubscription;
  
  // Professional sensor fusion
  bool _useSensorFusion = false; // Will be enabled if device supports it
  AccuracyMetrics? _currentAccuracy;

  @override
  void initState() {
    super.initState();
    _arService = ARService();
    _setupScrollListener();
    _checkPermissionsAndInitialize();
  }

  void _setupScrollListener() {
    _measurementsScrollController.addListener(() {
      if (_measurementsScrollController.position.pixels >= 
          _measurementsScrollController.position.maxScrollExtent - 100) {
        // User is near the end, load more items
        _loadMoreItems();
      }
    });
  }

  void _loadMoreItems() {
    final totalItems = _measurementPoints.length;
    if (_visibleItemCount < totalItems) {
      // Use a microtask to avoid blocking the UI thread
      Future.microtask(() {
        if (mounted) {
          setState(() {
            _visibleItemCount += _lazyLoadBatchSize;
            if (_visibleItemCount > totalItems) {
              _visibleItemCount = totalItems;
            }
          });
        }
      });
    }
  }

  Future<void> _checkPermissionsAndInitialize() async {
    _addDebugLog('Checking camera permissions...');
    
    try {
      // Check camera permission
      final cameraStatus = await Permission.camera.status;
      _addDebugLog('Camera permission status: $cameraStatus');
      
      if (cameraStatus.isDenied) {
        _addDebugLog('Requesting camera permission...');
        final result = await Permission.camera.request();
        _addDebugLog('Camera permission request result: $result');
        
        if (result.isDenied) {
          _addDebugLog('Camera permission denied - showing error');
          setState(() {
            _statusMessage = 'Camera permission denied. Please enable camera access in Settings.';
          });
          _showPermissionErrorDialog();
          return;
        }
      }
      
      if (cameraStatus.isPermanentlyDenied) {
        _addDebugLog('Camera permission permanently denied - showing settings dialog');
        setState(() {
          _statusMessage = 'Camera permission permanently denied. Please enable in Settings.';
        });
        _showPermissionSettingsDialog();
        return;
      }
      
      _addDebugLog('Camera permission granted - initializing AR');
      await _initializeAR();
      
    } catch (e) {
      _addDebugLog('Permission check error: $e');
      setState(() {
        _statusMessage = 'Permission check failed: $e';
      });
      _showErrorDialog('Permission Error: $e');
    }
  }

  Future<void> _initializeAR() async {
    final measurementMode = context.read<AppStateBloc>().state.measurementMode;
    final deviceCapabilities = context.read<AppStateBloc>().state.deviceCapabilities;
    
    if (measurementMode == null || deviceCapabilities == null) {
      _addDebugLog('⚠️ Measurement mode or device capabilities not set yet - waiting...');
      setState(() {
        _statusMessage = 'Loading device capabilities...';
      });
      
      // Wait for device capabilities to load
      await Future.delayed(const Duration(milliseconds: 500));
      return _initializeAR(); // Retry
    }

    _addDebugLog('✅ Measurement mode: $measurementMode');
    _addDebugLog('✅ Device capabilities: ${deviceCapabilities.deviceModel}');

    // Check if device supports professional sensor fusion (RoomPlan + LiDAR)
    final supportsSensorFusion = deviceCapabilities.supportsRoomPlan && deviceCapabilities.hasLiDAR;
    
    _addDebugLog('🔍 Device capability check:');
    _addDebugLog('  - RoomPlan: ${deviceCapabilities.supportsRoomPlan}');
    _addDebugLog('  - LiDAR: ${deviceCapabilities.hasLiDAR}');
    _addDebugLog('  - Sensor Fusion: $supportsSensorFusion');
    
    // For professional devices, use direct RoomPlan flow (no sensor fusion)
    if (supportsSensorFusion && measurementMode == MeasurementMode.roomPlan) {
      _addDebugLog('🚀 Professional device detected - using direct RoomPlan flow');
      _addDebugLog('  - Measurement Mode: $measurementMode');
      _addDebugLog('  - Supports RoomPlan: ${deviceCapabilities.supportsRoomPlan}');
      _addDebugLog('  - Has LiDAR: ${deviceCapabilities.hasLiDAR}');
      setState(() {
        _statusMessage = 'Initializing Apple RoomPlan...';
      });
      
      // Initialize RoomPlan service for direct flow
      final roomPlanInitialized = await RoomPlanService.initialize();
      if (roomPlanInitialized) {
        _isUsingRoomPlan = true;
        _setupRoomPlanListeners();
        setState(() {
          _statusMessage = 'Apple RoomPlan ready - Tap start to begin professional scanning';
        });
        _addDebugLog('✅ RoomPlan initialized successfully - direct flow active');
        return;
      } else {
        _addDebugLog('⚠️ RoomPlan initialization failed - falling back to sensor fusion');
        // Fall through to sensor fusion
      }
    } else {
      _addDebugLog('ℹ️ Not using direct RoomPlan flow:');
      _addDebugLog('  - Supports Sensor Fusion: $supportsSensorFusion');
      _addDebugLog('  - Measurement Mode: $measurementMode');
      _addDebugLog('  - RoomPlan + LiDAR: ${deviceCapabilities.supportsRoomPlan && deviceCapabilities.hasLiDAR}');
    }
    
    // Check for sensor fusion (fallback or non-RoomPlan mode)
    if (supportsSensorFusion) {
      _addDebugLog('🚀 Device supports professional sensor fusion - initializing...');
      setState(() {
        _statusMessage = 'Initializing professional sensor fusion...';
      });
      
      final fusionReady = await SensorFusionService.initialize(deviceCapabilities);
      if (fusionReady) {
        _useSensorFusion = true;
        _addDebugLog('✅ Professional sensor fusion system ready');
        _setupSensorFusionListeners();
        setState(() {
          _statusMessage = 'Professional sensor fusion ready - Commercial-grade accuracy available';
        });
        return;
      } else {
        _addDebugLog('⚠️ Sensor fusion failed - falling back to standard AR');
        _useSensorFusion = false;
      }
    } else {
      _addDebugLog('ℹ️ Device does not support professional sensor fusion (requires RoomPlan + LiDAR)');
      _useSensorFusion = false;
    }

    // Check if we should use RoomPlan
    _isUsingRoomPlan = measurementMode == MeasurementMode.roomPlan && 
                      FeatureFlags.enableRoomPlanIntegration;

    if (_isUsingRoomPlan) {
      // Initialize RoomPlan service
      final roomPlanInitialized = await RoomPlanService.initialize();
      if (roomPlanInitialized) {
        _setupRoomPlanListeners();
        setState(() => _statusMessage = 'Apple RoomPlan ready');
      } else {
        setState(() => _statusMessage = 'RoomPlan initialization failed, falling back to ${measurementMode.name}');
        _isUsingRoomPlan = false;
        // Fall back to the originally requested mode
        final config = ARSessionConfig(mode: measurementMode);
        await _arService.initialize(config);
        _setupARListeners();
      }
    } else {
      // Use regular AR detection
      final config = ARSessionConfig(mode: measurementMode);
      final initialized = await _arService.initialize(config);
      if (initialized) {
        _setupARListeners();
      }
    }
  }

  void _setupSensorFusionListeners() {
    _sensorFusionStatusSubscription = SensorFusionService.statusStream.listen((status) {
      _addDebugLog('Sensor Fusion: $status');
      if (mounted) {
        setState(() => _statusMessage = status);
      }
    });

    _sensorFusionMeasurementSubscription = SensorFusionService.measurementStream.listen((newPoints) {
      // Handle fused measurement points - only clear if we have new points
      if (newPoints.isNotEmpty) {
        _measurementPoints.clear();
        _measurementPoints.addAll(newPoints);
        
        if (mounted) {
          setState(() {
            // Trigger rebuild with updated list
          });
          
          if (_measurementPoints.isNotEmpty && _isScanning) {
            _addDebugLog('✅ Professional sensor fusion active - ${_measurementPoints.length} fused points');
          }
        }
      }
    });

    _sensorFusionAccuracySubscription = SensorFusionService.accuracyStream.listen((metrics) {
      _currentAccuracy = metrics;
      if (mounted) {
        setState(() {
          // Update accuracy display
        });
        _addDebugLog('📊 Accuracy: ${metrics.toString()}');
      }
    });
  }

  void _setupRoomPlanListeners() {
    RoomPlanService.statusStream.listen((status) {
      _addDebugLog('RoomPlan: $status');
      if (mounted) {
        setState(() => _statusMessage = status);
      }
    });

    RoomPlanService.measurementStream.listen((newPoints) {
      // Handle individual points instead of full lists
      for (final point in newPoints) {
        // Add each new point to our local list
        if (!_measurementPoints.any((p) => p.id == point.id)) {
          _measurementPoints.add(point);
          
          // Log every 10th point for performance
          if (_measurementPoints.length % 10 == 0 || _measurementPoints.length <= 10) {
            print('🏠 ROOMPLAN RAW DATA - New point added: ${point.type} (Total: ${_measurementPoints.length})');
            _addDebugLog('🏠 RoomPlan Detection: New ${point.type.toString().split('.').last} detected (Total: ${_measurementPoints.length})');
          }
        }
      }
      
      if (mounted) {
        // Throttle UI updates to prevent freezing
        final now = DateTime.now();
        final shouldUpdateUI = _lastUIUpdate == null || 
            now.difference(_lastUIUpdate!).inMilliseconds >= _uiUpdateThrottleMs;
        
        if (shouldUpdateUI) {
          // Use a microtask to prevent blocking the UI thread
          Future.microtask(() {
            if (mounted) {
              setState(() {
                // Trigger rebuild with updated list
              });
              _lastUIUpdate = now;
              
              // Update status when points are detected
              if (_measurementPoints.isNotEmpty && _isScanning) {
                _addDebugLog('✅ RoomPlan detection successful - ${_measurementPoints.length} features total');
                _statusMessage = 'RoomPlan active! ${_measurementPoints.length} features detected.';
              }
            }
          });
        }
      }
    });
  }

  void _setupARListeners() {
    _arService.statusStream.listen((status) {
      _addDebugLog('Real AR: $status');
      if (mounted) {
        setState(() => _statusMessage = status);
        
        // Store error message to show after user stops
        if (status.toLowerCase().contains('error') || 
            status.toLowerCase().contains('failed') ||
            status.toLowerCase().contains('not supported')) {
          _lastError = status;
          _addDebugLog('Camera/AR error detected: $status (will show after stop)');
        }
      }
    });

    _arService.measurementStream.listen((newPoints) {
      // Handle individual points instead of full lists
      for (final point in newPoints) {
        // Add each new point to our local list
        if (!_measurementPoints.any((p) => p.id == point.id)) {
          _measurementPoints.add(point);
          
          // Log every 10th point for performance
          if (_measurementPoints.length % 10 == 0 || _measurementPoints.length <= 10) {
            print('🔍 AR RAW DATA - New point added: ${point.type} (Total: ${_measurementPoints.length})');
            _addDebugLog('🔍 AR Detection: New ${point.type.toString().split('.').last} detected (Total: ${_measurementPoints.length})');
          }
        }
      }
      
      if (mounted) {
        // Throttle UI updates to prevent freezing
        final now = DateTime.now();
        final shouldUpdateUI = _lastUIUpdate == null || 
            now.difference(_lastUIUpdate!).inMilliseconds >= _uiUpdateThrottleMs;
        
        if (shouldUpdateUI) {
          // Use a microtask to prevent blocking the UI thread
          Future.microtask(() {
            if (mounted) {
              setState(() {
                // Trigger rebuild with updated list
              });
              _lastUIUpdate = now;
              
              // Provide real-time feedback (throttled)
              _provideRealTimeFeedback();
              
              // Update status when points are detected
              if (_measurementPoints.isNotEmpty && _isScanning) {
                _addDebugLog('✅ Detection successful - ${_measurementPoints.length} points total');
              }
            }
          });
        }
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          // AR View with feature points enabled
          Positioned.fill(
            child: ARKitSceneView(
              onARKitViewCreated: _onARKitViewCreated,
              enableTapRecognizer: true,
              planeDetection: ARPlaneDetection.horizontalAndVertical,
              showFeaturePoints: true, // Always show ARKit feature points
            ),
          ),
          
          // Top controls
          Positioned(
            top: MediaQuery.of(context).padding.top,
            left: 0,
            right: 0,
            child: _buildTopControls(),
          ),

          // Status message
          Positioned(
            top: MediaQuery.of(context).padding.top + 80,
            left: 16,
            right: 16,
            child: _buildStatusCard(),
          ),

          // Scanning quality indicator
          if (_isScanning && _measurementPoints.isNotEmpty)
            Positioned(
              top: MediaQuery.of(context).padding.top + 150,
              left: 16,
              child: _buildScanningQualityIndicator(),
            ),

          // Measurement points list - only show when actively scanning
          if (_isScanning && _measurementPoints.isNotEmpty)
            Positioned(
              top: MediaQuery.of(context).padding.top + 150,
              right: 16,
              child: _buildMeasurementsList(),
            ),

          // Debug console
          if (_showDebugConsole)
            Positioned(
              bottom: MediaQuery.of(context).padding.bottom + 200,
              left: 16,
              right: 16,
              child: _buildDebugConsole(),
            ),

          // Bottom controls
          Positioned(
            bottom: MediaQuery.of(context).padding.bottom + 16,
            left: 16,
            right: 16,
            child: _buildBottomControls(),
          ),

          // Center crosshair
          const Positioned.fill(
            child: Center(
              child: Icon(
                Icons.add,
                size: 24,
                color: Colors.white,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTopControls() {
    return Container(
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          CircleAvatar(
            backgroundColor: Colors.black.withOpacity(0.5),
            child: IconButton(
              onPressed: () => Navigator.pop(context),
              icon: const Icon(Icons.close, color: Colors.white),
            ),
          ),
          Expanded(
            child: Center(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.black.withOpacity(0.5),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Text(
                  _getModeDisplayName(),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ),
          CircleAvatar(
            backgroundColor: Colors.black.withOpacity(0.5),
            child: IconButton(
              onPressed: () => setState(() => _showDebugConsole = !_showDebugConsole),
              icon: Icon(
                _showDebugConsole ? Icons.bug_report : Icons.bug_report_outlined,
                color: _showDebugConsole ? Colors.green : Colors.white,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatusCard() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.black.withOpacity(0.7),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          if (_isScanning) ...[
            const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
              ),
            ),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: Text(
              _statusMessage,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 14,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildScanningQualityIndicator() {
    if (_useSensorFusion && _currentAccuracy != null) {
      return _buildProfessionalAccuracyIndicator();
    }
    
    final quality = _calculateScanningQuality();
    
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      decoration: BoxDecoration(
        color: _getQualityColor(quality).withOpacity(0.8),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(_getQualityIcon(quality), size: 16, color: Colors.white),
          const SizedBox(width: 6),
          Text(
            'Scan Quality: ${_getQualityText(quality)}',
            style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w500),
          ),
        ],
      ),
    );
  }

  Widget _buildProfessionalAccuracyIndicator() {
    if (_currentAccuracy == null) return const SizedBox.shrink();
    
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.green.withOpacity(0.8),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.verified, size: 16, color: Colors.white),
          const SizedBox(width: 6),
          Text(
            'Professional: ${_currentAccuracy!.overallAccuracy.toStringAsFixed(1)}%',
            style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w500),
          ),
        ],
      ),
    );
  }

  Color _getQualityColor(double quality) {
    if (_measurementPoints.isEmpty) return Colors.grey;
    if (quality >= 0.8) return Colors.green;
    if (quality >= 0.6) return Colors.orange;
    return Colors.red;
  }

  IconData _getQualityIcon(double quality) {
    if (_measurementPoints.isEmpty) return Icons.play_circle_outline;
    if (quality >= 0.8) return Icons.check_circle;
    if (quality >= 0.6) return Icons.warning;
    return Icons.error;
  }

  String _getQualityText(double quality) {
    if (_measurementPoints.isEmpty) return 'Starting...';
    if (quality >= 0.8) return 'Excellent';
    if (quality >= 0.6) return 'Good';
    if (quality >= 0.4) return 'Fair';
    if (quality >= 0.2) return 'Poor';
    return 'Starting...';
  }

  Widget _buildMeasurementsList() {
    // Calculate how many items to show (lazy loading)
    final totalItems = _measurementPoints.length;
    final itemsToShow = totalItems > _visibleItemCount ? _visibleItemCount : totalItems;
    final hasMoreItems = totalItems > _visibleItemCount;
    
    return Container(
      width: 200,
      constraints: const BoxConstraints(maxHeight: 300),
      decoration: BoxDecoration(
        color: Colors.black.withOpacity(0.7),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              'Measurements ($totalItems)${hasMoreItems ? ' - Showing $itemsToShow' : ''}',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Flexible(
            child: ListView.builder(
              controller: _measurementsScrollController,
              shrinkWrap: true,
              padding: const EdgeInsets.only(bottom: 12),
              itemCount: itemsToShow,
              itemBuilder: (context, index) {
                final point = _measurementPoints[index];
                return Container(
                  decoration: BoxDecoration(
                    border: index < itemsToShow - 1 
                        ? const Border(bottom: BorderSide(color: Colors.white24, width: 0.5))
                        : null,
                  ),
                  child: ListTile(
                    dense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    leading: Icon(
                      _getTypeIcon(point.type),
                      color: _getTypeColor(point.type),
                      size: 14,
                    ),
                    title: Text(
                      point.label ?? 'Point ${index + 1}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      point.type.toString().split('.').last,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 9,
                      ),
                    ),
                    trailing: IconButton(
                      onPressed: () => _removeMeasurementPoint(point.id),
                      icon: const Icon(
                        Icons.close,
                        color: Colors.white70,
                        size: 14,
                      ),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBottomControls() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        // Left: Clear button (circle) - only show if there's data
        if (_measurementPoints.isNotEmpty)
          _buildCircleButton(
            icon: Icons.clear,
            onPressed: _clearMeasurements,
            backgroundColor: Colors.grey.withOpacity(0.7),
            iconColor: Colors.white,
            size: 55,
            isIcon: true,
          )
        else
          const SizedBox(width: 55), // Placeholder to maintain spacing
        
        // Center: Main scan/stop button (large circle)
        _buildCircleButton(
          icon: _isScanning ? Icons.stop : Icons.play_arrow,
          onPressed: _isScanning ? _stopScanning : _startScanning,
          backgroundColor: _isScanning ? Colors.red : Colors.red,
          iconColor: Colors.white,
          size: 80, // Large center button
          centerSize: 50,
          isIcon: false,
          isScanning: _isScanning,
        ),
        
        // Right: Generate floor plan button (circle) - only show after scanning stops with data
        if (!_isScanning && _measurementPoints.length >= 3)
          _buildCircleButton(
            icon: Icons.house_siding,
            onPressed: _generateFloorPlan,
            backgroundColor: Colors.blue,
            iconColor: Colors.white,
            size: 55,
            isIcon: true,
          )
        else
          const SizedBox(width: 55), // Placeholder to maintain spacing
      ],
    );
  }

  Widget _buildCircleButton({
    required IconData icon,
    required VoidCallback? onPressed,
    required Color backgroundColor,
    required Color iconColor,
    double size = 60,
    double centerSize = 50,
    bool isIcon = false,
    bool isScanning = false,
  }) {
    return GestureDetector(
      onTap: onPressed,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(
            color: Colors.white,
            width: 2,
          ),
        ),
        child: isIcon 
          ? Icon(icon, color: iconColor, size: size * 0.4) 
          : isScanning 
            ? Center(
                child: Container(
                  width: centerSize,
                  height: centerSize,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: backgroundColor,
                  ),
                ),
              ) 
            : Center(
                child: Container(
                  width: size,
                  height: size,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: backgroundColor,
                  ),
                ),
              ),
      ),
    );
  }

  void _onARKitViewCreated(ARKitController controller) {
    _addDebugLog('🎯 ARKit view created - setting up AR service');
    _arService.onARKitViewCreated(controller);
    _addDebugLog('✅ AR service setup complete');
    
    // Note: Tap handling would be implemented based on the specific ARKit plugin version
    // For now, we'll handle taps through the UI
  }

  void _startScanning() {
    if (_useSensorFusion) {
      _addDebugLog('🚀 Starting professional sensor fusion scanning...');
      _addDebugLog('🎯 Target: Commercial-grade accuracy (±1-2cm room dimensions, 95% door detection, 90% window detection)');
      setState(() {
        _isScanning = true;
        _lastError = null; // Clear any previous errors
        _visibleItemCount = _lazyLoadBatchSize; // Reset lazy loading for new scan
        _statusMessage = 'Professional sensor fusion scanning... Combining RoomPlan + LiDAR + ARKit';
      });
      
      SensorFusionService.startScanning();
      _addDebugLog('Professional sensor fusion scanning started');
    } else {
      _addDebugLog('🚀 Starting ${_isUsingRoomPlan ? 'RoomPlan' : 'AR'} scanning...');
      _addDebugLog('📱 Device: ${_getModeDisplayName()}');
      _addDebugLog('🎯 Target: Detect walls, doors, windows, and corners');
      setState(() {
        _isScanning = true;
        _lastError = null; // Clear any previous errors
        _visibleItemCount = _lazyLoadBatchSize; // Reset lazy loading for new scan
      });
      
      if (_isUsingRoomPlan) {
        _addDebugLog('🏠 Starting RoomPlan scanning...');
        RoomPlanService.startScanning();
        setState(() {
          _statusMessage = 'RoomPlan scanning... Move device to scan the room';
        });
        _addDebugLog('RoomPlan scanning started');
      } else {
        _addDebugLog('📱 Starting AR scanning...');
        _arService.startScanning();
        setState(() {
          _statusMessage = 'Scanning... Move slowly to detect walls, doors, and windows';
        });
        _addDebugLog('AR scanning started, status updated');
      }
    }
    
    // No auto-timeout - scanning continues until user stops manually
  }
  
  // Removed auto-timeout methods - scanning continues until user stops manually

  void _stopScanning() {
    _addDebugLog('⏹️ Manual stop scanning... Current points: ${_measurementPoints.length}');
    
    // Filter duplicate points before final analysis
    _filterDuplicatePoints();
    
    _addDebugLog('📊 Final scan results:');
    if (_measurementPoints.isNotEmpty) {
      final wallCount = _measurementPoints.where((p) => p.type == MeasurementType.wall).length;
      final doorCount = _measurementPoints.where((p) => p.type == MeasurementType.door).length;
      final windowCount = _measurementPoints.where((p) => p.type == MeasurementType.window).length;
      final cornerCount = _measurementPoints.where((p) => p.type == MeasurementType.corner).length;
      _addDebugLog('   Walls: $wallCount');
      _addDebugLog('   Doors: $doorCount');
      _addDebugLog('   Windows: $windowCount');
      _addDebugLog('   Corners: $cornerCount');
      _addDebugLog('   Total: ${_measurementPoints.length}');
      
      // Log professional accuracy metrics if available
      if (_currentAccuracy != null) {
        _addDebugLog('📊 Professional Accuracy Metrics:');
        _addDebugLog('   Room Dimensions: ${_currentAccuracy!.roomDimensions.toStringAsFixed(1)}% (±1-2cm target)');
        _addDebugLog('   Door Detection: ${_currentAccuracy!.doorDetection.toStringAsFixed(1)}% (95% target)');
        _addDebugLog('   Window Detection: ${_currentAccuracy!.windowDetection.toStringAsFixed(1)}% (90% target)');
        _addDebugLog('   Overall Accuracy: ${_currentAccuracy!.overallAccuracy.toStringAsFixed(1)}%');
      }
    } else {
      _addDebugLog('   No points detected');
    }
    
    // Log detailed scan analysis
    _logDetailedScanAnalysis();
    
    setState(() => _isScanning = false);
    
    if (_useSensorFusion) {
      // Get final measurements from sensor fusion service before stopping
      final finalMeasurements = SensorFusionService.currentMeasurements;
      if (finalMeasurements.isNotEmpty) {
        _measurementPoints.clear();
        _measurementPoints.addAll(finalMeasurements);
        _addDebugLog('🔄 Retrieved ${finalMeasurements.length} final measurements from sensor fusion');
      }
      SensorFusionService.stopScanning();
    } else if (_isUsingRoomPlan) {
      RoomPlanService.stopScanning();
    } else {
      _arService.stopScanning();
    }
    
    // Update status message
    setState(() {
      if (_measurementPoints.length >= 3) {
        final accuracyText = _currentAccuracy != null 
            ? ' (${_currentAccuracy!.overallAccuracy.toStringAsFixed(1)}% accuracy)'
            : '';
        _statusMessage = 'Professional scan complete! ${_measurementPoints.length} points detected$accuracyText. Ready to generate floor plan.';
        _addDebugLog('Professional scan complete with ${_measurementPoints.length} points');
      } else {
        _statusMessage = 'Scan stopped manually. ${_measurementPoints.length} points detected.';
        _addDebugLog('Manual stop: ${_measurementPoints.length} points detected');
      }
    });
    
    // Show appropriate dialog after stopping
    if (_lastError != null) {
      _addDebugLog('Showing error dialog after stop: $_lastError');
      Future.delayed(const Duration(milliseconds: 500), () {
        if (mounted) {
          _showCameraErrorDialog(_lastError!);
          _lastError = null; // Clear error after showing
        }
      });
    } else if (_measurementPoints.isEmpty) {
      _addDebugLog('Manual stop with no points detected - showing no detection dialog');
      Future.delayed(const Duration(milliseconds: 500), () {
        if (mounted) {
          _showNoDetectionDialog();
        }
      });
    } else {
      _addDebugLog('Manual stop with ${_measurementPoints.length} points - no automatic actions');
    }
    
    // Show multi-room detection results
    _showMultiRoomDetectionResults();
  }

  void _showMultiRoomDetectionResults() async {
    try {
      _addDebugLog('🔍 Multi-room detection check: ${_measurementPoints.length} points available');
      
      if (_measurementPoints.isEmpty) {
        // Try to get measurements from sensor fusion service as fallback
        if (_useSensorFusion) {
          final fallbackMeasurements = SensorFusionService.currentMeasurements;
          if (fallbackMeasurements.isNotEmpty) {
            _measurementPoints.addAll(fallbackMeasurements);
            _addDebugLog('🔄 Fallback: Retrieved ${fallbackMeasurements.length} measurements from sensor fusion');
          }
        }
        
        if (_measurementPoints.isEmpty) {
          _addDebugLog('⚠️ No measurement points available for multi-room detection');
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('No measurement points available. Please scan the room first.'),
                duration: Duration(seconds: 3),
                backgroundColor: Colors.orange,
              ),
            );
          }
          return;
        }
      }
      
      _addDebugLog('🏠 Detecting multiple rooms...');
      final rooms = await _arService.generateMultiRoomFloorPlan(_measurementPoints);
      
      _addDebugLog('✅ Multi-room detection complete:');
      for (int i = 0; i < rooms.length; i++) {
        final room = rooms[i];
        _addDebugLog('   Room ${i + 1}: ${room.name} (${room.area.toStringAsFixed(1)}m²)');
        _addDebugLog('     - Walls: ${room.walls.length}');
        _addDebugLog('     - Doors: ${room.doors.length}');
        _addDebugLog('     - Windows: ${room.windows.length}');
      }
      
      // Show success message
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Multi-room detection: ${rooms.length} rooms found'),
            duration: const Duration(seconds: 3),
            backgroundColor: Colors.green,
          ),
        );
      }
    } catch (e) {
      _addDebugLog('❌ Multi-room detection failed: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Multi-room detection failed: $e'),
            duration: const Duration(seconds: 3),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }
  
  // Removed success dialog - no dialog shown when points are detected


  void _showCameraErrorDialog(String errorMessage) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Row(
          children: [
            const Icon(Icons.error, color: Colors.red, size: 24),
            const SizedBox(width: 8),
            const Text('Camera Error'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Camera or AR detection failed:',
              style: const TextStyle(fontWeight: FontWeight.w500),
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Colors.red.shade50,
                borderRadius: BorderRadius.circular(4),
                border: Border.all(color: Colors.red.shade200),
              ),
              child: Text(
                errorMessage,
                style: TextStyle(
                  color: Colors.red.shade700,
                  fontSize: 12,
                  fontFamily: 'monospace',
                ),
              ),
            ),
            const SizedBox(height: 16),
            const Text('Possible solutions:', style: TextStyle(fontWeight: FontWeight.w500)),
            const SizedBox(height: 8),
            _buildSolutionItem('1. Check camera permissions', Icons.camera_alt),
            _buildSolutionItem('2. Restart the app', Icons.refresh),
            _buildSolutionItem('3. Try Photo Processing mode', Icons.photo_camera),
            _buildSolutionItem('4. Check device compatibility', Icons.phone_android),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(context);
              _switchToPhotoMode();
            },
            child: const Text('Switch to Photo Mode'),
          ),
        ],
      ),
    );
  }

  void _showNoDetectionDialog() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Row(
          children: [
            const Icon(Icons.warning, color: Colors.orange, size: 24),
            const SizedBox(width: 8),
            const Text('No Detection'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'No measurement points were detected during scanning.',
              style: const TextStyle(fontWeight: FontWeight.w500),
            ),
            const SizedBox(height: 16),
            const Text('Possible reasons:', style: TextStyle(fontWeight: FontWeight.w500)),
            const SizedBox(height: 8),
            _buildReasonItem('• Your device may not support ${_getModeDisplayName()} hardware features'),
            _buildReasonItem('• The room lighting may be too dim for AR detection'),
            _buildReasonItem('• The camera may need time to focus and detect surfaces'),
            _buildReasonItem('• Move the device more slowly and point at walls/floors'),
            const SizedBox(height: 16),
            const Text('What you can do:', style: TextStyle(fontWeight: FontWeight.w500)),
            const SizedBox(height: 8),
            _buildSolutionItem('1. Try Photo Processing mode instead', Icons.photo_camera),
            _buildSolutionItem('2. Add measurement points manually', Icons.add_location),
            _buildSolutionItem('3. Improve room lighting', Icons.lightbulb),
            _buildSolutionItem('4. Move device closer to surfaces', Icons.straighten),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Try Again'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(context);
              _switchToPhotoMode();
            },
            child: const Text('Switch to Photo Mode'),
          ),
        ],
      ),
    );
  }

  Widget _buildReasonItem(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 14,
          color: Colors.grey.shade700,
        ),
      ),
    );
  }

  Widget _buildSolutionItem(String text, IconData icon) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          Icon(icon, size: 16, color: Theme.of(context).primaryColor),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(fontSize: 14),
            ),
          ),
        ],
      ),
    );
  }

  void _switchToPhotoMode() {
    context.read<AppStateBloc>().add(const SetMeasurementMode(MeasurementMode.photoProcessing));
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (context) => const PhotoCaptureScreen(),
      ),
    );
  }

  String _getModeDisplayName() {
    if (_isUsingRoomPlan) {
      return 'RoomPlan';
    }
    
    if (_useSensorFusion) {
      return 'Professional Fusion';
    }
    
    final mode = context.read<AppStateBloc>().state.measurementMode;
    switch (mode) {
      case MeasurementMode.roomPlan:
        return 'RoomPlan';
      case MeasurementMode.lidar:
        return 'LiDAR';
      case MeasurementMode.depthCamera:
        return 'Depth Camera';
      case MeasurementMode.basicAR:
        return 'ARKit';
      default:
        return 'ARKit';
    }
  }
  
  // Removed detection item builder - no longer needed

  void _removeMeasurementPoint(String id) {
    _arService.removeMeasurementPoint(id);
  }

  void _clearMeasurements() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Clear All Measurements'),
        content: const Text('Are you sure you want to clear all measurement points?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              _arService.clearMeasurements();
              Navigator.pop(context);
            },
            child: const Text('Clear'),
          ),
        ],
      ),
    );
  }

  Future<void> _generateFloorPlan() async {
    try {
      context.read<AppStateBloc>().add(const SetLoadingState(true));
      
      // Use the room that was already created by multi-room detection
      final rooms = await _arService.generateMultiRoomFloorPlan(_measurementPoints);
      
      if (rooms.isEmpty) {
        throw Exception('No rooms available for floor plan generation');
      }
      
      // Create a floor plan with the detected rooms
      final floorPlan = FloorPlan(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        name: 'Real AR Measurement ${DateTime.now().day}/${DateTime.now().month}',
        rooms: rooms,
        totalArea: rooms.fold(0.0, (sum, room) => sum + room.area),
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
        source: FloorPlanSource.lidar,
      );
      
      context.read<AppStateBloc>().add(SetCurrentFloorPlan(floorPlan));
      context.read<AppStateBloc>().add(const SetLoadingState(false));
      
      if (mounted) {
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (context) => const FloorPlanScreen(),
          ),
        );
      }
    } catch (e) {
      context.read<AppStateBloc>().add(const SetLoadingState(false));
      if (mounted) {
        _showErrorDialog('Failed to generate floor plan: $e');
      }
    }
  }





  void _showErrorDialog(String message) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Error'),
        content: Text(message),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }
  
  void _showPermissionErrorDialog() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Row(
          children: [
            const Icon(Icons.camera_alt, color: Colors.red, size: 24),
            const SizedBox(width: 8),
            const Text('Camera Permission Required'),
          ],
        ),
        content: const Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'This app needs camera access to perform AR measurements.',
              style: TextStyle(fontWeight: FontWeight.w500),
            ),
            SizedBox(height: 12),
            Text('To enable camera access:'),
            SizedBox(height: 8),
            Text('1. Tap "Open Settings" below'),
            Text('2. Find "Ar Measurement" in the app list'),
            Text('3. Turn on "Camera" permission'),
            Text('4. Return to the app'),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(context);
              _openAppSettings();
            },
            child: const Text('Open Settings'),
          ),
        ],
      ),
    );
  }
  
  void _showPermissionSettingsDialog() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Row(
          children: [
            const Icon(Icons.settings, color: Colors.orange, size: 24),
            const SizedBox(width: 8),
            const Text('Permission Settings'),
          ],
        ),
        content: const Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Camera permission has been permanently denied.',
              style: TextStyle(fontWeight: FontWeight.w500),
            ),
            SizedBox(height: 12),
            Text('You need to manually enable camera access:'),
            SizedBox(height: 8),
            Text('1. Open your device Settings'),
            Text('2. Go to Apps & Notifications'),
            Text('3. Find "Ar Measurement"'),
            Text('4. Tap Permissions'),
            Text('5. Enable Camera'),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(context);
              _openAppSettings();
            },
            child: const Text('Open Settings'),
          ),
        ],
      ),
    );
  }
  
  Future<void> _openAppSettings() async {
    try {
      await openAppSettings();
      _addDebugLog('Opened app settings');
    } catch (e) {
      _addDebugLog('Failed to open app settings: $e');
      _showErrorDialog('Could not open settings. Please manually enable camera permission in your device settings.');
    }
  }


  IconData _getTypeIcon(MeasurementType type) {
    switch (type) {
      case MeasurementType.wall:
        return Icons.crop_square;
      case MeasurementType.partition:
        return Icons.view_column;
      case MeasurementType.door:
        return Icons.door_front_door;
      case MeasurementType.window:
        return Icons.window;
      case MeasurementType.opening:
        return Icons.meeting_room;
      case MeasurementType.corner:
        return Icons.crop_free;
      case MeasurementType.floor:
        return Icons.layers;
      case MeasurementType.ceiling:
        return Icons.layers;
    }
  }

  Color _getTypeColor(MeasurementType type) {
    switch (type) {
      case MeasurementType.wall:
        return Colors.blue;
      case MeasurementType.partition:
        return Colors.purple;
      case MeasurementType.door:
        return Colors.green;
      case MeasurementType.window:
        return Colors.orange;
      case MeasurementType.opening:
        return Colors.purple.shade300;
      case MeasurementType.corner:
        return Colors.red;
      case MeasurementType.floor:
        return Colors.brown;
      case MeasurementType.ceiling:
        return Colors.grey;
    }
  }


  void _addDebugLog(String message) {
    final timestamp = DateTime.now().toString().substring(11, 19);
    final logMessage = '[$timestamp] $message';
    print(logMessage); // Console log
    
    setState(() {
      _debugLogs.add(logMessage);
      if (_debugLogs.length > 10) {
        _debugLogs.removeAt(0); // Keep only last 10 logs for performance
      }
    });
  }

  void _filterDuplicatePoints() {
    final uniquePoints = <String, MeasurementPoint>{};
    final originalCount = _measurementPoints.length;
    
    for (final point in _measurementPoints) {
      // Create a key based on position (rounded to 2 decimal places)
      final key = '${point.position.x.toStringAsFixed(2)}_'
                 '${point.position.y.toStringAsFixed(2)}_'
                 '${point.position.z.toStringAsFixed(2)}_'
                 '${point.type.toString()}';
      
      if (!uniquePoints.containsKey(key)) {
        uniquePoints[key] = point;
      }
    }
    
    setState(() {
      _measurementPoints = uniquePoints.values.toList();
    });
    
    final filteredCount = originalCount - _measurementPoints.length;
    if (filteredCount > 0) {
      _addDebugLog('Filtered $filteredCount duplicate points: ${_measurementPoints.length} unique points remaining');
    }
  }

  int _calculateCornersFromWalls() {
    final wallPoints = _measurementPoints.where((p) => p.type == MeasurementType.wall).toList();
    if (wallPoints.length < 3) return 0;
    
    // Simple corner detection: find points where walls would intersect
    // This is a basic implementation - in reality, you'd need more sophisticated geometry
    final Set<String> cornerPositions = {};
    
    for (int i = 0; i < wallPoints.length; i++) {
      for (int j = i + 1; j < wallPoints.length; j++) {
        final p1 = wallPoints[i].position;
        final p2 = wallPoints[j].position;
        
        // Check if points are close enough to form a corner (within 0.5m)
        final distance = (p1 - p2).length;
        if (distance < 0.5) {
          final cornerKey = '${(p1.x + p2.x) / 2},${(p1.y + p2.y) / 2},${(p1.z + p2.z) / 2}';
          cornerPositions.add(cornerKey);
        }
      }
    }
    
    return cornerPositions.length;
  }

  void _logDetailedScanAnalysis() {
    if (_measurementPoints.isEmpty) {
      _addDebugLog('=== SCAN ANALYSIS ===');
      _addDebugLog('No points detected - scan incomplete');
      _addDebugLog('====================');
      return;
    }
    
    _addDebugLog('=== SCAN ANALYSIS ===');
    _addDebugLog('Total points: ${_measurementPoints.length}');
    
    // Analyze point distribution
    final xValues = _measurementPoints.map((p) => p.position.x).toList();
    final yValues = _measurementPoints.map((p) => p.position.y).toList();
    final zValues = _measurementPoints.map((p) => p.position.z).toList();
    
    _addDebugLog('X range: ${xValues.reduce((a, b) => a < b ? a : b).toStringAsFixed(2)} to ${xValues.reduce((a, b) => a > b ? a : b).toStringAsFixed(2)}');
    _addDebugLog('Y range: ${yValues.reduce((a, b) => a < b ? a : b).toStringAsFixed(2)} to ${yValues.reduce((a, b) => a > b ? a : b).toStringAsFixed(2)}');
    _addDebugLog('Z range: ${zValues.reduce((a, b) => a < b ? a : b).toStringAsFixed(2)} to ${zValues.reduce((a, b) => a > b ? a : b).toStringAsFixed(2)}');
    
    // Check for room-like structure
    final wallCount = _measurementPoints.where((p) => p.type == MeasurementType.wall).length;
    final cornerCount = _measurementPoints.where((p) => p.type == MeasurementType.corner).length;
    final doorCount = _measurementPoints.where((p) => p.type == MeasurementType.door).length;
    final windowCount = _measurementPoints.where((p) => p.type == MeasurementType.window).length;
    
    // Calculate corners from wall intersections (if no explicit corners detected)
    final calculatedCorners = _calculateCornersFromWalls();
    final totalCorners = cornerCount + calculatedCorners;
    
    final hasEnoughWalls = wallCount >= 3;
    final hasCorners = totalCorners > 0;
    
    _addDebugLog('Room structure analysis:');
    _addDebugLog('  Walls: $wallCount (${hasEnoughWalls ? 'GOOD' : 'NEEDS MORE'})');
    _addDebugLog('  Corners: $totalCorners (${hasCorners ? 'GOOD' : 'NEEDS MORE'})');
    _addDebugLog('  Doors: $doorCount');
    _addDebugLog('  Windows: $windowCount');
    _addDebugLog('  Overall: ${hasEnoughWalls && hasCorners ? 'GOOD ROOM STRUCTURE' : 'NEEDS MORE SCANNING'}');
    
    // Calculate scan quality
    final scanQuality = _calculateScanningQuality();
    _addDebugLog('Scan quality: ${(scanQuality * 100).toStringAsFixed(1)}%');
    
    _addDebugLog('====================');
  }

  double _calculateScanningQuality() {
    // Always return a quality score, even with no points
    if (_measurementPoints.isEmpty) {
      return 0.1; // Return "Poor" quality when no points
    }
    
    final wallCount = _measurementPoints.where((p) => p.type == MeasurementType.wall).length;
    final pointDistribution = _calculatePointDistribution();
    final duplicateRatio = _calculateDuplicateRatio();
    
    // Quality factors: wall count (40%), point distribution (40%), uniqueness (20%)
    // But ensure we always have a minimum quality score based on total points
    final baseQuality = (_measurementPoints.length / 100).clamp(0.0, 0.3); // Max 30% from point count
    final wallQuality = (wallCount / 4 * 0.4).clamp(0.0, 0.4);
    final distributionQuality = (pointDistribution * 0.4).clamp(0.0, 0.4);
    final uniquenessQuality = ((1 - duplicateRatio) * 0.2).clamp(0.0, 0.2);
    
    return (baseQuality + wallQuality + distributionQuality + uniquenessQuality).clamp(0.0, 1.0);
  }

  double _calculatePointDistribution() {
    if (_measurementPoints.length < 2) return 0.0;
    
    // Calculate how well distributed the points are in 3D space
    final xValues = _measurementPoints.map((p) => p.position.x).toList();
    final yValues = _measurementPoints.map((p) => p.position.y).toList();
    final zValues = _measurementPoints.map((p) => p.position.z).toList();
    
    final xRange = xValues.reduce((a, b) => a > b ? a : b) - xValues.reduce((a, b) => a < b ? a : b);
    final yRange = yValues.reduce((a, b) => a > b ? a : b) - yValues.reduce((a, b) => a < b ? a : b);
    final zRange = zValues.reduce((a, b) => a > b ? a : b) - zValues.reduce((a, b) => a < b ? a : b);
    
    // Good distribution if points span reasonable ranges in all dimensions
    final avgRange = (xRange + yRange + zRange) / 3;
    return avgRange > 1.0 ? 1.0 : avgRange; // Normalize to 0-1
  }

  double _calculateDuplicateRatio() {
    if (_measurementPoints.isEmpty) return 0.0;
    
    final uniqueKeys = <String>{};
    for (final point in _measurementPoints) {
      final key = '${point.position.x.toStringAsFixed(1)}_'
                 '${point.position.y.toStringAsFixed(1)}_'
                 '${point.position.z.toStringAsFixed(1)}';
      uniqueKeys.add(key);
    }
    
    return 1.0 - (uniqueKeys.length / _measurementPoints.length);
  }

  void _provideRealTimeFeedback() {
    if (!_isScanning) return;
    
    final recentPoints = _measurementPoints.where((p) => 
      p.timestamp.isAfter(DateTime.now().subtract(const Duration(seconds: 3)))
    ).length;
    
    if (recentPoints == 0) {
      setState(() {
        _statusMessage = 'Move device slowly - point at walls, floors, and surfaces';
      });
    } else if (recentPoints < 3) {
      setState(() {
        _statusMessage = 'Good! Keep scanning - try different angles and lighting';
      });
    } else if (recentPoints < 10) {
      setState(() {
        _statusMessage = 'Excellent! Detection working - scan systematically';
      });
    } else {
      setState(() {
        _statusMessage = 'Perfect! ${_measurementPoints.length} surfaces detected';
      });
    }
  }

  Widget _buildDebugConsole() {
    return Container(
      height: 150,
      decoration: BoxDecoration(
        color: Colors.black.withOpacity(0.8),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: const BoxDecoration(
              color: Colors.green,
              borderRadius: BorderRadius.only(
                topLeft: Radius.circular(8),
                topRight: Radius.circular(8),
              ),
            ),
            child: Row(
              children: [
                const Icon(Icons.bug_report, color: Colors.white, size: 16),
                const SizedBox(width: 8),
                const Text(
                  'Debug Console',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const Spacer(),
                GestureDetector(
                  onTap: () => setState(() => _showDebugConsole = false),
                  child: const Icon(Icons.close, color: Colors.white, size: 16),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.all(8),
              itemCount: _debugLogs.length,
              itemBuilder: (context, index) {
                return Text(
                  _debugLogs[index],
                  style: const TextStyle(
                    color: Colors.green,
                    fontSize: 10,
                    fontFamily: 'monospace',
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    // Cancel sensor fusion subscriptions to prevent setState() after dispose
    _sensorFusionStatusSubscription?.cancel();
    _sensorFusionMeasurementSubscription?.cancel();
    _sensorFusionAccuracySubscription?.cancel();
    
    _measurementsScrollController.dispose();
    _arService.dispose();
    super.dispose();
  }
}
