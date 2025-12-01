import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:camera/camera.dart';
import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';

class CameraService {
  CameraController? _controller;
  List<CameraDescription> _cameras = [];
  bool _isInitialized = false;
  int _currentCameraIndex = 0;

  bool get isInitialized => _isInitialized;
  CameraController? get controller => _controller;
  List<CameraDescription> get cameras => _cameras;

  Future<bool> initialize() async {
    try {
      debugPrint('🎥 CameraService: Starting initialization...');
      
      // Get available cameras first (permission should already be granted)
      _cameras = await availableCameras();
      debugPrint('🎥 CameraService: Found ${_cameras.length} cameras');
      
      if (_cameras.isEmpty) {
        debugPrint('🎥 CameraService: No cameras available');
        throw Exception('No cameras available');
      }

      // Initialize with back camera (usually index 0)
      debugPrint('🎥 CameraService: Initializing camera $_currentCameraIndex...');
      await _initializeCamera(_currentCameraIndex);
      debugPrint('🎥 CameraService: Camera initialized successfully');
      return true;
    } catch (e) {
      debugPrint('🎥 CameraService: Initialization error: $e');
      return false;
    }
  }

  Future<void> _initializeCamera(int cameraIndex) async {
    if (cameraIndex >= _cameras.length) {
      debugPrint('🎥 CameraService: Invalid camera index $cameraIndex');
      return;
    }

    debugPrint('🎥 CameraService: Disposing old controller...');
    _controller?.dispose();
    _isInitialized = false;

    debugPrint('🎥 CameraService: Creating new controller for camera: ${_cameras[cameraIndex].name}');
    _controller = CameraController(
      _cameras[cameraIndex],
      ResolutionPreset.high,
      enableAudio: false,
      imageFormatGroup: ImageFormatGroup.jpeg,
    );

    debugPrint('🎥 CameraService: Initializing controller...');
    await _controller!.initialize();
    
    if (_controller!.value.isInitialized) {
      _isInitialized = true;
      _currentCameraIndex = cameraIndex;
      debugPrint('🎥 CameraService: Controller initialized successfully');
    } else {
      debugPrint('🎥 CameraService: Controller initialization failed');
      throw Exception('Camera controller initialization failed');
    }
  }

  Future<void> switchCamera() async {
    if (_cameras.length <= 1) return;

    final newIndex = (_currentCameraIndex + 1) % _cameras.length;
    await _initializeCamera(newIndex);
  }

  Future<String?> capturePhoto() async {
    if (!_isInitialized || _controller == null) {
      throw Exception('Camera not initialized');
    }

    try {
      final XFile photo = await _controller!.takePicture();
      return photo.path;
    } catch (e) {
      debugPrint('Photo capture error: $e');
      return null;
    }
  }

  Future<List<String>> captureMultiplePhotos({
    required int count,
    Duration delay = const Duration(milliseconds: 500),
  }) async {
    final List<String> photoPaths = [];

    for (int i = 0; i < count; i++) {
      final photoPath = await capturePhoto();
      if (photoPath != null) {
        photoPaths.add(photoPath);
      }
      
      if (i < count - 1) {
        await Future.delayed(delay);
      }
    }

    return photoPaths;
  }

  Future<String?> captureAndProcessPhoto() async {
    final photoPath = await capturePhoto();
    if (photoPath == null) return null;

    try {
      // Process the image for better analysis
      final File imageFile = File(photoPath);
      final Uint8List imageBytes = await imageFile.readAsBytes();
      final img.Image? image = img.decodeImage(imageBytes);
      
      if (image == null) return photoPath;

      // Apply image enhancements for better processing
      final enhancedImage = _enhanceImageForProcessing(image);
      
      // Save enhanced image
      final directory = await getTemporaryDirectory();
      final enhancedPath = '${directory.path}/enhanced_${DateTime.now().millisecondsSinceEpoch}.jpg';
      final enhancedFile = File(enhancedPath);
      await enhancedFile.writeAsBytes(img.encodeJpg(enhancedImage, quality: 90));
      
      return enhancedPath;
    } catch (e) {
      debugPrint('Image processing error: $e');
      return photoPath; // Return original if processing fails
    }
  }

  img.Image _enhanceImageForProcessing(img.Image image) {
    // Apply image enhancements for better computer vision processing
    var enhanced = image;

    // Adjust contrast and brightness
    enhanced = img.adjustColor(enhanced, 
      contrast: 1.2, 
      brightness: 1.1,
    );

    // Apply slight sharpening
    enhanced = img.convolution(enhanced, 
      filter: [
        0, -1, 0,
        -1, 5, -1,
        0, -1, 0
      ],
      div: 1,
    );

    // Reduce noise
    enhanced = img.gaussianBlur(enhanced, radius: 1);

    return enhanced;
  }

  Future<CaptureSession> startCaptureSession(String sessionName) async {
    final directory = await getApplicationDocumentsDirectory();
    final sessionDir = Directory('${directory.path}/capture_sessions/$sessionName');
    await sessionDir.create(recursive: true);

    return CaptureSession(
      name: sessionName,
      directory: sessionDir,
      startTime: DateTime.now(),
    );
  }

  Future<void> setFlashMode(FlashMode mode) async {
    if (_controller != null && _isInitialized) {
      await _controller!.setFlashMode(mode);
    }
  }

  Future<void> setFocusMode(FocusMode mode) async {
    if (_controller != null && _isInitialized) {
      await _controller!.setFocusMode(mode);
    }
  }

  Future<void> setExposureMode(ExposureMode mode) async {
    if (_controller != null && _isInitialized) {
      await _controller!.setExposureMode(mode);
    }
  }

  Future<void> setZoomLevel(double zoom) async {
    if (_controller != null && _isInitialized) {
      final maxZoom = await _controller!.getMaxZoomLevel();
      final minZoom = await _controller!.getMinZoomLevel();
      final clampedZoom = zoom.clamp(minZoom, maxZoom);
      await _controller!.setZoomLevel(clampedZoom);
    }
  }

  Future<void> focusOnPoint(Offset point) async {
    if (_controller != null && _isInitialized) {
      await _controller!.setFocusPoint(point);
      await _controller!.setExposurePoint(point);
    }
  }

  CameraDescription? get currentCamera {
    if (_cameras.isEmpty || _currentCameraIndex >= _cameras.length) {
      return null;
    }
    return _cameras[_currentCameraIndex];
  }

  bool get hasFlash {
    final camera = currentCamera;
    return camera?.lensDirection == CameraLensDirection.back;
  }

  Future<double> getMaxZoomLevel() async {
    if (_controller != null && _isInitialized) {
      return await _controller!.getMaxZoomLevel();
    }
    return 1.0;
  }

  Future<double> getMinZoomLevel() async {
    if (_controller != null && _isInitialized) {
      return await _controller!.getMinZoomLevel();
    }
    return 1.0;
  }

  void dispose() {
    _controller?.dispose();
    _isInitialized = false;
  }
}

class CaptureSession {
  final String name;
  final Directory directory;
  final DateTime startTime;
  final List<String> capturedPhotos = [];

  CaptureSession({
    required this.name,
    required this.directory,
    required this.startTime,
  });

  Future<String> addPhoto(String photoPath) async {
    final fileName = 'photo_${capturedPhotos.length + 1}_${DateTime.now().millisecondsSinceEpoch}.jpg';
    final newPath = '${directory.path}/$fileName';
    
    await File(photoPath).copy(newPath);
    capturedPhotos.add(newPath);
    
    return newPath;
  }

  Map<String, dynamic> toJson() {
    return {
      'name': name,
      'directory': directory.path,
      'startTime': startTime.toIso8601String(),
      'capturedPhotos': capturedPhotos,
      'photoCount': capturedPhotos.length,
    };
  }
}
