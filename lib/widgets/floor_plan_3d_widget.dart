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

  Future<void> _validateModel() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    if (widget.usdzFilePath == null || widget.usdzFilePath!.isEmpty) {
      setState(() {
        _errorMessage = 'USDZ file not available for this scan';
        _isLoading = false;
      });
      print('🏠 3D Viewer: ⚠️ No USDZ file - RoomPlan did not generate 3D model');
      print('🏠 3D Viewer: This is expected - not all scans produce USDZ files');
      return;
    }

    final file = File(widget.usdzFilePath!);
    if (!await file.exists()) {
      setState(() {
        _errorMessage = 'File not found';
        _isLoading = false;
      });
      return;
    }

    print('🏠 3D: File OK');
    setState(() {
      _isLoading = false;
      _errorMessage = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return Container(
        height: 500,
        color: Colors.grey.shade50,
        child: const Center(
          child: CircularProgressIndicator(),
        ),
      );
    }

    if (_errorMessage != null) {
      return Container(
        height: 500,
        color: Colors.grey.shade50,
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

    return _build3DView();
  }

  Widget _build3DView() {
    print('🏠 3D: Loading USDZ viewer');
    
    return Container(
      height: 500,
    color: Colors.transparent,
      child: Stack(
        children: [
          // Native SceneKit Viewer
          if (Platform.isIOS && widget.usdzFilePath != null)
            UiKitView(
              viewType: 'usdz-viewer',
              creationParams: {'usdzFilePath': widget.usdzFilePath},
              creationParamsCodec: const StandardMessageCodec(),
            )
          else
            const Center(child: Text('iOS only')),
          
        
        ],
      ),
    );
  }
}
