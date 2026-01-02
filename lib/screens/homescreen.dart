import 'dart:async';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shimmer/shimmer.dart';
import '../bloc/app_state_bloc.dart';
import '../bloc/app_state_event.dart';
import '../bloc/upload_bloc.dart';
import '../bloc/upload_event.dart';
import '../bloc/upload_state.dart';
import '../bloc/room_plans_bloc.dart';
import '../bloc/room_plans_event.dart';
import '../bloc/room_plans_state.dart';
import '../models/device_capabilities.dart';
import '../models/floor_plan.dart';
import '../models/room_plan_api_item.dart';
import '../services/roomplan_service.dart';
import '../services/floor_plan_storage_service.dart';
import 'floor_plan_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  bool _shouldLoadModels = false; // Control when to start loading 3D models

  // Store file paths when scan completes to avoid "No active scan" errors
  String? _lastScanJsonPath;
  String? _lastScanUsdzPath;

  // Track if upload dialog is already shown
  bool _uploadDialogShown = false;

  // Track if retry dialog is shown (to prevent race conditions)
  bool _retryDialogShown = false;

  // Scroll controller for pagination
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    // Add scroll listener for pagination
    _scrollController.addListener(_onScroll);

    // Set current screen to home
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<AppStateBloc>().add(const SetCurrentScreen(AppScreen.home));
      // Load room plans from API
      context.read<RoomPlansBloc>().add(const FetchRoomPlans());

      // Start loading 3D models after UI is rendered (prevents initial freeze)
      Future.delayed(const Duration(milliseconds: 300), () {
        if (mounted) {
          setState(() {
            _shouldLoadModels = true;
          });
        }
      });
    });
  }

  void _onScroll() {
    if (_isBottom) {
      context.read<RoomPlansBloc>().add(const LoadMoreRoomPlans());
    }
  }

  bool get _isBottom {
    if (!_scrollController.hasClients) return false;
    final maxScroll = _scrollController.position.maxScrollExtent;
    final currentScroll = _scrollController.offset;
    // Trigger when user is within 200 pixels of the bottom
    return currentScroll >= (maxScroll - 200);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Refresh when returning to home screen
    context.read<RoomPlansBloc>().add(const RefreshRoomPlans());
  }

  @override
  void didUpdateWidget(HomeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Refresh when widget is updated
    context.read<RoomPlansBloc>().add(const RefreshRoomPlans());
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    WidgetsBinding.instance.removeObserver(this);
    // Close any open dialogs
    if (_uploadDialogShown) {
      _uploadDialogShown = false;
    }
    // Clear pending data
    _pendingUploadData = null;
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);

    // Reset RoomPlan state when app goes to background or becomes inactive
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      RoomPlanService.forceReset();
    }
  }

  /// Show upload progress dialog
  void _showUploadDialog() {
    if (_uploadDialogShown || !mounted) return;
    _uploadDialogShown = true;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => const PopScope(
        canPop: false,
        child: Dialog(
          child: Padding(
            padding: EdgeInsets.all(24.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircularProgressIndicator(),
                SizedBox(height: 16),
                Text('Uploading scan...', style: TextStyle(fontSize: 16)),
              ],
            ),
          ),
        ),
      ),
    ).then((_) {
      // Dialog was closed (either by us or system)
      _uploadDialogShown = false;
    });
  }

  /// Close all dialogs safely
  void _closeAllDialogs() {
    if (!mounted) return;

    try {
      // Pop all dialogs until we can't pop anymore
      while (Navigator.of(context, rootNavigator: true).canPop()) {
        Navigator.of(context, rootNavigator: true).pop();
      }
    } catch (e) {
      print('⚠️ Error closing dialogs: $e');
    }
    _uploadDialogShown = false;
    _retryDialogShown = false;
  }

  /// Show retry/cancel dialog on upload failure
  void _showRetryDialog(String errorMessage) {
    if (!mounted || _retryDialogShown) return;
    _retryDialogShown = true;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Colors.red.shade50,
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.cloud_off_rounded,
                color: Colors.red.shade400,
                size: 24,
              ),
            ),
            const SizedBox(width: 12),
            const Expanded(
              child: Text(
                'Upload Failed',
                style: TextStyle(
                  color: Colors.black,
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              errorMessage,
              style: TextStyle(
                color: Colors.grey.shade700,
                fontSize: 14,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Would you like to try again?',
              style: TextStyle(color: Colors.grey.shade600, fontSize: 13),
            ),
          ],
        ),
        actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        actions: [
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () {
                    _retryDialogShown = false;
                    Navigator.of(dialogContext).pop();
                    context.read<UploadBloc>().add(CancelUpload());
                    _pendingUploadData = null;
                  },
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.grey.shade700,
                    side: BorderSide(color: Colors.grey.shade300),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  child: const Text(
                    'Cancel',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: ElevatedButton(
                  onPressed: () {
                    _retryDialogShown = false;
                    Navigator.of(dialogContext).pop();
                    context.read<UploadBloc>().add(RetryUpload());
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.black,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  child: const Text(
                    'Try Again',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return BlocListener<UploadBloc, UploadState>(
      listener: (context, uploadState) {
        if (!mounted) return;

        // Handle upload success
        if (uploadState.isSuccess) {
          _closeAllDialogs();
          context.read<UploadBloc>().add(ResetUploadState());
          _handleUploadSuccess();
        }
        // Handle retry dialog
        else if (uploadState.showRetryDialog && !uploadState.isUploading) {
          _closeAllDialogs();
          _showRetryDialog(uploadState.errorMessage ?? 'Upload failed');
        }
        // Show upload progress dialog
        else if (uploadState.isUploading && !_uploadDialogShown) {
          _showUploadDialog();
        }
      },
      child: Scaffold(
        backgroundColor: const Color(0xFFF5F5F5), // Different white (off-white)
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final screenHeight = constraints.maxHeight;
              // Detect device type (iPad vs iPhone)
              final shortestSide = MediaQuery.of(context).size.shortestSide;
              final isTablet = shortestSide >= 600;

              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Fixed header at top
                  Padding(
                    padding: EdgeInsets.only(
                      left: 24,
                      right: 24,
                      top: isTablet ? 24 : 0,
                      bottom: 16,
                    ),
                    child: _buildHeader(),
                  ),
                  // Description text
                  SizedBox(height: 20),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 100),
                    child: Text(
                      'Point your camera at the room and slowly move around to capture walls, doors, and windows. A 2D floor plan will be generated automatically.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: isTablet ? 14 : 13,
                        color: Colors.grey.shade600,
                        height: 1.4,
                      ),
                    ),
                  ),
                  // Scan Room button centered
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 25,
                    ),
                    child: Center(
                      child: SizedBox(
                        width: isTablet ? 300 : double.infinity,
                        child: ElevatedButton(
                          onPressed: _startQuickScan,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.black,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 16),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: const Text(
                            'Scan Room',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  // Scrollable content
                  Expanded(
                    child: SingleChildScrollView(
                      controller: _scrollController,
                      padding: EdgeInsets.only(
                        left: 24,
                        right: 24,
                        bottom: isTablet ? 24 : 0,
                      ),
                      child: _buildRecentScansSection(
                        screenHeight: screenHeight,
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Row(
      children: [
        // Logo in black color with left margin
        Padding(
          padding: const EdgeInsets.only(right: 12),
          child: ColorFiltered(
            colorFilter: const ColorFilter.mode(Colors.black, BlendMode.srcIn),
            child: Image.asset(
              'assets/icons/logo_home.png',
              width: 50,
              height: 50,
              fit: BoxFit.contain,
            ),
          ),
        ),
        // AR FLOOR PLAN text
        const Text(
          'CA ROOM SCAN',
          style: TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.bold,
            color: Colors.black,
            letterSpacing: 1.2,
          ),
        ),
      ],
    );
  }

  // Removed _buildDeviceCapabilities, _buildCapabilityRow, _buildScanningOptions, and _buildScanButton methods

  void _startQuickScan() async {
    try {
      // Force stop any existing scanning and reset state
      await RoomPlanService.stopScanning();
      RoomPlanService.forceReset();

      // Set measurement mode
      context.read<AppStateBloc>().add(
        const SetMeasurementMode(MeasurementMode.roomPlan),
      );

      // Check if already initialized, if not initialize
      if (!RoomPlanService.isInitialized) {
        final initialized = await RoomPlanService.initialize();
        if (!initialized) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('RoomPlan initialization failed'),
                backgroundColor: Colors.red,
              ),
            );
          }
          return;
        }
      }

      // Start scanning directly
      final scanStarted = await RoomPlanService.startScanning();
      if (!scanStarted) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Failed to start scanning - try again'),
              backgroundColor: Colors.red,
            ),
          );
        }
        return;
      }

      // Listen for scan completion and cancellation
      RoomPlanService.statusStream.listen((status) async {
        debugPrint('🔍 RoomPlan Status: $status');
        if (status.contains('completed') || status.contains('finished')) {
          // Immediately store file paths before any delay or reset
          try {
            _lastScanJsonPath = await RoomPlanService.getJsonFilePath();
            _lastScanUsdzPath = await RoomPlanService.getUsdzFilePath();
            debugPrint(
              '📁 Stored file paths - JSON: $_lastScanJsonPath, USDZ: $_lastScanUsdzPath',
            );
          } catch (e) {
            debugPrint('⚠️ Could not store file paths immediately: $e');
          }

          Future.delayed(const Duration(seconds: 2), () {
            if (mounted) {
              _generateFloorPlanFromRoomPlan();
            }
          });
        } else if (status.contains('cancelled') ||
            status.contains('stopped') ||
            status.contains('failed')) {
          // Handle cancellation - reset state for next scan
          RoomPlanService.forceReset();
          // Clear stored paths
          _lastScanJsonPath = null;
          _lastScanUsdzPath = null;
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Scan cancelled - ready for next scan'),
                backgroundColor: Colors.orange,
              ),
            );
          }
        }
      });
    } catch (e) {
      // Reset state on error
      await RoomPlanService.stopScanning();
      RoomPlanService.forceReset();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error starting scan: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  Future<void> _generateFloorPlanFromRoomPlan() async {
    try {
      // Get file paths - use stored paths first, then try RoomPlan service
      String? jsonPath = _lastScanJsonPath;
      String? usdzPath = _lastScanUsdzPath;

      // If stored paths are not available, try to get from RoomPlan service
      if (jsonPath == null || jsonPath.isEmpty) {
        try {
          jsonPath = await RoomPlanService.getJsonFilePath();
          debugPrint('📁 Got JSON path from RoomPlan service: $jsonPath');
        } catch (e) {
          debugPrint('⚠️ Error getting JSON path from RoomPlan service: $e');
        }
      }

      if (usdzPath == null || usdzPath.isEmpty) {
        try {
          usdzPath = await RoomPlanService.getUsdzFilePath();
          debugPrint('📁 Got USDZ path from RoomPlan service: $usdzPath');
        } catch (e) {
          debugPrint('⚠️ Error getting USDZ path from RoomPlan service: $e');
        }
      }

      // If still no JSON path, check if files exist in documents directory
      if (jsonPath == null || jsonPath.isEmpty) {
        try {
          final docsDir = await getApplicationDocumentsDirectory();
          final roomDataDir = Directory('${docsDir.path}/RoomDataScans');
          if (await roomDataDir.exists()) {
            final files = await roomDataDir.list().toList();
            // Find most recent JSON file
            final jsonFiles = files
                .whereType<File>()
                .where((f) => f.path.endsWith('.json'))
                .toList();
            if (jsonFiles.isNotEmpty) {
              // Sort by modification time, get most recent
              jsonFiles.sort(
                (a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()),
              );
              jsonPath = jsonFiles.first.path;
              debugPrint('📁 Found JSON file in RoomDataScans: $jsonPath');
            }
          }
        } catch (e) {
          debugPrint('⚠️ Error searching for JSON file: $e');
        }
      }

      if (jsonPath == null || jsonPath.isEmpty) {
        throw Exception('No JSON file found from RoomPlan scan');
      }

      // Create ZIP file containing JSON and USDZ files
      final zipPath = await _createZipFile(jsonPath, usdzPath);
      if (zipPath == null) {
        throw Exception('Failed to create ZIP file');
      }

      // Store paths for post-upload handling (projectName will be set from dialog)
      _pendingUploadData = {
        'jsonPath': jsonPath,
        'usdzPath': usdzPath,
        'zipPath': zipPath,
      };

      // Show dialog to ask for room plan name
      if (mounted) {
        await _showRoomPlanNameDialog(zipPath);
      }
    } catch (e) {
      // Show error message
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  // Store pending upload data for post-upload handling
  Map<String, dynamic>? _pendingUploadData;

  Future<void> _showRoomPlanNameDialog(String zipPath) async {
    if (!mounted) return;

    // Show simple loader before opening bottom sheet
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) =>
          const Center(child: CircularProgressIndicator(color: Colors.white)),
    );

    // Small delay to show loader
    await Future.delayed(const Duration(milliseconds: 300));

    if (!mounted) return;

    // Close loader safely
    try {
      Navigator.of(context, rootNavigator: true).pop();
    } catch (e) {
      print('⚠️ Error closing loader: $e');
    }

    // Small delay after closing loader
    await Future.delayed(const Duration(milliseconds: 100));

    if (!mounted) return;

    String? result;

    try {
      result = await showModalBottomSheet<String>(
        context: context,
        isScrollControlled: true,
        isDismissible: true,
        enableDrag: true,
        backgroundColor: Colors.white,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        builder: (BuildContext sheetContext) {
          return _RoomPlanNameBottomSheet(
            onSubmit: (name) => Navigator.of(sheetContext).pop(name),
            onCancel: () => Navigator.of(sheetContext).pop(),
          );
        },
      );
    } catch (e) {
      print('❌ Error showing bottom sheet: $e');
      return;
    }

    // Ensure widget is still mounted before proceeding
    if (!mounted) return;

    // If user submitted a name, proceed with upload
    if (result != null && result.isNotEmpty) {
      // Update pending data with project name
      if (_pendingUploadData != null) {
        _pendingUploadData!['projectName'] = result;
      }

      // Delay to ensure bottom sheet is fully dismissed before showing upload dialog
      await Future.delayed(const Duration(milliseconds: 300));

      if (!mounted) return;

      // Dispatch upload event to Bloc
      print('SURYA 🚀 Starting upload process with name: $result');
      print('SURYA 🚀 ZIP Path: $zipPath');
      context.read<UploadBloc>().add(
        UploadRoomPlan(zipPath: zipPath, projectName: result),
      );
    } else {
      // User cancelled - clear pending data and dismiss
      _pendingUploadData = null;
      print('SURYA ❌ Upload cancelled by user');
    }
  }

  Future<void> _handleUploadSuccess() async {
    if (_pendingUploadData == null || !mounted) return;

    try {
      final jsonPath = _pendingUploadData!['jsonPath'] as String;
      final usdzPath = _pendingUploadData!['usdzPath'] as String?;
      final projectName = _pendingUploadData!['projectName'] as String?;

      if (projectName == null || projectName.isEmpty) {
        throw Exception('Project name is missing');
      }

      print('✅ Upload completed successfully');

      // Get the room data from RoomPlan service
      final room = RoomPlanService.getCurrentRoom();

      if (room == null) {
        throw Exception('No room detected from RoomPlan scan');
      }

      // Create a floor plan with the detected room
      final floorPlan = FloorPlan(
        id: 'roomplan_${DateTime.now().millisecondsSinceEpoch}',
        name: projectName,
        rooms: [room],
        totalArea: room.area,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
        source: FloorPlanSource.roomPlan,
        metadata: {'jsonFilePath': jsonPath, 'usdzFilePath': usdzPath ?? ''},
      );

      // Update app state with the floor plan
      context.read<AppStateBloc>().add(SetCurrentFloorPlan(floorPlan));

      // Save to recent scans storage
      await FloorPlanStorageService.saveFloorPlan(
        floorPlan,
        jsonFilePath: jsonPath,
        usdzFilePath: usdzPath ?? '',
      );

      // Clear pending data before navigation
      _pendingUploadData = null;

      // Navigate to floor plan screen immediately
      // Don't wait for refresh - let it happen in background
      if (mounted) {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) => const FloorPlanScreen(),
            settings: const RouteSettings(name: '/floor-plan'),
          ),
        ).then((_) {
          // Refresh room plans when returning from floor plan screen
          // Give server time to process the upload (2-3 seconds delay)
          Future.delayed(const Duration(seconds: 2), () {
            if (mounted) {
              context.read<RoomPlansBloc>().add(const RefreshRoomPlans());
            }
          });
        });

        // Also refresh in background after a delay to give server time to process
        // This ensures the new room plan appears in the list
        Future.delayed(const Duration(seconds: 3), () {
          if (mounted) {
            context.read<RoomPlansBloc>().add(const RefreshRoomPlans());
          }
        });
      }
    } catch (e, stackTrace) {
      print('❌ Error in _handleUploadSuccess: $e');
      print('❌ Stack trace: $stackTrace');
      if (mounted) {
        // Close any open dialogs
        try {
          if (Navigator.of(context, rootNavigator: true).canPop()) {
            Navigator.of(context, rootNavigator: true).pop();
          }
        } catch (_) {}

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error processing upload: $e'),
            backgroundColor: Colors.red,
            duration: const Duration(seconds: 4),
          ),
        );
      }
      // Clear pending data on error
      _pendingUploadData = null;
    }
  }

  Future<String?> _createZipFile(String? jsonPath, String? usdzPath) async {
    try {
      final archive = Archive();

      // Add JSON file if available
      if (jsonPath != null && jsonPath.isNotEmpty) {
        final jsonFile = File(jsonPath);
        if (await jsonFile.exists()) {
          final jsonBytes = await jsonFile.readAsBytes();
          final jsonArchiveFile = ArchiveFile(
            'floorplan.json',
            jsonBytes.length,
            jsonBytes,
          );
          archive.addFile(jsonArchiveFile);
        }
      }

      // Add USDZ file if available
      if (usdzPath != null && usdzPath.isNotEmpty) {
        final usdzFile = File(usdzPath);
        if (await usdzFile.exists()) {
          final usdzBytes = await usdzFile.readAsBytes();
          final usdzArchiveFile = ArchiveFile(
            'model.usdz',
            usdzBytes.length,
            usdzBytes,
          );
          archive.addFile(usdzArchiveFile);
        }
      }

      // Create ZIP file
      final zipEncoder = ZipEncoder();
      final zipBytes = zipEncoder.encode(archive);

      if (zipBytes == null) {
        return null;
      }

      // Save ZIP to Documents directory (not cache - more reliable for upload)
      final docsDir = await getApplicationDocumentsDirectory();
      final timestamp = DateTime.now().millisecondsSinceEpoch;
      final zipPath = '${docsDir.path}/roomplan_$timestamp.zip';
      final zipFile = File(zipPath);
      await zipFile.writeAsBytes(zipBytes);

      return zipPath;
    } catch (e) {
      debugPrint('Error creating ZIP file: $e');
      return null;
    }
  }

  Widget _buildRecentScansSection({double? screenHeight}) {
    // Calculate crossAxisCount based on screen size (responsive for iPad/iPhone)
    final shortestSide = MediaQuery.of(context).size.shortestSide;
    final isTablet = shortestSide >= 600;
    final crossAxisCount = isTablet ? 3 : 2;

    return BlocBuilder<RoomPlansBloc, RoomPlansState>(
      builder: (context, state) {
        // Show shimmer loading
        if (state.isLoading) {
          return _buildShimmerGrid(crossAxisCount);
        }

        // Show error state
        if (state.errorMessage != null) {
          return Card(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.wifi_off, size: 64, color: Colors.grey.shade400),
                  const SizedBox(height: 16),
                  Text(
                    'Unable to load room plans',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                      color: Colors.grey.shade700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    state.errorMessage!,
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 14, color: Colors.grey.shade600),
                  ),
                  const SizedBox(height: 24),
                  ElevatedButton.icon(
                    onPressed: () {
                      context.read<RoomPlansBloc>().add(const FetchRoomPlans());
                    },
                    icon: const Icon(Icons.refresh),
                    label: const Text('Retry'),
                    style: ElevatedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 24,
                        vertical: 12,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        }

        // Show empty state
        if (state.roomPlans.isEmpty) {
          // Calculate available height for centering
          final headerHeight = 80.0;
          final topPadding = 24.0;
          final headerSpacing = 32.0;
          final bottomPadding = 24.0;
          final availableHeight =
              (screenHeight ?? MediaQuery.of(context).size.height) -
              headerHeight -
              topPadding -
              headerSpacing -
              bottomPadding;

          return SizedBox(
            height: availableHeight > 0 ? availableHeight : 400,
            width: double.infinity,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: isTablet ? 120 : 100,
                      height: isTablet ? 120 : 100,
                      decoration: BoxDecoration(
                        color: Colors.grey.shade100,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.home,
                        size: isTablet ? 64 : 56,
                        color: Colors.grey.shade400,
                      ),
                    ),
                    Text(
                      'No Floor Plans Yet',
                      style: TextStyle(
                        fontSize: isTablet ? 20 : 18,
                        fontWeight: FontWeight.w600,
                        color: Colors.grey.shade700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Tap "Scan Room" to start your first scan',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: isTablet ? 14 : 13,
                        color: Colors.grey.shade500,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }

        // Show grid of room plans with bottom loader
        return Column(
          children: [
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: crossAxisCount,
                crossAxisSpacing: 12,
                mainAxisSpacing: 12,
                childAspectRatio: 0.85,
              ),
              itemCount: state.roomPlans.length,
              itemBuilder: (context, index) {
                final plan = state.roomPlans[index];
                final delayMs = _shouldLoadModels ? (100 + (index * 100)) : 999999;
                return _buildApiRoomPlanCard(plan, loadDelay: delayMs);
              },
            ),
            // Bottom loader for pagination
            if (state.isLoadingMore)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Center(
                  child: SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.5,
                      valueColor: AlwaysStoppedAnimation<Color>(Colors.black),
                    ),
                  ),
                ),
              ),
            // End of list indicator
            if (state.hasReachedMax && state.roomPlans.length >= state.limit)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Center(
                  child: Text(
                    'No more floor plans',
                    style: TextStyle(
                      color: Colors.grey.shade500,
                      fontSize: 13,
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _buildShimmerGrid(int crossAxisCount) {
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: crossAxisCount,
        crossAxisSpacing: 12,
        mainAxisSpacing: 12,
        childAspectRatio: 0.85,
      ),
      itemCount: 6, // Show 6 shimmer placeholders
      itemBuilder: (context, index) {
        return _buildShimmerCard();
      },
    );
  }

  Widget _buildShimmerCard() {
    return Card(
      color: Colors.white,
      elevation: 0.1,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Shimmer.fromColors(
        baseColor: Colors.grey.shade300,
        highlightColor: Colors.grey.shade100,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.center,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              // 3D Preview placeholder
              Expanded(
                child: Container(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              // Bottom row placeholder
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    width: 80,
                    height: 16,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                  Container(
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildApiRoomPlanCard(RoomPlanApiItem plan, {int loadDelay = 0}) {
    return Card(
      color: Colors.white.withValues(alpha: 0.9),
      elevation: 0.1,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: InkWell(
        onTap: () => _loadAndViewApiFloorPlan(plan),
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.center,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              // 3D Model Preview in center
              Expanded(
                child: Center(
                  child: SizedBox(
                    width: double.infinity,
                    child: IgnorePointer(
                      child: _build3DPreviewFromUrl(plan, loadDelay: loadDelay),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.home, size: 16, color: Colors.grey.shade600),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            plan.projectName,
                            style: TextStyle(
                              fontSize: 14,
                              color: Colors.grey.shade600,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                  PopupMenuButton<String>(
                    color: Colors.white,
                    onSelected: (value) {
                      if (value == 'view') {
                        _loadAndViewApiFloorPlan(plan);
                      } else if (value == 'delete') {
                        _deleteApiFloorPlan(plan.id);
                      }
                    },
                    itemBuilder: (context) => [
                      const PopupMenuItem(
                        value: 'view',
                        child: Row(
                          children: [
                            Icon(Icons.visibility, size: 16),
                            SizedBox(width: 8),
                            Text('View'),
                          ],
                        ),
                      ),
                      const PopupMenuItem(
                        value: 'delete',
                        child: Row(
                          children: [
                            Icon(Icons.delete, size: 16, color: Colors.red),
                            SizedBox(width: 8),
                            Text('Delete', style: TextStyle(color: Colors.red)),
                          ],
                        ),
                      ),
                    ],
                    icon: Icon(Icons.more_vert, size: 18, color: Colors.black),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _build3DPreviewFromUrl(RoomPlanApiItem plan, {int loadDelay = 0}) {
    // Check if USDZ file already exists (downloaded previously)
    return FutureBuilder<String?>(
      future: _getCachedUsdzPath(plan.id),
      builder: (context, snapshot) {
        // Show placeholder while checking
        if (!snapshot.hasData || snapshot.data == null) {
          return Container(
            width: double.infinity,
            height: double.infinity,
            decoration: BoxDecoration(
              color: Colors.grey.shade100,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.view_in_ar, size: 48, color: Colors.grey.shade600),
                  const SizedBox(height: 8),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Text(
                      plan.projectName,
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.grey.shade600,
                        fontWeight: FontWeight.w500,
                      ),
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          );
        }

        final usdzPath = snapshot.data!;

        // File exists - show 3D model preview
        if (Platform.isIOS) {
          return ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Container(
              color: Colors.grey.shade100,
              child: UiKitView(
                key: ValueKey('usdz_card_${plan.id}_$usdzPath'),
                viewType: 'usdz-viewer',
                creationParams: {
                  'usdzFilePath': usdzPath,
                  'zoomFactor': 1.0, // Moderate zoom for card preview
                },
                creationParamsCodec: const StandardMessageCodec(),
              ),
            ),
          );
        }

        // Non-iOS fallback
        return Container(
          width: double.infinity,
          height: double.infinity,
          decoration: BoxDecoration(
            color: Colors.grey.shade100,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.view_in_ar, size: 48, color: Colors.grey.shade600),
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Text(
                    plan.projectName,
                    style: TextStyle(
                      fontSize: 12,
                      color: Colors.grey.shade600,
                      fontWeight: FontWeight.w500,
                    ),
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// Check if USDZ file exists for this API plan (cached from previous download)
  Future<String?> _getCachedUsdzPath(int planId) async {
    try {
      // Use Documents directory for persistent storage (not temp directory which can be cleared)
      final docsDir = await getApplicationDocumentsDirectory();
      final apiCacheDir = Directory('${docsDir.path}/api_cache');
      final usdzPath = '${apiCacheDir.path}/api_${planId}_model.usdz';
      final file = File(usdzPath);

      if (await file.exists()) {
        debugPrint('✅ Found cached USDZ for plan $planId: $usdzPath');
        return usdzPath;
      }

      debugPrint('❌ No cached USDZ for plan $planId');
      return null;
    } catch (e) {
      debugPrint('Error checking cached USDZ: $e');
      return null;
    }
  }

  Future<void> _loadAndViewApiFloorPlan(RoomPlanApiItem plan) async {
    if (!mounted) return;

    // Check if files already exist before creating floor plan
    // Use Documents directory for persistent storage (not temp directory which can be cleared)
    final docsDir = await getApplicationDocumentsDirectory();
    final apiCacheDir = Directory('${docsDir.path}/api_cache');
    if (!await apiCacheDir.exists()) {
      await apiCacheDir.create(recursive: true);
    }
    final apiIdStr = plan.id.toString();
    final existingJsonPath =
        '${apiCacheDir.path}/api_${apiIdStr}_floorplan.json';
    final existingUsdzPath = '${apiCacheDir.path}/api_${apiIdStr}_model.usdz';

    final jsonFile = File(existingJsonPath);
    final usdzFile = File(existingUsdzPath);
    final filesExist = await jsonFile.exists() && await usdzFile.exists();

    // Create floor plan with appropriate metadata
    final metadata = <String, dynamic>{
      'jsonUrl': plan.jsonUrl,
      'usdzUrl': plan.usdzUrl,
      'apiId': plan.id,
    };

    FloorPlan? floorPlan;

    if (filesExist) {
      // Files already exist - load from JSON and set needsDownload to false
      debugPrint(
        '✅ Files already exist for plan ${plan.id}, loading from cache',
      );
      try {
        floorPlan = await FloorPlanStorageService.loadFloorPlanFromJsonPath(
          existingJsonPath,
          originalId: 'api_${plan.id}',
          originalName: plan.projectName,
          originalCreatedAt: DateTime.now(),
          originalSource: FloorPlanSource.roomPlan,
          usdzFilePath: existingUsdzPath,
        );

        if (floorPlan != null) {
          // Update metadata with file paths and URLs
          final updatedMetadata = Map<String, dynamic>.from(
            floorPlan.metadata ?? {},
          );
          updatedMetadata['jsonFilePath'] = existingJsonPath;
          updatedMetadata['usdzFilePath'] = existingUsdzPath;
          updatedMetadata['jsonUrl'] = plan.jsonUrl;
          updatedMetadata['usdzUrl'] = plan.usdzUrl;
          updatedMetadata['apiId'] = plan.id;
          updatedMetadata['needsDownload'] = false; // Files already exist

          floorPlan = FloorPlan(
            id: floorPlan.id,
            name: floorPlan.name,
            rooms: floorPlan.rooms,
            totalArea: floorPlan.totalArea,
            createdAt: floorPlan.createdAt,
            updatedAt: floorPlan.updatedAt,
            source: floorPlan.source,
            metadata: updatedMetadata,
          );
        }
      } catch (e) {
        debugPrint('Error loading existing floor plan: $e');
        // Fall through to create minimal floor plan
      }
    }

    // If loading failed or files don't exist, create minimal floor plan
    if (floorPlan == null) {
      metadata['needsDownload'] =
          true; // Flag to indicate files need to be downloaded
      floorPlan = FloorPlan(
        id: 'api_${plan.id}',
        name: plan.projectName,
        rooms: [],
        totalArea: 0.0,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
        source: FloorPlanSource.roomPlan,
        metadata: metadata,
      );
    }

    // Update app state and navigate immediately
    if (mounted) {
      context.read<AppStateBloc>().add(SetCurrentFloorPlan(floorPlan));
      Navigator.push(
        context,
        MaterialPageRoute(builder: (context) => const FloorPlanScreen()),
      );
    }
  }

  Future<void> _deleteApiFloorPlan(int planId) async {
    // Show confirmation dialog
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete Floor Plan'),
        content: const Text(
          'Are you sure you want to delete this floor plan? This action cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      // TODO: Implement delete API call if available
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Delete functionality not yet implemented'),
          backgroundColor: Colors.orange,
        ),
      );
    }
  }
}

/// Separate StatefulWidget for bottom sheet to manage its own TextField state
class _RoomPlanNameBottomSheet extends StatefulWidget {
  final Function(String) onSubmit;
  final VoidCallback onCancel;

  const _RoomPlanNameBottomSheet({
    required this.onSubmit,
    required this.onCancel,
  });

  @override
  State<_RoomPlanNameBottomSheet> createState() =>
      _RoomPlanNameBottomSheetState();
}

class _RoomPlanNameBottomSheetState extends State<_RoomPlanNameBottomSheet> {
  late TextEditingController _nameController;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController();
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Container(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Handle bar
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.grey.shade300,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 20),

            // Title
            const Text(
              'Add Room Plan Name',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: Colors.black,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Enter a name for your room plan',
              style: TextStyle(fontSize: 14, color: Colors.grey.shade600),
            ),
            const SizedBox(height: 24),

            // Text field - no autofocus, keyboard shows only on tap
            TextField(
              controller: _nameController,
              autofocus: false,
              style: const TextStyle(color: Colors.black, fontSize: 16),
              cursorColor: Colors.black,
              decoration: InputDecoration(
                hintText: 'Enter room plan name',
                hintStyle: TextStyle(color: Colors.grey.shade400),
                filled: true,
                fillColor: Colors.grey.shade100,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: Colors.black, width: 2),
                ),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 16,
                ),
              ),
              onSubmitted: (value) {
                if (value.trim().isNotEmpty) {
                  widget.onSubmit(value.trim());
                }
              },
            ),
            const SizedBox(height: 24),

            // Done button - full width at bottom
            SizedBox(
              width: double.infinity,
              height: 50,
              child: ElevatedButton(
                onPressed: () {
                  final name = _nameController.text.trim();
                  if (name.isNotEmpty) {
                    widget.onSubmit(name);
                  }
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.black,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  elevation: 0,
                ),
                child: const Text(
                  'Done',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                ),
              ),
            ),
            const SizedBox(height: 8),

            // Cancel button - full width
            SizedBox(
              width: double.infinity,
              height: 50,
              child: TextButton(
                onPressed: widget.onCancel,
                style: TextButton.styleFrom(
                  foregroundColor: Colors.grey.shade600,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: const Text(
                  'Cancel',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
