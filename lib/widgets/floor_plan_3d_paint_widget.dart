import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'dart:io';
import '../models/floor_plan.dart';
import '../services/material_customization_service.dart';
import 'material_picker_widget.dart' as material_picker;

class FloorPlan3DPaintWidget extends StatefulWidget {
  final FloorPlan floorPlan;
  final String? usdzFilePath;

  const FloorPlan3DPaintWidget({
    super.key,
    required this.floorPlan,
    this.usdzFilePath,
  });

  @override
  State<FloorPlan3DPaintWidget> createState() => _FloorPlan3DPaintWidgetState();
}

class _FloorPlan3DPaintWidgetState extends State<FloorPlan3DPaintWidget> {
  bool _isLoading = true;
  String? _errorMessage;
  bool _furnitureHidden = false; // Show furniture initially, user can hide it
  bool _showMaterialPanel = false;
  material_picker.MaterialTarget _currentTarget = material_picker.MaterialTarget.walls;
  Color? _selectedWallColor;
  Color? _selectedFloorColor;
  String? _selectedWallTexture;
  String? _selectedFloorTexture;

  @override
  void initState() {
    super.initState();
    _validateModel();
  }

  @override
  void didUpdateWidget(FloorPlan3DPaintWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.usdzFilePath != oldWidget.usdzFilePath) {
      _validateModel();
    }
  }

  Future<void> _validateModel() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    if (widget.usdzFilePath == null || widget.usdzFilePath!.isEmpty) {
      setState(() {
        _errorMessage = 'USDZ file not available for this scan';
        _isLoading = false;
      });
      debugPrint('🎨 Paint 3D Viewer: ⚠️ No USDZ file - RoomPlan did not generate 3D model');
      return;
    }

    // Check if it's a URL - skip file existence check for URLs
    final isUrl = widget.usdzFilePath!.startsWith('http://') || 
                  widget.usdzFilePath!.startsWith('https://');
    
    if (isUrl) {
      debugPrint('🎨 Paint 3D: ✅ URL detected, skipping file existence check: ${widget.usdzFilePath}');
      setState(() {
        _isLoading = false;
        _errorMessage = null;
      });
      // Hide furniture by default when entering paint mode
      // Wait for scene to load before calling hideFurniture
      await _hideFurnitureWithRetry();
      return;
    }

    // For local files, check existence
    final file = File(widget.usdzFilePath!);
    if (!await file.exists()) {
      setState(() {
        _errorMessage = 'File not found';
        _isLoading = false;
      });
      return;
    }

    debugPrint('🎨 Paint 3D: File OK');
    setState(() {
      _isLoading = false;
      _errorMessage = null;
    });

    // Hide furniture by default when entering paint mode
    // Wait for scene to load before calling hideFurniture
    await _hideFurnitureWithRetry();
  }

  /// Hide furniture with retry logic - waits for scene to load
  Future<void> _hideFurnitureWithRetry() async {
    const maxRetries = 10;
    const retryDelay = Duration(milliseconds: 500);
    
    for (int attempt = 0; attempt < maxRetries; attempt++) {
      try {
        final success = await MaterialCustomizationService.hideFurniture();
        if (success) {
          debugPrint('✅ Paint 3D: Furniture hidden successfully');
          return;
        }
      } on PlatformException catch (e) {
        // Only retry if it's a NO_SCENE error (scene not loaded yet)
        if (e.code == 'NO_SCENE' && attempt < maxRetries - 1) {
          debugPrint('⏳ Paint 3D: Scene not ready, waiting... (attempt ${attempt + 1}/$maxRetries)');
          await Future.delayed(retryDelay);
        } else {
          // Other errors or max retries reached
          debugPrint('⚠️ Paint 3D: Could not hide furniture: ${e.message}');
          break;
        }
      } catch (e) {
        // Unexpected error
        debugPrint('⚠️ Paint 3D: Unexpected error hiding furniture: $e');
        break;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return Container(
        height: 500,
        color: Colors.grey.shade50,
        child: const Center(
          child: CircularProgressIndicator(),
        ),
      );
    }

    if (_errorMessage != null) {
      final isUrl = widget.usdzFilePath != null && 
                    (widget.usdzFilePath!.startsWith('http://') || 
                     widget.usdzFilePath!.startsWith('https://'));
      
      return Container(
        height: 500,
        color: Colors.grey.shade50,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
                Icon(
                  isUrl ? Icons.wifi_off : Icons.view_in_ar_outlined,
                  size: 64,
                  color: Colors.grey.shade400,
                ),
                const SizedBox(height: 24),
              Text(
                  isUrl ? 'Unable to load 3D model' : _errorMessage!,
                textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    color: Colors.grey.shade700,
                  ),
              ),
                const SizedBox(height: 12),
                Text(
                  isUrl 
                    ? 'Please check your internet connection and try again'
                    : 'Paint mode requires a 3D model',
                textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 14,
                    color: Colors.grey.shade600,
                  ),
                ),
                const SizedBox(height: 24),
                ElevatedButton.icon(
                  onPressed: _validateModel,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Retry'),
                  style: ElevatedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                  ),
              ),
            ],
            ),
          ),
        ),
      );
    }

    return _build3DView();
  }

  Widget _build3DView() {
    // Check if usdzFilePath is actually a URL
    final isUrl = widget.usdzFilePath != null &&
        (widget.usdzFilePath!.startsWith('http://') ||
            widget.usdzFilePath!.startsWith('https://'));

    return Container(
      color: Colors.white,
      child: Stack(
        children: [
          // Native SceneKit Viewer - use URL viewer for remote files
          // IMPORTANT: Use unique key to force recreation when path changes
          if (Platform.isIOS && widget.usdzFilePath != null)
            isUrl
                ? UiKitView(
                    key: ValueKey('usdz_paint_url_${widget.floorPlan.id}_${widget.usdzFilePath}'),
                    viewType: 'usdz-url-viewer',
                    creationParams: {
                      'usdzUrl': widget.usdzFilePath,
                    },
                    creationParamsCodec: const StandardMessageCodec(),
                  )
                : UiKitView(
                    key: ValueKey('usdz_paint_${widget.floorPlan.id}_${widget.usdzFilePath}'),
                    viewType: 'usdz-viewer',
                    creationParams: {
                      'usdzFilePath': widget.usdzFilePath,
                    },
                    creationParamsCodec: const StandardMessageCodec(),
                  )
          else
            const Center(child: Text('iOS only')),
          
          // Control buttons on the right side
          Positioned(
            top: 16,
            right: 16,
            child: Column(
              children: [
                // Wall customization button
                _buildControlButton(
                  icon: Icons.fence_sharp,
                  label: 'Walls',
                  isActive: _showMaterialPanel && _currentTarget == material_picker.MaterialTarget.walls,
                  onTap: () => _showMaterialPanelForTarget(material_picker.MaterialTarget.walls),
                ),
                
                const SizedBox(height: 12),
                
                // Floor customization button
                _buildControlButton(
                  icon: Icons.grid_4x4_outlined,
                  label: 'Floor',
                  isActive: _showMaterialPanel && _currentTarget == material_picker.MaterialTarget.floor,
                  onTap: () => _showMaterialPanelForTarget(material_picker.MaterialTarget.floor),
                ),
                
                const SizedBox(height: 12),
                
                // Furniture toggle button
                _buildControlButton(
                  icon: _furnitureHidden ? Icons.visibility_off : Icons.visibility,
                  label: 'Furniture',
                  isActive: !_furnitureHidden, // Active when furniture is visible
                  onTap: _toggleFurniture,
                ),
                
                const SizedBox(height: 12),
                
                // Reset materials button
                _buildControlButton(
                  icon: Icons.refresh,
                  label: 'Reset',
                  isActive: false,
                  onTap: _resetMaterials,
                ),
              ],
            ),
          ),
          
          // Material selection panel (appears when wall/floor button is clicked)
          if (_showMaterialPanel)
            Positioned(
              top: 16,
              bottom: 16,
              left: 16,
              child: _buildMaterialSelectionPanel(),
            ),
        ],
      ),
    );
  }


  Future<void> _toggleFurniture() async {
    final success = _furnitureHidden
        ? await MaterialCustomizationService.showFurniture()
        : await MaterialCustomizationService.hideFurniture();

    if (success && mounted) {
      setState(() {
        _furnitureHidden = !_furnitureHidden;
      });
    }
  }

  Future<void> _resetMaterials() async {
    final success = await MaterialCustomizationService.resetMaterials();
    
    if (success) {
      setState(() {
        _selectedWallColor = null;
        _selectedFloorColor = null;
        _selectedWallTexture = null;
        _selectedFloorTexture = null;
      });
    }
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
          color: isActive ? Theme.of(context).primaryColor : Colors.white,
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

  void _showMaterialPanelForTarget(material_picker.MaterialTarget target) {
    setState(() {
      _currentTarget = target;
      _showMaterialPanel = true; // Always show panel when switching targets
    });
  }

  Widget _buildMaterialSelectionPanel() {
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
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
          // Header
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Theme.of(context).primaryColor,
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(12),
                topRight: Radius.circular(12),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  _currentTarget == material_picker.MaterialTarget.walls 
                      ? Icons.fence 
                      : Icons.view_in_ar,
                  color: Colors.white,
                  size: 20,
                ),
                const SizedBox(width: 8),
                Text(
                  'Customize ${_currentTarget == material_picker.MaterialTarget.walls ? 'Walls' : 'Floor'}',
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
                      _showMaterialPanel = false;
                    });
                  },
                  child: const Icon(
                    Icons.close,
                    color: Colors.white,
                    size: 20,
                  ),
                ),
              ],
            ),
          ),
          
          // Colors Section
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Row(
              children: [
                Icon(
                  Icons.palette,
                  size: 18,
                  color: Theme.of(context).primaryColor,
                ),
                const SizedBox(width: 8),
                const Text(
                  'Colors',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          _buildColorPicker(),
          
          const SizedBox(height: 8),
          
          // Textures Section
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
            child: Row(
              children: [
                Icon(
                  Icons.texture,
                  size: 18,
                  color: Theme.of(context).primaryColor,
                ),
                const SizedBox(width: 8),
                const Text(
                  'Textures',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          _buildTexturePicker(),
          
          const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }

  Widget _buildColorPicker() {
    final colors = _currentTarget == material_picker.MaterialTarget.walls 
        ? _getWallColors() 
        : _getFloorColors();

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(), // Disable internal scrolling
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 8,
          mainAxisSpacing: 4,
          crossAxisSpacing: 4,
        ),
        itemCount: colors.length,
        itemBuilder: (context, index) {
          final color = colors[index];
          final isNone = color == Colors.transparent;
          final isSelected = _currentTarget == material_picker.MaterialTarget.walls 
              ? _selectedWallColor == color 
              : _selectedFloorColor == color;

          return GestureDetector(
            onTap: () => _applyColor(color),
            child: Container(
              decoration: BoxDecoration(
                color: isNone ? Colors.grey.shade100 : color,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: isSelected 
                    ? Colors.black 
                    : (isNone ? Colors.grey.shade400 : Colors.grey.shade300),
                  width: isSelected ? 3 : (isNone ? 2 : 1),
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.1),
                    blurRadius: 2,
                    offset: const Offset(0, 1),
                  ),
                ],
              ),
              child: Center(
                child: isNone 
                  ? Text(
                      'None',
                      style: TextStyle(
                        fontSize: 8,
                        fontWeight: FontWeight.w600,
                        color: Colors.grey.shade600,
                      ),
                    )
                  : null,
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildTexturePicker() {
    final textures = _currentTarget == material_picker.MaterialTarget.walls 
        ? _getWallTextures() 
        : _getFloorTextures();

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(), // Disable internal scrolling
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
          mainAxisSpacing: 6,
          crossAxisSpacing: 6,
        ),
        itemCount: textures.length,
        itemBuilder: (context, index) {
          final texture = textures[index];
          final isNone = texture['asset'] == 'none';
          final isSelected = _currentTarget == material_picker.MaterialTarget.walls 
              ? _selectedWallTexture == texture['asset'] 
              : _selectedFloorTexture == texture['asset'];

          return GestureDetector(
            onTap: () => _applyTexture(texture['asset']!),
            child: Container(
              decoration: BoxDecoration(
                color: isNone ? Colors.grey.shade100 : Colors.grey.shade200,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: isSelected 
                    ? Colors.black 
                    : (isNone ? Colors.grey.shade400 : Colors.grey.shade300),
                  width: isSelected ? 3 : (isNone ? 2 : 1),
                ),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    isNone ? Icons.clear : Icons.texture,
                    size: 16,
                    color: isNone ? Colors.grey.shade600 : Colors.grey.shade600,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    texture['name']!,
                    style: TextStyle(
                      fontSize: 8,
                      fontWeight: isNone ? FontWeight.w600 : FontWeight.normal,
                      color: isNone ? Colors.grey.shade600 : Colors.black87,
                    ),
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  List<Color> _getWallColors() {
    return [
      Colors.transparent, // None - Default
      Colors.white,
      const Color(0xFFF5F5DC), // Beige
      const Color(0xFFE8E8E8), // Light Grey
      const Color(0xFFD3D3D3), // Grey
      const Color(0xFFFFE4C4), // Bisque
      const Color(0xFFFFF8DC), // Cornsilk
      const Color(0xFFE6E6FA), // Lavender
      const Color(0xFFB0C4DE), // Light Steel Blue
      const Color(0xFFF0F8FF), // Alice Blue
      const Color(0xFFFAF0E6), // Linen
      const Color(0xFFF5FFFA), // Mint Cream
      const Color(0xFFFFFAF0), // Floral White
      const Color(0xFFFDF5E6), // Old Lace
      const Color(0xFFF0FFFF), // Azure
      const Color(0xFFE0FFFF), // Light Cyan
      const Color(0xFFF5F5F5), // White Smoke
      const Color(0xFFFFFACD), // Lemon Chiffon
      const Color(0xFFFFEFD5), // Papaya Whip
      const Color(0xFFC0C0C0), // Silver
      const Color(0xFFA9A9A9), // Dark Grey
      const Color(0xFF808080), // Grey
      const Color(0xFF696969), // Dim Grey
      const Color(0xFF708090), // Slate Grey
      const Color(0xFF2F4F4F), // Dark Slate Grey
      const Color(0xFF4682B4), // Steel Blue
      const Color(0xFF87CEEB), // Sky Blue
      const Color(0xFF87CEFA), // Light Sky Blue
      const Color(0xFFADD8E6), // Light Blue
      const Color(0xFFB0E0E6), // Powder Blue
      const Color(0xFF6495ED), // Cornflower Blue
      const Color(0xFF00BFFF), // Deep Sky Blue
      const Color(0xFF1E90FF), // Dodger Blue
      const Color(0xFF4169E1), // Royal Blue
      const Color(0xFF0000FF), // Blue
      const Color(0xFF0000CD), // Medium Blue
      const Color(0xFF000080), // Navy
      const Color(0xFF8A2BE2), // Blue Violet
      const Color(0xFF4B0082), // Indigo
      const Color(0xFF9370DB), // Medium Purple
      const Color(0xFF8B008B), // Dark Magenta
      const Color(0xFF9400D3), // Dark Violet
      const Color(0xFFDA70D6), // Orchid
      const Color(0xFFEE82EE), // Violet
      const Color(0xFFFF00FF), // Magenta
      const Color(0xFFDDA0DD), // Plum
      const Color(0xFFE6E6FA), // Lavender
      const Color(0xFFFFCCCB), // Light Pink
      const Color(0xFFFFB6C1), // Light Pink
      const Color(0xFFFF69B4), // Hot Pink
      const Color(0xFFFF1493), // Deep Pink
      const Color(0xFFDC143C), // Crimson
      const Color(0xFFB22222), // Fire Brick
      const Color(0xFFCD5C5C), // Indian Red
      const Color(0xFFF08080), // Light Coral
      const Color(0xFFFA8072), // Salmon
      const Color(0xFFFF7F50), // Coral
      const Color(0xFFFF6347), // Tomato
      const Color(0xFFFF4500), // Orange Red
      const Color(0xFFFF8C00), // Dark Orange
      const Color(0xFFFFA500), // Orange
      const Color(0xFFFFD700), // Gold
      const Color(0xFFB8860B), // Dark Golden Rod
      const Color(0xFFDAA520), // Golden Rod
      const Color(0xFFF0E68C), // Khaki
      const Color(0xFFEEE8AA), // Pale Golden Rod
      const Color(0xFFFAFAD2), // Light Golden Rod Yellow
      const Color(0xFFFFFFE0), // Light Yellow
      const Color(0xFFFFFF00), // Yellow
      const Color(0xFFADFF2F), // Green Yellow
      const Color(0xFF7FFF00), // Chartreuse
      const Color(0xFF00FF00), // Lime
      const Color(0xFF32CD32), // Lime Green
      const Color(0xFF98FB98), // Pale Green
      const Color(0xFF90EE90), // Light Green
      const Color(0xFF00FA9A), // Medium Spring Green
      const Color(0xFF3CB371), // Medium Sea Green
      const Color(0xFF2E8B57), // Sea Green
      const Color(0xFF228B22), // Forest Green
      const Color(0xFF008000), // Green
      const Color(0xFF006400), // Dark Green
      const Color(0xFF9ACD32), // Yellow Green
      const Color(0xFF6B8E23), // Olive Drab
      const Color(0xFF808000), // Olive
      const Color(0xFF556B2F), // Dark Olive Green
    ];
  }

  List<Color> _getFloorColors() {
    return [
      Colors.transparent, // None - Default
      const Color(0xFF8B4513), // Saddle Brown (wood)
      const Color(0xFFD2691E), // Chocolate (dark wood)
      const Color(0xFFDEB887), // Burly Wood (light wood)
      const Color(0xFFE5E5E5), // Light Grey (tile)
      const Color(0xFF696969), // Dim Grey (dark tile)
      const Color(0xFF2F4F4F), // Dark Slate Grey
      const Color(0xFFFAF0E6), // Linen (carpet)
      const Color(0xFFBEABA3), // Taupe (carpet)
      const Color(0xFFA0522D), // Sienna
      const Color(0xFFCD853F), // Peru
      const Color(0xFFD2B48C), // Tan
      const Color(0xFFF4A460), // Sandy Brown
      const Color(0xFFBC8F8F), // Rosy Brown
      const Color(0xFF708090), // Slate Grey
      const Color(0xFF778899), // Light Slate Grey
      const Color(0xFFB0C4DE), // Light Steel Blue
      const Color(0xFF9370DB), // Medium Purple
      const Color(0xFF8A2BE2), // Blue Violet
      const Color(0xFF4B0082), // Indigo
      const Color(0xFF191970), // Midnight Blue
      const Color(0xFF000080), // Navy
      const Color(0xFF00008B), // Dark Blue
      const Color(0xFF0000CD), // Medium Blue
      const Color(0xFF0000FF), // Blue
      const Color(0xFF4169E1), // Royal Blue
      const Color(0xFF1E90FF), // Dodger Blue
      const Color(0xFF00BFFF), // Deep Sky Blue
      const Color(0xFF6495ED), // Cornflower Blue
      const Color(0xFF4682B4), // Steel Blue
      const Color(0xFF5F9EA0), // Cadet Blue
      const Color(0xFF87CEEB), // Sky Blue
      const Color(0xFF87CEFA), // Light Sky Blue
      const Color(0xFFADD8E6), // Light Blue
      const Color(0xFFB0E0E6), // Powder Blue
      const Color(0xFFE0FFFF), // Light Cyan
      const Color(0xFFF0FFFF), // Azure
      const Color(0xFFF5FFFA), // Mint Cream
      const Color(0xFFF0FFF0), // Honeydew
      const Color(0xFFFAFAD2), // Light Golden Rod Yellow
      const Color(0xFFFFFFE0), // Light Yellow
      const Color(0xFFFFFF00), // Yellow
      const Color(0xFFADFF2F), // Green Yellow
      const Color(0xFF7FFF00), // Chartreuse
      const Color(0xFF7CFC00), // Lawn Green
      const Color(0xFF00FF00), // Lime
      const Color(0xFF32CD32), // Lime Green
      const Color(0xFF98FB98), // Pale Green
      const Color(0xFF90EE90), // Light Green
      const Color(0xFF00FA9A), // Medium Spring Green
      const Color(0xFF00FF7F), // Spring Green
      const Color(0xFF3CB371), // Medium Sea Green
      const Color(0xFF2E8B57), // Sea Green
      const Color(0xFF228B22), // Forest Green
      const Color(0xFF008000), // Green
      const Color(0xFF006400), // Dark Green
      const Color(0xFF9ACD32), // Yellow Green
      const Color(0xFF6B8E23), // Olive Drab
      const Color(0xFF808000), // Olive
      const Color(0xFF556B2F), // Dark Olive Green
    ];
  }

  List<Map<String, String>> _getWallTextures() {
    return [
      {'name': 'None', 'asset': 'none'},
      {'name': 'White Paint', 'asset': 'wall_white'},
      {'name': 'Brick', 'asset': 'wall_brick'},
      {'name': 'Wood Panels', 'asset': 'wall_wood'},
      {'name': 'Concrete', 'asset': 'wall_concrete'},
    ];
  }

  List<Map<String, String>> _getFloorTextures() {
    return [
      {'name': 'None', 'asset': 'none'},
      {'name': 'Hardwood', 'asset': 'floor_wood'},
      {'name': 'Tile', 'asset': 'floor_tile'},
      {'name': 'Carpet', 'asset': 'floor_carpet'},
      {'name': 'Marble', 'asset': 'floor_marble'},
    ];
  }

  Future<void> _applyColor(Color color) async {
    final isNone = color == Colors.transparent;

    if (_currentTarget == material_picker.MaterialTarget.walls) {
      if (isNone) {
        await MaterialCustomizationService.resetWallMaterials();
      } else {
        await MaterialCustomizationService.applyWallColor(color);
      }
      setState(() {
        _selectedWallColor = color;
      });
    } else {
      if (isNone) {
        await MaterialCustomizationService.resetFloorMaterials();
      } else {
        await MaterialCustomizationService.applyFloorColor(color);
      }
      setState(() {
        _selectedFloorColor = color;
      });
    }
  }

  Future<void> _applyTexture(String textureName) async {
    final isNone = textureName == 'none';
    debugPrint('🎨 Paint 3D: _applyTexture called with textureName: $textureName, isNone: $isNone');
    debugPrint('🎨 Paint 3D: Current target: $_currentTarget');

    if (_currentTarget == material_picker.MaterialTarget.walls) {
      if (isNone) {
        debugPrint('🎨 Paint 3D: Resetting wall materials');
        await MaterialCustomizationService.resetWallMaterials();
        } else {
          debugPrint('🎨 Paint 3D: Applying wall texture: $textureName');
          await MaterialCustomizationService.applyWallTexture(textureName);
          
          // Debug texture loading to see what's happening on iOS side
          debugPrint('🔍 Paint 3D: Running debug texture loading for: $textureName');
          final debugInfo = await MaterialCustomizationService.debugTextureLoading(textureName);
          debugPrint('🔍 Paint 3D: iOS Debug Info: $debugInfo');
        }
        setState(() {
          _selectedWallTexture = textureName;
        });
    } else {
      if (isNone) {
        debugPrint('🎨 Paint 3D: Resetting floor materials');
        await MaterialCustomizationService.resetFloorMaterials();
        } else {
          debugPrint('🎨 Paint 3D: Applying floor texture: $textureName');
          await MaterialCustomizationService.applyFloorTexture(textureName);
          
          // Debug texture loading to see what's happening on iOS side
          debugPrint('🔍 Paint 3D: Running debug texture loading for: $textureName');
          final debugInfo = await MaterialCustomizationService.debugTextureLoading(textureName);
          debugPrint('🔍 Paint 3D: iOS Debug Info: $debugInfo');
          
          // Test with bright color to verify visibility
          debugPrint('🧪 Paint 3D: Testing texture visibility with bright red...');
          final testResult = await MaterialCustomizationService.testTextureVisibility('bright_red');
          debugPrint('🧪 Paint 3D: Bright red test result: $testResult');
        }
        setState(() {
          _selectedFloorTexture = textureName;
        });
    }
  }
}

