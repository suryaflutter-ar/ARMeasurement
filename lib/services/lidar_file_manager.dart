import 'dart:io';
import 'package:path_provider/path_provider.dart';

class LiDARFileManager {
  static const String _exportsFolder = 'LiDAR_Exports';
  
  /// Get the Documents directory path
  static Future<String> getDocumentsPath() async {
    final dir = await getApplicationDocumentsDirectory();
    return dir.path;
  }
  
  /// Get the LiDAR exports folder path
  static Future<String> getExportsPath() async {
    final docsPath = await getDocumentsPath();
    return '$docsPath/$_exportsFolder';
  }
  
  /// Find the latest OBJ file in the exports folder
  static Future<String?> getLatestObjPath() async {
    try {
      final exportsPath = await getExportsPath();
      final exportsDir = Directory(exportsPath);
      
      if (!await exportsDir.exists()) {
        print('📁 Exports directory does not exist: $exportsPath');
        return null;
      }
      
      final files = exportsDir
          .listSync()
          .where((f) => f.path.endsWith('.obj'))
          .toList();

      if (files.isEmpty) {
        print('📁 No OBJ files found in exports directory');
        return null;
      }
      
      // Sort by modification time (newest first)
      files.sort((a, b) => b.statSync().modified.compareTo(a.statSync().modified));
      
      final latestFile = files.first.path;
      print('📁 Latest OBJ file: $latestFile');
      return latestFile;
    } catch (e) {
      print('❌ Error finding latest OBJ: $e');
      return null;
    }
  }
  
  /// Get all OBJ files in the exports folder
  static Future<List<String>> getAllObjFiles() async {
    try {
      final exportsPath = await getExportsPath();
      final exportsDir = Directory(exportsPath);
      
      if (!await exportsDir.exists()) {
        return [];
      }
      
      final files = exportsDir
          .listSync()
          .where((f) => f.path.endsWith('.obj'))
          .map((f) => f.path)
          .toList();
      
      // Sort by modification time (newest first)
      files.sort((a, b) => File(b).statSync().modified.compareTo(File(a).statSync().modified));
      
      return files;
    } catch (e) {
      print('❌ Error getting OBJ files: $e');
      return [];
    }
  }
  
  /// Check if MTL file exists for an OBJ file
  static Future<bool> hasMtlFile(String objPath) async {
    try {
      final objFile = File(objPath);
      final dir = objFile.parent.path;
      final objName = objFile.path.split('/').last.split('.').first;
      final mtlPath = '$dir/$objName.mtl';
      
      return await File(mtlPath).exists();
    } catch (e) {
      print('❌ Error checking MTL file: $e');
      return false;
    }
  }
  
  /// Get MTL file path for an OBJ file
  static String? getMtlPath(String objPath) {
    try {
      final objFile = File(objPath);
      final dir = objFile.parent.path;
      final objName = objFile.path.split('/').last.split('.').first;
      return '$dir/$objName.mtl';
    } catch (e) {
      print('❌ Error getting MTL path: $e');
      return null;
    }
  }
  
  /// Get texture files referenced in MTL
  static Future<List<String>> getTextureFiles(String objPath) async {
    try {
      final mtlPath = getMtlPath(objPath);
      if (mtlPath == null) return [];
      
      final mtlFile = File(mtlPath);
      if (!await mtlFile.exists()) return [];
      
      final content = await mtlFile.readAsString();
      final lines = content.split('\n');
      final textures = <String>[];
      
      for (final line in lines) {
        final trimmed = line.trim();
        if (trimmed.startsWith('map_Kd ')) {
          final textureName = trimmed.substring(7).trim();
          final dir = mtlFile.parent.path;
          final texturePath = '$dir/$textureName';
          
          if (await File(texturePath).exists()) {
            textures.add(texturePath);
          }
        }
      }
      
      return textures;
    } catch (e) {
      print('❌ Error getting texture files: $e');
      return [];
    }
  }
  
  /// Get file information for an OBJ file
  static Future<Map<String, dynamic>> getFileInfo(String objPath) async {
    try {
      final objFile = File(objPath);
      if (!await objFile.exists()) {
        return {'error': 'File not found'};
      }
      
      final stat = await objFile.stat();
      final objName = objFile.path.split('/').last;
      final mtlExists = await hasMtlFile(objPath);
      final textures = await getTextureFiles(objPath);
      
      return {
        'name': objName,
        'path': objPath,
        'size': '${(stat.size / 1024).toStringAsFixed(1)} KB',
        'modified': stat.modified.toString().substring(0, 19),
        'hasMtl': mtlExists,
        'textureCount': textures.length,
        'textures': textures,
      };
    } catch (e) {
      print('❌ Error getting file info: $e');
      return {'error': e.toString()};
    }
  }
  
  /// Create exports directory if it doesn't exist
  static Future<void> ensureExportsDirectory() async {
    try {
      final exportsPath = await getExportsPath();
      final exportsDir = Directory(exportsPath);
      
      if (!await exportsDir.exists()) {
        await exportsDir.create(recursive: true);
        print('📁 Created exports directory: $exportsPath');
      }
    } catch (e) {
      print('❌ Error creating exports directory: $e');
    }
  }
}
