import '../services/floor_plan_storage_service.dart';

/// Script to add USDZ path to existing scan
class UsdzPathUpdater {
  static Future<void> addUsdzPathToExistingScan() async {
    try {
      print('🔧 USDZ Updater: Starting USDZ path update...');
      
      // The existing scan details from your message
      const floorPlanId = 'roomplan_1759494771518';
      const usdzFilePath = 'assets/json/room_scan_1759473320.usdz';
      
      print('🔧 USDZ Updater: Adding USDZ path to scan: $floorPlanId');
      print('🔧 USDZ Updater: USDZ file: $usdzFilePath');
      
      // Add USDZ path to the existing scan
      final success = await FloorPlanStorageService.addUsdzPathToExistingScan(
        floorPlanId, 
        usdzFilePath,
      );
      
      if (success) {
        print('🔧 USDZ Updater: ✅ Successfully added USDZ path to existing scan');
        
        // Verify the update
        final recentPlans = await FloorPlanStorageService.getRecentFloorPlans();
        for (final plan in recentPlans) {
          if (plan.id == floorPlanId) {
            print('🔧 USDZ Updater: ✅ Verification - Plan found:');
            print('🔧 USDZ Updater:   ID: ${plan.id}');
            print('🔧 USDZ Updater:   Name: ${plan.name}');
            print('🔧 USDZ Updater:   JSON Path: ${plan.jsonFilePath}');
            print('🔧 USDZ Updater:   USDZ Path: ${plan.usdzFilePath}');
            print('🔧 USDZ Updater:   Source: ${plan.source}');
            break;
          }
        }
      } else {
        print('🔧 USDZ Updater: ❌ Failed to add USDZ path to existing scan');
      }
      
    } catch (e) {
      print('🔧 USDZ Updater: ❌ Error updating USDZ path: $e');
    }
  }
  
  /// Call this method from your app to update the existing scan
  static Future<void> runUpdate() async {
    await addUsdzPathToExistingScan();
  }
}
