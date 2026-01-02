import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Widget that displays USDZ models directly from URL using RealityKit
/// No pre-downloading required - loads asynchronously from the server
class UsdzUrlViewerWidget extends StatefulWidget {
  final String? usdzUrl;
  final String? usdzFilePath; // Fallback to local file if URL not available
  final double? zoomFactor;

  const UsdzUrlViewerWidget({
    super.key,
    this.usdzUrl,
    this.usdzFilePath,
    this.zoomFactor,
  });

  @override
  State<UsdzUrlViewerWidget> createState() => _UsdzUrlViewerWidgetState();
}

class _UsdzUrlViewerWidgetState extends State<UsdzUrlViewerWidget> {
  bool _isValidated = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _validate();
  }

  @override
  void didUpdateWidget(UsdzUrlViewerWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.usdzUrl != oldWidget.usdzUrl ||
        widget.usdzFilePath != oldWidget.usdzFilePath) {
      _validate();
    }
  }

  void _validate() {
    setState(() {
      _isValidated = false;
      _errorMessage = null;
    });

    // Check if we have either URL or file path
    final hasUrl = widget.usdzUrl != null && widget.usdzUrl!.isNotEmpty;
    final hasFilePath =
        widget.usdzFilePath != null && widget.usdzFilePath!.isNotEmpty;

    if (!hasUrl && !hasFilePath) {
      setState(() {
        _errorMessage = 'No USDZ source provided';
        _isValidated = true;
      });
      return;
    }

    // If using URL, validation is done - RealityKit handles async loading
    if (hasUrl) {
      debugPrint('🌐 UsdzUrlViewer: Will load from URL: ${widget.usdzUrl}');
      setState(() {
        _isValidated = true;
      });
      return;
    }

    // If using file path, validate file exists
    if (hasFilePath) {
      _validateFilePath();
    }
  }

  Future<void> _validateFilePath() async {
    final file = File(widget.usdzFilePath!);
    final exists = await file.exists();

    setState(() {
      if (exists) {
        debugPrint(
          '📁 UsdzUrlViewer: Will load from file: ${widget.usdzFilePath}',
        );
        _isValidated = true;
      } else {
        _errorMessage = 'File not found';
        _isValidated = true;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_isValidated) {
      return Container(
        color: Colors.grey.shade100,
        child: const Center(
          child: SizedBox(
            width: 24,
            height: 24,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }

    if (_errorMessage != null) {
      return Container(
        color: Colors.grey.shade100,
        child: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.view_in_ar, size: 48, color: Colors.grey.shade400),
              const SizedBox(height: 8),
              Text(
                _errorMessage!,
                style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      );
    }

    if (!Platform.isIOS) {
      return Container(
        color: Colors.grey.shade100,
        child: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.view_in_ar, size: 48, color: Colors.grey.shade400),
              const SizedBox(height: 8),
              Text(
                'iOS only',
                style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
              ),
            ],
          ),
        ),
      );
    }

    // Use URL if available, otherwise use file path
    final params = <String, dynamic>{};

    if (widget.usdzUrl != null && widget.usdzUrl!.isNotEmpty) {
      params['usdzUrl'] = widget.usdzUrl;
    } else if (widget.usdzFilePath != null && widget.usdzFilePath!.isNotEmpty) {
      params['usdzFilePath'] = widget.usdzFilePath;
    }

    if (widget.zoomFactor != null) {
      params['zoomFactor'] = widget.zoomFactor;
    }

    return UiKitView(
      key: ValueKey(
        'usdz_url_${widget.usdzUrl ?? widget.usdzFilePath}_${widget.zoomFactor}',
      ),
      viewType: 'usdz-url-viewer',
      creationParams: params,
      creationParamsCodec: const StandardMessageCodec(),
      onPlatformViewCreated: (int viewId) {
        debugPrint('🌐 UsdzUrlViewer: Platform view created with ID: $viewId');
      },
    );
  }
}
