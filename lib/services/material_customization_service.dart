import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Service for customizing materials (colors/textures) in 3D USDZ models
class MaterialCustomizationService {
  static const MethodChannel _channel = 
      MethodChannel('ar_measurement/material_customization');

  /// Apply a color to all walls in the 3D model
  /// [color] - The color to apply (will be converted to RGB values)
  static Future<bool> applyWallColor(Color color) async {
    try {
      final result = await _channel.invokeMethod('applyWallColor', {
        'red': color.red,
        'green': color.green,
        'blue': color.blue,
        'alpha': color.alpha,
      });
      return result == true;
    } catch (e) {
      debugPrint('❌ MaterialCustomizationService: Error applying wall color: $e');
      return false;
    }
  }

  /// Apply a texture to all walls in the 3D model
  /// [textureName] - Name of the texture asset (without path/extension)
  static Future<bool> applyWallTexture(String textureName) async {
    try {
      debugPrint('🎨 MaterialCustomizationService: Calling applyWallTexture with textureName: "$textureName"');
      debugPrint('🎨 MaterialCustomizationService: Texture name being passed: "$textureName"');
      final result = await _channel.invokeMethod('applyWallTexture', {
        'textureName': textureName,
      });
      debugPrint('✅ MaterialCustomizationService: applyWallTexture result: $result');
      return result == true;
    } catch (e) {
      debugPrint('❌ MaterialCustomizationService: Error applying wall texture: $e');
      return false;
    }
  }

  /// Apply a color to the floor in the 3D model
  /// [color] - The color to apply (will be converted to RGB values)
  static Future<bool> applyFloorColor(Color color) async {
    try {
      final result = await _channel.invokeMethod('applyFloorColor', {
        'red': color.red,
        'green': color.green,
        'blue': color.blue,
        'alpha': color.alpha,
      });
      return result == true;
    } catch (e) {
      debugPrint('❌ MaterialCustomizationService: Error applying floor color: $e');
      return false;
    }
  }

  /// Apply a texture to the floor in the 3D model
  /// [textureName] - Name of the texture asset (without path/extension)
  static Future<bool> applyFloorTexture(String textureName) async {
    try {
      debugPrint('🎨 MaterialCustomizationService: Calling applyFloorTexture with textureName: "$textureName"');
      debugPrint('🎨 MaterialCustomizationService: Texture name being passed: "$textureName"');
      final result = await _channel.invokeMethod('applyFloorTexture', {
        'textureName': textureName,
      });
      debugPrint('✅ MaterialCustomizationService: applyFloorTexture result: $result');
      return result == true;
    } catch (e) {
      debugPrint('❌ MaterialCustomizationService: Error applying floor texture: $e');
      return false;
    }
  }

  /// Reset all materials to their original state
  static Future<bool> resetMaterials() async {
    try {
      final result = await _channel.invokeMethod('resetMaterials');
      return result == true;
    } catch (e) {
      debugPrint('❌ MaterialCustomizationService: Error resetting materials: $e');
      return false;
    }
  }

  /// Reset only wall materials to their original state
  static Future<bool> resetWallMaterials() async {
    try {
      final result = await _channel.invokeMethod('resetWallMaterials');
      return result == true;
    } catch (e) {
      debugPrint('❌ MaterialCustomizationService: Error resetting wall materials: $e');
      return false;
    }
  }

  /// Reset only floor materials to their original state
  static Future<bool> resetFloorMaterials() async {
    try {
      final result = await _channel.invokeMethod('resetFloorMaterials');
      return result == true;
    } catch (e) {
      debugPrint('❌ MaterialCustomizationService: Error resetting floor materials: $e');
      return false;
    }
  }

  /// Hide all furniture objects in the 3D model
  static Future<bool> hideFurniture() async {
    try {
      final result = await _channel.invokeMethod('hideFurniture');
      return result == true;
    } catch (e) {
      debugPrint('❌ MaterialCustomizationService: Error hiding furniture: $e');
      return false;
    }
  }

  /// Debug texture loading to see what's happening on iOS side
  static Future<Map<String, dynamic>?> debugTextureLoading(String textureName) async {
    try {
      debugPrint('🔍 MaterialCustomizationService: Calling debugTextureLoading with textureName: "$textureName"');
      final result = await _channel.invokeMethod('debugTextureLoading', {
        'textureName': textureName,
      });
      debugPrint('🔍 MaterialCustomizationService: Debug result: $result');
      return Map<String, dynamic>.from(result);
    } catch (e) {
      debugPrint('❌ MaterialCustomizationService: Error debugging texture loading: $e');
      return null;
    }
  }

  static Future<bool> testTextureVisibility(String testType) async {
    try {
      debugPrint('🧪 MaterialCustomizationService: Calling testTextureVisibility with testType: "$testType"');
      final result = await _channel.invokeMethod('testTextureVisibility', {
        'testType': testType,
      });
      debugPrint('🧪 MaterialCustomizationService: Test result: $result');
      return result == true;
    } catch (e) {
      debugPrint('❌ MaterialCustomizationService: Error testing texture visibility: $e');
      return false;
    }
  }

  /// Show all furniture objects in the 3D model
  static Future<bool> showFurniture() async {
    try {
      final result = await _channel.invokeMethod('showFurniture');
      return result == true;
    } catch (e) {
      debugPrint('❌ MaterialCustomizationService: Error showing furniture: $e');
      return false;
    }
  }

  /// Export the customized 3D model
  /// Returns the file path of the exported model, or null if export failed
  static Future<String?> exportCustomizedModel() async {
    try {
      final result = await _channel.invokeMethod('exportCustomizedModel');
      return result as String?;
    } catch (e) {
      debugPrint('❌ MaterialCustomizationService: Error exporting model: $e');
      return null;
    }
  }
}

