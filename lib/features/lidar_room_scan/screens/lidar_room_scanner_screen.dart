import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/lidar_room_scanner_service.dart';

class LiDARRoomScannerScreen extends StatefulWidget {
  const LiDARRoomScannerScreen({super.key});

  @override
  State<LiDARRoomScannerScreen> createState() => _LiDARRoomScannerScreenState();
}

class _LiDARRoomScannerScreenState extends State<LiDARRoomScannerScreen> {
  final LiDARRoomScannerService _scannerService = LiDARRoomScannerService();

  bool _isLiDARAvailable = false;
  bool _isScanning = false;
  bool _isExporting = false;
  bool _isHybridScanning = false;

  RoomStatistics? _statistics;
  StreamSubscription<RoomScanEvent>? _eventSubscription;

  String _statusMessage = 'Initializing...';
  double? _exportProgress;

  @override
  void initState() {
    super.initState();
    _checkLiDARAvailability();
    _setupEventListener();
  }

  @override
  void dispose() {
    _eventSubscription?.cancel();
    super.dispose();
  }

  Future<void> _checkLiDARAvailability() async {
    debugPrint('🔍 LiDARRoomScannerScreen: Checking LiDAR availability...');
    try {
      final available = await _scannerService.checkLiDARAvailability();
      debugPrint('🔍 LiDARRoomScannerScreen: LiDAR availability result: $available');
      setState(() {
        _isLiDARAvailable = available;
        _statusMessage = available
            ? 'Ready to scan'
            : 'LiDAR not available on this device';
      });
    } catch (e, stackTrace) {
      debugPrint('❌ LiDARRoomScannerScreen: Error checking LiDAR: $e');
      debugPrint('❌ Stack trace: $stackTrace');
      setState(() {
        _isLiDARAvailable = false;
        _statusMessage = 'Error checking LiDAR availability: $e';
      });
    }
  }

  void _setupEventListener() {
    _eventSubscription = _scannerService.events.listen((event) {
      debugPrint('📡 Received event: ${event.type}');
      switch (event.type) {
        case 'scanStarted':
          setState(() {
            _isScanning = true;
            _statusMessage = 'Scanning started';
          });
          break;

        case 'scanStopped':
          setState(() {
            _isScanning = false;
            _statusMessage = 'Scanning stopped';
          });
          // Update statistics after stopping to show export button
          _updateStatistics();
          break;

        case 'meshUpdate':
          _updateStatistics();
          break;

        case 'exportStarted':
          setState(() {
            _isExporting = true;
            _exportProgress = null; // show indeterminate progress bar until we get updates
            _statusMessage = 'Exporting mesh...';
          });
          break;

        case 'exportProgress':
          setState(() {
            _exportProgress = (event.data['progress'] as num?)?.toDouble() ?? 0.0;
            _statusMessage = event.data['stage'] as String? ?? 'Exporting...';
          });
          break;

        case 'exportCompleted':
          setState(() {
            _isExporting = false;
            _exportProgress = 1.0;
            _statusMessage = 'Export completed';
          });
          _showExportSuccessDialog(event.data['path'] as String);
          break;

        case 'error':
          _showErrorDialog(event.data['message'] as String);
          break;
      }
    });
  }

  Future<void> _updateStatistics() async {
    final stats = await _scannerService.getRoomStatistics();
    if (stats != null) {
      debugPrint('📊 Statistics updated: ${stats.totalVertices} vertices, ${stats.totalFaces} faces');
      setState(() {
        _statistics = stats;
      });
    } else {
      debugPrint('⚠️ Failed to get statistics');
    }
  }

  Future<void> _startScan() async {
    final success = await _scannerService.startRoomScan();
    if (success) {
      setState(() {
        _isScanning = true;
      });
    }
  }

  Future<void> _stopScan() async {
    await _scannerService.stopRoomScan();
    setState(() {
      _isScanning = false;
    });
  }

  Future<void> _clearScan() async {
    await _scannerService.clearRoomScan();
    setState(() {
      _statistics = null;
    });
  }

  Future<void> _exportMesh(String format) async {
    setState(() {
      _isExporting = true;
    });

    final path = await _scannerService.exportRoomMesh(
      format: format,
      includeTexture: true,
    );

    setState(() {
      _isExporting = false;
    });

    if (path != null) {
      _showExportSuccessDialog(path);
    } else {
      _showErrorDialog('Export failed');
    }
  }

  Future<void> _exportHybridScan() async {
    setState(() {
      _isExporting = true;
      _exportProgress = null; // indeterminate
      _statusMessage = 'Exporting hybrid scan...';
    });

    final path = await _scannerService.exportHybridScan();

    setState(() {
      _isExporting = false;
      _exportProgress = 1.0;
      _statusMessage = path != null ? 'Hybrid export completed' : 'Hybrid export failed';
    });

    if (path != null) {
      _showExportSuccessDialog(path);
    } else {
      _showErrorDialog('Hybrid export failed');
    }
  }

  Future<void> _startHybridScan() async {
    final ok = await _scannerService.startHybridScan();
    if (ok) {
      setState(() {
        _isHybridScanning = true;
        _statusMessage = 'Hybrid scanning...';
      });
    } else {
      _showErrorDialog('Failed to start hybrid scan');
    }
  }

  Future<void> _stopHybridScan() async {
    await _scannerService.stopHybridScan();
    setState(() {
      _isHybridScanning = false;
      _statusMessage = 'Hybrid scan stopped';
    });
  }

  void _showExportSuccessDialog(String path) {
    // Extract filename from path
    final fileName = path.split('/').last;
    final format = fileName.split('.').last.toUpperCase();
    
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('✅ Export Successful'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'File: $fileName',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              Text('Format: $format'),
              const SizedBox(height: 16),
              const Text(
                '📍 Where to find it:',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              const Text(
                '1. Open the Files app on your iPhone',
                style: TextStyle(fontSize: 12),
              ),
              const Text(
                '2. Go to "On My iPhone" → Your App Name',
                style: TextStyle(fontSize: 12),
              ),
              const Text(
                '3. Find your exported file',
                style: TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 8),
              Text(
                'Full path:\n$path',
                style: const TextStyle(fontSize: 10, color: Colors.grey),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  void _showErrorDialog(String message) {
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('LiDAR Room Scanner'),
        actions: [
          if (_isScanning)
            IconButton(
              icon: const Icon(Icons.delete),
              onPressed: _clearScan,
              tooltip: 'Clear scan',
            ),
        ],
      ),
      body: Column(
        children: [
          // ARView
          Expanded(
            flex: 2,
            child: Container(
              color: Colors.black,
              child: const Center(
                child: UiKitView(
                  viewType: 'ar_measurement/lidar_ar_view',
                ),
              ),
            ),
          ),

          // Statistics Panel
          Expanded(
            flex: 1,
            child: Container(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  // Status
                  Text(
                    _statusMessage,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 16),

                  // Export progress
                  if (_isExporting)
                    LinearProgressIndicator(value: _exportProgress),

                  if (_statistics != null) ...[
                    const SizedBox(height: 16),
                    _buildStatisticsGrid(),
                  ],
                ],
              ),
            ),
          ),

          // Controls
          Container(
            padding: const EdgeInsets.all(16),
            child: _buildControls(),
          ),
        ],
      ),
    );
  }

  Widget _buildStatisticsGrid() {
    return GridView.count(
      shrinkWrap: true,
      crossAxisCount: 2,
      childAspectRatio: 3,
      mainAxisSpacing: 8,
      crossAxisSpacing: 8,
      children: [
        _buildStatCard('Vertices', _statistics!.totalVertices.toString()),
        _buildStatCard('Faces', _statistics!.totalFaces.toString()),
        _buildStatCard('Meshes', _statistics!.meshCount.toString()),
        _buildStatCard('Frames', _statistics!.capturedFrames.toString()),
        if (_statistics!.roomBounds != null) ...[
          _buildStatCard(
            'Width',
            '${_statistics!.roomBounds!.width.toStringAsFixed(2)}m',
          ),
          _buildStatCard(
            'Height',
            '${_statistics!.roomBounds!.height.toStringAsFixed(2)}m',
          ),
        ],
      ],
    );
  }

  Widget _buildStatCard(String label, String value) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(8.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              value,
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
              ),
            ),
            Text(
              label,
              style: const TextStyle(fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildControls() {
    if (!_isLiDARAvailable) {
      return const Text('LiDAR not available');
    }

    if (_isScanning) {
      // Normal mesh scan active: only allow stopping the room scan.
      return Row(
        children: [
          Expanded(
            child: ElevatedButton.icon(
              onPressed: _stopScan,
              icon: const Icon(Icons.stop),
              label: const Text('Stop Scan'),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.red,
              ),
            ),
          ),
        ],
      );
    }

    if (_isHybridScanning) {
      // Hybrid scan active without mesh scan.
      return Row(
        children: [
          Expanded(
            child: ElevatedButton.icon(
              onPressed: _stopHybridScan,
              icon: const Icon(Icons.stop_circle_outlined),
              label: const Text('Stop Hybrid'),
            ),
          ),
        ],
      );
    }

    // Neither scan is running.
    if ((_statistics != null && _statistics!.totalVertices > 0) ||
        (!_isScanning && _statistics != null)) {
      // We have mesh stats: show Resume + Export, plus Hybrid controls.
      return Column(
        children: [
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: _startScan,
                  icon: const Icon(Icons.play_arrow),
                  label: const Text('Resume'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: () {
                    debugPrint('📤 Export button pressed');
                    _showExportDialog();
                  },
                  icon: const Icon(Icons.save),
                  label: const Text('Export'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: ElevatedButton(
                  onPressed: _startHybridScan,
                  child: const Text('Start Hybrid'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ElevatedButton(
                  onPressed: () async {
                    await _exportHybridScan();
                  },
                  child: const Text('Export Hybrid'),
                ),
              ),
            ],
          ),
        ],
      );
    }

    return Column(
      children: [
        ElevatedButton.icon(
          onPressed: _startScan,
          icon: const Icon(Icons.play_arrow),
          label: const Text('Start Scan'),
          style: ElevatedButton.styleFrom(
            minimumSize: const Size(double.infinity, 50),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: ElevatedButton(
                onPressed: _startHybridScan,
                child: const Text('Start Hybrid'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: ElevatedButton(
                onPressed: () async {
                    await _exportHybridScan();
                },
                child: const Text('Export Hybrid'),
              ),
            ),
          ],
        ),
      ],
    );
  }

  void _showExportDialog() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Export Format'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: const Text('USDZ'),
              subtitle: const Text('Best for iOS/AR'),
              onTap: () {
                Navigator.pop(context);
                _exportMesh('usdz');
              },
            ),
            ListTile(
              title: const Text('OBJ'),
              subtitle: const Text('Universal format'),
              onTap: () {
                Navigator.pop(context);
                _exportMesh('obj');
              },
            ),
            ListTile(
              title: const Text('PLY'),
              subtitle: const Text('Point cloud format'),
              onTap: () {
                Navigator.pop(context);
                _exportMesh('ply');
              },
            ),
            const Divider(),
            ListTile(
              title: const Text('Photogrammetry ZIP'),
              subtitle: const Text('Photos + manifest for Mac/server'),
              onTap: () {
                Navigator.pop(context);
                _exportMesh('photogrammetry');
              },
            ),
          ],
        ),
      ),
    );
  }
}

