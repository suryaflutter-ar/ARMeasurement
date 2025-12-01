import 'dart:async';
import 'package:flutter/material.dart';
import '../services/lidar_room_scanner_service.dart';
import 'process_screen.dart';

enum ScanMode {
  photogrammetry,  // Show only Start Scan button
  metalTSDF,       // Show only Hybrid Start/Stop/Export buttons
}

class LiDARRoomScannerScreen extends StatefulWidget {
  final ScanMode? scanMode;
  
  const LiDARRoomScannerScreen({super.key, this.scanMode});

  @override
  State<LiDARRoomScannerScreen> createState() => _LiDARRoomScannerScreenState();
}

class _LiDARRoomScannerScreenState extends State<LiDARRoomScannerScreen> {
  final LiDARRoomScannerService _scannerService = LiDARRoomScannerService();

  bool _isLiDARAvailable = false;
  bool _isScanning = false;
  bool _isExporting = false;
  bool _isHybridScanning = false;
  bool _hasHybridScanData = false; // Track if hybrid scan has data to export

  RoomStatistics? _statistics;
  StreamSubscription<RoomScanEvent>? _eventSubscription;

  String _statusMessage = 'Initializing...';
  double? _exportProgress;
  String? _exportStage; // Current export stage (texture, mesh, zip)
  DateTime? _exportCompletedTime; // Track when export completed to suppress errors

  @override
  void initState() {
    super.initState();
    _checkLiDARAvailability();
    _setupEventListener();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Ensure AR session is active when screen becomes visible
    // This helps if user returns to this screen after export
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_isScanning && !_isHybridScanning && !_isExporting) {
        // Reset any stale state
        _updateStatistics();
      }
    });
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
          if (mounted) {
            setState(() {
              _isScanning = false;
              _statusMessage = 'Scanning stopped';
            });
            // Update statistics after stopping to show export button (non-blocking)
            _updateStatistics();
          }
          break;

        case 'meshUpdate':
          // Don't update statistics if we just exported (to keep export button hidden)
          if (!_isExporting && _statistics != null) {
            _updateStatistics();
          }
          break;

        case 'exportStarted':
          if (mounted) {
            setState(() {
              _isExporting = true;
              _exportProgress = 0.0; // Start at 0% to show progress indicator
              _statusMessage = 'Starting export...';
              _exportStage = 'Starting export...';
            });
          }
          break;

        case 'exportProgress':
          final progress = (event.data['progress'] as num?)?.toDouble() ?? 0.0;
          final stage = event.data['stage'] as String? ?? 'Exporting...';
          
          // Filter out zip-related messages
          if (stage.toLowerCase().contains('zip')) {
            debugPrint('📦 Skipping zip stage message: $stage');
            return;
          }
          
          setState(() {
            _exportProgress = progress;
            _exportStage = stage;
            _statusMessage = stage;
          });
          
          // Add a small delay to ensure each stage message is visible
          // This helps users see stage transitions (texture -> mesh)
          if (stage.isNotEmpty && stage != _statusMessage) {
            debugPrint('📊 Export stage: $stage (${(progress * 100).toInt()}%)');
          }
          break;

        case 'exportCompleted':
          _exportCompletedTime = DateTime.now(); // Track completion time
          final path = event.data['path'] as String? ?? '';
          
          // Clear scan data on native side to reset for next scan
          _scannerService.clearRoomScan();
          
          // Hide export overlay and navigate to process screen after a brief delay
          // This ensures camera view stays visible during transition
          if (mounted) {
            setState(() {
              _isExporting = false;
              _isScanning = false;
              _isHybridScanning = false;
              _hasHybridScanData = false; // Clear hybrid scan data flag
              _exportStage = null;
              // Clear statistics to hide export button and allow new scan
              _statistics = null;
            });
            
            // Small delay to ensure UI updates before navigation
            Future.delayed(const Duration(milliseconds: 300), () {
              if (mounted) {
                Navigator.of(context).pushReplacement(
                  MaterialPageRoute(
                    builder: (context) => ProcessScreen(exportPath: path),
                  ),
                );
              }
            });
          }
          break;

        case 'error':
          final errorMessage = event.data['message'] as String? ?? 'Unknown error';
          
          // Ignore world tracking errors when not actively scanning
          // These can occur after export when the AR session is still running but not being used
          if (errorMessage.contains('World tracking failed')) {
            if (!_isScanning && !_isHybridScanning) {
              debugPrint('⚠️ Ignoring world tracking error after scan completion: $errorMessage');
              return; // Don't show error dialog
            }
            // Also ignore if export just completed (within 5 seconds)
            if (_exportCompletedTime != null) {
              final secondsSinceExport = DateTime.now().difference(_exportCompletedTime!).inSeconds;
              if (secondsSinceExport < 5) {
                debugPrint('⚠️ Ignoring world tracking error shortly after export: $errorMessage');
                return; // Don't show error dialog
              }
            }
          }
          
          // Also ignore errors during export (they might be false positives)
          if (_isExporting) {
            debugPrint('⚠️ Ignoring error during export: $errorMessage');
            return; // Don't show error dialog during export
          }
          
          _showErrorDialog(errorMessage);
          break;
      }
    });
  }

  Future<void> _updateStatistics() async {
    // Run statistics update in background to avoid blocking UI
    try {
      final stats = await _scannerService.getRoomStatistics();
      if (mounted && stats != null) {
        debugPrint('📊 Statistics updated: ${stats.totalVertices} vertices, ${stats.totalFaces} faces');
        setState(() {
          _statistics = stats;
        });
      } else if (mounted) {
        debugPrint('⚠️ Failed to get statistics');
      }
    } catch (e) {
      debugPrint('⚠️ Error updating statistics: $e');
    }
  }

  Future<void> _startScan() async {
    // Ensure we're not in any conflicting state
    if (_isExporting) {
      debugPrint('⚠️ Cannot start scan while exporting');
      return;
    }
    
    // Clear any existing scan state on native side before starting new scan
    // This prevents "ALREADY_SCANNING" errors
    try {
      await _scannerService.clearRoomScan();
      debugPrint('🧹 Cleared previous scan state');
    } catch (e) {
      debugPrint('⚠️ Error clearing scan (may not be needed): $e');
    }
    
    // Small delay to ensure clear completes
    await Future.delayed(const Duration(milliseconds: 100));
    
    final success = await _scannerService.startRoomScan();
    if (success && mounted) {
      setState(() {
        _isScanning = true;
        _isHybridScanning = false;
      });
    } else if (mounted) {
      debugPrint('⚠️ Failed to start scan');
    }
  }

  Future<void> _stopScan() async {
    // Update UI immediately to prevent freezing
    setState(() {
      _isScanning = false;
    });
    
    // Stop scan in background without blocking UI
    // The mesh data is preserved on the native side
    _scannerService.stopRoomScan().then((_) {
      // Update statistics after stop completes to ensure mesh is safe
      _updateStatistics();
    }).catchError((error) {
      debugPrint('Error stopping scan: $error');
      // Still update statistics even if stop had an error
      _updateStatistics();
    });
  }

  Future<void> _clearScan() async {
    await _scannerService.clearRoomScan();
    setState(() {
      _statistics = null;
    });
  }

  Future<void> _exportMesh(String format) async {
    // Set initial state - progress will be updated via events
    if (mounted) {
      setState(() {
        _isExporting = true;
        _exportProgress = 0.0; // Start at 0% to show progress indicator
        _statusMessage = 'Starting export...';
        _exportStage = 'Preparing export...';
      });
    }

    // Export will trigger events that update progress
    final path = await _scannerService.exportRoomMesh(
      format: format,
      includeTexture: true,
    );

    // If export completes without events, navigate to process screen
    if (path != null) {
      // Clear scan data on native side to reset for next scan
      await _scannerService.clearRoomScan();
      
      if (mounted) {
        setState(() {
          _isExporting = false;
          _isScanning = false;
          _isHybridScanning = false;
          _hasHybridScanData = false; // Clear hybrid scan data flag
          _exportStage = null;
          // Clear statistics to hide export button and allow new scan
          _statistics = null;
        });
        
        // Small delay to ensure UI updates and camera stays visible before navigation
        Future.delayed(const Duration(milliseconds: 300), () {
          if (mounted) {
            Navigator.of(context).pushReplacement(
              MaterialPageRoute(
                builder: (context) => ProcessScreen(exportPath: path),
              ),
            );
          }
        });
      }
    } else if (mounted) {
      setState(() {
        _exportProgress = 0.0;
        _exportStage = 'Export failed';
        _statusMessage = 'Export failed';
      });
      
      // Hide after showing error message
      Future.delayed(const Duration(seconds: 2), () {
        if (mounted) {
          setState(() {
            _isExporting = false;
            _exportStage = null;
            // Also clear statistics on error to hide export button
            _statistics = null;
          });
        }
      });
    }
    // Otherwise, events will handle the completion
  }

  Future<void> _exportHybridScan() async {
    // Set initial state - progress will be updated via events
    if (mounted) {
      setState(() {
        _isExporting = true;
        _exportProgress = 0.0; // Start at 0% to show progress indicator
        _statusMessage = 'Starting hybrid export...';
        _exportStage = 'Preparing hybrid export...';
      });
    }

    // Export will trigger events that update progress
    final path = await _scannerService.exportHybridScan();

    // If export completes without events, navigate to process screen
    if (path != null) {
      // Clear scan data on native side to reset for next scan
      await _scannerService.clearRoomScan();
      
      if (mounted) {
        setState(() {
          _isExporting = false;
          _isScanning = false;
          _isHybridScanning = false;
          _hasHybridScanData = false; // Clear hybrid scan data flag
          _exportStage = null;
          // Clear statistics to hide export button and allow new scan
          _statistics = null;
        });
        
        // Small delay to ensure UI updates and camera stays visible before navigation
        Future.delayed(const Duration(milliseconds: 300), () {
          if (mounted) {
            Navigator.of(context).pushReplacement(
              MaterialPageRoute(
                builder: (context) => ProcessScreen(exportPath: path),
              ),
            );
          }
        });
      }
    } else if (mounted) {
      setState(() {
        _exportProgress = 0.0;
        _exportStage = 'Hybrid export failed';
        _statusMessage = 'Hybrid export failed';
      });
      
      // Hide after showing error message
      Future.delayed(const Duration(seconds: 2), () {
        if (mounted) {
          setState(() {
            _isExporting = false;
            _exportStage = null;
          });
        }
      });
    }
    // Otherwise, events will handle the completion
  }

  Future<void> _startHybridScan() async {
    // Ensure we're not in any conflicting state
    if (_isExporting) {
      debugPrint('⚠️ Cannot start hybrid scan while exporting');
      return;
    }
    
    // Clear any existing scan state on native side before starting new scan
    // This prevents "ALREADY_SCANNING" errors
    try {
      await _scannerService.clearRoomScan();
      debugPrint('🧹 Cleared previous scan state');
    } catch (e) {
      debugPrint('⚠️ Error clearing scan (may not be needed): $e');
    }
    
    // Small delay to ensure clear completes
    await Future.delayed(const Duration(milliseconds: 100));
    
    final ok = await _scannerService.startHybridScan();
    if (ok && mounted) {
      setState(() {
        _isHybridScanning = true;
        _isScanning = false;
        _statusMessage = 'Hybrid scanning...';
      });
    } else if (mounted) {
      _showErrorDialog('Failed to start hybrid scan');
    }
  }

  Future<void> _stopHybridScan() async {
    // Update UI immediately to prevent freezing
    setState(() {
      _isHybridScanning = false;
      _hasHybridScanData = true; // Mark that we have hybrid scan data to export
      _statusMessage = 'Hybrid scan stopped';
    });
    
    // Stop hybrid scan in background without blocking UI
    // The mesh data is preserved on the native side
    _scannerService.stopHybridScan().then((_) {
      // Update statistics after stop completes (if available)
      _updateStatistics();
    }).catchError((error) {
      debugPrint('Error stopping hybrid scan: $error');
      // Still update statistics even if stop had an error
      _updateStatistics();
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
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          // Full screen ARView - must be first to ensure proper rendering
          const Positioned.fill(
            child: UiKitView(
              viewType: 'ar_measurement/lidar_ar_view',
            ),
          ),
          // Export progress indicator (centered on camera view) - overlay on top
          if (_isExporting)
            Positioned.fill(
              child: IgnorePointer(
                ignoring: false,
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Stage message
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.6),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          _exportStage ?? 'Preparing export...',
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ),
                      const SizedBox(height: 16),
                      // Progress loader and percentage in Row
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.6),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            SizedBox(
                              width: 24,
                              height: 24,
                              child: _exportProgress != null
                                  ? CircularProgressIndicator(
                                      value: _exportProgress,
                                      strokeWidth: 3,
                                      color: Colors.white,
                                      backgroundColor: Colors.white.withValues(alpha: 0.3),
                                    )
                                  : const CircularProgressIndicator(
                                      strokeWidth: 3,
                                      color: Colors.white,
                                      backgroundColor: Colors.white30,
                                    ),
                            ),
                            const SizedBox(width: 12),
                            Text(
                              _exportProgress != null
                                  ? '${(_exportProgress! * 100).toInt()}%'
                                  : '0%',
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w500,
                                color: Colors.white,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),

          // Overlay controls at bottom - Only Start/Stop/Export buttons
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              child: Container(
                padding: const EdgeInsets.all(16),
                child: _buildControls(),
                // REMOVED WIDGETS (preserved for restoration):
                // - Status message (_statusMessage)
                // - Export progress indicator
                // - Statistics grid (_buildStatisticsGrid())
                // To restore, uncomment the Column below and add back:
                // child: Column(
                //   mainAxisSize: MainAxisSize.min,
                //   children: [
                //     Text(_statusMessage, style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w500)),
                //     SizedBox(height: 12),
                //     if (_isExporting) LinearProgressIndicator(...),
                //     if (_statistics != null) ...[
                //       SizedBox(height: 12),
                //       _buildStatisticsGrid(),
                //       SizedBox(height: 12),
                //     ],
                //     _buildControls(),
                //   ],
                // ),
              ),
            ),
          ),

          // Top bar with close button (left) and export button (right)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              child: Padding(
                padding: EdgeInsets.all(
                  MediaQuery.of(context).size.shortestSide >= 600 ? 20 : 16,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    // Close button on left
                    Container(
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.6),
                        shape: BoxShape.circle,
                      ),
                      child: IconButton(
                        icon: Icon(
                          Icons.close,
                          color: Colors.white,
                          size: MediaQuery.of(context).size.shortestSide >= 600 ? 28 : 24,
                        ),
                        onPressed: () => Navigator.pop(context),
                        padding: EdgeInsets.all(
                          MediaQuery.of(context).size.shortestSide >= 600 ? 12 : 8,
                        ),
                      ),
                    ),
                    // Export button on right (only show if scan data exists)
                    Builder(
                      builder: (context) {
                        final scanMode = widget.scanMode;
                        
                        // For Metal TSDF mode, show export if hybrid scan was stopped and has data
                        if (scanMode == ScanMode.metalTSDF) {
                          if (_isHybridScanning || !_hasHybridScanData) {
                            return const SizedBox.shrink();
                          }
                        } else {
                          // For Photogrammetry mode, show export if scan data exists
                          final hasData = (_statistics != null && _statistics!.totalVertices > 0) ||
                              (!_isScanning && _statistics != null);
                          if (!hasData) {
                            return const SizedBox.shrink();
                          }
                        }
                        
                        final isTablet = MediaQuery.of(context).size.shortestSide >= 600;
                        
                        return TextButton(
                          onPressed: () {
                            debugPrint('📤 Export button pressed');
                            if (scanMode == ScanMode.metalTSDF) {
                              _exportHybridScan();
                            } else {
                              // Normal scan - export photogrammetry zip
                              _exportMesh('photogrammetry');
                            }
                          },
                          style: TextButton.styleFrom(
                            backgroundColor: Colors.black,
                            padding: EdgeInsets.symmetric(
                              horizontal: isTablet ? 16 : 12,
                              vertical: isTablet ? 8 : 6,
                            ),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(
                                isTablet ? 8 : 6,
                              ),
                            ),
                          ),
                          child: Text(
                            'Export',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: isTablet ? 14 : 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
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
    return Container(
      padding: const EdgeInsets.all(8.0),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            value,
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: Colors.black,
            ),
          ),
          Text(
            label,
            style: const TextStyle(
              fontSize: 11,
              color: Colors.black87,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildControls() {
    if (!_isLiDARAvailable) {
      return const Text('LiDAR not available');
    }

    final scanMode = widget.scanMode;

    // Photogrammetry mode: Show only Start Scan related buttons
    if (scanMode == ScanMode.photogrammetry) {
      if (_isScanning) {
        return Center(
          child: GestureDetector(
            onTap: _stopScan,
            behavior: HitTestBehavior.opaque,
            child: Container(
              width: 80,
              height: 80,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: Colors.red,
                  width: 3,
                ),
              ),
              child: Center(
                child: Container(
                  width: 50,
                  height: 50,
                  decoration: const BoxDecoration(
                    color: Colors.red,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
            ),
          ),
        );
      }

      // No Export button - use top right button instead
      // Show Start button when no scan data or when scan is stopped

      return Center(
        child: GestureDetector(
          onTap: _startScan,
          behavior: HitTestBehavior.opaque,
          child: Container(
            width: 80,
            height: 80,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: Colors.white,
                width: 3,
              ),
            ),
            child: Center(
              child: Container(
                width: 50,
                height: 50,
                decoration: const BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                ),
              ),
            ),
          ),
        ),
      );
    }

    // Metal TSDF mode: Show only Hybrid Start/Stop buttons as circles (Export in top right)
    if (scanMode == ScanMode.metalTSDF) {
      if (_isHybridScanning) {
        return Center(
          child: GestureDetector(
            onTap: _stopHybridScan,
            behavior: HitTestBehavior.opaque,
            child: Container(
              width: 80,
              height: 80,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: Colors.red,
                  width: 3,
                ),
              ),
              child: Center(
                child: Container(
                  width: 50,
                  height: 50,
                  decoration: const BoxDecoration(
                    color: Colors.red,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
            ),
          ),
        );
      }

      return Center(
        child: GestureDetector(
          onTap: _startHybridScan,
          behavior: HitTestBehavior.opaque,
          child: Container(
            width: 80,
            height: 80,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: Colors.white,
                width: 3,
              ),
            ),
            child: Center(
              child: Container(
                width: 50,
                height: 50,
                decoration: const BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                ),
              ),
            ),
          ),
        ),
      );
    }

    // Default mode: Show all buttons (original behavior)
    if (_isScanning) {
      return Center(
        child: GestureDetector(
          onTap: _stopScan,
          behavior: HitTestBehavior.opaque,
          child: Container(
            width: 80,
            height: 80,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: Colors.red,
                width: 3,
              ),
            ),
            child: Center(
              child: Container(
                width: 50,
                height: 50,
                decoration: const BoxDecoration(
                  color: Colors.red,
                  shape: BoxShape.circle,
                ),
              ),
            ),
          ),
        ),
      );
    }

    if (_isHybridScanning) {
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

    if ((_statistics != null && _statistics!.totalVertices > 0) ||
        (!_isScanning && _statistics != null)) {
      // No Export button - use top right button instead
      // Show Start Hybrid button when scan data exists
      return Center(
        child: ElevatedButton(
          onPressed: _startHybridScan,
          child: const Text('Start Hybrid'),
        ),
      );
    }

    return Center(
      child: GestureDetector(
        onTap: _startScan,
        behavior: HitTestBehavior.opaque,
        child: Container(
          width: 80,
          height: 80,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              color: Colors.white,
              width: 3,
            ),
          ),
          child: Center(
            child: Container(
              width: 50,
              height: 50,
              decoration: const BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
              ),
            ),
          ),
        ),
      ),
    );
  }

}

