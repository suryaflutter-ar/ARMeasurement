import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../bloc/app_state_bloc.dart';
import '../bloc/app_state_event.dart';
import '../services/roomplan_service.dart';
import '../services/floor_plan_storage_service.dart';
import '../services/floor_plan_cleaner_service.dart';
import '../models/floor_plan.dart';
import 'floor_plan_screen.dart';

class RoomPlanScreen extends StatefulWidget {
  const RoomPlanScreen({super.key});

  @override
  State<RoomPlanScreen> createState() => _RoomPlanScreenState();
}

class _RoomPlanScreenState extends State<RoomPlanScreen> {
  bool _isInitialized = false;
  bool _isScanning = false;
  String _statusMessage = 'Initializing Apple RoomPlan...';
  final List<String> _debugLogs = [];
  bool _showDebugConsole = false;
  
  // Stream subscriptions for proper disposal
  StreamSubscription<String>? _roomPlanStatusSubscription;
  StreamSubscription<List<dynamic>>? _roomPlanMeasurementSubscription;

  @override
  void initState() {
    super.initState();
    _initializeRoomPlan();
  }

  Future<void> _initializeRoomPlan() async {
    try {
      _addDebugLog('🚀 Initializing Apple RoomPlan...');
      
      final roomPlanInitialized = await RoomPlanService.initialize();
      if (roomPlanInitialized) {
        _isInitialized = true;
        _setupRoomPlanListeners();
        setState(() {
          _statusMessage = 'Apple RoomPlan ready - Starting professional scanning...';
        });
        _addDebugLog('✅ Apple RoomPlan initialized successfully');
        
        // Automatically start scanning to launch native RoomPlan interface
        _addDebugLog('🚀 Auto-starting RoomPlan scan to launch native interface...');
        await _startScanning();
      } else {
        setState(() {
          _statusMessage = 'RoomPlan initialization failed';
        });
        _addDebugLog('❌ RoomPlan initialization failed');
      }
    } catch (e) {
      setState(() {
        _statusMessage = 'RoomPlan error: $e';
      });
      _addDebugLog('❌ RoomPlan error: $e');
    }
  }

  void _setupRoomPlanListeners() {
    _roomPlanStatusSubscription = RoomPlanService.statusStream.listen((status) {
      _addDebugLog('RoomPlan: $status');
      if (mounted) {
        setState(() => _statusMessage = status);
        
        // Auto-redirect to floor plan when scan completes
        if (status.contains('completed') || status.contains('finished')) {
          _addDebugLog('🏠 RoomPlan scan completed - auto-redirecting to floor plan');
          Future.delayed(const Duration(seconds: 2), () {
            if (mounted) {
              _generateFloorPlan();
            }
          });
        }
      }
    });

    _roomPlanMeasurementSubscription = RoomPlanService.measurementStream.listen((newPoints) {
      _addDebugLog('RoomPlan: Received ${newPoints.length} measurement points');
      if (mounted) {
        setState(() {
          // Update UI with new points
        });
      }
    });
  }

  Future<void> _startScanning() async {
    if (!_isInitialized) return;
    
    _addDebugLog('🏠 Starting Apple RoomPlan scanning...');
    setState(() {
      _isScanning = true;
      _statusMessage = 'RoomPlan scanning... Move device slowly around the room';
    });
    
    await RoomPlanService.startScanning();
    _addDebugLog('RoomPlan scanning started');
  }

  void _stopScanning() {
    _addDebugLog('⏹️ Stopping RoomPlan scanning...');
    setState(() {
      _isScanning = false;
      _statusMessage = 'RoomPlan scanning stopped';
    });
    
    RoomPlanService.stopScanning();
  }

  Future<void> _generateFloorPlan() async {
    try {
      context.read<AppStateBloc>().add(const SetLoadingState(true));
      _addDebugLog('🏗️ Generating floor plan from RoomPlan data...');
      
      // Get the room data from RoomPlan service
      final room = RoomPlanService.getCurrentRoom();
      
      if (room == null) {
        throw Exception('No room detected from RoomPlan scan');
      }
      
      _addDebugLog('✅ Room detected - Area: ${room.area.toStringAsFixed(1)}m², Walls: ${room.walls.length}');
      _addDebugLog('   Doors: ${room.doors.length}, Windows: ${room.windows.length}');
      
      // Create a floor plan with the detected room
      final rawFloorPlan = FloorPlan(
        id: 'roomplan_${DateTime.now().millisecondsSinceEpoch}',
        name: 'RoomPlan Scan ${DateTime.now().day}/${DateTime.now().month}/${DateTime.now().year}',
        rooms: [room],
        totalArea: room.area,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
        source: FloorPlanSource.lidar, // Use lidar as closest match
        metadata: {
          'scan_date': DateTime.now().toIso8601String(),
          'room_count': 1,
          'wall_count': room.walls.length,
          'door_count': room.doors.length,
          'window_count': room.windows.length,
        },
      );
      
      // Clean the floor plan to remove fake windows/doors
      _addDebugLog('🧹 Cleaning floor plan data...');
      final floorPlan = FloorPlanCleanerService.cleanFloorPlan(rawFloorPlan);
      _addDebugLog('✅ Floor plan cleaned - Final: ${floorPlan.rooms.first.doors.length} doors, ${floorPlan.rooms.first.windows.length} windows');
      
      _addDebugLog('💾 ===== SAVING FLOOR PLAN =====');
      _addDebugLog('💾 Floor Plan ID: ${floorPlan.id}');
      _addDebugLog('💾 Floor Plan Name: ${floorPlan.name}');
      _addDebugLog('💾 Total Area: ${floorPlan.totalArea.toStringAsFixed(1)}m²');
      _addDebugLog('💾 Rooms: ${floorPlan.rooms.length}');
      _addDebugLog('💾 Doors: ${floorPlan.doorCount}');
      _addDebugLog('💾 Windows: ${floorPlan.windowCount}');
      
      // Get the original JSON file path from RoomPlan service
      final jsonPath = await RoomPlanService.getJsonFilePath();
      final usdzPath = await RoomPlanService.getUsdzFilePath();
      _addDebugLog('📁 ===== FILE PATH INFO =====');
      _addDebugLog('📁 Original JSON file path: $jsonPath');
      _addDebugLog('📁 Original USDZ file path: $usdzPath');
      _addDebugLog('📁 JSON path is null: ${jsonPath == null}');
      _addDebugLog('📁 JSON path is empty: ${jsonPath?.isEmpty ?? true}');
      _addDebugLog('📁 USDZ path is null: ${usdzPath == null}');
      _addDebugLog('📁 USDZ path is empty: ${usdzPath?.isEmpty ?? true}');
      
      // Only use iPad file storage JSON file - no assets fallback
      String? finalJsonPath = jsonPath;
      String? finalUsdzPath = usdzPath;
      if (finalJsonPath == null || finalJsonPath.isEmpty) {
        _addDebugLog('❌ RoomPlan service did not provide JSON file path');
        _addDebugLog('❌ Cannot save floor plan without JSON file path');
        _addDebugLog('❌ Please ensure RoomPlan scan completed successfully');
        
        if (mounted) {
          _showErrorDialog('RoomPlan scan did not provide JSON file path. Please try scanning again.');
        }
        return;
      }
      
      // Save the floor plan to local storage with JSON file path
      final saved = await FloorPlanStorageService.saveFloorPlan(floorPlan, jsonFilePath: finalJsonPath, usdzFilePath: finalUsdzPath);
      if (saved) {
        _addDebugLog('✅ Floor plan saved successfully with JSON path');
      } else {
        _addDebugLog('⚠️ Failed to save floor plan to storage');
      }
      
      // Update app state with the new floor plan
      context.read<AppStateBloc>().add(SetCurrentFloorPlan(floorPlan));
      context.read<AppStateBloc>().add(const SetLoadingState(false));
      
      _addDebugLog('🎉 Floor plan generated successfully - Redirecting to floor plan screen...');
      
      if (mounted) {
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (context) => const FloorPlanScreen(),
          ),
        );
      }
    } catch (e) {
      context.read<AppStateBloc>().add(const SetLoadingState(false));
      if (mounted) {
        _showErrorDialog('Failed to generate floor plan: $e');
      }
    }
  }

  void _showErrorDialog(String message) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Error'),
        content: Text(message),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  void _addDebugLog(String message) {
    final timestamp = DateTime.now().toString().substring(11, 19);
    final logMessage = '[$timestamp] $message';
    print(logMessage);
    
    setState(() {
      _debugLogs.add(logMessage);
      if (_debugLogs.length > 10) {
        _debugLogs.removeAt(0);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          // Native RoomPlan interface should take over the entire screen
          // The flutter_roomplan plugin handles the native UI automatically
          
          // NO PLACEHOLDER UI - Let native RoomPlan camera take over completely
          
          // Only show minimal debug controls if needed
          if (_showDebugConsole)
            Positioned(
              bottom: MediaQuery.of(context).padding.bottom + 200,
              left: 16,
              right: 16,
              child: _buildDebugConsole(),
            ),

          // Minimal top controls - only debug toggle
          Positioned(
            top: MediaQuery.of(context).padding.top + 20,
            right: 16,
            child: _buildTopControls(),
          ),
        ],
      ),
    );
  }

  Widget _buildStatusCard() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.black.withOpacity(0.7),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          if (_isScanning) ...[
            const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
              ),
            ),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: Text(
              _statusMessage,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 14,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTopControls() {
    return Row(
      children: [
        // Debug toggle
        CircleAvatar(
          backgroundColor: Colors.black.withOpacity(0.5),
          child: IconButton(
            onPressed: () => setState(() => _showDebugConsole = !_showDebugConsole),
            icon: Icon(
              _showDebugConsole ? Icons.bug_report : Icons.bug_report_outlined,
              color: _showDebugConsole ? Colors.green : Colors.white,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildBottomControls() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        // Left: Back button
        _buildCircleButton(
          icon: Icons.arrow_back,
          onPressed: () => Navigator.pop(context),
          backgroundColor: Colors.grey.withOpacity(0.7),
          iconColor: Colors.white,
          size: 55,
          isIcon: true,
        ),
        
        // Center: Start/Stop button
        _buildCircleButton(
          icon: _isScanning ? Icons.stop : Icons.play_arrow,
          onPressed: _isScanning ? _stopScanning : _startScanning,
          backgroundColor: _isScanning ? Colors.red : Colors.green,
          iconColor: Colors.white,
          size: 80,
          centerSize: 50,
          isIcon: false,
          isScanning: _isScanning,
        ),
        
        // Right: Generate floor plan button
        _buildCircleButton(
          icon: Icons.house_siding,
          onPressed: _generateFloorPlan,
          backgroundColor: Colors.blue,
          iconColor: Colors.white,
          size: 55,
          isIcon: true,
        ),
      ],
    );
  }

  Widget _buildCircleButton({
    required IconData icon,
    required VoidCallback? onPressed,
    required Color backgroundColor,
    required Color iconColor,
    double size = 60,
    double centerSize = 50,
    bool isIcon = false,
    bool isScanning = false,
  }) {
    return GestureDetector(
      onTap: onPressed,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(
            color: Colors.white,
            width: 2,
          ),
        ),
        child: isIcon 
          ? Icon(icon, color: iconColor, size: size * 0.4) 
          : isScanning 
            ? Center(
                child: Container(
                  width: centerSize,
                  height: centerSize,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: backgroundColor,
                  ),
                ),
              ) 
            : Center(
                child: Container(
                  width: size,
                  height: size,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: backgroundColor,
                  ),
                ),
              ),
      ),
    );
  }

  Widget _buildDebugConsole() {
    return Container(
      height: 150,
      decoration: BoxDecoration(
        color: Colors.black.withOpacity(0.8),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: const BoxDecoration(
              color: Colors.green,
              borderRadius: BorderRadius.only(
                topLeft: Radius.circular(8),
                topRight: Radius.circular(8),
              ),
            ),
            child: Row(
              children: [
                const Icon(Icons.bug_report, color: Colors.white, size: 16),
                const SizedBox(width: 8),
                const Text(
                  'Debug Console',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const Spacer(),
                GestureDetector(
                  onTap: () => setState(() => _showDebugConsole = false),
                  child: const Icon(Icons.close, color: Colors.white, size: 16),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.all(8),
              itemCount: _debugLogs.length,
              itemBuilder: (context, index) {
                return Text(
                  _debugLogs[index],
                  style: const TextStyle(
                    color: Colors.green,
                    fontSize: 10,
                    fontFamily: 'monospace',
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _roomPlanStatusSubscription?.cancel();
    _roomPlanMeasurementSubscription?.cancel();
    super.dispose();
  }
}
