import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_cube/flutter_cube.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

class ObjTextureViewer extends StatefulWidget {
  final String objFilePath;

  const ObjTextureViewer({super.key, required this.objFilePath});

  @override
  State<ObjTextureViewer> createState() => _ObjTextureViewerState();
}

class _ObjTextureViewerState extends State<ObjTextureViewer> {
  Object? _object;
  String? _status;
  bool _loading = true;
  String? _mtlPath;
  String? _texturePath;
  Map<String, dynamic> _fileInfo = {};

  @override
  void initState() {
    super.initState();
    _loadModel();
  }

  Future<void> _loadModel() async {
    try {
      final objFile = File(widget.objFilePath);
      if (!await objFile.exists()) {
        setState(() {
          _status = "❌ OBJ file not found";
          _loading = false;
        });
        return;
      }

      // Get file information
      final stat = await objFile.stat();
      _fileInfo = {
        'name': objFile.path.split('/').last,
        'size': '${(stat.size / 1024).toStringAsFixed(1)} KB',
        'modified': stat.modified.toString().substring(0, 19),
        'path': objFile.path,
      };

      // Ensure .mtl and texture (if present) are in same folder
      final dir = objFile.parent.path;
      print("📂 Loading model from $dir");

      // Check for MTL file
      final objName = objFile.path.split('/').last.split('.').first;
      final mtlFile = File('$dir/$objName.mtl');
      
      if (await mtlFile.exists()) {
        _mtlPath = mtlFile.path;
        print("📄 Found MTL file: $_mtlPath");
        
        // Parse MTL to find texture files
        await _parseMtlForTextures(mtlFile);
      }

      // Create the Object
      final obj = Object(fileName: widget.objFilePath);
      
      // Enable lighting for better visibility
      obj.lighting = true;

      setState(() {
        _object = obj;
        _loading = false;
        _status = "✅ Model loaded successfully";
      });
      
      print("🎨 3D Model loaded: ${_fileInfo['name']}");
    } catch (e) {
      setState(() {
        _status = "⚠️ Error loading model: $e";
        _loading = false;
      });
      print("❌ Error loading model: $e");
    }
  }

  Future<void> _parseMtlForTextures(File mtlFile) async {
    try {
      final content = await mtlFile.readAsString();
      final lines = content.split('\n');
      
      for (final line in lines) {
        final trimmed = line.trim();
        if (trimmed.startsWith('map_Kd ')) {
          // Found texture reference
          final textureName = trimmed.substring(7).trim();
          final dir = mtlFile.parent.path;
          final textureFile = File('$dir/$textureName');
          
          if (await textureFile.exists()) {
            _texturePath = textureFile.path;
            print("🖼️ Found texture: $_texturePath");
          } else {
            print("⚠️ Texture file not found: $textureName");
          }
        }
      }
    } catch (e) {
      print("❌ Error parsing MTL file: $e");
    }
  }

  Future<String?> _getLatestObjPath() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final files = Directory(dir.path)
          .listSync()
          .where((f) => f.path.endsWith('.obj'))
          .toList();

      if (files.isEmpty) return null;
      
      files.sort((a, b) => b.statSync().modified.compareTo(a.statSync().modified));
      return files.first.path;
    } catch (e) {
      print("❌ Error finding latest OBJ: $e");
      return null;
    }
  }

  void _shareFiles() {
    final files = <String>[widget.objFilePath];
    if (_mtlPath != null) files.add(_mtlPath!);
    if (_texturePath != null) files.add(_texturePath!);
    
    Share.shareFiles(files, text: 'LiDAR scan files');
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('3D Model Viewer'),
          backgroundColor: Colors.blue.shade700,
          foregroundColor: Colors.white,
        ),
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const CircularProgressIndicator(),
              const SizedBox(height: 16),
              Text(
                'Loading 3D Model...',
                style: TextStyle(
                  fontSize: 16,
                  color: Colors.grey.shade600,
                ),
              ),
              if (_fileInfo.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  _fileInfo['name'] ?? '',
                  style: TextStyle(
                    fontSize: 14,
                    color: Colors.grey.shade500,
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    }

    if (_object == null) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('3D Model Viewer'),
          backgroundColor: Colors.red.shade700,
          foregroundColor: Colors.white,
        ),
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.error_outline,
                size: 64,
                color: Colors.red.shade400,
              ),
              const SizedBox(height: 16),
              Text(
                _status ?? "Error loading OBJ",
                style: const TextStyle(fontSize: 16),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              ElevatedButton(
                onPressed: () {
                  setState(() {
                    _loading = true;
                    _object = null;
                  });
                  _loadModel();
                },
                child: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('3D Model'),
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            icon: const Icon(Icons.share),
            onPressed: _shareFiles,
            tooltip: 'Share Files',
          ),
        ],
      ),
       body: Stack(
         children: [
           // 3D Model Viewer
           Cube(
             onSceneCreated: (Scene scene) {
               scene.world.add(_object!);
               
               // Set camera position for better visibility
               scene.camera.position.z = 3.0;
               scene.camera.position.y = 1.5;
               scene.camera.position.x = 1.0;
               
               print("🌟 Scene created with OBJ model");
               print("📏 Camera position: ${scene.camera.position}");
               print("🔍 Model added to scene successfully");
             },
           ),
           
           // Camera Position Button (bottom-left)
           Positioned(
             bottom: 16,
             left: 16,
             child: FloatingActionButton(
               mini: true,
               onPressed: () {
                 // Force scene recreation with different camera position
                 setState(() {
                   _object = _object; // Trigger rebuild
                 });
               },
               tooltip: 'Reset Camera View',
               child: const Icon(Icons.center_focus_strong),
             ),
           ),
           
           // Status Overlay (top-right)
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
                 mainAxisSize: MainAxisSize.min,
                 children: [
                   Text(
                     '3D Model Viewer',
                     style: TextStyle(
                       color: Colors.yellow,
                       fontSize: 12,
                       fontWeight: FontWeight.bold,
                     ),
                   ),
                   const SizedBox(height: 4),
                   Text(
                     'File: ${_fileInfo['name'] ?? 'OBJ'}',
                     style: TextStyle(color: Colors.white, fontSize: 10),
                   ),
                   Text(
                     'Size: ${_fileInfo['size'] ?? 'Unknown'}',
                     style: TextStyle(color: Colors.white70, fontSize: 10),
                   ),
                   Text(
                     'Status: ${_status ?? 'Loading...'}',
                     style: TextStyle(color: Colors.green, fontSize: 10),
                   ),
                 ],
               ),
             ),
           ),
         ],
       ),
    );
  }
}
