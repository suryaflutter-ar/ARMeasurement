import 'package:flutter/material.dart';
import '../lidar_scanner.dart';
import 'obj_texture_viewer.dart';

class ScanPage extends StatefulWidget {
  const ScanPage({super.key});

  @override
  _ScanPageState createState() => _ScanPageState();
}

class _ScanPageState extends State<ScanPage> {
  bool scanning = false;
  String status = 'Idle';

  void start() async {
    try {
      setState(() { scanning = true; status = 'Starting...'; });
      await LidarScanner.startScan();
      setState(() { status = 'Scanning...'; });
    } catch (e) {
      setState(() { status = 'Error starting: $e'; scanning = false; });
    }
  }

  void stopAndExport() async {
    setState(() { status = 'Stopping and exporting...'; });
    try {
      final path = await LidarScanner.stopAndExport();
      setState(() { scanning = false; status = 'Exported: $path'; });
      
      // Navigate directly to Textured 3D Viewer
      if (mounted) {
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (context) => ObjTextureViewer(
              objFilePath: path,
            ),
          ),
        );
      }
    } catch (e) {
      setState(() { scanning = false; status = 'Export failed: $e'; });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('LiDAR Scanner (iOS)')),
      body: Padding(
        padding: EdgeInsets.all(16),
        child: Column(children: [
          Text(status),
          SizedBox(height: 20),
          ElevatedButton(
            onPressed: scanning ? null : start,
            child: Text('Start Scan')
          ),
          ElevatedButton(
            onPressed: scanning ? stopAndExport : null,
            child: Text('Stop & Export')
          ),
        ]),
      ),
    );
  }
}
