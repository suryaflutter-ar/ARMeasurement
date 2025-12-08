import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'dart:io';
import '../models/floor_plan.dart';

class FloorPlan3DWidget extends StatefulWidget {
  final FloorPlan floorPlan;
  final String? usdzFilePath;

  const FloorPlan3DWidget({
    super.key,
    required this.floorPlan,
    this.usdzFilePath,
  });

  @override
  State<FloorPlan3DWidget> createState() => _FloorPlan3DWidgetState();
}

class _FloorPlan3DWidgetState extends State<FloorPlan3DWidget> {
  bool _isLoading = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _validateModel();
  }

  @override
  void didUpdateWidget(FloorPlan3DWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.usdzFilePath != oldWidget.usdzFilePath) {
      _validateModel();
    }
  }

  @override
  void dispose() {
    // No ARKit controller to dispose
    super.dispose();
  }

  Future<void> _validateModel() async {
    debugPrint('🏠 3D Viewer: Starting validation...');
    debugPrint('🏠 3D Viewer: USDZ path: ${widget.usdzFilePath}');
    debugPrint('🏠 3D Viewer: Path length: ${widget.usdzFilePath?.length ?? 0}');
    
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    if (widget.usdzFilePath == null || widget.usdzFilePath!.isEmpty) {
      setState(() {
        _errorMessage = 'USDZ file not available for this scan';
        _isLoading = false;
      });
      debugPrint('🏠 3D Viewer: ⚠️ No USDZ file - RoomPlan did not generate 3D model');
      debugPrint('🏠 3D Viewer: This is expected - not all scans produce USDZ files');
      return;
    }

    final file = File(widget.usdzFilePath!);
    debugPrint('🏠 3D Viewer: Checking file existence: ${file.path}');
    debugPrint('🏠 3D Viewer: File parent directory: ${file.parent.path}');
    
    // Check if parent directory exists
    final parentDir = Directory(file.parent.path);
    final parentExists = await parentDir.exists();
    debugPrint('🏠 3D Viewer: Parent directory exists: $parentExists');
    
    if (parentExists) {
      // List files in parent directory for debugging
      final files = await parentDir.list().toList();
      debugPrint('🏠 3D Viewer: Files in directory: ${files.map((f) => f.path.split('/').last).join(', ')}');
    }
    
    // Retry logic for file existence check (file might still be writing)
    bool fileExists = false;
    int retryCount = 0;
    const maxRetries = 5;
    
    while (!fileExists && retryCount < maxRetries) {
      fileExists = await file.exists();
      if (!fileExists) {
        retryCount++;
        debugPrint('🏠 3D Viewer: File not found, retry $retryCount/$maxRetries...');
        await Future.delayed(const Duration(milliseconds: 200));
      }
    }
    
    if (!fileExists) {
      setState(() {
        _errorMessage = 'File not found after $maxRetries retries: ${file.path}';
        _isLoading = false;
      });
      debugPrint('🏠 3D Viewer: ❌ File does not exist after retries: ${file.path}');
      return;
    }

    final fileSize = await file.length();
    debugPrint('🏠 3D Viewer: ✅ File exists, size: $fileSize bytes');
    
    setState(() {
      _isLoading = false;
      _errorMessage = null;
    });
    
    debugPrint('🏠 3D Viewer: ✅ Validation complete, ready to show 3D model');
  }

  @override
  Widget build(BuildContext context) {
    // Use same background color as 2D floor plan
    final backgroundColor = Theme.of(context).brightness == Brightness.dark 
        ? const Color(0xFF1A1A2E) 
        : const Color(0xFFF8F9FA);
    
    if (_isLoading) {
      return Container(
        color: backgroundColor,
        child: const Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              CircularProgressIndicator(),
              SizedBox(height: 16),
              Text(
                'Loading 3D model...',
                style: TextStyle(fontSize: 16),
              ),
            ],
          ),
        ),
      );
    }

    if (_errorMessage != null) {
      return Container(
        color: backgroundColor,
        child: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.view_in_ar_outlined, size: 48, color: Colors.grey.shade400),
              const SizedBox(height: 16),
              Text(
                _errorMessage!,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 14),
              ),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: _validateModel,
                child: const Text('Retry'),
              ),
              if (widget.usdzFilePath != null) ...[
                const SizedBox(height: 8),
                Text(
                  'Path: ${widget.usdzFilePath}',
                  style: TextStyle(fontSize: 10, color: Colors.grey.shade600),
                  textAlign: TextAlign.center,
                ),
              ],
            ],
          ),
        ),
      );
    }

    return _build3DView(backgroundColor);
  }

  Widget _build3DView(Color backgroundColor) {
    return Container(
      color: Colors.white,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Native SceneKit Viewer (same as paint widget)
          // IMPORTANT: Use unique key to force recreation when path changes
          if (Platform.isIOS && widget.usdzFilePath != null)
            UiKitView(
              key: ValueKey('usdz_3d_${widget.floorPlan.id}_${widget.usdzFilePath}'),
              viewType: 'usdz-viewer',
              creationParams: {
                'usdzFilePath': widget.usdzFilePath,
              },
              creationParamsCodec: const StandardMessageCodec(),
            )
          else
            const Center(child: Text('iOS only')),
        ],
      ),
    );
  }
}