import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'dart:io';
import '../services/lidar_mesh_scanner_service.dart';

class LiDARMeshScannerScreen extends StatefulWidget {
  const LiDARMeshScannerScreen({super.key});

  @override
  State<LiDARMeshScannerScreen> createState() => _LiDARMeshScannerScreenState();
}

class _LiDARMeshScannerScreenState extends State<LiDARMeshScannerScreen> {
  final LiDARMeshScannerService _lidarService = LiDARMeshScannerService();
  bool _isLiDARAvailable = false;
  bool _isChecking = true;
  String? _lastExportedFile;

  @override
  void initState() {
    super.initState();
    _checkLiDARAvailability();
  }

  Future<void> _checkLiDARAvailability() async {
    final isAvailable = await _lidarService.isLiDARAvailable();
    setState(() {
      _isLiDARAvailable = isAvailable;
      _isChecking = false;
    });
  }

  Future<void> _startScanning() async {
    final started = await _lidarService.startScanning();
    if (!started && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Failed to start scanning')),
      );
    }
  }

  Future<void> _exportMesh(String format) async {
    // Show loading dialog
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => PopScope(
        canPop: false, // Prevent dismissing while exporting
        child: const Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(),
              SizedBox(height: 16),
              Text(
                'Exporting mesh...',
                style: TextStyle(color: Colors.white),
              ),
            ],
          ),
        ),
      ),
    );

    try {
      final filePath = await _lidarService.exportMesh(format);

      if (mounted) {
        Navigator.pop(context); // Close loading dialog
      }

      if (filePath != null && filePath.isNotEmpty) {
        setState(() {
          _lastExportedFile = filePath;
        });

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Mesh exported: ${filePath.split('/').last}'),
              action: SnackBarAction(
                label: 'Share',
                onPressed: () => _shareMesh(filePath),
              ),
              duration: const Duration(seconds: 4),
            ),
          );
        }
      } else {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Export failed. Please scan first.'),
              backgroundColor: Colors.red,
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        Navigator.pop(context); // Close loading dialog
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Export error: $e'),
            backgroundColor: Colors.red,
            duration: const Duration(seconds: 4),
          ),
        );
      }
    }
  }

  Future<void> _shareMesh(String filePath) async {
    final file = File(filePath);
    if (await file.exists()) {
      await Share.shareXFiles(
        [XFile(filePath)],
        text: '3D Mesh Scan',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('LiDAR Mesh Scanner'),
        elevation: 2,
      ),
      body: _isChecking
          ? const Center(child: CircularProgressIndicator())
          : !_isLiDARAvailable
              ? _buildUnsupportedView()
              : _buildScannerView(),
    );
  }

  Widget _buildUnsupportedView() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.warning_amber_rounded,
              size: 80,
              color: Colors.orange[700],
            ),
            const SizedBox(height: 24),
            const Text(
              'LiDAR Not Available',
              style: TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'This device does not support LiDAR mesh scanning.\n\n'
              'Supported devices:\n'
              '• iPhone 12 Pro and later\n'
              '• iPad Pro (4th gen) and later',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 16,
                color: Colors.grey[600],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildScannerView() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildInfoCard(),
          const SizedBox(height: 24),
          _buildScanButton(),
          const SizedBox(height: 32),
          const Text(
            'Export Options',
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 16),
          _buildExportButtons(),
          if (_lastExportedFile != null) ...[
            const SizedBox(height: 24),
            _buildLastExportCard(),
          ],
        ],
      ),
    );
  }

  Widget _buildInfoCard() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.check_circle, color: Colors.green[600]),
                const SizedBox(width: 8),
                const Text(
                  'LiDAR Available',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            const Text(
              'Your device supports high-quality 3D mesh scanning.\n\n'
              'Tips for best results:\n'
              '• Move slowly around the object\n'
              '• Maintain good lighting\n'
              '• Keep 1-3 meters distance\n'
              '• Scan from multiple angles',
              style: TextStyle(fontSize: 14),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildScanButton() {
    return ElevatedButton.icon(
      onPressed: _startScanning,
      icon: const Icon(Icons.camera_alt, size: 28),
      label: const Text(
        'Start 3D Scan',
        style: TextStyle(fontSize: 18),
      ),
      style: ElevatedButton.styleFrom(
        padding: const EdgeInsets.symmetric(vertical: 20),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
      ),
    );
  }

  Widget _buildExportButtons() {
    return Column(
      children: [
        _buildExportButton('OBJ', 'obj', Icons.view_in_ar),
        const SizedBox(height: 12),
        _buildExportButton('PLY', 'ply', Icons.scatter_plot),
        const SizedBox(height: 12),
        _buildExportButton('STL', 'stl', Icons.polyline),
      ],
    );
  }

  Widget _buildExportButton(String label, String format, IconData icon) {
    return OutlinedButton.icon(
      onPressed: () => _exportMesh(format),
      icon: Icon(icon),
      label: Text('Export as $label'),
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(vertical: 16),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
        ),
      ),
    );
  }

  Widget _buildLastExportCard() {
    return Card(
      color: Colors.green[50],
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Last Export',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              _lastExportedFile!.split('/').last,
              style: const TextStyle(fontSize: 14),
            ),
            const SizedBox(height: 12),
            ElevatedButton.icon(
              onPressed: () => _shareMesh(_lastExportedFile!),
              icon: const Icon(Icons.share, size: 20),
              label: const Text('Share File'),
              style: ElevatedButton.styleFrom(
                minimumSize: const Size(double.infinity, 40),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

