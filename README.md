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
- Python 3.8+ (for photo processing server)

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

### 4. Python Processing Server Setup

For non-LiDAR devices, you'll need to set up a Python server for photo processing:

#### Server Requirements
```bash
pip install flask opencv-python numpy pillow tensorflow scikit-image
```

#### Basic Server Implementation

Create `python_server/app.py`:

```python
from flask import Flask, request, jsonify
import cv2
import numpy as np
from datetime import datetime
import os
import json

app = Flask(__name__)

@app.route('/health', methods=['GET'])
def health_check():
    return jsonify({'status': 'healthy', 'timestamp': datetime.now().isoformat()})

@app.route('/api/process-photos', methods=['POST'])
def process_photos():
    try:
        # Get uploaded photos
        photos = request.files.getlist('photos')
        session_id = request.form.get('session_id')
        
        if not photos:
            return jsonify({'success': False, 'error': 'No photos provided'}), 400
        
        # Process photos to generate floor plan
        floor_plan = process_photos_to_floor_plan(photos, session_id)
        
        return jsonify({
            'success': True,
            'floor_plan': floor_plan,
            'processing_time': 2.5,  # Example processing time
            'debug_info': {
                'photos_processed': len(photos),
                'algorithm': 'computer_vision_v1'
            }
        })
        
    except Exception as e:
        return jsonify({'success': False, 'error': str(e)}), 500

def process_photos_to_floor_plan(photos, session_id):
    """
    Process uploaded photos to generate floor plan data.
    This is a simplified example - you'll need to implement
    actual computer vision algorithms for room detection.
    """
    
    # Example floor plan structure
    floor_plan = {
        'id': session_id,
        'name': f'Floor Plan {datetime.now().strftime("%Y-%m-%d %H:%M")}',
        'rooms': [
            {
                'id': 'room_1',
                'name': 'Living Room',
                'walls': generate_example_walls(),
                'doors': generate_example_doors(),
                'windows': generate_example_windows(),
                'area': 25.5,
                'perimeter': 20.4,
                'center': {'x': 0.0, 'y': 2.0},
                'createdAt': datetime.now().isoformat(),
                'updatedAt': datetime.now().isoformat()
            }
        ],
        'totalArea': 25.5,
        'createdAt': datetime.now().isoformat(),
        'updatedAt': datetime.now().isoformat(),
        'source': 'photoProcessing'
    }
    
    return floor_plan

def generate_example_walls():
    """Generate example wall measurement points"""
    walls = [
        {
            'id': 'wall_1',
            'position': {'x': -2.5, 'y': 0.0, 'z': -2.0},
            'timestamp': datetime.now().isoformat(),
            'label': 'North Wall',
            'type': 'MeasurementType.wall'
        },
        {
            'id': 'wall_2',
            'position': {'x': 2.5, 'y': 0.0, 'z': -2.0},
            'timestamp': datetime.now().isoformat(),
            'label': 'East Wall',
            'type': 'MeasurementType.wall'
        },
        {
            'id': 'wall_3',
            'position': {'x': 2.5, 'y': 0.0, 'z': 2.0},
            'timestamp': datetime.now().isoformat(),
            'label': 'South Wall',
            'type': 'MeasurementType.wall'
        },
        {
            'id': 'wall_4',
            'position': {'x': -2.5, 'y': 0.0, 'z': 2.0},
            'timestamp': datetime.now().isoformat(),
            'label': 'West Wall',
            'type': 'MeasurementType.wall'
        }
    ]
    return walls

def generate_example_doors():
    """Generate example door measurement points"""
    return [
        {
            'id': 'door_1',
            'position': {'x': 0.0, 'y': 0.0, 'z': -2.0},
            'timestamp': datetime.now().isoformat(),
            'label': 'Main Door',
            'type': 'MeasurementType.door'
        }
    ]

def generate_example_windows():
    """Generate example window measurement points"""
    return [
        {
            'id': 'window_1',
            'position': {'x': 2.5, 'y': 0.0, 'z': 0.0},
            'timestamp': datetime.now().isoformat(),
            'label': 'East Window',
            'type': 'MeasurementType.window'
        }
    ]

if __name__ == '__main__':
    app.run(host='0.0.0.0', port=5000, debug=True)
```

#### Advanced Computer Vision Implementation

For production use, implement these computer vision techniques:

```python
# Advanced photo processing functions
def detect_room_structure(images):
    """
    Use computer vision to detect room structure from photos
    - Edge detection for walls
    - Corner detection for room boundaries
    - Object detection for doors/windows
    """
    pass

def estimate_depth_from_photos(images):
    """
    Estimate depth information from multiple photos
    - Structure from Motion (SfM)
    - Stereo vision techniques
    - Monocular depth estimation
    """
    pass

def generate_3d_point_cloud(images):
    """
    Generate 3D point cloud from photo sequence
    - Feature matching between images
    - Camera pose estimation
    - 3D reconstruction
    """
    pass
```

#### Running the Server

```bash
cd python_server
python app.py
```

The server will run on `http://localhost:5000`. Update the `ApiService` in your Flutter app to point to your server URL.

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
5. Tap "Process" to send to server
6. Wait for AI processing and floor plan generation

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
│   ├── camera_service.dart
│   └── api_service.dart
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
- Check server URL in ApiService
- Ensure Python server is running
- Verify network connectivity
- Check server logs for errors

**Build errors**
- Run `flutter clean && flutter pub get`
- Update dependencies to latest versions
- Check platform-specific configurations

### Performance Tips

- Use LiDAR mode for best accuracy
- Capture photos in good lighting
- Move device slowly during scanning
- Ensure stable network for photo processing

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