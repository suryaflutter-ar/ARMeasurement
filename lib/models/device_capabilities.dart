class DeviceCapabilities {
  final bool hasLiDAR;
  final bool hasDepthCamera;
  final bool hasARKit;
  final bool hasARCore;
  final String deviceModel;
  final String osVersion;
  final List<String> supportedFeatures;
  final bool supportsRoomPlan;

  DeviceCapabilities({
    required this.hasLiDAR,
    required this.hasDepthCamera,
    required this.hasARKit,
    required this.hasARCore,
    required this.deviceModel,
    required this.osVersion,
    required this.supportedFeatures,
    this.supportsRoomPlan = false,
  });

  Map<String, dynamic> toJson() {
    return {
      'hasLiDAR': hasLiDAR,
      'hasDepthCamera': hasDepthCamera,
      'hasARKit': hasARKit,
      'hasARCore': hasARCore,
      'deviceModel': deviceModel,
      'osVersion': osVersion,
      'supportedFeatures': supportedFeatures,
      'supportsRoomPlan': supportsRoomPlan,
    };
  }

  factory DeviceCapabilities.fromJson(Map<String, dynamic> json) {
    return DeviceCapabilities(
      hasLiDAR: json['hasLiDAR'] ?? false,
      hasDepthCamera: json['hasDepthCamera'] ?? false,
      hasARKit: json['hasARKit'] ?? false,
      hasARCore: json['hasARCore'] ?? false,
      deviceModel: json['deviceModel'] ?? 'Unknown',
      osVersion: json['osVersion'] ?? 'Unknown',
      supportedFeatures: List<String>.from(json['supportedFeatures'] ?? []),
      supportsRoomPlan: json['supportsRoomPlan'] ?? false,
    );
  }

  bool get supportsAdvancedAR => hasLiDAR || hasDepthCamera;
  bool get supportsBasicAR => hasARKit || hasARCore;
  
  MeasurementMode get recommendedMode {
    if (supportsRoomPlan) return MeasurementMode.roomPlan;
    if (hasLiDAR) return MeasurementMode.lidar;
    if (hasDepthCamera) return MeasurementMode.depthCamera;
    if (supportsBasicAR) return MeasurementMode.basicAR;
    return MeasurementMode.photoProcessing;
  }
}

enum MeasurementMode {
  lidar,
  depthCamera, 
  basicAR,
  photoProcessing,
  roomPlan, // Apple RoomPlan API (iOS 16.0+, LiDAR required)
}

class ARSessionConfig {
  final MeasurementMode mode;
  final bool enablePlaneDetection;
  final bool enableLightEstimation;
  final bool enableOcclusion;
  final double confidence;

  ARSessionConfig({
    required this.mode,
    this.enablePlaneDetection = true,
    this.enableLightEstimation = true,
    this.enableOcclusion = false,
    this.confidence = 0.7,
  });

  Map<String, dynamic> toJson() {
    return {
      'mode': mode.toString(),
      'enablePlaneDetection': enablePlaneDetection,
      'enableLightEstimation': enableLightEstimation,
      'enableOcclusion': enableOcclusion,
      'confidence': confidence,
    };
  }

  factory ARSessionConfig.fromJson(Map<String, dynamic> json) {
    return ARSessionConfig(
      mode: MeasurementMode.values.firstWhere(
        (e) => e.toString() == json['mode'],
        orElse: () => MeasurementMode.photoProcessing,
      ),
      enablePlaneDetection: json['enablePlaneDetection'] ?? true,
      enableLightEstimation: json['enableLightEstimation'] ?? true,
      enableOcclusion: json['enableOcclusion'] ?? false,
      confidence: json['confidence']?.toDouble() ?? 0.7,
    );
  }
}
