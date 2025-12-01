import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

class USDZFileViewer extends StatefulWidget {
  final String usdzFilePath;
  final String fileName;
  
  const USDZFileViewer({
    super.key,
    required this.usdzFilePath,
    required this.fileName,
  });

  @override
  State<USDZFileViewer> createState() => _USDZFileViewerState();
}

class _USDZFileViewerState extends State<USDZFileViewer> {
  late Key _sceneKey;

  @override
  void initState() {
    super.initState();
    _sceneKey = ValueKey(widget.usdzFilePath);
  }

  void _reloadScene() {
    setState(() {
      _sceneKey = ValueKey('${widget.usdzFilePath}_${DateTime.now().millisecondsSinceEpoch}');
    });
  }
    
  Future<void> _shareFile() async {
    final file = File(widget.usdzFilePath);
    if (!file.existsSync()) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('USDZ file not found'),
            backgroundColor: Colors.red,
          ),
        );
      }
      return;
    }

    await Share.shareXFiles([XFile(widget.usdzFilePath)], text: widget.fileName);
  }

  Widget _buildViewer() {
    if (!Platform.isIOS) {
      return _buildMessage(
        title: 'USDZ preview not supported',
        message: 'The USDZ viewer is currently available on iOS only.',
      );
    }

    return UiKitView(
      key: _sceneKey,
      viewType: 'usdz-viewer',
      creationParams: {
        'usdzFilePath': widget.usdzFilePath,
        'fileName': widget.fileName,
      },
      creationParamsCodec: const StandardMessageCodec(),
    );
  }

  Widget _buildMessage({required String title, required String message}) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.info_outline, size: 56, color: Colors.white70),
            const SizedBox(height: 16),
            Text(
              title,
              style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 12),
            Text(
              message,
              style: const TextStyle(color: Colors.white70, fontSize: 16),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final fileExists = File(widget.usdzFilePath).existsSync();

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: Text(widget.fileName.isEmpty ? 'USDZ Viewer' : widget.fileName),
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Reload Model',
            onPressed: _reloadScene,
          ),
          IconButton(
            icon: const Icon(Icons.share),
            tooltip: 'Share USDZ',
            onPressed: _shareFile,
          ),
        ],
      ),
      body: fileExists
          ? Stack(
              fit: StackFit.expand,
        children: [
                _buildViewer(),
                Align(
                  alignment: Alignment.bottomCenter,
            child: Container(
                    margin: const EdgeInsets.all(16),
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.6),
                borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.white12),
              ),
              child: Column(
                      mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                          widget.fileName,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                        const SizedBox(height: 4),
                    Text(
                          widget.usdzFilePath,
                      style: const TextStyle(
                        color: Colors.white70,
                            fontSize: 12,
                            fontFamily: 'monospace',
                      ),
                    ),
                  const SizedBox(height: 8),
                        const Text(
                          'Pinch to zoom • Drag to rotate • Two-finger pan to move',
                          style: TextStyle(color: Colors.white54, fontSize: 12),
                    ),
                      ],
                    ),
                      ),
                    ),
                  ],
            )
          : _buildMessage(
              title: 'USDZ file not found',
              message: widget.usdzFilePath,
      ),
    );
  }
}
