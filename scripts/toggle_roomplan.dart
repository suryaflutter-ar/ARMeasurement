#!/usr/bin/env dart

import 'dart:io';

/// Script to easily enable/disable RoomPlan integration
/// Usage: dart scripts/toggle_roomplan.dart [enable|disable]

void main(List<String> args) {
  if (args.isEmpty) {
    print('Usage: dart scripts/toggle_roomplan.dart [enable|disable]');
    print('Current status: ${getCurrentStatus()}');
    exit(1);
  }

  final command = args[0].toLowerCase();
  
  switch (command) {
    case 'enable':
      enableRoomPlan();
      break;
    case 'disable':
      disableRoomPlan();
      break;
    case 'status':
      print('RoomPlan integration: ${getCurrentStatus()}');
      break;
    default:
      print('Invalid command. Use: enable, disable, or status');
      exit(1);
  }
}

void enableRoomPlan() {
  print('🚀 Enabling RoomPlan integration...');
  
  try {
    // 1. Enable feature flag
    _updateFeatureFlag(true);
    
    // 2. Enable dependency
    _updatePubspec(true);
    
    // 3. Update iOS deployment target
    _updateiOSTarget('16.0');
    
    print('✅ RoomPlan integration enabled!');
    print('');
    print('Next steps:');
    print('1. Uncomment FlutterRoomplan code in lib/services/roomplan_service.dart');
    print('2. Run: flutter clean && flutter pub get');
    print('3. Run: flutter build ios --no-codesign');
    print('4. Test on iOS 16.0+ device with LiDAR');
    
  } catch (e) {
    print('❌ Failed to enable RoomPlan: $e');
    exit(1);
  }
}

void disableRoomPlan() {
  print('⏸️ Disabling RoomPlan integration...');
  
  try {
    // 1. Disable feature flag
    _updateFeatureFlag(false);
    
    // 2. Comment out dependency
    _updatePubspec(false);
    
    // 3. Revert iOS deployment target
    _updateiOSTarget('13.0');
    
    print('✅ RoomPlan integration disabled!');
    print('');
    print('App will work on iOS 13.0+ with existing AR functionality.');
    
  } catch (e) {
    print('❌ Failed to disable RoomPlan: $e');
    exit(1);
  }
}

String getCurrentStatus() {
  try {
    final featureFlagsFile = File('lib/config/feature_flags.dart');
    final content = featureFlagsFile.readAsStringSync();
    
    if (content.contains('enableRoomPlanIntegration = true')) {
      return 'ENABLED';
    } else {
      return 'DISABLED';
    }
  } catch (e) {
    return 'UNKNOWN';
  }
}

void _updateFeatureFlag(bool enable) {
  final file = File('lib/config/feature_flags.dart');
  var content = file.readAsStringSync();
  
  if (enable) {
    content = content.replaceAll(
      'enableRoomPlanIntegration = false',
      'enableRoomPlanIntegration = true'
    );
  } else {
    content = content.replaceAll(
      'enableRoomPlanIntegration = true',
      'enableRoomPlanIntegration = false'
    );
  }
  
  file.writeAsStringSync(content);
  print('  ✓ Updated feature flag');
}

void _updatePubspec(bool enable) {
  final file = File('pubspec.yaml');
  var content = file.readAsStringSync();
  
  if (enable) {
    content = content.replaceAll(
      '# flutter_roomplan: ^1.0.7  # Commented out',
      'flutter_roomplan: ^1.0.7'
    );
  } else {
    content = content.replaceAll(
      'flutter_roomplan: ^1.0.7',
      '# flutter_roomplan: ^1.0.7  # Commented out'
    );
  }
  
  file.writeAsStringSync(content);
  print('  ✓ Updated pubspec.yaml');
}

void _updateiOSTarget(String version) {
  // Update Podfile
  final podfile = File('ios/Podfile');
  var content = podfile.readAsStringSync();
  
  content = content.replaceAll(
    RegExp(r"platform :ios, '\d+\.\d+'"),
    "platform :ios, '$version'"
  );
  
  podfile.writeAsStringSync(content);
  
  // Update AppFrameworkInfo.plist
  final plist = File('ios/Flutter/AppFrameworkInfo.plist');
  var plistContent = plist.readAsStringSync();
  
  plistContent = plistContent.replaceAll(
    RegExp(r'<string>\d+\.\d+</string>'),
    '<string>$version</string>'
  );
  
  plist.writeAsStringSync(plistContent);
  
  print('  ✓ Updated iOS deployment target to $version');
}
