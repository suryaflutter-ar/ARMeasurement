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

    // Check if it's a URL - skip file existence check for URLs
    final isUrl = widget.usdzFilePath!.startsWith('http://') || 
                  widget.usdzFilePath!.startsWith('https://');
    
    if (isUrl) {
      debugPrint('🏠 3D Viewer: ✅ URL detected, skipping file existence check: ${widget.usdzFilePath}');
      // For URLs, we'll let the native viewer handle loading
      // If it fails, the native side will handle the error
      setState(() {
        _isLoading = false;
        _errorMessage = null;
      });
      debugPrint('🏠 3D Viewer: ✅ Validation complete, ready to show 3D model from URL');
      return;
    }

    // For local files, check existence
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
      final isUrl = widget.usdzFilePath != null && 
                    (widget.usdzFilePath!.startsWith('http://') || 
                     widget.usdzFilePath!.startsWith('https://'));
      
      return Container(
        color: backgroundColor,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24.0),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  isUrl ? Icons.wifi_off : Icons.view_in_ar_outlined,
                  size: 64,
                  color: Colors.grey.shade400,
                ),
                const SizedBox(height: 24),
                Text(
                  isUrl ? 'Unable to load 3D model' : _errorMessage!,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    color: Colors.grey.shade700,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  isUrl 
                    ? 'Please check your internet connection and try again'
                    : 'The 3D model file could not be found',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 14,
                    color: Colors.grey.shade600,
                  ),
                ),
                const SizedBox(height: 24),
                ElevatedButton.icon(
                  onPressed: _validateModel,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Retry'),
                  style: ElevatedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                  ),
                ),
                if (widget.usdzFilePath != null && !isUrl) ...[
                  const SizedBox(height: 16),
                  Text(
                    'Path: ${widget.usdzFilePath}',
                    style: TextStyle(fontSize: 10, color: Colors.grey.shade500),
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    }

    return _build3DView(backgroundColor);
  }

  Widget _build3DView(Color backgroundColor) {
    // Priority: Use local file if available, otherwise use URL
    final isFilePathUrl = widget.usdzFilePath != null &&
        (widget.usdzFilePath!.startsWith('http://') ||
            widget.usdzFilePath!.startsWith('https://'));
    final hasLocalFile = widget.usdzFilePath != null &&
        widget.usdzFilePath!.isNotEmpty &&
        !isFilePathUrl;

    // Get URL from metadata for fallback
    final usdzUrl = widget.floorPlan.metadata?['usdzUrl'] as String?;
    final effectiveUrl = usdzUrl ?? (isFilePathUrl ? widget.usdzFilePath : null);
    final hasUrl = effectiveUrl != null && effectiveUrl.isNotEmpty;

    debugPrint('🏠 3D View Build: usdzFilePath: ${widget.usdzFilePath}');
    debugPrint('🏠 3D View Build: hasLocalFile: $hasLocalFile');
    debugPrint('🏠 3D View Build: usdzUrl from metadata: $usdzUrl');
    debugPrint('🏠 3D View Build: effectiveUrl: $effectiveUrl');
    debugPrint('🏠 3D View Build: hasUrl: $hasUrl');
    debugPrint('🏠 3D View Build: Will use: ${hasLocalFile ? "LOCAL FILE" : (hasUrl ? "URL" : "NONE")}');

    return Container(
      color: Colors.white,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (Platform.isIOS && (hasLocalFile || hasUrl))
            // Priority: Use local file viewer if available, otherwise URL viewer
            hasLocalFile
                ? UiKitView(
                    key: ValueKey('usdz_3d_${widget.floorPlan.id}_${widget.usdzFilePath}'),
                    viewType: 'usdz-viewer',
                    creationParams: {
                      'usdzFilePath': widget.usdzFilePath,
                    },
                    creationParamsCodec: const StandardMessageCodec(),
                    onPlatformViewCreated: (int viewId) {
                      debugPrint('🏠 3D Viewer: File viewer created with ID: $viewId');
                    },
                  )
                : UiKitView(
                    key: ValueKey('usdz_url_3d_${widget.floorPlan.id}_$effectiveUrl'),
                    viewType: 'usdz-url-viewer',
                    creationParams: {
                      'usdzUrl': effectiveUrl,
                    },
                    creationParamsCodec: const StandardMessageCodec(),
                    onPlatformViewCreated: (int viewId) {
                      debugPrint('🏠 3D Viewer: URL viewer created with ID: $viewId');
                    },
                  )
          else if (!Platform.isIOS)
            Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.view_in_ar_outlined, size: 64, color: Colors.grey.shade400),
                  const SizedBox(height: 16),
                  Text(
                    '3D Viewer is only available on iOS',
                    style: TextStyle(color: Colors.grey.shade600),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}