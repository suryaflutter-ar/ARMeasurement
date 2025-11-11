import 'dart:async';
import 'dart:collection';
import 'package:flutter/services.dart';
import 'package:vector_math/vector_math_64.dart';

/// Real-time mesh data from LiDAR scanning
class MeshData {
  final List<Vector3> vertices;
  final List<int> indices;
  final List<Vector3> normals;
  final List<Vector2> texCoords;
  final DateTime timestamp;
  final String meshId;
  
  MeshData({
    required this.vertices,
    required this.indices,
    required this.normals,
    required this.texCoords,
    required this.timestamp,
    required this.meshId,
  });
  
  /// Create MeshData from platform channel data
  factory MeshData.fromMap(Map<dynamic, dynamic> data) {
    final verticesList = data['vertices'] as List<dynamic>? ?? [];
    final indicesList = data['indices'] as List<dynamic>? ?? [];
    final normalsList = data['normals'] as List<dynamic>? ?? [];
    final texCoordsList = data['texCoords'] as List<dynamic>? ?? [];
    
    return MeshData(
      vertices: verticesList.map((v) {
        if (v is Map) {
          return Vector3(
            (v['x'] as num?)?.toDouble() ?? 0.0,
            (v['y'] as num?)?.toDouble() ?? 0.0,
            (v['z'] as num?)?.toDouble() ?? 0.0,
          );
        }
        return Vector3.zero();
      }).toList(),
      indices: indicesList.cast<int>(),
      normals: normalsList.map((n) {
        if (n is Map) {
          return Vector3(
            (n['x'] as num?)?.toDouble() ?? 0.0,
            (n['y'] as num?)?.toDouble() ?? 0.0,
            (n['z'] as num?)?.toDouble() ?? 0.0,
          );
        }
        return Vector3(0, 1, 0);
      }).toList(),
      texCoords: texCoordsList.map((t) {
        if (t is Map) {
          return Vector2(
            (t['u'] as num?)?.toDouble() ?? 0.0,
            (t['v'] as num?)?.toDouble() ?? 0.0,
          );
        }
        return Vector2.zero();
      }).toList(),
      timestamp: DateTime.fromMillisecondsSinceEpoch(
        data['timestamp'] as int? ?? DateTime.now().millisecondsSinceEpoch,
      ),
      meshId: data['meshId'] as String? ?? 'unknown',
    );
  }
  
  /// Convert to Map for platform channel communication
  Map<String, dynamic> toMap() {
    return {
      'vertices': vertices.map((v) => {'x': v.x, 'y': v.y, 'z': v.z}).toList(),
      'indices': indices,
      'normals': normals.map((n) => {'x': n.x, 'y': n.y, 'z': n.z}).toList(),
      'texCoords': texCoords.map((t) => {'u': t.x, 'v': t.y}).toList(),
      'timestamp': timestamp.millisecondsSinceEpoch,
      'meshId': meshId,
    };
  }
  
  /// Convert to OBJ format string
  String toOBJString() {
    final buffer = StringBuffer();
    buffer.writeln('# LiDAR Scan Export');
    buffer.writeln('# Generated: ${timestamp.toIso8601String()}');
    buffer.writeln('# Vertices: ${vertices.length}, Faces: ${indices.length ~/ 3}');
    buffer.writeln();
    
    // Vertices
    for (final vertex in vertices) {
      buffer.writeln('v ${vertex.x} ${vertex.y} ${vertex.z}');
    }
    
    // Texture coordinates
    for (final texCoord in texCoords) {
      buffer.writeln('vt ${texCoord.x} ${texCoord.y}');
    }
    
    // Normals
    for (final normal in normals) {
      buffer.writeln('vn ${normal.x} ${normal.y} ${normal.z}');
    }
    
    // Faces
    for (int i = 0; i < indices.length; i += 3) {
      final v1 = indices[i] + 1;
      final v2 = indices[i + 1] + 1;
      final v3 = indices[i + 2] + 1;
      
      if (texCoords.isNotEmpty && normals.isNotEmpty) {
        buffer.writeln('f $v1/$v1/$v1 $v2/$v2/$v2 $v3/$v3/$v3');
      } else if (texCoords.isNotEmpty) {
        buffer.writeln('f $v1/$v1 $v2/$v2 $v3/$v3');
      } else {
        buffer.writeln('f $v1 $v2 $v3');
      }
    }
    
    return buffer.toString();
  }
  
  /// Get mesh statistics
  Map<String, dynamic> getStatistics() {
    return {
      'vertexCount': vertices.length,
      'faceCount': indices.length ~/ 3,
      'normalCount': normals.length,
      'texCoordCount': texCoords.length,
      'meshId': meshId,
      'timestamp': timestamp.toIso8601String(),
    };
  }
  
  /// Get face count
  int get faceCount => indices.length ~/ 3;
  
  /// Get vertex count
  int get vertexCount => vertices.length;
  
  @override
  String toString() {
    return 'MeshData(id: $meshId, vertices: ${vertices.length}, faces: ${indices.length ~/ 3})';
  }
}

/// Compressed mesh data for efficient transmission
class CompressedMesh {
  final List<int> vertices;
  final List<int> indices;
  final double compressionRatio;
  final String meshId;
  final DateTime timestamp;
  
  CompressedMesh({
    required this.vertices,
    required this.indices,
    required this.compressionRatio,
    required this.meshId,
    required this.timestamp,
  });
  
  /// Decompress to full MeshData
  MeshData decompress() {
    const precision = 1000; // 1mm precision
    
    final decompressedVertices = <Vector3>[];
    for (int i = 0; i < vertices.length; i += 3) {
      decompressedVertices.add(Vector3(
        vertices[i] / precision,
        vertices[i + 1] / precision,
        vertices[i + 2] / precision,
      ));
    }
    
    return MeshData(
      vertices: decompressedVertices,
      indices: indices,
      normals: [], // Will be calculated if needed
      texCoords: [], // Will be calculated if needed
      timestamp: timestamp,
      meshId: meshId,
    );
  }
}

/// LiDAR scanning service using platform channels
class LiDARService {
  static const platform = MethodChannel('lidar_scanner');
  static const EventChannel _eventChannel = EventChannel('lidar_scanner_events');
  
  final StreamController<MeshData> _meshStream = StreamController.broadcast();
  final StreamController<CompressedMesh> _compressedStream = StreamController.broadcast();
  final StreamController<String> _statusStream = StreamController.broadcast();
  final StreamController<Map<String, dynamic>> _progressStream = StreamController.broadcast();
  
  bool _isScanning = false;
  bool _isInitialized = false;
  
  /// Stream of real-time mesh data
  Stream<MeshData> get meshStream => _meshStream.stream;
  
  /// Stream of compressed mesh data
  Stream<CompressedMesh> get compressedStream => _compressedStream.stream;
  
  /// Stream of status updates
  Stream<String> get statusStream => _statusStream.stream;
  
  /// Stream of progress updates
  Stream<Map<String, dynamic>> get progressStream => _progressStream.stream;
  
  /// Test method channel connectivity with retry
  Future<bool> testConnectivity() async {
    for (int attempt = 1; attempt <= 3; attempt++) {
      try {
        print('🔍 Testing method channel connectivity (attempt $attempt/3)');
        final result = await platform.invokeMethod('test');
        print('✅ Method channel test successful: $result');
        return true;
      } on PlatformException catch (e) {
        print('❌ Method channel test failed (attempt $attempt): ${e.message}');
        if (e.code == 'missing_plugin' || e.message?.contains('No implementation found') == true) {
          print('❌ Method channel not registered - check iOS AppDelegate setup');
          
          // Wait before retry
          if (attempt < 3) {
            print('⏳ Waiting 2 seconds before retry...');
            await Future.delayed(const Duration(seconds: 2));
          }
        }
      } catch (e) {
        print('❌ Method channel test error (attempt $attempt): $e');
        if (attempt < 3) {
          await Future.delayed(const Duration(seconds: 1));
        }
      }
    }
    
    print('❌ Method channel test failed after 3 attempts');
    return false;
  }
  
  /// Initialize the LiDAR service
  Future<bool> initialize() async {
    if (_isInitialized) return true;
    
    try {
      // Set up method call handler
      platform.setMethodCallHandler(_handleMethodCall);
      
      // Set up event channel listener for progress updates
      _eventChannel.receiveBroadcastStream().listen(
        (dynamic data) {
          if (data is Map<String, dynamic>) {
            _progressStream.add(data);
            print('📊 Progress update: ${data['progress']} - ${data['message']}');
          }
        },
        onError: (error) {
          print('❌ EventChannel error: $error');
        },
      );
      
      // Initialize native side
      final result = await platform.invokeMethod('initialize');
      _isInitialized = result == true;
      
      if (_isInitialized) {
        _statusStream.add('LiDAR service initialized');
        print('✅ LiDAR service initialized');
      } else {
        _statusStream.add('Failed to initialize LiDAR service');
        print('❌ Failed to initialize LiDAR service');
      }
      
      return _isInitialized;
    } on PlatformException catch (e) {
      _statusStream.add('Platform error: ${e.message}');
      print('❌ Platform error: ${e.message}');
      
      // Check if it's a missing plugin error
      if (e.code == 'missing_plugin' || e.message?.contains('No implementation found') == true) {
        print('❌ LiDAR method channel not registered - check iOS AppDelegate');
        _statusStream.add('LiDAR method channel not available - check iOS setup');
      }
      
      return false;
    } catch (e) {
      _statusStream.add('Unexpected error: $e');
      print('❌ Unexpected error: $e');
      return false;
    }
  }
  
  /// Start LiDAR scanning
  Future<bool> startLiDARScan() async {
    if (!_isInitialized) {
      final initialized = await initialize();
      if (!initialized) return false;
    }
    
    if (_isScanning) return true;
    
    try {
      final result = await platform.invokeMethod('startLiDARScanning');
      _isScanning = result == true;
      
      if (_isScanning) {
        _statusStream.add('LiDAR scanning started');
        print('🚀 LiDAR scanning started');
      } else {
        _statusStream.add('Failed to start LiDAR scanning');
        print('❌ Failed to start LiDAR scanning');
      }
      
      return _isScanning;
    } on PlatformException catch (e) {
      _statusStream.add('Failed to start scanning: ${e.message}');
      print('❌ Failed to start scanning: ${e.message}');
      return false;
    }
  }
  
  /// Stop LiDAR scanning
  Future<bool> stopLiDARScan() async {
    if (!_isScanning) return true;
    
    try {
      final result = await platform.invokeMethod('stopLiDARScanning');
      _isScanning = false;
      
      if (result == true) {
        _statusStream.add('LiDAR scanning stopped');
        print('⏹️ LiDAR scanning stopped');
      } else {
        _statusStream.add('Failed to stop LiDAR scanning');
        print('❌ Failed to stop LiDAR scanning');
      }
      
      return result == true;
    } on PlatformException catch (e) {
      _statusStream.add('Failed to stop scanning: ${e.message}');
      print('❌ Failed to stop scanning: ${e.message}');
      return false;
    }
  }
  
  /// Export current mesh to file
  Future<String?> exportMesh(ExportFormat format) async {
    try {
      final result = await platform.invokeMethod('exportMesh', {
        'format': format.name,
      });
      
      if (result is String) {
        _statusStream.add('Mesh exported to Documents folder: $result');
        print('💾 Mesh exported to Documents folder: $result');
        return result;
      } else {
        _statusStream.add('Failed to export mesh');
        print('❌ Failed to export mesh');
        return null;
      }
    } on PlatformException catch (e) {
      _statusStream.add('Export error: ${e.message}');
      print('❌ Export error: ${e.message}');
      return null;
    }
  }
  
  /// Get list of exported files
  Future<List<String>> getExportedFiles() async {
    try {
      final result = await platform.invokeMethod('getExportedFiles');
      if (result is List) {
        return result.cast<String>();
      }
      return [];
    } on PlatformException catch (e) {
      print('❌ Error getting exported files: ${e.message}');
      return [];
    }
  }
  
  /// Handle method calls from native side
  Future<dynamic> _handleMethodCall(MethodCall call) async {
    switch (call.method) {
      case 'meshUpdate':
        try {
          final meshData = MeshData.fromMap(Map<String, dynamic>.from(call.arguments));
          _meshStream.add(meshData);
          print('📦 Received mesh update: ${meshData.vertexCount} vertices, ${meshData.faceCount} faces');
        } catch (e) {
          print('❌ Error processing mesh update: $e');
        }
        break;
        
      case 'compressedMeshUpdate':
        try {
          final compressedData = call.arguments as Map<String, dynamic>;
          final compressedMesh = CompressedMesh(
            vertices: List<int>.from(compressedData['vertices'] ?? []),
            indices: List<int>.from(compressedData['indices'] ?? []),
            compressionRatio: compressedData['compressionRatio']?.toDouble() ?? 0.0,
            meshId: compressedData['meshId'] as String? ?? 'unknown',
            timestamp: DateTime.fromMillisecondsSinceEpoch(
              compressedData['timestamp'] as int? ?? DateTime.now().millisecondsSinceEpoch,
            ),
          );
          _compressedStream.add(compressedMesh);
          print('📦 Received compressed mesh: ${compressedMesh.vertices.length} vertices');
        } catch (e) {
          print('❌ Error processing compressed mesh: $e');
        }
        break;
        
      case 'statusUpdate':
        final status = call.arguments as String? ?? 'Unknown status';
        _statusStream.add(status);
        print('📊 Status: $status');
        break;
        
      case 'onTextureMappingComplete':
        final textureData = call.arguments as Map<String, dynamic>;
        _statusStream.add('Texture mapping completed');
        print('✅ Texture mapping completed: ${textureData['textureSize']}');
        break;
        
      case 'onFrameCaptured':
        final frameData = call.arguments as Map<String, dynamic>;
        _statusStream.add('Frame captured: ${frameData['frameNumber']}');
        print('📸 Frame captured: ${frameData['frameNumber']}');
        break;
        
      case 'exportComplete':
        final exportData = call.arguments as Map<String, dynamic>;
        _statusStream.add('Export completed: ${exportData['objPath']}');
        print('✅ Export completed: ${exportData['objPath']}');
        break;
        
      default:
        print('❌ Unknown method call: ${call.method}');
    }
  }
  
  /// Dispose resources
  void dispose() {
    _meshStream.close();
    _compressedStream.close();
    _statusStream.close();
  }
}

/// Export format enumeration
enum ExportFormat { obj, gltf, usdz, ply }

/// Frame rate optimizer for real-time performance
class FrameRateOptimizer {
  static const targetFPS = 30;
  static const frameInterval = 1000 ~/ targetFPS; // 33ms per frame
  
  DateTime _lastFrameTime = DateTime.now();
  
  bool shouldProcessFrame() {
    final now = DateTime.now();
    final elapsed = now.difference(_lastFrameTime).inMilliseconds;
    
    if (elapsed >= frameInterval) {
      _lastFrameTime = now;
      return true;
    }
    
    return false;
  }
  
  void reset() {
    _lastFrameTime = DateTime.now();
  }
}

/// Mesh memory manager for efficient memory usage
class MeshMemoryManager {
  final int _maxMeshCount;
  final Queue<MeshData> _meshQueue = Queue();
  
  MeshMemoryManager({int maxMeshCount = 10}) : _maxMeshCount = maxMeshCount;
  
  void addMesh(MeshData mesh) {
    _meshQueue.add(mesh);
    
    // Remove oldest mesh if over limit
    if (_meshQueue.length > _maxMeshCount) {
      final oldestMesh = _meshQueue.removeFirst();
      _disposeMesh(oldestMesh);
    }
  }
  
  List<MeshData> getAllMeshes() {
    return List.from(_meshQueue);
  }
  
  MeshData? getLatestMesh() {
    return _meshQueue.isNotEmpty ? _meshQueue.last : null;
  }
  
  void _disposeMesh(MeshData mesh) {
    // Clean up resources if needed
    print('🗑️ Disposed mesh: ${mesh.meshId}');
  }
  
  void clear() {
    _meshQueue.clear();
  }
}
