import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'dart:io';
import '../services/floor_plan_storage_service.dart';

/// Widget to manually update USDZ paths for existing floor plans
/// This is a one-time helper widget that can be removed after updating all scans
class UsdzPathUpdaterWidget extends StatefulWidget {
  const UsdzPathUpdaterWidget({super.key});

  @override
  State<UsdzPathUpdaterWidget> createState() => _UsdzPathUpdaterWidgetState();
}

class _UsdzPathUpdaterWidgetState extends State<UsdzPathUpdaterWidget> {
  bool _isUpdating = false;
  String _status = 'Ready to update USDZ paths';
  final List<String> _logs = [];

  Future<void> _updateUsdzPaths() async {
    setState(() {
      _isUpdating = true;
      _status = 'Updating USDZ paths...';
      _logs.clear();
    });

    try {
      _addLog('🔄 Starting USDZ path update...');
      
      // Get all recent floor plans
      final recentPlans = await FloorPlanStorageService.getRecentFloorPlans();
      _addLog('📋 Found ${recentPlans.length} floor plans');
      
      if (recentPlans.isEmpty) {
        _addLog('⚠️ No floor plans found to update');
        setState(() {
          _status = 'No floor plans found';
          _isUpdating = false;
        });
        return;
      }
      
      int updatedCount = 0;
      int skippedCount = 0;
      int failedCount = 0;
      
      for (final plan in recentPlans) {
        _addLog('');
        _addLog('📍 Processing: ${plan.name}');
        _addLog('   ID: ${plan.id}');
        _addLog('   JSON: ${plan.jsonFilePath.split('/').last}');
        
        // Skip if already has USDZ path
        if (plan.usdzFilePath.isNotEmpty) {
          _addLog('   ✅ Already has USDZ path');
          skippedCount++;
          continue;
        }
        
        // Check if JSON file path is available
        if (plan.jsonFilePath.isEmpty) {
          _addLog('   ❌ No JSON file path available');
          failedCount++;
          continue;
        }
        
        // Construct USDZ file path based on JSON file path
        final jsonFileName = plan.jsonFilePath.split('/').last;
        final usdzFileName = jsonFileName.replaceAll('.json', '.usdz');
        final jsonFileDir = plan.jsonFilePath.substring(0, plan.jsonFilePath.lastIndexOf('/'));
        final usdzFilePath = '$jsonFileDir/$usdzFileName';
        
        _addLog('   🔍 Looking for: $usdzFileName');
        
        // Check if USDZ file exists
        final usdzFile = File(usdzFilePath);
        if (await usdzFile.exists()) {
          _addLog('   ✅ USDZ file found!');
          
          // Update the floor plan with USDZ path
          final success = await FloorPlanStorageService.addUsdzPathToExistingScan(
            plan.id,
            usdzFilePath,
          );
          
          if (success) {
            _addLog('   ✅ Successfully updated with USDZ path');
            updatedCount++;
          } else {
            _addLog('   ❌ Failed to update');
            failedCount++;
          }
        } else {
          _addLog('   ❌ USDZ file not found at: $usdzFilePath');
          
          // Try searching in RoomDataScans directory
          try {
            final appDocDir = await getApplicationDocumentsDirectory();
            final roomDataDir = Directory('${appDocDir.path}/RoomDataScans');
            
            if (await roomDataDir.exists()) {
              final usdzFiles = roomDataDir
                  .listSync()
                  .where((file) => file.path.endsWith('.usdz'))
                  .toList();
              
              _addLog('   🔍 Found ${usdzFiles.length} USDZ files in RoomDataScans');
              
              // Try to find exact match
              File? matchingFile;
              for (final file in usdzFiles) {
                if (file.path.endsWith(usdzFileName)) {
                  matchingFile = File(file.path);
                  break;
                }
              }
              
              if (matchingFile != null) {
                _addLog('   ✅ Found matching USDZ in current app directory!');
                
                final success = await FloorPlanStorageService.addUsdzPathToExistingScan(
                  plan.id,
                  matchingFile.path,
                );
                
                if (success) {
                  _addLog('   ✅ Successfully updated with USDZ path');
                  updatedCount++;
                } else {
                  _addLog('   ❌ Failed to update');
                  failedCount++;
                }
              } else {
                _addLog('   ❌ No matching USDZ file found');
                failedCount++;
              }
            }
          } catch (e) {
            _addLog('   ❌ Error searching for USDZ: $e');
            failedCount++;
          }
        }
      }
      
      _addLog('');
      _addLog('📊 === UPDATE SUMMARY ===');
      _addLog('   ✅ Updated: $updatedCount');
      _addLog('   ⏭️ Skipped: $skippedCount');
      _addLog('   ❌ Failed: $failedCount');
      _addLog('   📋 Total: ${recentPlans.length}');
      
      setState(() {
        _status = 'Update complete: $updatedCount updated, $skippedCount skipped, $failedCount failed';
        _isUpdating = false;
      });
    } catch (e) {
      _addLog('❌ Error during update: $e');
      setState(() {
        _status = 'Error: $e';
        _isUpdating = false;
      });
    }
  }

  void _addLog(String message) {
    setState(() {
      _logs.add(message);
    });
    debugPrint(message);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('USDZ Path Updater'),
        backgroundColor: Colors.blue,
      ),
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'USDZ Path Updater',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'This tool will scan all floor plans and automatically add USDZ file paths if they exist in the same directory as the JSON files.',
                      style: TextStyle(fontSize: 14, color: Colors.grey),
                    ),
                    const SizedBox(height: 16),
                    ElevatedButton(
                      onPressed: _isUpdating ? null : _updateUsdzPaths,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.blue,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      child: _isUpdating
                          ? const Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                                  ),
                                ),
                                SizedBox(width: 12),
                                Text('Updating...', style: TextStyle(color: Colors.white)),
                              ],
                            )
                          : const Text('Update USDZ Paths', style: TextStyle(color: Colors.white)),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      _status,
                      style: TextStyle(
                        fontSize: 12,
                        color: _status.contains('Error') ? Colors.red : Colors.blue,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              'Update Log:',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: Card(
                child: Container(
                  padding: const EdgeInsets.all(12),
                  child: _logs.isEmpty
                      ? const Center(
                          child: Text(
                            'No logs yet. Click "Update USDZ Paths" to start.',
                            style: TextStyle(color: Colors.grey),
                          ),
                        )
                      : ListView.builder(
                          itemCount: _logs.length,
                          itemBuilder: (context, index) {
                            final log = _logs[index];
                            return Padding(
                              padding: const EdgeInsets.symmetric(vertical: 2),
                              child: Text(
                                log,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontFamily: 'monospace',
                                  color: log.contains('❌')
                                      ? Colors.red
                                      : log.contains('✅')
                                          ? Colors.green
                                          : log.contains('⚠️')
                                              ? Colors.orange
                                              : Colors.black87,
                                ),
                              ),
                            );
                          },
                        ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

