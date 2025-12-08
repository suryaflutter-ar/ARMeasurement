import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'dart:io';
import 'package:archive/archive_io.dart';
import 'package:uuid/uuid.dart';
import 'package:path_provider/path_provider.dart';
import '../../../../models/floor_plan.dart';
import '../../../../services/floor_plan_storage_service.dart';
import '../../../../bloc/recent_floor_plans_bloc.dart';
import '../../../../bloc/recent_floor_plans_event.dart';

enum ProcessingMode {
  full,
  medium,
  raw,
  preview,
}

class ProcessScreen extends StatefulWidget {
  final String exportPath;
  
  const ProcessScreen({
    super.key,
    required this.exportPath,
  });

  @override
  State<ProcessScreen> createState() => _ProcessScreenState();
}

class _ProcessScreenState extends State<ProcessScreen> {
  final TextEditingController _titleController = TextEditingController();
  ProcessingMode _selectedMode = ProcessingMode.medium;
  List<String> _capturedImages = [];
  
  // Upload state
  bool _isUploading = false;
  bool _isProcessing = false;
  double _uploadProgress = 0.0;

  @override
  void initState() {
    super.initState();
    // Prefill with current date in "28 Nov 2025" format
    final now = DateTime.now();
    final months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 
                    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    _titleController.text = '${now.day} ${months[now.month - 1]} ${now.year}';
    
    // Load captured images from export path
    _loadCapturedImages();
  }
  
  Future<void> _loadCapturedImages() async {
    try {
      // Export path is the zip file: /Documents/scan_1764344620.zip
      // The actual folder should be: /Documents/scan_1764344620/photos
      String exportPath = widget.exportPath;
      
      // Extract scan folder name from zip filename (e.g., scan_1764344620 from scan_1764344620.zip)
      String scanFolderName = '';
      if (exportPath.endsWith('.zip')) {
        final zipFileName = exportPath.split('/').last; // scan_1764344620.zip
        scanFolderName = zipFileName.substring(0, zipFileName.length - 4); // scan_1764344620
      } else {
        scanFolderName = exportPath.split('/').last;
      }
      
      // Get the Documents directory path (everything before the zip filename)
      final documentsPath = exportPath.substring(0, exportPath.lastIndexOf('/'));
      
      // First, check if the scan folder itself exists
      final scanFolder = Directory('$documentsPath/$scanFolderName');
      debugPrint('📸 Checking if scan folder exists: ${scanFolder.path}');
      
      if (!await scanFolder.exists()) {
        debugPrint('⚠️ Scan folder does not exist, checking for zip file...');
        
        // Check if zip file exists
        final zipFile = File(widget.exportPath);
        if (await zipFile.exists()) {
          debugPrint('📦 Zip file found, extracting...');
          try {
            // Extract zip file using archive package
            extractFileToDisk(widget.exportPath, scanFolder.path);
            debugPrint('✅ Zip file extracted successfully to: ${scanFolder.path}');
            
            // Wait a moment for file system to sync
            await Future.delayed(const Duration(milliseconds: 500));
            
            // Verify extraction by listing contents
            if (await scanFolder.exists()) {
              try {
                final contents = await scanFolder.list().toList();
                debugPrint('📸 Extracted folder contents:');
                for (final item in contents) {
                  final name = item.path.split('/').last;
                  debugPrint('   - $name');
                }
              } catch (e) {
                debugPrint('⚠️ Error listing extracted folder: $e');
              }
            }
          } catch (e) {
            debugPrint('❌ Error extracting zip file: $e');
          }
        } else {
          debugPrint('⚠️ Zip file not found at: ${widget.exportPath}');
        }
      } else {
        debugPrint('✅ Scan folder exists!');
        // List contents to verify
        try {
          final contents = await scanFolder.list().toList();
          debugPrint('📸 Scan folder contents:');
          for (final item in contents) {
            final name = item.path.split('/').last;
            debugPrint('   - $name');
          }
        } catch (e) {
          debugPrint('⚠️ Error listing scan folder: $e');
        }
      }
      
      // Try multiple possible locations for the photos folder
      final possiblePaths = [
        // Primary: Documents/scan_XXXXX/photos
        '$documentsPath/$scanFolderName/photos',
        // Nested structure: Documents/scan_XXXXX/scan_XXXXX/photos (when zip is extracted)
        '$documentsPath/$scanFolderName/$scanFolderName/photos',
        // Alternative: Developer/Documents/scan_XXXXX/photos
        '${documentsPath.replaceAll('/Documents/', '/Developer/Documents/')}/$scanFolderName/photos',
        // Nested in Developer: Developer/Documents/scan_XXXXX/scan_XXXXX/photos
        '${documentsPath.replaceAll('/Documents/', '/Developer/Documents/')}/$scanFolderName/$scanFolderName/photos',
        // If export path was already the folder (without .zip)
        exportPath.endsWith('.zip') 
            ? '${exportPath.substring(0, exportPath.length - 4)}/photos'
            : '$exportPath/photos',
      ];
      
      Directory? foundPhotosFolder;
      
      for (final path in possiblePaths) {
        final photosFolder = Directory(path);
        debugPrint('📸 Trying photos path: ${photosFolder.path}');
        if (await photosFolder.exists()) {
          foundPhotosFolder = photosFolder;
          debugPrint('✅ Found photos folder at: ${photosFolder.path}');
          break;
        }
      }
      
      if (foundPhotosFolder != null) {
        // List all files in the photos folder
        final files = await foundPhotosFolder.list().toList();
        
        // Filter for .jpg files and sort them
        final imageFiles = files
            .whereType<FileSystemEntity>()
            .where((file) {
              if (file is File) {
                final name = file.path.toLowerCase();
                return name.endsWith('.jpg') || name.endsWith('.jpeg');
              }
              return false;
            })
            .map((file) => file.path)
            .toList()
          ..sort(); // Sort alphabetically (photo_0000398059287.jpg format)
        
        debugPrint('📸 Found ${imageFiles.length} images in photos folder');
        
        if (mounted) {
          setState(() {
            _capturedImages = imageFiles;
          });
        }
      } else {
        debugPrint('⚠️ Photos folder not found in any of the tried paths');
        debugPrint('📸 Export path was: ${widget.exportPath}');
        debugPrint('📸 Scan folder name: $scanFolderName');
        debugPrint('📸 Documents path: $documentsPath');
        if (mounted) {
          setState(() {
            _capturedImages = [];
          });
        }
      }
    } catch (e) {
      debugPrint('Error loading captured images: $e');
      debugPrint('Stack trace: ${StackTrace.current}');
      // Fallback to empty list
      if (mounted) {
        setState(() {
          _capturedImages = [];
        });
      }
    }
  }

  @override
  void dispose() {
    _titleController.dispose();
    super.dispose();
  }

  String _getDescription(ProcessingMode mode) {
    switch (mode) {
      case ProcessingMode.full:
        return 'Full processing with complete detail and maximum quality. Best for professional use and comprehensive analysis.';
      case ProcessingMode.medium:
        return 'Provides a good balance of resolution and usability. Best for game engines and mobile.';
      case ProcessingMode.raw:
        return 'Maximum quality processing with highest resolution. Best for professional use and detailed analysis.';
      case ProcessingMode.preview:
        return 'Quick preview mode for fast visualization. Lower quality but fastest processing time.';
    }
  }

  IconData _getIcon(ProcessingMode mode) {
    switch (mode) {
      case ProcessingMode.full:
        return Icons.arrow_drop_up; // Single upward triangle
      case ProcessingMode.medium:
        return Icons.keyboard_double_arrow_up; // Double upward triangles
      case ProcessingMode.raw:
        return Icons.grid_4x4; // 4x4 grid
      case ProcessingMode.preview:
        return Icons.grid_3x3; // 3x3 grid (Dense in screenshot)
    }
  }

  @override
  Widget build(BuildContext context) {
    // Detect device type (iPad vs iPhone)
    final shortestSide = MediaQuery.of(context).size.shortestSide;
    final isTablet = shortestSide >= 600;
    
    return Scaffold(
      backgroundColor: const Color(0xFFF5F5F5),
      body: SafeArea(
        child: Column(
          children: [
            // Header with close button and refresh button
            Container(
              color: const Color(0xFFF5F5F5), // Same as body color
              padding: EdgeInsets.only(
                top: isTablet ? 8 : 4,
                bottom: isTablet ? 20 : 16,
                left: isTablet ? 20 : 16,
                right: isTablet ? 20 : 16,
              ),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  // Centered title
                  Text(
                    'Process Images',
                    style: TextStyle(
                      fontSize: isTablet ? 16 : 14,
                      fontWeight: FontWeight.normal,
                    ),
                  ),
                  // Close button on right (disabled during upload/processing)
                  Align(
                    alignment: Alignment.centerRight,
                    child: IconButton(
                      icon: Icon(
                        Icons.close,
                        color: (_isUploading || _isProcessing) 
                            ? Colors.grey 
                            : Colors.black,
                        size: isTablet ? 24 : 20,
                      ),
                      onPressed: (_isUploading || _isProcessing)
                          ? null // Disable during upload/processing
                          : () {
                              // Navigate back to home screen
                              Navigator.of(context).popUntil((route) => route.isFirst);
                            },
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                    ),
                  ),
                ],
              ),
            ),
            
            // Body content
            Expanded(
              child: SingleChildScrollView(
                padding: EdgeInsets.symmetric(
                  horizontal: isTablet ? 24 : 20,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Capture Title Section
                    Text(
                      'Capture title',
                      style: TextStyle(
                        fontSize: isTablet ? 16 : 14,
                        fontWeight: FontWeight.w500,
                        color: Colors.grey.shade700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _titleController,
                      enabled: !_isUploading && !_isProcessing, // Disable during upload/processing
                      decoration: InputDecoration(
                        filled: true,
                        fillColor: _isUploading || _isProcessing 
                            ? Colors.grey.shade100 
                            : Colors.white,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: BorderSide(color: Colors.grey.shade300),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: BorderSide(color: Colors.grey.shade300),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: BorderSide(color: Colors.grey.shade400),
                        ),
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: isTablet ? 16 : 12,
                          vertical: isTablet ? 16 : 12,
                        ),
                      ),
                      style: TextStyle(
                        fontSize: isTablet ? 16 : 14,
                      ),
                    ),
                    const SizedBox(height: 24),
                    
                    // Processing Mode Buttons - Single container with all tabs
                    Container(
                      decoration: BoxDecoration(
                        color: Colors.white,
                        border: Border.all(
                          color: Colors.grey.shade300,
                          width: 1,
                        ),
                        borderRadius: BorderRadius.zero,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: _buildModeButton(
                              context,
                              ProcessingMode.full,
                              'Full',
                              isTablet,
                            ),
                          ),
                          Expanded(
                            child: _buildModeButton(
                              context,
                              ProcessingMode.medium,
                              'Medium',
                              isTablet,
                            ),
                          ),
                          Expanded(
                            child: _buildModeButton(
                              context,
                              ProcessingMode.raw,
                              'Raw',
                              isTablet,
                            ),
                          ),
                          Expanded(
                            child: _buildModeButton(
                              context,
                              ProcessingMode.preview,
                              'Preview',
                              isTablet,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    
                    // Description Text
                    Text(
                      _getDescription(_selectedMode),
                      style: TextStyle(
                        fontSize: isTablet ? 14 : 12,
                        color: Colors.grey.shade600,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 24),
                    
                    // Captured Images Grid
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Text(
                          'Captured Images',
                          style: TextStyle(
                            fontSize: isTablet ? 16 : 14,
                            fontWeight: FontWeight.w500,
                            color: Colors.grey.shade700,
                          ),
                        ),
                        if (_capturedImages.isNotEmpty)
                          Text(
                            '${_capturedImages.length} photos',
                            style: TextStyle(
                              fontSize: isTablet ? 14 : 12,
                              fontWeight: FontWeight.normal,
                              color: Colors.grey.shade600,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    _buildImageGrid(isTablet),
                    const SizedBox(height: 16),
                    _buildCaptureGuidance(isTablet),
                  ],
                ),
              ),
            ),
            
            // Bottom button or upload progress
            Container(
              color: const Color(0xFFF5F5F5), // Same as header and body
              padding: EdgeInsets.all(isTablet ? 24 : 20),
              child: _isUploading || _isProcessing
                  ? _buildUploadProgress(isTablet)
                  : SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        onPressed: _handleUploadAndProcess,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.black,
                          padding: EdgeInsets.symmetric(
                            vertical: isTablet ? 12 : 10,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                        child: Text(
                          'Upload & Process',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: isTablet ? 14 : 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildModeButton(
    BuildContext context,
    ProcessingMode mode,
    String label,
    bool isTablet,
  ) {
    final isSelected = _selectedMode == mode;
    
    return GestureDetector(
      onTap: () {
        setState(() {
          _selectedMode = mode;
        });
      },
      child: Container(
        padding: EdgeInsets.symmetric(
          vertical: isTablet ? 14 : 12,
          horizontal: isTablet ? 10 : 8,
        ),
        decoration: BoxDecoration(
          color: isSelected ? Colors.white : Colors.grey.shade200,
          borderRadius: BorderRadius.zero, // No radius
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              _getIcon(mode),
              size: isTablet ? 22 : 20,
              color: Colors.black,
            ),
            SizedBox(height: isTablet ? 6 : 4),
            Text(
              label,
              style: TextStyle(
                fontSize: isTablet ? 13 : 12,
                fontWeight: isSelected ? FontWeight.w600 : FontWeight.normal,
                color: Colors.black,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildImageGrid(bool isTablet) {
    // Show first 30 images (3 rows x 10 columns in portrait)
    final displayCount = 30;
    final imagesToShow = _capturedImages.take(displayCount).toList();
    final hasMore = _capturedImages.length > displayCount;
    
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 10, // 10 columns per row in portrait
        crossAxisSpacing: isTablet ? 6 : 4,
        mainAxisSpacing: isTablet ? 6 : 4,
        childAspectRatio: 0.75, // Increased height (taller images)
      ),
      itemCount: imagesToShow.length,
      itemBuilder: (context, index) {
        final isLastItem = index == imagesToShow.length - 1 && hasMore;
        
        return Stack(
          fit: StackFit.expand,
          children: [
            // Image placeholder (replace with actual image widget)
            Container(
              decoration: BoxDecoration(
                color: Colors.grey.shade200,
                borderRadius: BorderRadius.circular(4),
                border: Border.all(
                  color: Colors.grey.shade300,
                  width: 1,
                ),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: _capturedImages[index].isNotEmpty
                    ? Image.file(
                        File(_capturedImages[index]),
                        fit: BoxFit.cover,
                        errorBuilder: (context, error, stackTrace) {
                          return Center(
                            child: Icon(
                              Icons.image,
                              size: isTablet ? 50 : 40,
                              color: Colors.grey.shade400,
                            ),
                          );
                        },
                      )
                    : Center(
                        child: Icon(
                          Icons.image,
                          size: isTablet ? 50 : 40,
                          color: Colors.grey.shade400,
                        ),
                      ),
              ),
            ),
            // "View more" icon on top of last item
            if (isLastItem)
              Positioned(
                top: isTablet ? 6 : 4,
                right: isTablet ? 6 : 4,
                child: Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: isTablet ? 6 : 4,
                    vertical: isTablet ? 3 : 2,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.add_circle_outline,
                        color: Colors.white,
                        size: isTablet ? 14 : 12,
                      ),
                      const SizedBox(width: 3),
                      Text(
                        'View more',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: isTablet ? 10 : 8,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _buildCaptureGuidance(bool isTablet) {
    final photoCount = _capturedImages.length;

    String headline;
    Color headlineColor;
    String detail;

    if (photoCount == 0) {
      headline = 'No photos found for this scan';
      headlineColor = Colors.red.shade600;
      detail =
          'Try re-running the LiDAR scan and wait a bit before finishing so the app can capture enough views of the room.';
    } else if (photoCount < 80) {
      headline = 'Coverage may be too low';
      headlineColor = Colors.orange.shade700;
      detail =
          'For a typical room, aim for around 120–220 photos. Move slowly around the perimeter and look at each wall, floor, and ceiling.';
    } else if (photoCount > 320) {
      headline = 'You captured many photos (${photoCount.toString()})';
      headlineColor = Colors.orange.shade700;
      detail =
          'Next time, move in a smooth loop around the room without pacing back and forth over the same path. Pause briefly at corners and avoid spinning in place.';
    } else {
      headline = 'Nice capture – good photo count ($photoCount)';
      headlineColor = Colors.green.shade700;
      detail =
          'You are in the recommended range (≈120–220 photos). Keep walking slowly around the room, covering all walls and the floor/ceiling without stopping too long in one spot.';
    }

    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(isTablet ? 14 : 12),
      decoration: BoxDecoration(
        color: Colors.grey.shade100,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: Colors.grey.shade300,
          width: 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            headline,
            style: TextStyle(
              fontSize: isTablet ? 14 : 13,
              fontWeight: FontWeight.w600,
              color: headlineColor,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            detail,
            style: TextStyle(
              fontSize: isTablet ? 12 : 11,
              color: Colors.grey.shade700,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Tip: avoid duplicate captures by walking in a single loop, keeping ~20–30 cm between positions and briefly pausing when turning corners.',
            style: TextStyle(
              fontSize: isTablet ? 11 : 10,
              color: Colors.grey.shade600,
              height: 1.3,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildUploadProgress(bool isTablet) {
    if (_isProcessing) {
      // Processing state - just text, no loader
      return Center(
        child: Text(
          'PROCESSING...',
          style: TextStyle(
            fontSize: isTablet ? 16 : 14,
            fontWeight: FontWeight.w500,
            color: Colors.black,
          ),
        ),
      );
    }

    // Uploading state with progress in Column
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Uploading text
        Text(
          'Uploading',
          style: TextStyle(
            fontSize: isTablet ? 16 : 14,
            fontWeight: FontWeight.w500,
            color: Colors.black,
          ),
        ),
        const SizedBox(height: 16),
        // Circular progress indicator with percentage
        Stack(
          alignment: Alignment.center,
          children: [
            SizedBox(
              width: isTablet ? 50 : 40,
              height: isTablet ? 50 : 40,
              child: CircularProgressIndicator(
                value: _uploadProgress,
                strokeWidth: 3,
                valueColor: const AlwaysStoppedAnimation<Color>(Colors.black),
                backgroundColor: Colors.grey.shade300,
              ),
            ),
            Text(
              '${(_uploadProgress * 100).toInt()}%',
              style: TextStyle(
                fontSize: isTablet ? 12 : 10,
                fontWeight: FontWeight.w600,
                color: Colors.black,
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        // Don't close screen message
        Text(
          'Don\'t close screen until finish the upload',
          style: TextStyle(
            fontSize: isTablet ? 12 : 11,
            fontWeight: FontWeight.normal,
            color: Colors.grey.shade600,
          ),
          textAlign: TextAlign.center,
        ),
      ],
    );
  }

  Future<void> _handleUploadAndProcess() async {
    // Get zip file size for progress calculation
    final zipFile = File(widget.exportPath);
    if (!await zipFile.exists()) {
      debugPrint('⚠️ Zip file not found for upload');
      return;
    }

    final fileSize = await zipFile.length();
    debugPrint('📦 Uploading zip file, size: ${fileSize / 1024 / 1024} MB');

    setState(() {
      _isUploading = true;
      _uploadProgress = 0.0;
    });

    // Simulate upload progress based on file size
    // Larger files take longer to upload
    final uploadDuration = Duration(
      milliseconds: (fileSize / 1024).round().clamp(2000, 10000), // 2-10 seconds
    );
    const updateInterval = Duration(milliseconds: 100);
    final totalUpdates = uploadDuration.inMilliseconds ~/ updateInterval.inMilliseconds;

    // Simulate progress updates
    for (int i = 0; i <= totalUpdates; i++) {
      if (!mounted) break;
      
      await Future.delayed(updateInterval);
      
      setState(() {
        _uploadProgress = (i / totalUpdates).clamp(0.0, 0.99); // Cap at 99% during upload
      });
    }

    // Complete upload
    if (mounted) {
      setState(() {
        _uploadProgress = 1.0;
      });

      // Wait a moment, then switch to processing
      await Future.delayed(const Duration(milliseconds: 500));

      if (mounted) {
        setState(() {
          _isUploading = false;
          _isProcessing = true;
        });

        // Simulate processing time
        await Future.delayed(const Duration(seconds: 2));

        if (mounted) {
          setState(() {
            _isProcessing = false;
          });

          // Save to local database
          await _saveToLocalDatabase();

          // Refresh recent floor plans BLoC
          if (mounted) {
            context.read<RecentFloorPlansBloc>().add(const RefreshRecentFloorPlans());
          }

          // Navigate to home screen
          if (mounted) {
            Navigator.of(context).popUntil((route) => route.isFirst);
          }
        }
      }
    }
  }

  Future<void> _saveToLocalDatabase() async {
    try {
      final uuid = const Uuid();
      final scanId = uuid.v4();
      final scanName = _titleController.text.isNotEmpty 
          ? _titleController.text 
          : 'Scan ${DateTime.now().day} ${['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][DateTime.now().month - 1]} ${DateTime.now().year}';
      
      // Look for USDZ file in Documents/LiDAR/ directory
      String? usdzFilePath = await _findLiDARUsdzFile();
      
      await FloorPlanStorageService.addRecentPlan(
        id: scanId,
        name: scanName,
        createdAt: DateTime.now(),
        jsonFilePath: widget.exportPath,
        usdzFilePath: usdzFilePath ?? '', // Use found USDZ path or empty
        source: FloorPlanSource.lidar,
      );
      
      debugPrint('💾 Saved scan to local database: $scanName');
      if (usdzFilePath != null) {
        debugPrint('💾 Found USDZ file: $usdzFilePath');
      } else {
        debugPrint('💾 No USDZ file found - will show Processing');
      }
    } catch (e) {
      debugPrint('❌ Error saving to local database: $e');
    }
  }

  Future<String?> _findLiDARUsdzFile() async {
    try {
      // Extract scan ID/timestamp from export path
      // Export path format: /Documents/scan_1764816150.zip or /Documents/scan_1764816150
      String scanId = '';
      final exportPath = widget.exportPath;
      
      debugPrint('🔍 ProcessScreen: Export path: $exportPath');
      
      if (exportPath.endsWith('.zip')) {
        // Extract from zip filename: scan_1764816150.zip -> scan_1764816150
        final zipFileName = exportPath.split('/').last;
        scanId = zipFileName.substring(0, zipFileName.length - 4);
      } else {
        // Extract folder name: scan_1764816150
        scanId = exportPath.split('/').last;
      }
      
      debugPrint('🔍 ProcessScreen: Extracted scan ID: $scanId');
      debugPrint('🔍 ProcessScreen: Looking for LiDAR USDZ file with scan ID: $scanId');
      
      // Check Documents/LiDAR/scan_<timestamp>.usdz
      final documentsDir = await getApplicationDocumentsDirectory();
      final lidarDir = Directory('${documentsDir.path}/LiDAR');
      
      if (await lidarDir.exists()) {
        final usdzFile = File('${lidarDir.path}/$scanId.usdz');
        if (await usdzFile.exists()) {
          debugPrint('✅ Found LiDAR USDZ file: ${usdzFile.path}');
          return usdzFile.path;
        } else {
          debugPrint('⚠️ USDZ file not found at: ${usdzFile.path}');
        }
        
        // Also try to find any USDZ file with matching timestamp pattern
        final files = await lidarDir.list().toList();
        for (final entity in files) {
          if (entity is File && entity.path.toLowerCase().endsWith('.usdz')) {
            final fileName = entity.path.split('/').last;
            // Check if filename contains the scan ID
            if (fileName.contains(scanId)) {
              debugPrint('✅ Found matching LiDAR USDZ file: ${entity.path}');
              return entity.path;
            }
          }
        }
      } else {
        debugPrint('⚠️ LiDAR directory does not exist: ${lidarDir.path}');
      }
      
      // Fallback: Look for most recent USDZ file in LiDAR directory
      if (await lidarDir.exists()) {
        final files = await lidarDir.list().toList();
        final usdzFiles = <File>[];
        for (final entity in files) {
          if (entity is File && entity.path.toLowerCase().endsWith('.usdz')) {
            usdzFiles.add(entity);
          }
        }
        
        if (usdzFiles.isNotEmpty) {
          // Sort by modification time, newest first
          usdzFiles.sort((a, b) {
            final aStat = a.statSync();
            final bStat = b.statSync();
            return bStat.modified.compareTo(aStat.modified);
          });
          
          debugPrint('✅ Found most recent LiDAR USDZ file: ${usdzFiles.first.path}');
          return usdzFiles.first.path;
        }
      }
      
      debugPrint('⚠️ No LiDAR USDZ file found');
      return null;
    } catch (e) {
      debugPrint('❌ Error finding LiDAR USDZ file: $e');
      return null;
    }
  }
}

