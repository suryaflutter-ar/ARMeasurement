# AR House Measurement App

A comprehensive Flutter application for measuring interior spaces using both LiDAR and non-LiDAR approaches. The app automatically detects device capabilities and provides the best measurement experience available.

## Features

### 🏠 Dual Measurement Approaches
- **LiDAR Devices**: Real-time 3D scanning with precise measurements
- **Non-LiDAR Devices**: Photo capture with AI-powered floor plan generation

### 📱 Device Support
- **iOS**: LiDAR support on iPhone 12 Pro/Pro Max and later, iPad Pro (4th gen) and later
- **Android**: ARCore support with depth camera enhancement where available
- **Universal**: Photo processing mode works on all devices

### 🎯 Key Capabilities
- Automatic device capability detection
- Real-time AR measurement and scanning
- Automatic wall, door, and window detection
- 2D floor plan generation and visualization
- Measurement export and sharing
- Beautiful Material 3 UI design

## Screenshots

[Add screenshots of your app here]

## Installation

### Prerequisites
- Flutter SDK (3.9.2 or later)
- Xcode 14+ (for iOS development)
- Android Studio with Android SDK 21+ (for Android development)

### 1. Clone and Setup Flutter App

```bash
git clone <your-repo-url>
cd ar_measurement
flutter pub get
```

### 2. iOS Setup

1. Open `ios/Runner.xcworkspace` in Xcode
2. Configure your development team and bundle identifier
3. Ensure iOS deployment target is 11.0 or later
4. The app requires physical device testing for AR features

### 3. Android Setup

1. Open `android` folder in Android Studio
2. Configure your package name in `build.gradle`
3. Ensure minSdkVersion is 21 or later
4. Install ARCore on test devices from Google Play Store

## Usage

### 1. Launch the App
The app will automatically detect your device capabilities and show available measurement modes.

### 2. Choose Measurement Mode

#### LiDAR Mode (iPhone 12 Pro+ / iPad Pro 4th gen+)
1. Tap "LiDAR Scanning"
2. Grant camera permissions
3. Point device at room corners and walls
4. Tap "Start Scanning" to begin automatic detection
5. Add manual points by tapping on surfaces
6. Generate floor plan when complete

#### AR Mode (ARKit/ARCore devices)
1. Tap "AR Measurement"
2. Grant camera permissions
3. Wait for plane detection
4. Manually tap to place measurement points
5. Label points as walls, doors, or windows
6. Generate floor plan

#### Photo Mode (All devices)
1. Tap "Photo Processing"
2. Grant camera permissions
3. Capture 8+ photos of room from different angles
4. Include corners, doors, and windows
5. Tap "Process" to generate floor plan

### 3. View and Share Results
- View interactive 2D floor plan
- Toggle measurements and labels
- Export floor plan data
- Share with others

## Architecture

### Flutter App Structure
```
lib/
├── main.dart                 # App entry point
├── models/                   # Data models
│   ├── measurement_point.dart
│   ├── room.dart
│   ├── floor_plan.dart
│   └── device_capabilities.dart
├── services/                 # Business logic
│   ├── device_detection_service.dart
│   ├── ar_service.dart
│   └── camera_service.dart
├── providers/                # State management
│   └── app_state_provider.dart
├── screens/                  # UI screens
│   ├── home_screen.dart
│   ├── ar_measurement_screen.dart
│   ├── photo_capture_screen.dart
│   └── floor_plan_screen.dart
└── widgets/                  # Reusable widgets
    └── floor_plan_widget.dart
```

### Key Technologies
- **Flutter**: Cross-platform mobile development
- **Riverpod**: State management
- **ARKit**: iOS augmented reality
- **ARCore**: Android augmented reality
- **Camera Plugin**: Photo capture
- **Custom Platform Channels**: Native device detection

## API Reference

### Device Capabilities Detection

The app automatically detects device capabilities:

```dart
final capabilities = await DeviceDetectionService.getDeviceCapabilities();
print('LiDAR: ${capabilities.hasLiDAR}');
print('Depth Camera: ${capabilities.hasDepthCamera}');
print('Recommended Mode: ${capabilities.recommendedMode}');
```

### Measurement Data Structure

```dart
class MeasurementPoint {
  final String id;
  final Vector3 position;      // 3D coordinates
  final DateTime timestamp;
  final String? label;
  final MeasurementType type;  // wall, door, window, corner
}

class Room {
  final String id;
  final String name;
  final List<MeasurementPoint> walls;
  final List<MeasurementPoint> doors;
  final List<MeasurementPoint> windows;
  final double area;           // Square meters
  final double perimeter;      // Meters
}
```

## Contributing

1. Fork the repository
2. Create a feature branch
3. Make your changes
4. Add tests if applicable
5. Submit a pull request

## Troubleshooting

### Common Issues

**AR not working on iOS**
- Ensure iOS 11.0+ and physical device
- Check ARKit requirements in Info.plist
- Verify camera permissions

**Photo processing fails**
- Verify camera permissions are granted
- Ensure good lighting conditions
- Capture photos from multiple angles

**Build errors**
- Run `flutter clean && flutter pub get`
- Update dependencies to latest versions
- Check platform-specific configurations

### Performance Tips

- Use LiDAR mode for best accuracy
- Capture photos in good lighting
- Move device slowly during scanning

## Roadmap

- [ ] Advanced computer vision algorithms
- [ ] 3D floor plan visualization
- [ ] Multi-room support
- [ ] Cloud storage integration
- [ ] Measurement history
- [ ] Export to CAD formats
- [ ] Collaborative editing

## License

MIT License - see LICENSE file for details

## Support

For issues and questions:
- Create an issue on GitHub
- Check the troubleshooting guide
- Review the API documentation

---

**Note**: This app requires physical devices for testing AR features. The iOS Simulator and Android Emulator do not support camera or AR functionality.