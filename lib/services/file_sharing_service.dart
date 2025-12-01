import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:share_plus/share_plus.dart';
import 'package:path_provider/path_provider.dart';

/// Service for handling file sharing and management
class FileSharingService {
  /// Share a file using the system share sheet
  static Future<void> shareFile(String filePath) async {
    try {
      final file = File(filePath);
      if (await file.exists()) {
        await Share.shareXFiles([XFile(filePath)], text: 'LiDAR Scan Export');
        debugPrint('✅ File shared successfully: $filePath');
      } else {
        debugPrint('❌ File does not exist: $filePath');
      }
    } catch (e) {
      debugPrint('❌ Error sharing file: $e');
    }
  }
  
  /// Share multiple files
  static Future<void> shareFiles(List<String> filePaths) async {
    try {
      final files = filePaths.map((path) => XFile(path)).toList();
      await Share.shareXFiles(files, text: 'LiDAR Scan Exports');
      debugPrint('✅ Files shared successfully: ${filePaths.length} files');
    } catch (e) {
      debugPrint('❌ Error sharing files: $e');
    }
  }
  
  /// Get file size in human readable format
  static Future<String> getFileSize(String filePath) async {
    try {
      final file = File(filePath);
      if (await file.exists()) {
        final bytes = await file.length();
        return _formatBytes(bytes);
      }
      return 'Unknown';
    } catch (e) {
      return 'Error';
    }
  }
  
  /// Get file creation date
  static Future<DateTime?> getFileDate(String filePath) async {
    try {
      final file = File(filePath);
      if (await file.exists()) {
        final stat = await file.stat();
        return stat.modified;
      }
      return null;
    } catch (e) {
      return null;
    }
  }
  
  /// Check if file exists
  static Future<bool> fileExists(String filePath) async {
    try {
      final file = File(filePath);
      return await file.exists();
    } catch (e) {
      return false;
    }
  }
  
  /// Delete a file
  static Future<bool> deleteFile(String filePath) async {
    try {
      final file = File(filePath);
      if (await file.exists()) {
        await file.delete();
        debugPrint('✅ File deleted: $filePath');
        return true;
      }
      return false;
    } catch (e) {
      debugPrint('❌ Error deleting file: $e');
      return false;
    }
  }
  
  /// Get app documents directory path
  static Future<String> getDocumentsPath() async {
    try {
      final directory = await getApplicationDocumentsDirectory();
      return directory.path;
    } catch (e) {
      debugPrint('❌ Error getting documents path: $e');
      return '';
    }
  }
  
  /// Get exports directory path
  static Future<String> getExportsPath() async {
    try {
      final documentsPath = await getDocumentsPath();
      return '$documentsPath/LiDAR_Exports';
    } catch (e) {
      debugPrint('❌ Error getting exports path: $e');
      return '';
    }
  }
  
  /// Format bytes to human readable string
  static String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
  }
  
  /// Get file extension
  static String getFileExtension(String filePath) {
    return filePath.split('.').last.toLowerCase();
  }
  
  /// Get file name without path
  static String getFileName(String filePath) {
    return filePath.split('/').last;
  }
  
  /// Check if file is a 3D model
  static bool is3DModel(String filePath) {
    final extension = getFileExtension(filePath);
    return ['usdz', 'obj', 'gltf', 'glb', 'ply'].contains(extension);
  }
}

/// Model for exported file information
class ExportedFile {
  final String path;
  final String name;
  final String extension;
  final String size;
  final DateTime? date;
  final bool is3DModel;
  
  ExportedFile({
    required this.path,
    required this.name,
    required this.extension,
    required this.size,
    required this.date,
    required this.is3DModel,
  });
  
  /// Create ExportedFile from file path
  static Future<ExportedFile> fromPath(String filePath) async {
    final name = FileSharingService.getFileName(filePath);
    final extension = FileSharingService.getFileExtension(filePath);
    final size = await FileSharingService.getFileSize(filePath);
    final date = await FileSharingService.getFileDate(filePath);
    final is3DModel = FileSharingService.is3DModel(filePath);
    
    return ExportedFile(
      path: filePath,
      name: name,
      extension: extension,
      size: size,
      date: date,
      is3DModel: is3DModel,
    );
  }
  
  @override
  String toString() {
    return 'ExportedFile(name: $name, size: $size, date: $date)';
  }
}

