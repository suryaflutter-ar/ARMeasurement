import 'package:flutter/foundation.dart';
import '../services/floor_plan_storage_service.dart';

/// Script to add USDZ path to existing scan
class UsdzPathUpdater {
  static Future<void> addUsdzPathToExistingScan() async {
    try {
      debugPrint('🔧 USDZ Updater: Starting USDZ path update...');
      
      // The existing scan details from your message
      const floorPlanId = 'roomplan_1759494771518';
      const usdzFilePath = 'assets/json/room_scan_1759473320.usdz';
      
      debugPrint('🔧 USDZ Updater: Adding USDZ path to scan: $floorPlanId');
      debugPrint('🔧 USDZ Updater: USDZ file: $usdzFilePath');
      
      // Add USDZ path to the existing scan
      final success = await FloorPlanStorageService.addUsdzPathToExistingScan(
        floorPlanId, 
        usdzFilePath,
      );
      
      if (success) {
        debugPrint('🔧 USDZ Updater: ✅ Successfully added USDZ path to existing scan');
        
        // Verify the update
        final recentPlans = await FloorPlanStorageService.getRecentFloorPlans();
        for (final plan in recentPlans) {
          if (plan.id == floorPlanId) {
            debugPrint('🔧 USDZ Updater: ✅ Verification - Plan found:');
            debugPrint('🔧 USDZ Updater:   ID: ${plan.id}');
            debugPrint('🔧 USDZ Updater:   Name: ${plan.name}');
            debugPrint('🔧 USDZ Updater:   JSON Path: ${plan.jsonFilePath}');
            debugPrint('🔧 USDZ Updater:   USDZ Path: ${plan.usdzFilePath}');
            debugPrint('🔧 USDZ Updater:   Source: ${plan.source}');
            break;
          }
        }
      } else {
        debugPrint('🔧 USDZ Updater: ❌ Failed to add USDZ path to existing scan');
      }
      
    } catch (e) {
      debugPrint('🔧 USDZ Updater: ❌ Error updating USDZ path: $e');
    }
  }
  
  /// Call this method from your app to update the existing scan
  static Future<void> runUpdate() async {
    await addUsdzPathToExistingScan();
  }
}
