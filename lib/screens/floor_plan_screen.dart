import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:path_provider/path_provider.dart';
import 'package:gal/gal.dart';
import 'package:http/http.dart' as http;
import '../bloc/app_state_bloc.dart';
import '../bloc/app_state_state.dart';
import '../bloc/app_state_event.dart';
import '../models/floor_plan.dart';
import '../models/measurement_point.dart';
import '../widgets/floor_plan_3d_widget.dart';
import '../widgets/floor_plan_3d_paint_widget.dart';
import '../widgets/polycam_floor_plan/polycam_floor_plan.dart';
import '../services/roomplan_service.dart';
import '../services/floor_plan_storage_service.dart';
import '../services/preferences_service.dart';
import '../utils/unit_converter.dart';
import 'dart:io';
import 'dart:convert';
import 'dart:ui' as ui;

class FloorPlanScreen extends StatefulWidget {
  const FloorPlanScreen({super.key});

  @override
  State<FloorPlanScreen> createState() => _FloorPlanScreenState();
}

class _FloorPlanScreenState extends State<FloorPlanScreen> {
  bool _showMeasurements = true;
  final bool _showLabels =
      false; // Labels hidden by default - user can enable via settings
  bool _showTotalArea = true; // Show total area by default
  bool _is3DView = false; // Start with 2D view
  bool _isPaintView = false; // Paint view for material customization
  MeasurementUnit _measurementUnit =
      MeasurementUnit.metric; // Default to meters

  // Address input controller
  final TextEditingController _addressController = TextEditingController();

  // Key for capturing floor plan image
  final GlobalKey _floorPlanRepaintKey = GlobalKey();

  // Side panel state for 2D floor plan
  bool _showSidePanel = false;
  String _currentPanelTarget = 'Walls'; // 'Walls', 'Floor', or 'Settings'

  // Tree structure state
  bool _isFloorPlanExpanded = true; // Floor Plan root expanded by default
  final Set<String> _expandedRooms = {}; // Set of expanded room IDs
  final Set<String> _expandedSections =
      {}; // Set of expanded section keys (roomId_section)

  // Cache the USDZ path future to prevent continuous rebuilds
  String? _lastFloorPlanId;
  Future<String?>? _usdzPathFuture;
  String?
  _lastInitializedFloorPlanId; // Track which floor plan we've initialized expanded rooms for

  // Track if we're downloading files from URLs
  bool _isDownloading = false;
  String? _downloadingFloorPlanId;

  @override
  void initState() {
    super.initState();
    _loadPreferences();
    // Check if we need to download files from URLs
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkAndDownloadFiles();
    });
  }

  @override
  void dispose() {
    _addressController.dispose();
    super.dispose();
  }

  Future<void> _loadPreferences() async {
    final unit = await PreferencesService.getMeasurementUnit();
    setState(() {
      _measurementUnit = unit;
    });
  }

  /// Check if floor plan has URLs in metadata and download files if needed
  Future<void> _checkAndDownloadFiles() async {
    if (_isDownloading) {
      debugPrint('⚠️ Already downloading, skipping check');
      return;
    }

    final appState = context.read<AppStateBloc>().state;
    final floorPlan = appState.currentFloorPlan;

    if (floorPlan == null) {
      debugPrint('⚠️ No floor plan, skipping download check');
      return;
    }

    debugPrint('🔍 Checking if download needed for plan: ${floorPlan.id}');

    // Get metadata values
    final needsDownload = floorPlan.metadata?['needsDownload'] == true;
    final jsonUrl = floorPlan.metadata?['jsonUrl'] as String?;
    final usdzUrl = floorPlan.metadata?['usdzUrl'] as String?;
    final apiId = floorPlan.metadata?['apiId'];
    final existingJsonPath = floorPlan.metadata?['jsonFilePath'] as String?;
    final existingUsdzPath = floorPlan.metadata?['usdzFilePath'] as String?;

    // If we have file paths in metadata, check if they exist
    if (existingJsonPath != null && existingUsdzPath != null) {
      final jsonFile = File(existingJsonPath);
      final usdzFile = File(existingUsdzPath);

      if (await jsonFile.exists() && await usdzFile.exists()) {
        debugPrint('✅ Files exist in metadata and on disk, no download needed');
        return; // Files already exist and are valid
      } else {
        debugPrint(
          '⚠️ Files in metadata don\'t exist on disk, will check cache or download',
        );
      }
    }

    // If no URLs, nothing to download
    if (jsonUrl == null && usdzUrl == null) {
      return;
    }

    // If needsDownload is false and we have file paths, don't download
    if (!needsDownload &&
        existingJsonPath != null &&
        existingUsdzPath != null) {
      return;
    }

    // Prevent duplicate downloads
    if (_downloadingFloorPlanId == floorPlan.id) {
      return;
    }

    // Check if files already exist in cache (even if not in metadata)
    String? cachedJsonPath;
    String? cachedUsdzPath;

    if (apiId != null) {
      // Use Documents directory for persistent storage (not temp directory which can be cleared)
      final docsDir = await getApplicationDocumentsDirectory();
      final apiCacheDir = Directory('${docsDir.path}/api_cache');
      final apiIdStr = apiId.toString();
      cachedJsonPath = '${apiCacheDir.path}/api_${apiIdStr}_floorplan.json';
      cachedUsdzPath = '${apiCacheDir.path}/api_${apiIdStr}_model.usdz';

      // Check if files already exist (only if directory exists)
      if (await apiCacheDir.exists()) {
        final jsonFile = File(cachedJsonPath);
        final usdzFile = File(cachedUsdzPath);

        if (await jsonFile.exists() && await usdzFile.exists()) {
          // Validate both files before using them
          final jsonValid = await _validateJsonFile(jsonFile);
          final usdzValid = await _validateUsdzFile(usdzFile);

          if (jsonValid && usdzValid) {
            debugPrint(
              '✅ Files already exist in cache and are valid, using cached versions',
            );
            // Files exist, update metadata and load floor plan
            final updatedMetadata = Map<String, dynamic>.from(
              floorPlan.metadata ?? {},
            );
            updatedMetadata['jsonFilePath'] = cachedJsonPath;
            updatedMetadata['usdzFilePath'] = cachedUsdzPath;
            updatedMetadata['needsDownload'] = false;

            // Load floor plan from existing JSON
            try {
              final loadedFloorPlan =
                  await FloorPlanStorageService.loadFloorPlanFromJsonPath(
                    cachedJsonPath,
                    originalId: floorPlan.id,
                    originalName: floorPlan.name,
                    originalCreatedAt: floorPlan.createdAt,
                    originalSource: floorPlan.source,
                    usdzFilePath: cachedUsdzPath,
                  );

              if (loadedFloorPlan != null && mounted) {
                final finalMetadata = Map<String, dynamic>.from(
                  loadedFloorPlan.metadata ?? {},
                );
                finalMetadata['jsonFilePath'] = cachedJsonPath;
                finalMetadata['usdzFilePath'] = cachedUsdzPath;
                finalMetadata['jsonUrl'] = jsonUrl;
                finalMetadata['usdzUrl'] = usdzUrl;
                finalMetadata['apiId'] = apiId;
                finalMetadata['needsDownload'] = false;

                final finalFloorPlan = FloorPlan(
                  id: loadedFloorPlan.id,
                  name: loadedFloorPlan.name,
                  rooms: loadedFloorPlan.rooms,
                  totalArea: loadedFloorPlan.totalArea,
                  createdAt: loadedFloorPlan.createdAt,
                  updatedAt: loadedFloorPlan.updatedAt,
                  source: loadedFloorPlan.source,
                  metadata: finalMetadata,
                );

                context.read<AppStateBloc>().add(
                  SetCurrentFloorPlan(finalFloorPlan),
                );
                debugPrint(
                  '✅ Floor plan loaded from cache, no download needed',
                );
                // Make sure downloading state is false
                if (mounted) {
                  setState(() {
                    _isDownloading = false;
                    _downloadingFloorPlanId = null;
                  });
                }
                return; // No need to download - exit early
              }
            } catch (e) {
              debugPrint('❌ Error loading existing files: $e');
              // Continue to download if loading fails
            }
          } else {
            // One or both files are corrupted
            if (!jsonValid) {
              debugPrint('⚠️ Cached JSON file is corrupted, will re-download');
              try {
                await jsonFile.delete();
                debugPrint('✅ Deleted corrupted cached JSON file');
              } catch (e) {
                debugPrint('⚠️ Could not delete corrupted JSON file: $e');
              }
            }
            if (!usdzValid) {
              debugPrint('⚠️ Cached USDZ file is corrupted, will re-download');
              try {
                await usdzFile.delete();
                debugPrint('✅ Deleted corrupted cached USDZ file');
              } catch (e) {
                debugPrint('⚠️ Could not delete corrupted USDZ file: $e');
              }
            }
          }
        } else {
          debugPrint(
            '⚠️ Cache directory exists but files not found: JSON=${await jsonFile.exists()}, USDZ=${await usdzFile.exists()}',
          );
        }
      } else {
        debugPrint('⚠️ Cache directory does not exist yet');
      }
    }

    // Only download if needsDownload is true
    if (!needsDownload) {
      debugPrint('✅ needsDownload is false, skipping download');
      // Make sure downloading state is false
      if (mounted) {
        setState(() {
          _isDownloading = false;
          _downloadingFloorPlanId = null;
        });
      }
      return;
    }

    // Only set downloading state if we actually need to download
    debugPrint('📥 Starting download for plan ${floorPlan.id}');
    _downloadingFloorPlanId = floorPlan.id;

    // Update state to show loader - ONLY when we actually need to download
    if (mounted) {
      setState(() {
        _isDownloading = true;
      });
    }

    try {
      String? jsonPath = existingJsonPath;
      String? usdzPath = existingUsdzPath;

      // Download JSON file if URL is provided and file doesn't exist
      if (jsonUrl != null && jsonUrl.isNotEmpty) {
        if (jsonPath == null || !await File(jsonPath).exists()) {
          final apiIdStr = apiId?.toString() ?? floorPlan.id;
          jsonPath = await _downloadFileFromUrl(
            jsonUrl,
            'api_${apiIdStr}_floorplan.json',
          );
        }
      }

      // Download USDZ file if URL is provided and file doesn't exist
      if (usdzUrl != null && usdzUrl.isNotEmpty) {
        if (usdzPath == null || !await File(usdzPath).exists()) {
          final apiIdStr = apiId?.toString() ?? floorPlan.id;
          usdzPath = await _downloadFileFromUrl(
            usdzUrl,
            'api_${apiIdStr}_model.usdz',
          );
        }
      }

      if (!mounted) return;

      // Load floor plan from JSON if downloaded
      FloorPlan? updatedFloorPlan;
      if (jsonPath != null && await File(jsonPath).exists()) {
        try {
          updatedFloorPlan =
              await FloorPlanStorageService.loadFloorPlanFromJsonPath(
                jsonPath,
                originalId: floorPlan.id,
                originalName: floorPlan.name,
                originalCreatedAt: floorPlan.createdAt,
                originalSource: floorPlan.source,
                usdzFilePath: usdzPath ?? '',
              );
        } catch (e) {
          debugPrint('Error loading floor plan from JSON: $e');
          // If loading fails, use the existing floor plan but update metadata
          updatedFloorPlan = floorPlan;
        }
      } else {
        updatedFloorPlan = floorPlan;
      }

      // Update metadata with file paths
      if (updatedFloorPlan == null) {
        if (mounted) {
          setState(() {
            _isDownloading = false;
          });
        }
        return;
      }

      final updatedMetadata = Map<String, dynamic>.from(
        updatedFloorPlan.metadata ?? {},
      );
      if (jsonPath != null) {
        updatedMetadata['jsonFilePath'] = jsonPath;
      }
      if (usdzPath != null) {
        updatedMetadata['usdzFilePath'] = usdzPath;
      }
      // Keep URLs for reference
      updatedMetadata['jsonUrl'] = jsonUrl;
      updatedMetadata['usdzUrl'] = usdzUrl;
      updatedMetadata['needsDownload'] = false; // Mark as downloaded

      // Create updated floor plan
      final finalFloorPlan = FloorPlan(
        id: updatedFloorPlan.id,
        name: updatedFloorPlan.name,
        rooms: updatedFloorPlan.rooms,
        totalArea: updatedFloorPlan.totalArea,
        createdAt: updatedFloorPlan.createdAt,
        updatedAt: updatedFloorPlan.updatedAt,
        source: updatedFloorPlan.source,
        metadata: updatedMetadata,
      );

      // Update app state
      if (mounted) {
        context.read<AppStateBloc>().add(SetCurrentFloorPlan(finalFloorPlan));
      }

      // Save to recent scans storage if JSON was downloaded
      if (jsonPath != null) {
        await FloorPlanStorageService.saveFloorPlan(
          finalFloorPlan,
          jsonFilePath: jsonPath,
          usdzFilePath: usdzPath ?? '',
        );
      }
    } catch (e) {
      debugPrint('Error downloading files: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error downloading files: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isDownloading = false;
          _downloadingFloorPlanId = null;
        });
      }
    }
  }

  /// Download a file from URL
  Future<String?> _downloadFileFromUrl(String url, String fileName) async {
    try {
      debugPrint('Downloading file from: $url');

      // Use Documents directory for persistent storage (not temp directory which can be cleared)
      final docsDir = await getApplicationDocumentsDirectory();
      final apiCacheDir = Directory('${docsDir.path}/api_cache');
      if (!await apiCacheDir.exists()) {
        await apiCacheDir.create(recursive: true);
      }

      final filePath = '${apiCacheDir.path}/$fileName';
      final file = File(filePath);

      // Check if file already exists and is valid
      if (await file.exists()) {
        bool isValid = false;

        // Validate existing file based on type
        if (fileName.endsWith('.json')) {
          isValid = await _validateJsonFile(file);
          if (isValid) {
            debugPrint('✅ JSON file already exists and is valid at: $filePath');
            return filePath;
          } else {
            debugPrint('⚠️ Existing JSON file is corrupted, will re-download');
          }
        } else if (fileName.endsWith('.usdz')) {
          isValid = await _validateUsdzFile(file);
          if (isValid) {
            debugPrint('✅ USDZ file already exists and is valid at: $filePath');
            return filePath;
          } else {
            debugPrint('⚠️ Existing USDZ file is corrupted, will re-download');
          }
        } else {
          // For other file types, just check existence
          debugPrint('✅ File already exists at: $filePath');
          return filePath;
        }

        // Delete corrupted file if validation failed
        if (!isValid) {
          try {
            await file.delete();
            debugPrint('✅ Deleted corrupted file');
          } catch (e) {
            debugPrint('⚠️ Could not delete corrupted file: $e');
          }
        }
      }

      final response = await http.get(
        Uri.parse(url),
        headers: {'X-Api-Key': 'ntpnOdu7aD77e2VYRXTLe6orcf557LrK9ymz53Zp'},
      );

      if (response.statusCode == 200) {
        // Validate downloaded content before saving
        if (fileName.endsWith('.json')) {
          try {
            // Try to decode as JSON to validate
            final jsonString = utf8.decode(response.bodyBytes);
            jsonDecode(jsonString); // This will throw if invalid JSON
            debugPrint('✅ Downloaded content is valid JSON');
          } catch (e) {
            debugPrint('❌ Downloaded content is not valid JSON: $e');
            debugPrint(
              'Response preview: ${response.bodyBytes.take(100).toList()}',
            );
            return null;
          }
        } else if (fileName.endsWith('.usdz')) {
          // Validate USDZ file (should be ZIP archive, minimum size)
          final bodyBytes = response.bodyBytes;
          const minSize = 1024; // 1KB minimum

          if (bodyBytes.length < minSize) {
            debugPrint(
              '❌ Downloaded USDZ file is too small: ${bodyBytes.length} bytes (minimum: $minSize bytes)',
            );
            return null;
          }

          // Check for ZIP signature (PK - 0x50 0x4B)
          if (bodyBytes.length >= 2) {
            if (bodyBytes[0] != 0x50 || bodyBytes[1] != 0x4B) {
              debugPrint(
                '❌ Downloaded USDZ file does not have ZIP signature. First bytes: ${bodyBytes.take(4).toList()}',
              );
              return null;
            }
          }

          debugPrint(
            '✅ Downloaded USDZ content is valid (size: ${bodyBytes.length} bytes)',
          );
        }

        // Write file
        await file.writeAsBytes(response.bodyBytes);
        debugPrint('✅ File downloaded to: $filePath');

        // Verify the written file is valid
        if (fileName.endsWith('.json')) {
          if (!await _validateJsonFile(file)) {
            debugPrint('❌ Written JSON file is corrupted, deleting...');
            try {
              await file.delete();
            } catch (_) {}
            return null;
          }
        } else if (fileName.endsWith('.usdz')) {
          if (!await _validateUsdzFile(file)) {
            debugPrint('❌ Written USDZ file is corrupted, deleting...');
            try {
              await file.delete();
            } catch (_) {}
            return null;
          }
        }

        return filePath;
      } else {
        debugPrint('❌ Failed to download file: ${response.statusCode}');
        return null;
      }
    } catch (e) {
      debugPrint('❌ Error downloading file: $e');
      return null;
    }
  }

  /// Validate that a file is valid JSON
  Future<bool> _validateJsonFile(File file) async {
    try {
      final bytes = await file.readAsBytes();

      // Check if file is too small (likely corrupted)
      if (bytes.isEmpty) {
        debugPrint('⚠️ JSON file is empty');
        return false;
      }

      // Check if file starts with valid JSON characters
      if (bytes[0] != 0x7B && bytes[0] != 0x5B) {
        // { or [
        debugPrint('⚠️ JSON file does not start with {{ or [: ${bytes[0]}');
        return false;
      }

      // Try to decode and parse
      final jsonString = utf8.decode(bytes);
      jsonDecode(jsonString);
      return true;
    } catch (e) {
      debugPrint('⚠️ JSON file validation failed: $e');
      return false;
    }
  }

  /// Validate that a file is a valid USDZ file
  /// USDZ files are ZIP archives, so we check for ZIP signature and minimum size
  Future<bool> _validateUsdzFile(File file) async {
    try {
      final fileSize = await file.length();

      // USDZ files should be at least 1KB (1024 bytes)
      // Most valid USDZ files are at least 10KB, but we'll be lenient
      const minSize = 1024; // 1KB minimum

      if (fileSize < minSize) {
        debugPrint(
          '⚠️ USDZ file is too small: $fileSize bytes (minimum: $minSize bytes)',
        );
        return false;
      }

      // Read first few bytes to check ZIP signature
      // ZIP files start with "PK" (0x50 0x4B) or have ZIP local file header signature
      final bytes = await file.openRead(0, 4).first;

      // Check for ZIP signature: PK (0x50 0x4B) at the start
      if (bytes.length >= 2) {
        if (bytes[0] == 0x50 && bytes[1] == 0x4B) {
          // Valid ZIP signature
          debugPrint(
            '✅ USDZ file has valid ZIP signature, size: $fileSize bytes',
          );
          return true;
        } else {
          debugPrint(
            '⚠️ USDZ file does not have ZIP signature. First bytes: ${bytes.take(4).toList()}',
          );
          return false;
        }
      }

      debugPrint('⚠️ USDZ file is too small to validate signature');
      return false;
    } catch (e) {
      debugPrint('⚠️ USDZ file validation failed: $e');
      return false;
    }
  }

  /// Download floor plan as image
  Future<void> _downloadFloorPlanImage() async {
    try {
      // Get the current floor plan
      final appState = context.read<AppStateBloc>().state;
      final floorPlan = appState.currentFloorPlan;

      if (floorPlan == null) {
        _showSnackBar('No floor plan available');
        return;
      }

      // Show loading indicator
      _showSnackBar('Generating image...');

      // Create the image
      final image = await _generateFloorPlanImage(floorPlan);
      if (image == null) {
        _showSnackBar('Failed to generate image');
        return;
      }

      // Save to temporary file first
      final directory = await getApplicationDocumentsDirectory();
      final fileName =
          'floor_plan_${DateTime.now().millisecondsSinceEpoch}.png';
      final filePath = '${directory.path}/$fileName';
      final file = File(filePath);
      await file.writeAsBytes(image);

      // Save to gallery
      await Gal.putImage(filePath, album: 'AR Measurement');

      // Clean up temp file
      await file.delete();

      _showSnackBar('Image saved to Photos!');
      debugPrint('📸 Floor plan image saved to gallery');
    } catch (e) {
      debugPrint('❌ Error downloading floor plan image: $e');
      _showSnackBar('Error saving image: ${e.toString()}');
    }
  }

  /// Generate floor plan image with Polycam-style format
  Future<List<int>?> _generateFloorPlanImage(FloorPlan floorPlan) async {
    try {
      // Capture the actual floor plan widget
      final boundary =
          _floorPlanRepaintKey.currentContext?.findRenderObject()
              as RenderRepaintBoundary?;
      if (boundary == null) {
        debugPrint('❌ Could not find floor plan boundary');
        return null;
      }

      // Capture the floor plan at 3x resolution for quality
      final floorPlanImage = await boundary.toImage(pixelRatio: 3.0);
      final floorPlanByteData = await floorPlanImage.toByteData(
        format: ui.ImageByteFormat.png,
      );
      if (floorPlanByteData == null) return null;

      // Get floor plan dimensions and scale factor
      final fpWidth = floorPlanImage.width.toDouble();
      final fpHeight = floorPlanImage.height.toDouble();
      const double floorPlanScale = 1.4; // Scale up the floor plan
      final scaledFpWidth = fpWidth * floorPlanScale;
      final scaledFpHeight = fpHeight * floorPlanScale;

      // Final image dimensions with header and footer
      const double headerHeight = 400;
      const double footerHeight = 250;
      final double totalWidth = scaledFpWidth;
      final double totalHeight = scaledFpHeight + headerHeight + footerHeight;

      // Create a picture recorder for the final composite image
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);

      // Background
      canvas.drawRect(
        Rect.fromLTWH(0, 0, totalWidth, totalHeight),
        Paint()..color = Colors.white,
      );

      // Get address and area
      final address = _addressController.text.trim();
      final totalArea = UnitConverter.formatArea(
        floorPlan.totalArea,
        _measurementUnit,
      );

      // Draw header section
      double yOffset = 40;

      // Title "Room Plan"
      final titlePainter = TextPainter(
        text: const TextSpan(
          text: 'Room Plan',
          style: TextStyle(
            color: Colors.black,
            fontSize: 140,
            fontWeight: FontWeight.bold,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      titlePainter.paint(
        canvas,
        Offset((totalWidth - titlePainter.width) / 2, yOffset),
      );
      yOffset += titlePainter.height + 12;

      // Total area (show on top)
      final areaPainter = TextPainter(
        text: TextSpan(
          text: 'Total Area: $totalArea',
          style: TextStyle(
            color: Colors.grey.shade700,
            fontSize: 80,
            fontWeight: FontWeight.w500,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      areaPainter.paint(
        canvas,
        Offset((totalWidth - areaPainter.width) / 2, yOffset),
      );
      yOffset += areaPainter.height + 8;

      // Address (only show if entered)
      if (address.isNotEmpty) {
        final addressPainter = TextPainter(
          text: TextSpan(
            text: address,
            style: TextStyle(color: Colors.grey.shade600, fontSize: 60),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        addressPainter.paint(
          canvas,
          Offset((totalWidth - addressPainter.width) / 2, yOffset),
        );
      }

      // Draw the captured floor plan image (scaled up)
      canvas.save();
      canvas.translate(0, headerHeight);
      canvas.scale(floorPlanScale);
      canvas.drawImage(floorPlanImage, Offset.zero, Paint());
      canvas.restore();

      // Draw footer
      final footerY = headerHeight + scaledFpHeight + 20;

      // Icon size
      const double iconSize = 100;
      const double iconPadding = 16;

      // "made with" text
      final madeWithPainter = TextPainter(
        text: TextSpan(
          text: 'made with',
          style: TextStyle(color: Colors.grey.shade600, fontSize: 60),
        ),
        textDirection: TextDirection.ltr,
      )..layout();

      // App name
      final appNamePainter = TextPainter(
        text: const TextSpan(
          text: 'ClaimAssist',
          style: TextStyle(
            color: Colors.black,
            fontSize: 100,
            fontWeight: FontWeight.bold,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();

      final footerTotalHeight =
          madeWithPainter.height + 4 + appNamePainter.height;
      final footerStartY =
          footerY + (footerHeight - 120 - footerTotalHeight) / 2;

      // Calculate total footer content width (icon + text)
      final footerContentWidth = iconSize + iconPadding + appNamePainter.width;
      final footerStartX = (totalWidth - footerContentWidth) / 2;

      // Draw icon background (black circle with white icon)
      final iconCenterX = footerStartX + iconSize / 2;
      final iconCenterY =
          footerStartY + madeWithPainter.height + 4 + appNamePainter.height / 2;

      // Draw black rounded rect background for icon
      final iconRect = RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(iconCenterX, iconCenterY),
          width: iconSize,
          height: iconSize,
        ),
        const Radius.circular(12),
      );
      canvas.drawRRect(iconRect, Paint()..color = Colors.black);

      // Draw "C" letter as icon (white on black background)
      final iconTextPainter = TextPainter(
        text: const TextSpan(
          text: 'C',
          style: TextStyle(
            color: Colors.white,
            fontSize: 38,
            fontWeight: FontWeight.bold,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      iconTextPainter.paint(
        canvas,
        Offset(
          iconCenterX - iconTextPainter.width / 2,
          iconCenterY - iconTextPainter.height / 2,
        ),
      );

      // Draw "made with" centered above the app name
      madeWithPainter.paint(
        canvas,
        Offset(
          footerStartX +
              iconSize +
              iconPadding +
              (appNamePainter.width - madeWithPainter.width) / 2,
          footerStartY,
        ),
      );

      // Draw app name next to the icon
      appNamePainter.paint(
        canvas,
        Offset(
          footerStartX + iconSize + iconPadding,
          footerStartY + madeWithPainter.height + 4,
        ),
      );

      // Convert to image
      final picture = recorder.endRecording();
      final img = await picture.toImage(
        totalWidth.toInt(),
        totalHeight.toInt(),
      );
      final byteData = await img.toByteData(format: ui.ImageByteFormat.png);

      return byteData?.buffer.asUint8List();
    } catch (e) {
      debugPrint('❌ Error generating floor plan image: $e');
      return null;
    }
  }

  void _showSnackBar(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), duration: const Duration(seconds: 2)),
    );
  }

  /// Get or create cached USDZ path future for a floor plan
  Future<String?> _getCachedUsdzPath(FloorPlan floorPlan) {
    // If floor plan changed, create new future
    if (_lastFloorPlanId != floorPlan.id || _usdzPathFuture == null) {
      debugPrint(
        '🔍 USDZ Cache: Creating new future for ${floorPlan.id} (was: $_lastFloorPlanId)',
      );
      _lastFloorPlanId = floorPlan.id;
      _usdzPathFuture = _getUsdzFilePath(floorPlan).then((result) {
        debugPrint('🔍 USDZ Cache: Result for ${floorPlan.id}: $result');
        // Run diagnostic check
        _runUsdzDiagnostic(floorPlan.id, result);
        return result;
      });
    }
    return _usdzPathFuture!;
  }

  /// Diagnostic function to check USDZ file status
  Future<void> _runUsdzDiagnostic(String planId, String? resolvedPath) async {
    debugPrint('');
    debugPrint('🔬 ========== USDZ DIAGNOSTIC FOR $planId ==========');

    try {
      final docsDir = await getApplicationDocumentsDirectory();
      final docsPath = docsDir.path;

      debugPrint('🔬 Documents directory: $docsPath');
      debugPrint('🔬 Resolved USDZ path: $resolvedPath');

      // Check if floor_plans directory exists
      final floorPlansDir = Directory('$docsPath/floor_plans');
      final floorPlansDirExists = await floorPlansDir.exists();
      debugPrint('🔬 floor_plans/ directory exists: $floorPlansDirExists');

      if (floorPlansDirExists) {
        // List all subdirectories in floor_plans
        final contents = await floorPlansDir.list().toList();
        debugPrint('🔬 Contents of floor_plans/ (${contents.length} items):');
        for (final item in contents) {
          final name = item.path.split('/').last;
          if (item is Directory) {
            debugPrint('🔬   📁 $name/');
            // List contents of each plan directory
            final planContents = await item.list().toList();
            for (final planItem in planContents) {
              final itemName = planItem.path.split('/').last;
              if (planItem is File) {
                final size = await planItem.length();
                debugPrint('🔬      📄 $itemName ($size bytes)');
              }
            }
          } else if (item is File) {
            debugPrint('🔬   📄 $name');
          }
        }
      }

      // Check specific plan directory
      final specificPlanDir = Directory('$docsPath/floor_plans/$planId');
      final specificPlanDirExists = await specificPlanDir.exists();
      debugPrint('🔬 floor_plans/$planId/ exists: $specificPlanDirExists');

      if (specificPlanDirExists) {
        final planContents = await specificPlanDir.list().toList();
        debugPrint('🔬 Contents of floor_plans/$planId/:');
        for (final item in planContents) {
          final name = item.path.split('/').last;
          if (item is File) {
            final size = await item.length();
            debugPrint('🔬   📄 $name ($size bytes)');
          }
        }

        // Check for model.usdz specifically
        final modelFile = File('$docsPath/floor_plans/$planId/model.usdz');
        final modelExists = await modelFile.exists();
        debugPrint('🔬 model.usdz exists: $modelExists');
        if (modelExists) {
          final size = await modelFile.length();
          debugPrint('🔬 model.usdz size: $size bytes');
          debugPrint('🔬 model.usdz full path: ${modelFile.path}');
        }
      }

      // Check resolved path
      if (resolvedPath != null && resolvedPath.isNotEmpty) {
        final resolvedFile = File(resolvedPath);
        final resolvedExists = await resolvedFile.exists();
        debugPrint('🔬 Resolved file exists: $resolvedExists');
        if (resolvedExists) {
          final size = await resolvedFile.length();
          debugPrint('🔬 Resolved file size: $size bytes');
        } else {
          debugPrint('🔬 ❌ RESOLVED FILE DOES NOT EXIST!');
        }
      } else {
        debugPrint('🔬 ❌ No resolved path provided');
      }
    } catch (e) {
      debugPrint('🔬 ❌ Diagnostic error: $e');
    }

    debugPrint('🔬 ========== END DIAGNOSTIC ==========');
    debugPrint('');
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<AppStateBloc, AppState>(
      builder: (context, state) {
        final floorPlan = state.currentFloorPlan;

        if (floorPlan == null) {
          return Scaffold(
            backgroundColor: Colors.white,
            appBar: AppBar(
              backgroundColor: Colors.white,
              elevation: 0,
              title: const Text(
                'Floor Plan',
                style: TextStyle(color: Colors.black),
              ),
            ),
            body: Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.home_outlined, size: 64, color: Colors.grey),
                  const SizedBox(height: 16),
                  const Text(
                    'No floor plan available',
                    style: TextStyle(fontSize: 18, color: Colors.grey),
                  ),
                  const SizedBox(height: 24),
                  const Text(
                    'To generate a floor plan:',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    '1. Go to AR Measurement screen\n2. Start scanning\n3. Detect walls, floors, ceilings\n4. Click "Generate Floor Plan"',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 14, color: Colors.grey),
                  ),
                  const SizedBox(height: 24),
                  ElevatedButton.icon(
                    onPressed: () {
                      Navigator.pop(context);
                    },
                    icon: const Icon(Icons.arrow_back),
                    label: const Text('Back to AR Measurement'),
                  ),
                ],
              ),
            ),
          );
        }

        return PopScope(
          canPop: false,
          onPopInvoked: (didPop) {
            if (!didPop) {
              Navigator.of(context).pop();
            }
          },
          child: Scaffold(
            backgroundColor: Colors.white,
            appBar: AppBar(
              backgroundColor: Colors.white,
              elevation: 0,
              title: Text(
                _isPaintView
                    ? 'Paint View'
                    : (_is3DView ? '3D Floor Plan' : 'Floor Plan'),
              ),
              leading: IconButton(
                icon: const Icon(Icons.arrow_back),
                onPressed: () => Navigator.of(context).pop(),
                tooltip: 'Back to Home',
              ),
            ),
            body: Stack(
              children: [
                _buildFloorPlanView(floorPlan),
                // Show loading indicator when downloading
                if (_isDownloading)
                  Container(
                    color: Colors.black.withOpacity(0.3),
                    child: Center(
                      child: Container(
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            CircularProgressIndicator(),
                            SizedBox(height: 16),
                            Text(
                              'Downloading Room Plan...',
                              style: TextStyle(fontSize: 14),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildFloorPlanView(FloorPlan floorPlan) {
    return Column(
      children: [
        // 2D/3D Toggle Buttons - Always show all 3 tabs
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                decoration: BoxDecoration(
                  color: Theme.of(context).cardColor,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.grey.shade300),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _buildToggleButton(
                      'Floor Plan',
                      !_is3DView && !_isPaintView,
                      () => _switchTo2D(),
                    ),
                    _buildToggleButton(
                      'Room',
                      _is3DView && !_isPaintView,
                      () => _switchTo3D(),
                    ),
                    _buildToggleButton(
                      'Paint',
                      _isPaintView,
                      () => _switchToPaint(),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),

        // Floor plan view - Show selected view based on user choice
        Expanded(
          child: () {
            if (_isPaintView) {
              return _buildPaintView(floorPlan);
            } else if (_is3DView) {
              return _build3DView(floorPlan);
            } else {
              return _build2DView(floorPlan);
            }
          }(),
        ),

        // Stats bar
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.1),
                blurRadius: 4,
                offset: const Offset(0, -2),
              ),
            ],
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _buildStatItem('Rooms', '${floorPlan.roomCount}', Icons.home),
              _buildStatItem(
                'Area',
                UnitConverter.formatArea(floorPlan.totalArea, _measurementUnit),
                Icons.square_foot,
              ),
              _buildStatItem(
                'Walls',
                '${floorPlan.wallCount}',
                Icons.border_outer,
              ),
              _buildStatItem(
                'Doors',
                '${floorPlan.doorCount}',
                Icons.door_front_door,
              ),
              _buildStatItem(
                'Windows',
                '${floorPlan.windowCount}',
                Icons.window,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildStatItem(String label, String value, IconData icon) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 24, color: Colors.black),
        const SizedBox(height: 4),
        Text(
          value,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        ),
        Text(
          label,
          style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
        ),
      ],
    );
  }

  Widget _buildToggleButton(String label, bool isSelected, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
        decoration: BoxDecoration(
          color: isSelected ? Colors.black : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w500,
            color: isSelected ? Colors.white : Colors.grey.shade600,
          ),
        ),
      ),
    );
  }

  Widget _build2DView(FloorPlan floorPlan) {
    // Convert app FloorPlan to FloorPlanData for new Polycam widget
    final floorPlanData = FloorPlanConverter.convert(floorPlan);

    // Always use light theme for 2D floor plan for consistent white background
    const theme = FloorPlanTheme.light;

    return Stack(
      children: [
        // Floor plan widget wrapped in RepaintBoundary for image capture
        RepaintBoundary(
          key: _floorPlanRepaintKey,
          child: PolycamFloorPlanWidget(
            floorPlan: floorPlanData,
            theme: theme,
            showMeasurements: _showMeasurements,
            showLabels: _showLabels,
            showGrid: false,
            minScale: 0.5,
            maxScale: 5.0,
            padding: const EdgeInsets.all(16),
            backgroundColor: Colors.white,
            measurementUnit: _measurementUnit,
            showZoomControls: false,
            showScaleIndicator: false,
          ),
        ),

        // Control buttons (fixed position on right)
        Positioned(
          top: 16,
          right: 16,
          child: Column(
            children: [
              // Floor button (first)
              _buildControlButton(
                icon: Icons.layers_outlined,
                label: 'Floor',
                isActive: _showSidePanel && _currentPanelTarget == 'Floor',
                onTap: () => _showPanelForTarget('Floor'),
              ),

              const SizedBox(height: 12),

              // Settings button
              _buildControlButton(
                icon: Icons.settings_outlined,
                label: 'Settings',
                isActive: _showSidePanel && _currentPanelTarget == 'Settings',
                onTap: () => _showPanelForTarget('Settings'),
              ),

              const SizedBox(height: 12),

              // Download button
              _buildControlButton(
                icon: Icons.download,
                label: 'Download',
                isActive: false,
                onTap: _downloadFloorPlanImage,
              ),
            ],
          ),
        ),

        // Side panel (opens to the left of buttons)
        if (_showSidePanel)
          Positioned(
            top: 16,
            bottom: 16,
            right: 80, // Position to the left of buttons (48 + 16 + 16)
            child: _buildSidePanel(floorPlan),
          ),
      ],
    );
  }

  Widget _buildControlButton({
    required IconData icon,
    required String label,
    required bool isActive,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 48,
        height: 48,
        decoration: BoxDecoration(
          color: isActive ? Colors.black : Colors.white,
          borderRadius: BorderRadius.circular(8),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.1),
              blurRadius: 4,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Icon(
          icon,
          size: 24,
          color: isActive ? Colors.white : Colors.black,
        ),
      ),
    );
  }

  void _showPanelForTarget(String target) {
    setState(() {
      _currentPanelTarget = target;
      _showSidePanel = true;
    });
  }

  Widget _buildSidePanel(FloorPlan floorPlan) {
    final isSettings = _currentPanelTarget == 'Settings';

    return Container(
      width: 300,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.1),
            blurRadius: 8,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Header
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.black,
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(12),
                topRight: Radius.circular(12),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  isSettings ? Icons.settings_outlined : Icons.layers_outlined,
                  color: Colors.white,
                  size: 20,
                ),
                const SizedBox(width: 8),
                Text(
                  isSettings ? 'Settings' : 'Floor Plan Layers',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Spacer(),
                GestureDetector(
                  onTap: () {
                    setState(() {
                      _showSidePanel = false;
                    });
                  },
                  child: const Icon(Icons.close, color: Colors.white, size: 20),
                ),
              ],
            ),
          ),

          // Content
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(8),
              child: isSettings
                  ? _buildSettingsPanel()
                  : _buildTreeStructure(floorPlan),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSettingsPanel() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Measurement Units
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 8, vertical: 12),
          child: Text(
            'Measurement Units',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: Colors.black87,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: SegmentedButton<MeasurementUnit>(
            segments: const [
              ButtonSegment<MeasurementUnit>(
                value: MeasurementUnit.metric,
                label: Text('Meters'),
              ),
              ButtonSegment<MeasurementUnit>(
                value: MeasurementUnit.imperial,
                label: Text('Feet'),
              ),
            ],
            selected: {_measurementUnit},
            onSelectionChanged: (Set<MeasurementUnit> newSelection) {
              setState(() {
                _measurementUnit = newSelection.first;
              });
              PreferencesService.setMeasurementUnit(_measurementUnit);
            },
            style: SegmentedButton.styleFrom(
              selectedBackgroundColor: Colors.black,
              selectedForegroundColor: Colors.white,
              backgroundColor: Colors.grey.shade100,
              foregroundColor: Colors.black,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(3),
              ),
            ),
          ),
        ),

        const SizedBox(height: 16),

        // Show Measurements
        SwitchListTile(
          title: const Text('Show Measurements'),
          value: _showMeasurements,
          onChanged: (bool value) {
            setState(() {
              _showMeasurements = value;
            });
          },
          activeThumbColor: Colors.black,
          contentPadding: const EdgeInsets.symmetric(horizontal: 8),
        ),

        // Show Total Area
        SwitchListTile(
          title: const Text('Show Total Area'),
          value: _showTotalArea,
          onChanged: (bool value) {
            setState(() {
              _showTotalArea = value;
            });
          },
          activeThumbColor: Colors.black,
          contentPadding: const EdgeInsets.symmetric(horizontal: 8),
        ),

        const SizedBox(height: 16),

        // Address Input
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          child: Text(
            'Address',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: Colors.black87,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: TextField(
            controller: _addressController,
            decoration: InputDecoration(
              hintText: 'Enter address',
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
                borderSide: const BorderSide(color: Colors.black, width: 2),
              ),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 12,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildTreeStructure(FloorPlan floorPlan) {
    // Initialize expanded rooms for "Regenerated Room" when floor plan changes
    if (_lastInitializedFloorPlanId != floorPlan.id) {
      _lastInitializedFloorPlanId = floorPlan.id;
      // Reset and expand "Regenerated Room" by default
      final roomsToExpand = <String>[];
      for (final room in floorPlan.rooms) {
        if (room.name.toLowerCase().contains('regenerated room')) {
          roomsToExpand.add(room.id);
        }
      }
      if (roomsToExpand.isNotEmpty && mounted) {
        Future.microtask(() {
          if (mounted) {
            setState(() {
              _expandedRooms.clear();
              _expandedRooms.addAll(roomsToExpand);
            });
          }
        });
      } else if (mounted) {
        // Clear if no regenerated room found
        Future.microtask(() {
          if (mounted) {
            setState(() {
              _expandedRooms.clear();
            });
          }
        });
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        // Floor Plan root node
        _buildFlatNode(
          icon: Icons.map_outlined,
          title: 'Floor Plan',
          isExpanded: _isFloorPlanExpanded,
          onTap: () {
            setState(() {
              _isFloorPlanExpanded = !_isFloorPlanExpanded;
            });
          },
        ),
        // Rooms (shown when Floor Plan is expanded)
        if (_isFloorPlanExpanded)
          ...floorPlan.rooms.map<Widget>((room) => _buildRoomNode(room)),
      ],
    );
  }

  Widget _buildRoomNode(room) {
    final isExpanded = _expandedRooms.contains(room.id);
    // Filter out corners from walls
    final actualWalls = room.walls
        .where(
          (wall) =>
              wall.type != MeasurementType.corner &&
              !(wall.label?.toLowerCase().contains('corner') ?? false) &&
              wall.metadata?['source'] != 'floor_polygon',
        )
        .toList();
    final wallsCount = actualWalls.length;
    final doorsCount = room.doors.length;
    final windowsCount = room.windows.length;
    final openingsCount = room.openings.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        _buildFlatNode(
          icon: Icons.home_outlined,
          title: room.name,
          isExpanded: isExpanded,
          onTap: () {
            setState(() {
              if (isExpanded) {
                _expandedRooms.remove(room.id);
              } else {
                _expandedRooms.add(room.id);
              }
            });
          },
        ),
        // Room content (shown when room is expanded)
        if (isExpanded) ...[
          // Walls section (expandable)
          _buildFlatSectionNode(
            roomId: room.id,
            sectionKey: '${room.id}_walls',
            icon: Icons.fence_sharp,
            title: 'Walls',
            count: wallsCount,
            children: actualWalls
                .map<Widget>(
                  (wall) => _buildFlatItemNode(
                    icon: Icons.border_vertical,
                    title: wall.label ?? 'Wall ${wall.id.substring(0, 8)}',
                    subtitle: _getWallMeasurement(wall),
                  ),
                )
                .toList(),
          ),
          // Doors section (expandable)
          _buildFlatSectionNode(
            roomId: room.id,
            sectionKey: '${room.id}_doors',
            icon: Icons.door_front_door,
            title: 'Doors',
            count: doorsCount,
            children: room.doors
                .map<Widget>(
                  (door) => _buildFlatItemNode(
                    icon: Icons.door_front_door,
                    title: door.label ?? 'Door ${door.id.substring(0, 8)}',
                    subtitle: _getDoorMeasurement(door),
                  ),
                )
                .toList(),
          ),
          // Windows section (expandable)
          _buildFlatSectionNode(
            roomId: room.id,
            sectionKey: '${room.id}_windows',
            icon: Icons.window,
            title: 'Windows',
            count: windowsCount,
            children: room.windows
                .map<Widget>(
                  (window) => _buildFlatItemNode(
                    icon: Icons.window,
                    title:
                        window.label ?? 'Window ${window.id.substring(0, 8)}',
                    subtitle: _getWindowMeasurement(window),
                  ),
                )
                .toList(),
          ),
          // Openings section (not expandable)
          if (openingsCount > 0)
            _buildFlatNode(
              icon: Icons.open_in_new,
              title: 'Openings ($openingsCount)',
              isExpanded: false,
              onTap: () {},
            ),
        ],
      ],
    );
  }

  String _getWallMeasurement(wall) {
    final width = wall.dimensions?['width']?.toDouble() ?? 0.0;
    return width > 0 ? '${width.toStringAsFixed(2)}m' : 'N/A';
  }

  String _getDoorMeasurement(door) {
    final width = door.dimensions?['width']?.toDouble() ?? 0.0;
    final height = door.dimensions?['height']?.toDouble() ?? 0.0;
    if (width > 0 && height > 0) {
      return '${width.toStringAsFixed(2)}m × ${height.toStringAsFixed(2)}m';
    } else if (width > 0) {
      return '${width.toStringAsFixed(2)}m';
    }
    return 'N/A';
  }

  String _getWindowMeasurement(window) {
    final width = window.dimensions?['width']?.toDouble() ?? 0.0;
    final height = window.dimensions?['height']?.toDouble() ?? 0.0;
    if (width > 0 && height > 0) {
      return '${width.toStringAsFixed(2)}m × ${height.toStringAsFixed(2)}m';
    } else if (width > 0) {
      return '${width.toStringAsFixed(2)}m';
    }
    return 'N/A';
  }

  Widget _buildFlatNode({
    required IconData icon,
    required String title,
    required bool isExpanded,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            Icon(icon, size: 18, color: Colors.grey.shade700),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  color: Colors.grey.shade900,
                ),
              ),
            ),
            Icon(
              isExpanded
                  ? Icons.keyboard_arrow_down
                  : Icons.keyboard_arrow_right,
              size: 20,
              color: Colors.grey.shade600,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFlatSectionNode({
    required String roomId,
    required String sectionKey,
    required IconData icon,
    required String title,
    required int count,
    required List<Widget> children,
  }) {
    final isExpanded = _expandedSections.contains(sectionKey);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        GestureDetector(
          onTap: () {
            setState(() {
              if (isExpanded) {
                _expandedSections.remove(sectionKey);
              } else {
                _expandedSections.add(sectionKey);
              }
            });
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                Icon(icon, size: 18, color: Colors.grey.shade700),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    '$title ($count)',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                      color: Colors.grey.shade900,
                    ),
                  ),
                ),
                Icon(
                  isExpanded
                      ? Icons.keyboard_arrow_down
                      : Icons.keyboard_arrow_right,
                  size: 20,
                  color: Colors.grey.shade600,
                ),
              ],
            ),
          ),
        ),
        if (isExpanded && children.isNotEmpty) ...children,
      ],
    );
  }

  Widget _buildFlatItemNode({
    required IconData icon,
    required String title,
    String? subtitle,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        children: [
          Icon(icon, size: 16, color: Colors.grey.shade600),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w400,
                    color: Colors.grey.shade800,
                  ),
                ),
                if (subtitle != null)
                  Text(
                    subtitle,
                    style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _build3DView(FloorPlan floorPlan) {
    return FutureBuilder<String?>(
      // Use cached future to prevent continuous rebuilds
      key: ValueKey('3d_view_future_${floorPlan.id}'),
      future: _getCachedUsdzPath(floorPlan),
      builder: (context, snapshot) {
        // Show loading indicator while fetching USDZ path
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                CircularProgressIndicator(),
                SizedBox(height: 16),
                Text(
                  'Locating 3D model file...',
                  style: TextStyle(fontSize: 16),
                ),
              ],
            ),
          );
        }

        // Pass the USDZ path to the 3D widget
        return FloorPlan3DWidget(
          key: ValueKey('3d_widget_${floorPlan.id}_${snapshot.data}'),
          floorPlan: floorPlan,
          usdzFilePath: snapshot.data,
        );
      },
    );
  }

  Widget _buildPaintView(FloorPlan floorPlan) {
    return FutureBuilder<String?>(
      // Use cached future to prevent continuous rebuilds
      key: ValueKey('paint_view_future_${floorPlan.id}'),
      future: _getCachedUsdzPath(floorPlan),
      builder: (context, snapshot) {
        // Show loading indicator while fetching USDZ path
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                CircularProgressIndicator(),
                SizedBox(height: 16),
                Text(
                  'Locating 3D model file...',
                  style: TextStyle(fontSize: 16),
                ),
              ],
            ),
          );
        }

        // Pass the USDZ path to the paint widget
        return FloorPlan3DPaintWidget(
          key: ValueKey('paint_widget_${floorPlan.id}_${snapshot.data}'),
          floorPlan: floorPlan,
          usdzFilePath: snapshot.data,
        );
      },
    );
  }

  void _switchTo2D() {
    setState(() {
      _is3DView = false;
      _isPaintView = false;
      _showSidePanel = false; // Close side panel when switching views
    });
  }

  void _switchTo3D() {
    setState(() {
      _is3DView = true;
      _isPaintView = false;
      _showSidePanel = false; // Close side panel when switching views
    });
  }

  void _switchToPaint() {
    setState(() {
      _is3DView = false;
      _isPaintView = true;
      _showSidePanel = false; // Close side panel when switching views
    });
  }

  Future<String?> _getUsdzFilePath(FloorPlan floorPlan) async {
    debugPrint('');
    debugPrint('🔍 ========== USDZ RESOLUTION DEBUG ==========');
    debugPrint('🔍 Floor Plan ID: ${floorPlan.id}');
    debugPrint('🔍 Floor Plan Name: ${floorPlan.name}');

    // PRIORITY 0: Check if we have a URL in metadata (for API floor plans)
    final usdzUrl = floorPlan.metadata?['usdzUrl'] as String?;
    if (usdzUrl != null && usdzUrl.isNotEmpty) {
      // Check if we also have a downloaded file path
      final usdzFilePath = floorPlan.metadata?['usdzFilePath'] as String?;
      if (usdzFilePath != null && usdzFilePath.isNotEmpty) {
        final file = File(usdzFilePath);
        if (await file.exists()) {
          debugPrint(
            '🔍 USDZ Resolution: ✅ Using downloaded file: $usdzFilePath',
          );
          return usdzFilePath;
        }
      }
      // If no file path or file doesn't exist, return URL (widget will handle it)
      debugPrint(
        '🔍 USDZ Resolution: ✅ Using URL (no local file yet): $usdzUrl',
      );
      return usdzUrl;
    }

    // PRIORITY 1: Try to find the stored USDZ path for THIS specific floor plan
    RecentFloorPlan? storedPlan;
    try {
      final recentPlans = await FloorPlanStorageService.getRecentFloorPlans();
      debugPrint('🔍 Total recent plans in storage: ${recentPlans.length}');

      // Log ALL plans to see what's stored
      for (int i = 0; i < recentPlans.length; i++) {
        final plan = recentPlans[i];
        debugPrint('🔍   Plan[$i]: ${plan.id}');
        debugPrint('🔍     Name: ${plan.name}');
        debugPrint('🔍     JSON: ${plan.jsonFilePath}');
        debugPrint('🔍     USDZ: ${plan.usdzFilePath}');
      }

      for (final plan in recentPlans) {
        if (plan.id == floorPlan.id) {
          storedPlan = plan;
          debugPrint('🔍 ✅ Found matching plan by ID');
          break;
        }
      }
      // Only match by name if we haven't found by ID
      if (storedPlan == null && recentPlans.isNotEmpty) {
        for (final plan in recentPlans) {
          if (plan.name == floorPlan.name) {
            storedPlan = plan;
            debugPrint('🔍 ✅ Found matching plan by NAME');
            break;
          }
        }
      }
    } catch (e) {
      debugPrint('🔍 ❌ Error getting recent plans: $e');
      storedPlan = null;
    }

    debugPrint('🔍 Stored plan found: ${storedPlan != null}');
    debugPrint('🔍 Stored USDZ path: "${storedPlan?.usdzFilePath ?? 'null'}"');
    debugPrint('🔍 Floor plan source: ${floorPlan.source}');

    // For LiDAR scans, use the same logic as home screen - check Documents/LiDAR/ directory first
    if (floorPlan.source == FloorPlanSource.lidar && storedPlan != null) {
      debugPrint(
        '🔍 LiDAR scan detected - checking Documents/LiDAR/ directory...',
      );

      // Extract scan ID from JSON path (e.g., scan_1764816150 from scan_1764816150.zip)
      String? scanId;
      if (storedPlan.jsonFilePath.isNotEmpty) {
        final jsonPath = storedPlan.jsonFilePath;
        if (jsonPath.endsWith('.zip')) {
          final zipFileName = jsonPath.split('/').last;
          scanId = zipFileName.substring(0, zipFileName.length - 4);
        } else {
          scanId = jsonPath.split('/').last;
        }
      }

      if (scanId != null) {
        try {
          final documentsDir = await getApplicationDocumentsDirectory();
          final lidarDir = Directory('${documentsDir.path}/LiDAR');

          if (await lidarDir.exists()) {
            // Try exact match: scan_<timestamp>.usdz
            final usdzFile = File('${lidarDir.path}/$scanId.usdz');
            if (await usdzFile.exists()) {
              debugPrint(
                '🔍 USDZ Resolution: ✅ Found in LiDAR directory: ${usdzFile.path}',
              );
              return usdzFile.path;
            }

            // Try to find any USDZ file with matching scan ID
            final files = await lidarDir.list().toList();
            for (final entity in files) {
              if (entity is File &&
                  entity.path.toLowerCase().endsWith('.usdz')) {
                final fileName = entity.path.split('/').last;
                if (fileName.contains(scanId)) {
                  debugPrint(
                    '🔍 USDZ Resolution: ✅ Found matching LiDAR USDZ: ${entity.path}',
                  );
                  return entity.path;
                }
              }
            }

            // Fallback: Get most recent USDZ file
            final usdzFiles = <File>[];
            for (final entity in files) {
              if (entity is File &&
                  entity.path.toLowerCase().endsWith('.usdz')) {
                usdzFiles.add(entity);
              }
            }

            if (usdzFiles.isNotEmpty) {
              usdzFiles.sort((a, b) {
                final aStat = a.statSync();
                final bStat = b.statSync();
                return bStat.modified.compareTo(aStat.modified);
              });

              debugPrint(
                '🔍 USDZ Resolution: ✅ Using most recent LiDAR USDZ: ${usdzFiles.first.path}',
              );
              return usdzFiles.first.path;
            }
          }
        } catch (e) {
          debugPrint('🔍 ❌ Error checking LiDAR directory: $e');
        }
      }

      // If stored path is an absolute path to Documents/LiDAR/, try it directly
      if (storedPlan.usdzFilePath.isNotEmpty) {
        final file = File(storedPlan.usdzFilePath);
        if (await file.exists()) {
          debugPrint(
            '🔍 USDZ Resolution: ✅ Found at stored absolute path: ${file.path}',
          );
          return file.path;
        }
      }
    }

    // PRIORITY 2: Use the stored floor plan's USDZ path (from floor_plans/{id}/model.usdz)
    // Only for non-LiDAR sources
    final metadataUsdz = floorPlan.metadata?['usdzFilePath'] as String?;
    debugPrint('🔍 Metadata USDZ path: "$metadataUsdz"');

    final candidatePaths = <String?>[
      storedPlan?.usdzFilePath, // First: stored path from SharedPreferences
      metadataUsdz, // Second: path from floor plan metadata
      'floor_plans/${floorPlan.id}/model.usdz', // Third: standard location (only for non-LiDAR)
    ];

    debugPrint('🔍 Checking candidate paths:');
    for (int i = 0; i < candidatePaths.length; i++) {
      final candidate = candidatePaths[i];
      debugPrint('🔍   [$i] "$candidate"');

      if (candidate == null || candidate.isEmpty) {
        debugPrint('🔍       -> Skipped (null/empty)');
        continue;
      }

      final resolved = await FloorPlanStorageService.resolveStoredPath(
        candidate,
      );
      debugPrint('🔍       -> Resolved to: "$resolved"');

      if (resolved != null) {
        final exists = await File(resolved).exists();
        debugPrint('🔍       -> File exists: $exists');

        if (exists) {
          final file = File(resolved);
          final size = await file.length();
          debugPrint('🔍       -> File size: $size bytes');
          debugPrint('🔍 ========== USING THIS PATH ==========');
          debugPrint('🔍 ✅ Final USDZ path: $resolved');
          debugPrint('');

          if (storedPlan != null && storedPlan.usdzFilePath != resolved) {
            await FloorPlanStorageService.addUsdzPathToExistingScan(
              storedPlan.id,
              resolved,
            );
          }
          return resolved;
        }
      }
    }

    // PRIORITY 3: Search for USDZ file alongside JSON file
    if (storedPlan != null && storedPlan.jsonFilePath.isNotEmpty) {
      final foundUsdz = await _searchForUsdzNearJson(
        storedPlan.jsonFilePath,
        storedPlan.id,
      );
      if (foundUsdz != null) {
        debugPrint('🔍 USDZ Resolution: ✅ Found near JSON: $foundUsdz');
        await FloorPlanStorageService.addUsdzPathToExistingScan(
          storedPlan.id,
          foundUsdz,
        );
        return foundUsdz;
      }
    }

    // PRIORITY 4: Fall back to RoomPlanService ONLY if this IS the current/latest scan
    // Check if the floor plan ID matches what RoomPlan has stored
    debugPrint('🔍 Checking RoomPlanService fallback...');
    try {
      final currentJsonPath = await RoomPlanService.getJsonFilePath();
      final roomPlanUsdzPath = await RoomPlanService.getUsdzFilePath();

      debugPrint('🔍 RoomPlanService currentJsonPath: "$currentJsonPath"');
      debugPrint('🔍 RoomPlanService usdzPath: "$roomPlanUsdzPath"');

      // Only use RoomPlanService path if this floor plan matches the current scan
      // Check by comparing timestamps in the ID or by matching JSON paths
      bool isCurrentScan = false;

      if (currentJsonPath != null) {
        // Extract timestamp from floor plan ID (e.g., "roomplan_1764786312987")
        final floorPlanTimestamp = RegExp(
          r'(\d{10,})',
        ).firstMatch(floorPlan.id)?.group(1);
        final currentJsonTimestamp = RegExp(
          r'(\d{10,})',
        ).firstMatch(currentJsonPath)?.group(1);

        debugPrint('🔍 FloorPlan timestamp: $floorPlanTimestamp');
        debugPrint('🔍 Current JSON timestamp: $currentJsonTimestamp');

        if (floorPlanTimestamp != null && currentJsonTimestamp != null) {
          // Consider it the same scan if timestamps are within 10 seconds
          final fpTs = int.tryParse(floorPlanTimestamp) ?? 0;
          final cjTs = int.tryParse(currentJsonTimestamp) ?? 0;
          final diff = (fpTs - cjTs).abs();
          isCurrentScan = diff < 10000; // 10 seconds tolerance
          debugPrint(
            '🔍 Timestamp difference: $diff ms, isCurrentScan: $isCurrentScan',
          );
        }
      }

      // If no stored plan found, this might be a newly created floor plan
      if (storedPlan == null) {
        debugPrint('🔍 No stored plan found - assuming current scan');
        isCurrentScan = true;
      }

      if (isCurrentScan &&
          roomPlanUsdzPath != null &&
          roomPlanUsdzPath.isNotEmpty &&
          await File(roomPlanUsdzPath).exists()) {
        debugPrint('🔍 ========== USING ROOMPLAN SERVICE ==========');
        debugPrint(
          '🔍 ✅ Using RoomPlanService (IS current scan): $roomPlanUsdzPath',
        );
        debugPrint('');
        return roomPlanUsdzPath;
      } else if (!isCurrentScan) {
        debugPrint(
          '🔍 ⚠️ NOT using RoomPlanService - this is NOT the current scan!',
        );
        debugPrint(
          '🔍 ⚠️ Floor plan is from a previous scan, RoomPlanService has different model',
        );
      }
    } catch (e) {
      debugPrint('🔍 ❌ Error from RoomPlanService: $e');
    }

    debugPrint('🔍 ========== NO USDZ FOUND ==========');
    debugPrint('🔍 ❌ No USDZ file found for floor plan: ${floorPlan.id}');
    debugPrint('');
    return null;
  }

  /// Search for USDZ file near the JSON file or in common locations
  Future<String?> _searchForUsdzNearJson(
    String jsonFilePath,
    String planId,
  ) async {
    try {
      // Resolve the JSON path first
      final resolvedJson = await FloorPlanStorageService.resolveStoredPath(
        jsonFilePath,
      );
      if (resolvedJson == null) return null;

      final jsonFile = File(resolvedJson);
      if (!await jsonFile.exists()) return null;

      final jsonDir = jsonFile.parent;

      // Look for USDZ files in same directory as JSON
      final files = await jsonDir.list().toList();
      for (final entity in files) {
        if (entity is File && entity.path.toLowerCase().endsWith('.usdz')) {
          return entity.path;
        }
      }

      // Check parent directory
      final parentDir = jsonDir.parent;
      if (await parentDir.exists()) {
        final parentFiles = await parentDir.list().toList();
        for (final entity in parentFiles) {
          if (entity is File && entity.path.toLowerCase().endsWith('.usdz')) {
            return entity.path;
          }
        }
      }

      // Check the floor_plans/{planId} folder
      final docsDir = await getApplicationDocumentsDirectory();
      final planDir = Directory('${docsDir.path}/floor_plans/$planId');
      if (await planDir.exists()) {
        final planFiles = await planDir.list().toList();
        for (final entity in planFiles) {
          if (entity is File && entity.path.toLowerCase().endsWith('.usdz')) {
            return entity.path;
          }
        }
      }

      // Check RoomDataScans folder for matching timestamp
      final roomDataDir = Directory('${docsDir.path}/RoomDataScans');
      if (await roomDataDir.exists()) {
        final roomFiles = await roomDataDir.list().toList();

        // Try to find USDZ with similar name to JSON
        final jsonFileName = resolvedJson.split('/').last;
        final baseName = jsonFileName.replaceAll('.json', '');

        for (final entity in roomFiles) {
          if (entity is File && entity.path.toLowerCase().endsWith('.usdz')) {
            final usdzName = entity.path.split('/').last;
            if (usdzName.contains(
              baseName.replaceAll('floorplan', '').replaceAll('room_scan_', ''),
            )) {
              return entity.path;
            }
          }
        }

        // Just return the first USDZ if only one exists
        final usdzFiles = roomFiles
            .where((f) => f is File && f.path.toLowerCase().endsWith('.usdz'))
            .toList();
        if (usdzFiles.length == 1) {
          return usdzFiles.first.path;
        }
      }

      return null;
    } catch (e) {
      debugPrint('🔍 USDZ Search Error: $e');
      return null;
    }
  }

  void _navigateToDetails(FloorPlan floorPlan) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => _FloorPlanDetailsScreen(floorPlan: floorPlan),
      ),
    );
  }
}

class _FloorPlanDetailsScreen extends StatefulWidget {
  final FloorPlan floorPlan;

  const _FloorPlanDetailsScreen({required this.floorPlan});

  @override
  State<_FloorPlanDetailsScreen> createState() =>
      _FloorPlanDetailsScreenState();
}

class _FloorPlanDetailsScreenState extends State<_FloorPlanDetailsScreen> {
  MeasurementUnit _measurementUnit = MeasurementUnit.imperial;

  @override
  void initState() {
    super.initState();
    _loadPreferences();
  }

  Future<void> _loadPreferences() async {
    final unit = await PreferencesService.getMeasurementUnit();
    setState(() {
      _measurementUnit = unit;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Floor Plan Details')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildInfoCard(context, widget.floorPlan),
            const SizedBox(height: 16),
            _buildRoomsCard(context, widget.floorPlan),
            const SizedBox(height: 16),
            _buildMeasurementsCard(context, widget.floorPlan),
          ],
        ),
      ),
    );
  }

  Widget _buildInfoCard(BuildContext context, FloorPlan floorPlan) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.info_outline, color: Theme.of(context).primaryColor),
                const SizedBox(width: 8),
                const Text(
                  'Floor Plan Information',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                ),
              ],
            ),
            const SizedBox(height: 16),
            _buildDetailRow('Name', floorPlan.name),
            _buildDetailRow(
              'Total Area',
              UnitConverter.formatArea(floorPlan.totalArea, _measurementUnit),
            ),
            _buildDetailRow('Source', _getSourceDisplayName(floorPlan.source)),
            _buildDetailRow('Created', _formatDate(floorPlan.createdAt)),
            _buildDetailRow('Updated', _formatDate(floorPlan.updatedAt)),
            _buildDetailRow('Rooms', '${floorPlan.roomCount}'),
            _buildDetailRow('Doors', '${floorPlan.doorCount}'),
            _buildDetailRow('Windows', '${floorPlan.windowCount}'),
          ],
        ),
      ),
    );
  }

  Widget _buildRoomsCard(BuildContext context, FloorPlan floorPlan) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.home, color: Theme.of(context).primaryColor),
                const SizedBox(width: 8),
                const Text(
                  'Rooms',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                ),
              ],
            ),
            const SizedBox(height: 16),
            ...floorPlan.rooms.map((room) => _buildRoomItem(context, room)),
          ],
        ),
      ),
    );
  }

  Widget _buildRoomItem(BuildContext context, room) {
    final dimensions = room.getDimensions();

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).primaryColor.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                room.name,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const Spacer(),
              Text(
                '${room.area.toStringAsFixed(1)} m²',
                style: TextStyle(
                  fontSize: 14,
                  color: Theme.of(context).primaryColor,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              _buildDimensionChip(
                context,
                'W: ${dimensions['width']?.toStringAsFixed(1)}m',
              ),
              const SizedBox(width: 8),
              _buildDimensionChip(
                context,
                'L: ${dimensions['length']?.toStringAsFixed(1)}m',
              ),
              const SizedBox(width: 8),
              _buildDimensionChip(
                context,
                'H: ${dimensions['height']?.toStringAsFixed(1)}m',
              ),
            ],
          ),
          if (room.doors.isNotEmpty ||
              room.windows.isNotEmpty ||
              room.openings.isNotEmpty) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                if (room.doors.isNotEmpty)
                  Text(
                    '${room.doors.length} doors',
                    style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                  ),
                if (room.doors.isNotEmpty &&
                    (room.windows.isNotEmpty || room.openings.isNotEmpty))
                  Text(
                    ' • ',
                    style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                  ),
                if (room.windows.isNotEmpty)
                  Text(
                    '${room.windows.length} windows',
                    style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                  ),
                if (room.windows.isNotEmpty && room.openings.isNotEmpty)
                  Text(
                    ' • ',
                    style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                  ),
                if (room.openings.isNotEmpty)
                  Text(
                    '${room.openings.length} openings',
                    style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                  ),
              ],
            ),
            // Show actual door measurements
            if (room.doors.isNotEmpty) ...[
              const SizedBox(height: 4),
              Wrap(
                spacing: 4,
                runSpacing: 2,
                children: room.doors.map((door) {
                  final dimensions = door.dimensions;
                  String doorText = 'Door';
                  if (dimensions != null && dimensions['width'] != null) {
                    doorText = '${dimensions['width']!.toStringAsFixed(1)}m';
                  }
                  return Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.blue.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(3),
                      border: Border.all(
                        color: Colors.blue.withValues(alpha: 0.3),
                      ),
                    ),
                    child: Text(
                      doorText,
                      style: TextStyle(
                        fontSize: 10,
                        color: Colors.blue.shade700,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  );
                }).toList(),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildDimensionChip(BuildContext context, String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: Colors.grey.shade300),
      ),
      child: Text(text, style: const TextStyle(fontSize: 11)),
    );
  }

  Widget _buildMeasurementsSection(
    BuildContext context,
    String title,
    List<MeasurementPoint> items,
  ) {
    // Determine colors based on title
    Color bgColor, borderColor, textColor;
    switch (title) {
      case 'Doors':
        bgColor = Colors.green.withValues(alpha: 0.1);
        borderColor = Colors.green.withValues(alpha: 0.3);
        textColor = Colors.green.shade700;
        break;
      case 'Windows':
        bgColor = Colors.orange.withValues(alpha: 0.1);
        borderColor = Colors.orange.withValues(alpha: 0.3);
        textColor = Colors.orange.shade700;
        break;
      case 'Openings':
        bgColor = Colors.purple.withValues(alpha: 0.1);
        borderColor = Colors.purple.withValues(alpha: 0.3);
        textColor = Colors.purple.shade700;
        break;
      default:
        bgColor = Colors.grey.withValues(alpha: 0.1);
        borderColor = Colors.grey.withValues(alpha: 0.3);
        textColor = Colors.grey.shade700;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '$title (${items.length})',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: Theme.of(context).primaryColor,
          ),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 4,
          children: items.map((item) {
            final dimensions = item.dimensions;
            String measurementText = item.label ?? 'Unknown';

            if (dimensions != null && dimensions['width'] != null) {
              final width = dimensions['width']!.toStringAsFixed(1);
              measurementText = '${width}m';
            }

            return Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: bgColor,
                borderRadius: BorderRadius.circular(4),
                border: Border.all(color: borderColor),
              ),
              child: Text(
                measurementText,
                style: TextStyle(
                  fontSize: 12,
                  color: textColor,
                  fontWeight: FontWeight.w500,
                ),
              ),
            );
          }).toList(),
        ),
      ],
    );
  }

  Widget _buildMeasurementsCard(BuildContext context, FloorPlan floorPlan) {
    final allPoints = floorPlan.getAllMeasurementPoints();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.straighten, color: Theme.of(context).primaryColor),
                const SizedBox(width: 8),
                const Text(
                  'Measurement Points',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              'Total Points: ${allPoints.length}',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500),
            ),
            const SizedBox(height: 12),

            // Show door measurements summary
            if (floorPlan.doorCount > 0) ...[
              _buildMeasurementsSection(
                context,
                'Doors',
                floorPlan.getAllDoors(),
              ),
              const SizedBox(height: 12),
            ],

            // Show window measurements summary
            if (floorPlan.windowCount > 0) ...[
              _buildMeasurementsSection(
                context,
                'Windows',
                floorPlan.getAllWindows(),
              ),
              const SizedBox(height: 12),
            ],

            // Show opening measurements summary
            if (floorPlan.openingCount > 0) ...[
              _buildMeasurementsSection(
                context,
                'Openings',
                floorPlan.getAllOpenings(),
              ),
              const SizedBox(height: 12),
            ],

            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _buildMeasurementTypeChip(
                  context,
                  'Walls',
                  allPoints
                      .where((p) => p.type.toString().contains('wall'))
                      .length,
                  Colors.blue,
                ),
                _buildMeasurementTypeChip(
                  context,
                  'Doors',
                  allPoints
                      .where((p) => p.type.toString().contains('door'))
                      .length,
                  Colors.green,
                ),
                _buildMeasurementTypeChip(
                  context,
                  'Windows',
                  allPoints
                      .where((p) => p.type.toString().contains('window'))
                      .length,
                  Colors.orange,
                ),
                if (allPoints
                    .where((p) => p.type.toString().contains('opening'))
                    .isNotEmpty)
                  _buildMeasurementTypeChip(
                    context,
                    'Openings',
                    allPoints
                        .where((p) => p.type.toString().contains('opening'))
                        .length,
                    Colors.purple,
                  ),
                _buildMeasurementTypeChip(
                  context,
                  'Corners',
                  allPoints
                      .where((p) => p.type.toString().contains('corner'))
                      .length,
                  Colors.red,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMeasurementTypeChip(
    BuildContext context,
    String label,
    int count,
    Color color,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text(
            '$label ($count)',
            style: TextStyle(
              fontSize: 12,
              color: color.withValues(alpha: 0.8),
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDetailRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 100,
            child: Text(
              label,
              style: TextStyle(color: Colors.grey.shade600, fontSize: 14),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
            ),
          ),
        ],
      ),
    );
  }

  String _getSourceDisplayName(FloorPlanSource source) {
    switch (source) {
      case FloorPlanSource.lidar:
        return 'LiDAR Scanning';
      case FloorPlanSource.photoProcessing:
        return 'Photo Processing';
      case FloorPlanSource.manual:
        return 'Manual Entry';
      case FloorPlanSource.imported:
        return 'Imported';
      case FloorPlanSource.roomPlan:
        return 'Apple RoomPlan';
    }
  }

  String _formatDate(DateTime date) {
    return '${date.day}/${date.month}/${date.year} ${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
  }
}
