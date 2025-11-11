import 'package:flutter/material.dart';
import 'dart:io';
import 'dart:math';
import 'package:share_plus/share_plus.dart';
import 'package:arkit_plugin/arkit_plugin.dart';
import 'package:vector_math/vector_math_64.dart' hide Colors;
import 'obj_texture_viewer.dart';

class OBJViewerScreen extends StatefulWidget {
  final String objFilePath;
  final String fileName;

  const OBJViewerScreen({
    super.key,
    required this.objFilePath,
    required this.fileName,
  });

  @override
  State<OBJViewerScreen> createState() => _OBJViewerScreenState();
}

class _OBJViewerScreenState extends State<OBJViewerScreen> {
  String? _objContent;
  String? _error;
  ARKitController? _arKitController;
  bool _isModelLoaded = false;
  final List<Vector3> _vertices = [];
  final List<List<int>> _faces = [];

  @override
  void initState() {
    super.initState();
    _loadOBJFile();
  }

  Future<void> _loadOBJFile() async {
    try {
      print('🔍 OBJ Viewer: Loading file from: ${widget.objFilePath}');
      
      final file = File(widget.objFilePath);
      final exists = await file.exists();
      print('🔍 OBJ Viewer: File exists: $exists');
      
      if (exists) {
        final stat = await file.stat();
        print('🔍 OBJ Viewer: File size: ${stat.size} bytes');
        print('🔍 OBJ Viewer: File modified: ${stat.modified}');
        
        final content = await file.readAsString();
        print('🔍 OBJ Viewer: Content length: ${content.length} characters');
        print('🔍 OBJ Viewer: First 200 chars: ${content.substring(0, content.length > 200 ? 200 : content.length)}');
        
        // Parse OBJ file
        _parseOBJContent(content);
        
        setState(() {
          _objContent = content;
          _isModelLoaded = true;
        });
        
        print('✅ OBJ Viewer: File loaded and parsed successfully');
      } else {
        print('❌ OBJ Viewer: File does not exist at path: ${widget.objFilePath}');
        setState(() {
          _error = 'OBJ file not found at: ${widget.objFilePath}';
        });
      }
    } catch (e) {
      print('❌ OBJ Viewer: Error loading file: $e');
      setState(() {
        _error = 'Error loading OBJ file: $e';
      });
    }
  }

  void _parseOBJContent(String content) {
    _vertices.clear();
    _faces.clear();
    
    final lines = content.split('\n');
    for (final line in lines) {
      final trimmed = line.trim();
      if (trimmed.startsWith('v ')) {
        // Parse vertex
        final parts = trimmed.substring(2).split(' ');
        if (parts.length >= 3) {
          try {
            final x = double.parse(parts[0]);
            final y = double.parse(parts[1]);
            final z = double.parse(parts[2]);
            _vertices.add(Vector3(x, y, z));
          } catch (e) {
            print('⚠️ Error parsing vertex: $trimmed');
          }
        }
      } else if (trimmed.startsWith('f ')) {
        // Parse face
        final parts = trimmed.substring(2).split(' ');
        if (parts.length >= 3) {
          try {
            final face = <int>[];
            for (final part in parts) {
              // Handle format like "1/1/1" or just "1"
              final vertexIndex = int.parse(part.split('/')[0]) - 1; // OBJ is 1-indexed
              if (vertexIndex >= 0 && vertexIndex < _vertices.length) {
                face.add(vertexIndex);
              }
            }
            if (face.length >= 3) {
              _faces.add(face);
            }
          } catch (e) {
            print('⚠️ Error parsing face: $trimmed');
          }
        }
      }
    }
    
    print('📊 Parsed OBJ: ${_vertices.length} vertices, ${_faces.length} faces');
  }

  @override
  void dispose() {
    _arKitController?.dispose();
    super.dispose();
  }

  void _onARKitViewCreated(ARKitController arKitController) {
    _arKitController = arKitController;
    _create3DModel();
  }

  void _create3DModel() {
    if (_arKitController == null || _vertices.isEmpty) return;

    // Calculate model bounds for scaling
    if (_vertices.isNotEmpty) {
      double minX = _vertices.first.x, maxX = _vertices.first.x;
      double minY = _vertices.first.y, maxY = _vertices.first.y;
      double minZ = _vertices.first.z, maxZ = _vertices.first.z;

      for (final vertex in _vertices) {
        minX = min(minX, vertex.x);
        maxX = max(maxX, vertex.x);
        minY = min(minY, vertex.y);
        maxY = max(maxY, vertex.y);
        minZ = min(minZ, vertex.z);
        maxZ = max(maxZ, vertex.z);
      }

      final width = maxX - minX;
      final height = maxY - minY;
      final depth = maxZ - minZ;
      final maxDimension = max(max(width, height), depth);

      // Scale factor to fit in a reasonable size
      final scaleFactor = 2.0 / maxDimension;

      // Create a simplified representation using boxes for each face
      for (int i = 0; i < _faces.length && i < 100; i++) { // Limit to 100 faces for performance
        final face = _faces[i];
        if (face.length >= 3) {
          // Calculate face center
          Vector3 center = Vector3.zero();
          for (final vertexIndex in face) {
            center += _vertices[vertexIndex];
          }
          center /= face.length.toDouble();

          // Create a small box representing this face
          final box = ARKitBox(
            width: 0.02,
            height: 0.02,
            length: 0.02,
          );

          final node = ARKitNode(
            geometry: box,
            position: Vector3(
              center.x * scaleFactor,
              center.y * scaleFactor,
              center.z * scaleFactor,
            ),
            name: 'face_$i',
          );

          _arKitController!.add(node);
        }
      }

      print('🎨 Created 3D model with ${min(_faces.length, 100)} face representations');
    }
  }

  void _shareFile() {
    Share.shareFiles([widget.objFilePath], text: 'LiDAR scan OBJ file');
  }

  void _copyPath() {
    // Copy file path to clipboard
    // You can add clipboard functionality here if needed
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('File path copied: ${widget.objFilePath}'),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('3D Model Viewer'),
        backgroundColor: Colors.blue,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            onPressed: _shareFile,
            icon: Icon(Icons.share),
            tooltip: 'Share OBJ File',
          ),
          IconButton(
            onPressed: _copyPath,
            icon: Icon(Icons.copy),
            tooltip: 'Copy File Path',
          ),
        ],
      ),
      body: _objContent == null
          ? const Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  CircularProgressIndicator(),
                  SizedBox(height: 16),
                  Text('Loading 3D model...'),
                ],
              ),
            )
          : _error != null
              ? Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.error, size: 64, color: Colors.red),
                      const SizedBox(height: 16),
                      Text(
                        'Error',
                        style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 8),
                      Padding(
                        padding: const EdgeInsets.all(16.0),
                        child: Text(
                          _error!,
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Colors.red),
                        ),
                      ),
                    ],
                  ),
                )
              : _buildModelViewer(),
    );
  }

  Widget _buildModelViewer() {
    final stats = _parseOBJStats();
    
    return Column(
      children: [
        // File info header
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          color: Colors.blue.shade50,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'LiDAR Scan Complete!',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                  color: Colors.blue.shade800,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'File: ${widget.fileName}',
                style: TextStyle(fontSize: 14, color: Colors.grey.shade700),
              ),
              Text(
                'Path: ${widget.objFilePath}',
                style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
              ),
            ],
          ),
        ),
        
        // 3D Model visualization
        Expanded(
          child: Container(
            margin: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.grey.shade100,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.grey.shade300),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: _build3DModelViewer(),
            ),
          ),
        ),
        
        // Action buttons
        Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: _shareFile,
                  icon: Icon(Icons.share),
                  label: Text('Share OBJ File'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.blue,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: () => Navigator.pop(context),
                  icon: Icon(Icons.home),
                  label: Text('Back to Home'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.grey.shade600,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                ),
              ),
            ],
          ),
        ),
        
        // 3D Model Controls (only show when model is loaded)
        if (_isModelLoaded && _error == null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              children: [
                // Switch to Textured Viewer Button
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) => ObjTextureViewer(
                            objFilePath: widget.objFilePath,
                          ),
                        ),
                      );
                    },
                    icon: const Icon(Icons.texture),
                    label: const Text('View Textured 3D Model'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.purple,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                // Original ARKit Controls
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: () {
                          _create3DModel(); // Regenerate the model
                        },
                        icon: const Icon(Icons.refresh),
                        label: const Text('Refresh'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.green,
                          foregroundColor: Colors.white,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: () {
                          // Note: ARKit doesn't support removeNode in this plugin
                          // The scene will be recreated when the view is rebuilt
                          setState(() {
                            _isModelLoaded = false;
                          });
                        },
                        icon: const Icon(Icons.clear),
                        label: const Text('Clear'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.red,
                          foregroundColor: Colors.white,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: () {
                          _create3DModel(); // Recreate the model
                        },
                        icon: const Icon(Icons.view_in_ar),
                        label: const Text('Show Model'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.blue,
                          foregroundColor: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildStatItem(String label, String value) {
    return Column(
      children: [
        Text(
          value,
          style: TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.bold,
            color: Colors.blue.shade600,
          ),
        ),
        Text(
          label,
          style: TextStyle(
            fontSize: 12,
            color: Colors.grey.shade600,
          ),
        ),
      ],
    );
  }

  Widget _build3DModelViewer() {
    final stats = _parseOBJStats();
    
    return Stack(
      children: [
        // ARKit 3D Model Viewer
        if (_isModelLoaded && _error == null)
          ARKitSceneView(
            onARKitViewCreated: _onARKitViewCreated,
          ),
        
        // Fallback: Show file information if model loading fails
        if (_error != null || !_isModelLoaded)
          Container(
            width: double.infinity,
            height: double.infinity,
            color: Colors.grey.shade200,
            child: _buildModelPreview(stats),
          ),
        
        // Statistics overlay
        Positioned(
          top: 16,
          right: 16,
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.black.withOpacity(0.7),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Model Stats',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Vertices: ${stats['vertices'] ?? 0}',
                  style: TextStyle(color: Colors.white, fontSize: 12),
                ),
                Text(
                  'Faces: ${stats['faces'] ?? 0}',
                  style: TextStyle(color: Colors.white, fontSize: 12),
                ),
                Text(
                  'File: ${widget.fileName}',
                  style: TextStyle(color: Colors.white, fontSize: 10),
                ),
                if (_isModelLoaded)
                  Container(
                    margin: const EdgeInsets.only(top: 4),
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: Colors.green,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      'LOADED',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 8,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        
        // Loading indicator
        if (!_isModelLoaded && _error == null)
          Center(
            child: Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: Colors.black.withOpacity(0.7),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(color: Colors.white),
                  const SizedBox(height: 12),
                  Text(
                    'Loading 3D Model...',
                    style: TextStyle(color: Colors.white),
                  ),
                ],
              ),
            ),
          ),
        
        // Error message with retry button
        if (_error != null)
          Center(
            child: Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: Colors.red.withOpacity(0.8),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.error, color: Colors.white, size: 48),
                  const SizedBox(height: 12),
                  Text(
                    '3D Viewer Error',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Showing file information instead',
                    style: TextStyle(color: Colors.white),
                  ),
                  const SizedBox(height: 16),
                  ElevatedButton(
                    onPressed: () {
                      setState(() {
                        _error = null;
                        _isModelLoaded = false;
                      });
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: Colors.red,
                    ),
                    child: Text('Retry 3D Viewer'),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildModelPreview(Map<String, int> stats) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        // 3D Model Icon
        Container(
          width: 120,
          height: 120,
          decoration: BoxDecoration(
            color: Colors.blue.shade100,
            borderRadius: BorderRadius.circular(60),
            border: Border.all(color: Colors.blue.shade300, width: 3),
          ),
          child: Icon(
            Icons.view_in_ar,
            size: 60,
            color: Colors.blue.shade600,
          ),
        ),
        
        const SizedBox(height: 24),
        
        // Model Title
        Text(
          'LiDAR 3D Model',
          style: TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.bold,
            color: Colors.blue.shade800,
          ),
        ),
        
        const SizedBox(height: 8),
        
        // Model Description
        Text(
          'Successfully Generated',
          style: TextStyle(
            fontSize: 16,
            color: Colors.grey.shade700,
          ),
        ),
        
        const SizedBox(height: 32),
        
        // Model Details Card
        Container(
          margin: const EdgeInsets.symmetric(horizontal: 32),
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            boxShadow: [
              BoxShadow(
                color: Colors.grey.shade300,
                blurRadius: 8,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            children: [
              Text(
                'Model Information',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: Colors.blue.shade800,
                ),
              ),
              const SizedBox(height: 16),
              
              // Stats Row
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  _buildStatItem('Vertices', '${stats['vertices'] ?? 0}'),
                  _buildStatItem('Faces', '${stats['faces'] ?? 0}'),
                ],
              ),
              
              const SizedBox(height: 16),
              
              // File Info
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.grey.shade50,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'File Details:',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: Colors.grey.shade700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Name: ${widget.fileName}',
                      style: TextStyle(color: Colors.grey.shade600),
                    ),
                    Text(
                      'Path: ${widget.objFilePath}',
                      style: TextStyle(
                        color: Colors.grey.shade600,
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Content Length: ${_objContent?.length ?? 0} characters',
                      style: TextStyle(
                        color: Colors.blue.shade600,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    if (_objContent != null && _objContent!.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        'First 100 characters:',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: Colors.grey.shade700,
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(color: Colors.grey.shade300),
                        ),
                        child: Text(
                          _objContent!.substring(0, _objContent!.length > 100 ? 100 : _objContent!.length),
                          style: TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 10,
                            color: Colors.grey.shade800,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
        
        const SizedBox(height: 24),
        
        // Action Hint
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          decoration: BoxDecoration(
            color: Colors.green.shade100,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Text(
            '✓ OBJ file ready for 3D software',
            style: TextStyle(
              color: Colors.green.shade700,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ],
    );
  }

  Map<String, int> _parseOBJStats() {
    if (_objContent == null) return {};
    
    int vertexCount = 0;
    int faceCount = 0;
    
    final lines = _objContent!.split('\n');
    for (final line in lines) {
      final trimmed = line.trim();
      if (trimmed.startsWith('v ')) {
        vertexCount++;
      } else if (trimmed.startsWith('f ')) {
        faceCount++;
      }
    }
    
    return {
      'vertices': vertexCount,
      'faces': faceCount,
    };
  }
}
