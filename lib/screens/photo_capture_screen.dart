import 'dart:io';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:camera/camera.dart';
import 'package:vector_math/vector_math_64.dart' hide Colors;
import 'package:permission_handler/permission_handler.dart';
import '../bloc/app_state_bloc.dart';
import '../bloc/app_state_state.dart';
import '../bloc/app_state_event.dart';
import '../services/camera_service.dart';
import '../services/api_service.dart';
import '../models/floor_plan.dart';
import '../models/room.dart';
import '../models/measurement_point.dart';
import 'floor_plan_screen.dart';
import 'photo_gallery_screen.dart';

class PhotoCaptureScreen extends StatefulWidget {
  const PhotoCaptureScreen({super.key});

  @override
  State<PhotoCaptureScreen> createState() => _PhotoCaptureScreenState();
}

class _PhotoCaptureScreenState extends State<PhotoCaptureScreen> with WidgetsBindingObserver {
  late CameraService _cameraService;
  late ApiService _apiService;
  
  bool _isInitialized = false;
  bool _isCapturing = false;
  bool _isProcessing = false;
  bool _isInitializing = true;
  
  final List<String> _capturedPhotos = [];
  String _instructionText = 'Position your device to capture room corners and walls';
  final int _recommendedPhotoCount = 8;
  double _currentZoom = 1.0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _cameraService = CameraService();
    _apiService = ApiService();
    _initializeCamera();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cameraService.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (state == AppLifecycleState.resumed && !_isInitialized && !_isInitializing) {
      // App resumed, refresh permission status
      print('📸 PhotoCapture: App resumed, refreshing permission status...');
      _initializeCamera();
    }
  }

  Future<void> _initializeCamera() async {
    print('📸 PhotoCapture: Starting camera initialization...');
    
    try {
      setState(() {
        _isInitializing = true;
        _instructionText = 'Initializing camera...';
      });

      // Simple permission check
      var permissionStatus = await Permission.camera.status;
      print('📸 PhotoCapture: Camera permission status: $permissionStatus');
      
      // Request permission if not granted
      if (!permissionStatus.isGranted) {
        print('📸 PhotoCapture: Requesting camera permission...');
        permissionStatus = await Permission.camera.request();
        print('📸 PhotoCapture: Permission request result: $permissionStatus');
      }
      
      // Handle permission denial
      if (permissionStatus.isDenied) {
        if (mounted) {
          setState(() {
            _isInitializing = false;
            _isInitialized = false;
            _instructionText = 'Camera permission denied. Please enable camera access in Settings.';
          });
          _showPermissionDialog();
        }
        return;
      }
      
      if (permissionStatus.isPermanentlyDenied) {
        if (mounted) {
          setState(() {
            _isInitializing = false;
            _isInitialized = false;
            _instructionText = 'Camera permission permanently denied. Please enable in Settings.';
          });
          _showPermissionSettingsDialog();
        }
        return;
      }
      
      // Initialize camera service
      print('📸 PhotoCapture: Permission granted, initializing camera service...');
      final initialized = await _cameraService.initialize();
      print('📸 PhotoCapture: Camera service initialization result: $initialized');
      
      if (mounted) {
        setState(() {
          _isInitializing = false;
          _isInitialized = initialized;
          if (initialized) {
            _instructionText = 'Camera ready! Position your device to capture room corners and walls';
            print('📸 PhotoCapture: Camera initialized successfully');
          } else {
            _instructionText = 'Camera initialization failed. Please try again.';
            print('📸 PhotoCapture: Camera initialization failed');
          }
        });
      }
      
      // Additional check: Verify camera controller is actually ready
      if (initialized && _cameraService.controller != null) {
        print('📸 PhotoCapture: Camera controller is ready');
        // Force a rebuild to show the camera preview
        if (mounted) {
          setState(() {});
        }
      }
      
    } catch (e) {
      print('📸 PhotoCapture: Camera initialization error: $e');
      if (mounted) {
        setState(() {
          _isInitializing = false;
          _isInitialized = false;
          _instructionText = 'Camera error: $e. Please try again.';
        });
        _showCameraErrorDialog(e.toString());
      }
    }
  }
  
  void _showPermissionDialog() {
    if (!mounted) return;
    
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
              'This app needs camera access to capture photos for room measurement.',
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
    if (!mounted) return;
    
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
      // After returning from settings, wait a moment then refresh permission
      Future.delayed(const Duration(seconds: 2), () {
        if (mounted) {
          print('📸 PhotoCapture: Returning from settings, refreshing permission...');
          _initializeCamera();
        }
      });
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open settings. Please manually enable camera permission.')),
      );
    }
  }
  
  void _showCameraErrorDialog(String error) {
    if (!mounted) return;
    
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
              'Camera initialization failed:',
              style: const TextStyle(fontWeight: FontWeight.w500),
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Colors.grey.shade100,
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                error,
                style: const TextStyle(fontSize: 12),
              ),
            ),
            const SizedBox(height: 16),
            const Text('Possible solutions:', style: TextStyle(fontWeight: FontWeight.w500)),
            const SizedBox(height: 8),
            const Text('• Check camera permissions'),
            const Text('• Restart the app'),
            const Text('• Check if camera is being used by another app'),
            const Text('• Try switching between front/back camera'),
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
              _retryCameraInitialization();
            },
            child: const Text('Retry'),
          ),
        ],
      ),
    );
  }
  
  void _retryCameraInitialization() {
    print('📸 PhotoCapture: Retrying camera initialization...');
    setState(() {
      _isInitializing = true;
      _instructionText = 'Retrying camera initialization...';
    });
    _initializeCamera();
  }
  
  void _resetPermissionState() {
    print('📸 PhotoCapture: Resetting permission state...');
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.restart_alt, color: Colors.orange, size: 24),
            SizedBox(width: 8),
            Text('Reset Permission State'),
          ],
        ),
        content: const Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'This will help reset the camera permission state if it\'s stuck.',
              style: TextStyle(fontWeight: FontWeight.w500),
            ),
            SizedBox(height: 12),
            Text('Steps to follow:'),
            SizedBox(height: 8),
            Text('1. Tap "Reset & Go to Settings" below'),
            Text('2. In Settings, turn OFF camera permission'),
            Text('3. Wait 2 seconds, then turn it back ON'),
            Text('4. Return to the app'),
            Text('5. Try Photo Processing again'),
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
              _performPermissionReset();
            },
            child: const Text('Reset & Go to Settings'),
          ),
        ],
      ),
    );
  }
  
  void _performPermissionReset() {
    print('📸 PhotoCapture: Performing permission reset...');
    setState(() {
      _isInitializing = true;
      _instructionText = 'Resetting permission state...';
    });
    
    // Open settings for manual reset
    _openAppSettings();
  }
  
  Future<void> _forceRequestCameraPermission() async {
    print('📸 PhotoCapture: Force requesting camera permission...');
    
    try {
      // Show loading
      setState(() {
        _isInitializing = true;
        _instructionText = 'Requesting camera permission...';
      });
      
      // Force request permission
      final result = await Permission.camera.request();
      print('📸 PhotoCapture: Force permission result: $result');
      
      if (result.isGranted) {
        print('📸 PhotoCapture: Permission granted! Initializing camera...');
        _initializeCamera();
      } else if (result.isDenied) {
        setState(() {
          _isInitializing = false;
          _instructionText = 'Camera permission was denied. Please try again or check Settings.';
        });
        _showPermissionDialog();
      } else if (result.isPermanentlyDenied) {
        setState(() {
          _isInitializing = false;
          _instructionText = 'Camera permission permanently denied. Please enable in Settings.';
        });
        _showPermissionSettingsDialog();
      }
    } catch (e) {
      print('📸 PhotoCapture: Force permission error: $e');
      setState(() {
        _isInitializing = false;
        _instructionText = 'Permission request failed: $e';
      });
    }
  }

  Future<void> _initializeCameraWithBypass() async {
    print('📸 PhotoCapture: Initializing camera with permission bypass...');
    
    try {
      // Skip permission checks and go directly to camera initialization
      print('📸 PhotoCapture: Bypassing permission checks...');
      
      // Initialize camera directly
      final initialized = await _cameraService.initialize();
      print('📸 PhotoCapture: Camera service initialization result (bypass): $initialized');
      
      if (mounted) {
        setState(() {
          _isInitializing = false;
          _isInitialized = initialized;
          if (initialized) {
            _instructionText = 'Camera ready! (Permission bypassed for testing)';
            print('📸 PhotoCapture: Camera initialized successfully with bypass');
          } else {
            _instructionText = 'Camera initialization failed even with bypass.';
            print('📸 PhotoCapture: Camera initialization failed with bypass');
          }
        });
      }
    } catch (e) {
      print('📸 PhotoCapture: Camera initialization error (bypass): $e');
      if (mounted) {
        setState(() {
          _isInitializing = false;
          _isInitialized = false;
          _instructionText = 'Camera error with bypass: $e';
        });
        _showCameraErrorDialog('Bypass failed: $e');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    // Show loading state while initializing
    if (_isInitializing) {
      return Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          leading: IconButton(
            icon: const Icon(Icons.arrow_back, color: Colors.white),
            onPressed: () => Navigator.pop(context),
          ),
          title: const Text(
            'Photo Capture',
            style: TextStyle(color: Colors.white),
          ),
        ),
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 100,
                height: 100,
                decoration: BoxDecoration(
                  color: Theme.of(context).primaryColor.withOpacity(0.2),
                  shape: BoxShape.circle,
                  border: Border.all(color: Theme.of(context).primaryColor, width: 2),
                ),
                child: const Icon(
                  Icons.camera_alt,
                  size: 48,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 24),
              const Text(
                'Initializing Camera...',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 16),
              const CircularProgressIndicator(
                valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
              ),
              const SizedBox(height: 16),
              Text(
                _instructionText,
                style: const TextStyle(
                  color: Colors.white70,
                  fontSize: 14,
                ),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      );
    }
    
    if (!_isInitialized) {
      return Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          leading: IconButton(
            icon: const Icon(Icons.arrow_back, color: Colors.white),
            onPressed: () => Navigator.pop(context),
          ),
          title: const Text(
            'Photo Capture',
            style: TextStyle(color: Colors.white),
          ),
        ),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: 120,
                  height: 120,
                  decoration: BoxDecoration(
                    color: Colors.red.withOpacity(0.2),
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.red, width: 2),
                  ),
                  child: const Icon(
                    Icons.camera_alt_outlined,
                    size: 64,
                    color: Colors.red,
                  ),
                ),
                const SizedBox(height: 24),
                const Text(
                  'Camera Not Available',
                  style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.grey.shade900,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    _instructionText,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 16,
                      color: Colors.white70,
                      height: 1.4,
                    ),
                  ),
                ),
                const SizedBox(height: 32),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(Icons.arrow_back),
                        label: const Text('Go Back'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                          side: const BorderSide(color: Colors.white),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                        ),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _retryCameraInitialization,
                        icon: const Icon(Icons.refresh),
                        label: const Text('Retry'),
                        style: FilledButton.styleFrom(
                          backgroundColor: Theme.of(context).primaryColor,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                TextButton.icon(
                  onPressed: () => _showCameraErrorDialog('Camera initialization failed. Check debug console for details.'),
                  icon: const Icon(Icons.info_outline, size: 16),
                  label: const Text('Show Error Details'),
                  style: TextButton.styleFrom(
                    foregroundColor: Colors.white70,
                  ),
                ),
                const SizedBox(height: 8),
                TextButton.icon(
                  onPressed: () {
                    print('📸 PhotoCapture: Manual refresh requested');
                    _initializeCamera();
                  },
                  icon: const Icon(Icons.refresh, size: 16),
                  label: const Text('Check Permission Again'),
                  style: TextButton.styleFrom(
                    foregroundColor: Colors.white70,
                  ),
                ),
                const SizedBox(height: 8),
                TextButton.icon(
                  onPressed: _resetPermissionState,
                  icon: const Icon(Icons.restart_alt, size: 16),
                  label: const Text('Reset Permission State'),
                  style: TextButton.styleFrom(
                    foregroundColor: Colors.orange,
                  ),
                ),
                const SizedBox(height: 8),
                TextButton.icon(
                  onPressed: () {
                    print('📸 PhotoCapture: Force requesting camera permission...');
                    _forceRequestCameraPermission();
                  },
                  icon: const Icon(Icons.camera_alt, size: 16),
                  label: const Text('Force Request Permission'),
                  style: TextButton.styleFrom(
                    foregroundColor: Colors.blue,
                  ),
                ),
                const SizedBox(height: 8),
                TextButton.icon(
                  onPressed: () {
                    print('📸 PhotoCapture: Bypassing permission check for testing...');
                    setState(() {
                      _isInitializing = true;
                    });
                    _initializeCameraWithBypass();
                  },
                  icon: const Icon(Icons.bug_report, size: 16),
                  label: const Text('Bypass Permission (Test)'),
                  style: TextButton.styleFrom(
                    foregroundColor: Colors.red,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          // Camera Preview
          Positioned.fill(
            child: _buildCameraPreview(),
          ),

          // Top controls
          Positioned(
            top: MediaQuery.of(context).padding.top,
            left: 0,
            right: 0,
            child: _buildTopControls(),
          ),

          // Instructions
          Positioned(
            top: MediaQuery.of(context).padding.top + 80,
            left: 16,
            right: 16,
            child: _buildInstructionCard(),
          ),

          // Photo count indicator
          Positioned(
            top: MediaQuery.of(context).padding.top + 160,
            right: 16,
            child: _buildPhotoCounter(),
          ),

          // Captured photos preview
          if (_capturedPhotos.isNotEmpty)
            Positioned(
              top: MediaQuery.of(context).padding.top + 200,
              left: 16,
              child: _buildPhotosPreview(),
            ),

          // Bottom controls
          Positioned(
            bottom: MediaQuery.of(context).padding.bottom + 16,
            left: 16,
            right: 16,
            child: _buildBottomControls(),
          ),

          // Processing overlay
          if (_isProcessing)
            Positioned.fill(
              child: _buildProcessingOverlay(),
            ),

          // Grid overlay
          Positioned.fill(
            child: _buildGridOverlay(),
          ),
        ],
      ),
    );
  }

  Widget _buildCameraPreview() {
    final controller = _cameraService.controller;
    
    if (controller == null || !controller.value.isInitialized) {
      return Container(
        color: Colors.black,
        child: const Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              CircularProgressIndicator(
                valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
              ),
              SizedBox(height: 16),
              Text(
                'Loading camera...',
                style: TextStyle(color: Colors.white),
              ),
            ],
          ),
        ),
      );
    }

    try {
      return CameraPreview(controller);
    } catch (e) {
      print('📸 PhotoCapture: Camera preview error: $e');
      return Container(
        color: Colors.black,
        child: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(
                Icons.error_outline,
                color: Colors.red,
                size: 48,
              ),
              const SizedBox(height: 16),
              const Text(
                'Camera preview error',
                style: TextStyle(color: Colors.white, fontSize: 16),
              ),
              const SizedBox(height: 8),
              Text(
                e.toString(),
                style: const TextStyle(color: Colors.white70, fontSize: 12),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _retryCameraInitialization,
                child: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }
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
          const Spacer(),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: Colors.black.withOpacity(0.5),
              borderRadius: BorderRadius.circular(16),
            ),
            child: const Text(
              'Photo Mode',
              style: TextStyle(
                color: Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          const SizedBox(width: 8),
          CircleAvatar(
            backgroundColor: Colors.black.withOpacity(0.5),
            child: IconButton(
              onPressed: _switchCamera,
              icon: const Icon(Icons.flip_camera_ios, color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInstructionCard() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.black.withOpacity(0.7),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.info_outline, color: Colors.white, size: 20),
              const SizedBox(width: 8),
              const Text(
                'Capture Instructions',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            _getInstructionText(),
            style: const TextStyle(
              color: Colors.white70,
              fontSize: 14,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPhotoCounter() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: _capturedPhotos.length >= _recommendedPhotoCount
            ? Colors.green.withOpacity(0.8)
            : Colors.black.withOpacity(0.7),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            _capturedPhotos.length >= _recommendedPhotoCount
                ? Icons.check_circle
                : Icons.photo_camera,
            color: Colors.white,
            size: 16,
          ),
          const SizedBox(width: 8),
          Text(
            '${_capturedPhotos.length}/$_recommendedPhotoCount',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPhotosPreview() {
    return SizedBox(
      height: 80,
      width: 200,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        itemCount: _capturedPhotos.length,
        itemBuilder: (context, index) {
          return Container(
            margin: const EdgeInsets.only(right: 8),
            width: 60,
            height: 80,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: Colors.white, width: 2),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: Image.file(
                File(_capturedPhotos[index]),
                fit: BoxFit.cover,
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildBottomControls() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Zoom slider
        if (_cameraService.isInitialized)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.black.withOpacity(0.5),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(
              children: [
                const Icon(Icons.zoom_out, color: Colors.white, size: 20),
                Expanded(
                  child: Slider(
                    value: _currentZoom,
                    min: 1.0,
                    max: 5.0,
                    divisions: 20,
                    onChanged: (value) {
                      setState(() => _currentZoom = value);
                      _cameraService.setZoomLevel(value);
                    },
                  ),
                ),
                const Icon(Icons.zoom_in, color: Colors.white, size: 20),
              ],
            ),
          ),
        
        const SizedBox(height: 16),

        // Main controls
        Row(
          children: [
            // Delete last photo
            if (_capturedPhotos.isNotEmpty)
              CircleAvatar(
                radius: 30,
                backgroundColor: Colors.red.withOpacity(0.8),
                child: IconButton(
                  onPressed: _deleteLastPhoto,
                  icon: const Icon(Icons.delete, color: Colors.white),
                ),
              ),
            
            const Spacer(),

            // Capture button
            GestureDetector(
              onTap: _isCapturing ? null : _capturePhoto,
              child: Container(
                width: 80,
                height: 80,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white,
                  border: Border.all(color: Colors.grey.shade300, width: 4),
                ),
                child: _isCapturing
                    ? const CircularProgressIndicator()
                    : const Icon(
                        Icons.camera_alt,
                        size: 32,
                        color: Colors.black,
                      ),
              ),
            ),

            const Spacer(),

            // Process photos button
            if (_capturedPhotos.length >= 3)
              CircleAvatar(
                radius: 30,
                backgroundColor: Colors.green.withOpacity(0.8),
                child: IconButton(
                  onPressed: _processPhotos,
                  icon: const Icon(Icons.send, color: Colors.white),
                ),
              ),
          ],
        ),

        const SizedBox(height: 16),

        // Action buttons
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _capturedPhotos.isNotEmpty ? _clearAllPhotos : null,
                icon: const Icon(Icons.clear_all),
                label: const Text('Clear All'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: const BorderSide(color: Colors.white),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: FilledButton.icon(
                onPressed: _capturedPhotos.length >= 3 ? _showProcessingOptions : null,
                icon: const Icon(Icons.auto_fix_high),
                label: const Text('Process'),
                style: FilledButton.styleFrom(
                  backgroundColor: Theme.of(context).primaryColor,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildProcessingOverlay() {
    return Container(
      color: Colors.black.withOpacity(0.8),
      child: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const CircularProgressIndicator(
              valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
            ),
            const SizedBox(height: 24),
            const Text(
              'Processing Photos...',
              style: TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Analyzing ${_capturedPhotos.length} photos to generate floor plan',
              style: const TextStyle(
                color: Colors.white70,
                fontSize: 14,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            BlocBuilder<AppStateBloc, AppState>(
              builder: (context, state) {
                final status = state.processingStatus;
                if (status != null) {
                  return Text(
                    status,
                    style: const TextStyle(
                      color: Colors.white60,
                      fontSize: 12,
                    ),
                    textAlign: TextAlign.center,
                  );
                }
                return const SizedBox.shrink();
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildGridOverlay() {
    return CustomPaint(
      painter: GridPainter(),
      child: const SizedBox.expand(),
    );
  }

  String _getInstructionText() {
    if (_capturedPhotos.isEmpty) {
      return 'Start by capturing photos of room corners and walls. Move slowly and ensure good lighting.';
    } else if (_capturedPhotos.length < 4) {
      return 'Good start! Capture more angles including corners, doors, and windows for better accuracy.';
    } else if (_capturedPhotos.length < _recommendedPhotoCount) {
      return 'Great progress! A few more photos will help create a more detailed floor plan.';
    } else {
      return 'Perfect! You have enough photos. Tap "Process" to generate your floor plan.';
    }
  }

  Future<void> _capturePhoto() async {
    if (_isCapturing) return;

    setState(() => _isCapturing = true);

    try {
      final photoPath = await _cameraService.captureAndProcessPhoto();
      if (photoPath != null && mounted) {
        setState(() {
          _capturedPhotos.add(photoPath);
          _isCapturing = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isCapturing = false);
        _showErrorDialog('Failed to capture photo: $e');
      }
    }
  }

  void _deleteLastPhoto() {
    if (_capturedPhotos.isNotEmpty) {
      setState(() {
        final photoPath = _capturedPhotos.removeLast();
        // Delete the file
        File(photoPath).deleteSync();
      });
    }
  }

  void _clearAllPhotos() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Clear All Photos'),
        content: const Text('Are you sure you want to delete all captured photos?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              for (final photoPath in _capturedPhotos) {
                File(photoPath).deleteSync();
              }
              setState(() => _capturedPhotos.clear());
              Navigator.pop(context);
            },
            child: const Text('Clear'),
          ),
        ],
      ),
    );
  }

  Future<void> _processPhotos() async {
    if (_capturedPhotos.length < 3) {
      _showErrorDialog('Please capture at least 3 photos before processing.');
      return;
    }

    setState(() => _isProcessing = true);
    context.read<AppStateBloc>().add(const SetProcessingStatus('Uploading photos...'));

    try {
      final sessionId = DateTime.now().millisecondsSinceEpoch.toString();
      final result = await _apiService.processPhotosForFloorPlan(
        photoPaths: _capturedPhotos,
        sessionId: sessionId,
        metadata: {
          'device_info': 'Flutter App',
          'photo_count': _capturedPhotos.length,
          'timestamp': DateTime.now().toIso8601String(),
        },
      );

      if (result.success && result.floorPlan != null) {
        context.read<AppStateBloc>().add(SetCurrentFloorPlan(result.floorPlan));
        context.read<AppStateBloc>().add(const SetProcessingStatus(null));
        
        if (mounted) {
          Navigator.pushReplacement(
            context,
            MaterialPageRoute(
              builder: (context) => const FloorPlanScreen(),
            ),
          );
        }
      } else {
        throw Exception(result.error ?? 'Processing failed');
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isProcessing = false);
        context.read<AppStateBloc>().add(const SetProcessingStatus(null));
        _showErrorDialog('Processing failed: $e');
      }
    }
  }

  Future<void> _switchCamera() async {
    await _cameraService.switchCamera();
  }

  void _showProcessingOptions() {
    showModalBottomSheet(
      context: context,
      builder: (context) => Container(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Processing Options',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'You have captured ${_capturedPhotos.length} photos',
              style: const TextStyle(fontSize: 16),
            ),
            const SizedBox(height: 24),
            
            // View Photos Button
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: _viewCapturedPhotos,
                icon: const Icon(Icons.photo_library),
                label: const Text('View Captured Photos'),
              ),
            ),
            const SizedBox(height: 12),
            
            // Generate Local Floor Plan Button
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _generateLocalFloorPlan,
                icon: const Icon(Icons.home),
                label: const Text('Generate Floor Plan (Demo)'),
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.green,
                ),
              ),
            ),
            const SizedBox(height: 12),
            
            // Server Processing Button
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _processPhotos,
                icon: const Icon(Icons.cloud_upload),
                label: const Text('Process with AI Server'),
                style: FilledButton.styleFrom(
                  backgroundColor: Theme.of(context).primaryColor,
                ),
              ),
            ),
            const SizedBox(height: 16),
            
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
          ],
        ),
      ),
    );
  }

  void _viewCapturedPhotos() {
    Navigator.pop(context); // Close bottom sheet
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => PhotoGalleryScreen(photos: _capturedPhotos),
      ),
    );
  }

  void _generateLocalFloorPlan() {
    Navigator.pop(context); // Close bottom sheet
    
    // Generate a demo floor plan based on photo count
    final demoFloorPlan = _createDemoFloorPlan();
    context.read<AppStateBloc>().add(SetCurrentFloorPlan(demoFloorPlan));
    
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (context) => const FloorPlanScreen(),
      ),
    );
  }

  FloorPlan _createDemoFloorPlan() {
    final now = DateTime.now();
    final photoCount = _capturedPhotos.length;
    
    // Create demo measurement points based on photo count
    final walls = <MeasurementPoint>[];
    final doors = <MeasurementPoint>[];
    final windows = <MeasurementPoint>[];
    
    // Generate walls (minimum 4 for a room)
    final wallCount = (photoCount / 2).ceil().clamp(4, 8);
    for (int i = 0; i < wallCount; i++) {
      final angle = (i * 2 * 3.14159) / wallCount;
      final radius = 3.0; // 3 meter radius
      walls.add(MeasurementPoint(
        id: 'wall_$i',
        position: Vector3(
          radius * cos(angle),
          0.0,
          radius * sin(angle),
        ),
        timestamp: now,
        type: MeasurementType.wall,
        label: 'Wall ${i + 1}',
      ));
    }
    
    // Add a door
    doors.add(MeasurementPoint(
      id: 'door_1',
      position: Vector3(0.0, 0.0, -3.0),
      timestamp: now,
      type: MeasurementType.door,
      label: 'Main Door',
    ));
    
    // Add windows based on photo count
    if (photoCount >= 6) {
      windows.add(MeasurementPoint(
        id: 'window_1',
        position: Vector3(3.0, 1.0, 0.0),
        timestamp: now,
        type: MeasurementType.window,
        label: 'Window 1',
      ));
    }
    
    if (photoCount >= 8) {
      windows.add(MeasurementPoint(
        id: 'window_2',
        position: Vector3(-3.0, 1.0, 0.0),
        timestamp: now,
        type: MeasurementType.window,
        label: 'Window 2',
      ));
    }
    
    // Calculate area and perimeter
    final area = 3.14159 * 3 * 3; // π * r²
    final perimeter = 2 * 3.14159 * 3; // 2 * π * r
    
    final room = Room(
      id: 'demo_room_1',
      name: 'Living Room',
      walls: walls,
      doors: doors,
      windows: windows,
      area: area,
      perimeter: perimeter,
      center: Vector2(0.0, 0.0),
      createdAt: now,
      updatedAt: now,
    );
    
    return FloorPlan(
      id: 'demo_floor_plan',
      name: 'Photo Floor Plan ${now.day}/${now.month}',
      rooms: [room],
      totalArea: area,
      createdAt: now,
      updatedAt: now,
      source: FloorPlanSource.photoProcessing,
      metadata: {
        'photo_count': photoCount,
        'generation_method': 'demo',
        'note': 'This is a demo floor plan generated from $photoCount photos',
      },
    );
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

}

class GridPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white.withOpacity(0.3)
      ..strokeWidth = 1;

    // Draw grid lines
    const gridSize = 3;
    final stepX = size.width / gridSize;
    final stepY = size.height / gridSize;

    for (int i = 1; i < gridSize; i++) {
      // Vertical lines
      canvas.drawLine(
        Offset(i * stepX, 0),
        Offset(i * stepX, size.height),
        paint,
      );
      
      // Horizontal lines
      canvas.drawLine(
        Offset(0, i * stepY),
        Offset(size.width, i * stepY),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
