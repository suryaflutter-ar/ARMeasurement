/// Feature flags for enabling/disabling app features
/// Set to false to completely hide features from UI
class FeatureFlags {
  // RoomPlan Integration
  static const bool enableRoomPlanIntegration = true; // Set to true to enable (requires iOS 16.0+)
  
  // Other feature flags (for future use)
  static const bool enablePhotoProcessing = true;
  static const bool enableBasicAR = true;
  static const bool enableLiDAR = true;
  static const bool enableDebugMode = true;
  
  // Advanced features
  static const bool enableMultiRoomScanning = true;
  static const bool enableObjectDetection = true;
  static const bool enableUSDZExport = true;
  
  /// Check if RoomPlan should be available as an option
  static bool get shouldShowRoomPlan => enableRoomPlanIntegration;
  
  /// Check if device supports RoomPlan (iOS 16.0+, LiDAR)
  static bool isRoomPlanSupported() {
    // This will be implemented in device capabilities
    return enableRoomPlanIntegration;
  }
}
