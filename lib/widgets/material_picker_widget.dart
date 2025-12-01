import 'package:flutter/material.dart';

enum MaterialTarget { walls, floor }
enum MaterialType { color, texture }

class MaterialSelection {
  final MaterialTarget target;
  final MaterialType type;
  final Color? color;
  final String? textureName;

  MaterialSelection({
    required this.target,
    required this.type,
    this.color,
    this.textureName,
  });
}

class MaterialPickerWidget extends StatefulWidget {
  final Function(MaterialSelection) onMaterialSelected;
  
  const MaterialPickerWidget({
    super.key,
    required this.onMaterialSelected,
  });

  @override
  State<MaterialPickerWidget> createState() => _MaterialPickerWidgetState();
}

class _MaterialPickerWidgetState extends State<MaterialPickerWidget> {
  MaterialTarget _selectedTarget = MaterialTarget.walls;
  MaterialType _selectedType = MaterialType.color;
  Color _selectedColor = Colors.white;

  // Predefined wall colors
  final List<Color> _wallColors = [
    Colors.white,
    const Color(0xFFF5F5DC), // Beige
    const Color(0xFFE8E8E8), // Light Grey
    const Color(0xFFD3D3D3), // Grey
    const Color(0xFFFFE4C4), // Bisque
    const Color(0xFFFFF8DC), // Cornsilk
    const Color(0xFFE6E6FA), // Lavender
    const Color(0xFFB0C4DE), // Light Steel Blue
  ];

  // Predefined floor colors
  final List<Color> _floorColors = [
    const Color(0xFF8B4513), // Saddle Brown (wood)
    const Color(0xFFD2691E), // Chocolate (dark wood)
    const Color(0xFFDEB887), // Burly Wood (light wood)
    const Color(0xFFE5E5E5), // Light Grey (tile)
    const Color(0xFF696969), // Dim Grey (dark tile)
    const Color(0xFF2F4F4F), // Dark Slate Grey
    const Color(0xFFFAF0E6), // Linen (carpet)
    const Color(0xFFBEABA3), // Taupe (carpet)
  ];

  // Predefined wall textures
  final List<Map<String, String>> _wallTextures = [
    {'name': 'White Paint', 'asset': 'wall_white'},
    {'name': 'Brick', 'asset': 'wall_brick'},
    {'name': 'Wood Panels', 'asset': 'wall_wood'},
    {'name': 'Concrete', 'asset': 'wall_concrete'},
  ];

  // Predefined floor textures
  final List<Map<String, String>> _floorTextures = [
    {'name': 'Hardwood', 'asset': 'floor_wood'},
    {'name': 'Tile', 'asset': 'floor_tile'},
    {'name': 'Carpet', 'asset': 'floor_carpet'},
    {'name': 'Marble', 'asset': 'floor_marble'},
  ];

  @override
  Widget build(BuildContext context) {
    return Container(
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
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Target selector (Walls/Floor)
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                const Text(
                  'Apply to: ',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: SegmentedButton<MaterialTarget>(
                    segments: const [
                      ButtonSegment(
                        value: MaterialTarget.walls,
                        label: Text('Walls'),
                        icon: Icon(Icons.square, size: 16),
                      ),
                      ButtonSegment(
                        value: MaterialTarget.floor,
                        label: Text('Floor'),
                        icon: Icon(Icons.layers, size: 16),
                      ),
                    ],
                    selected: {_selectedTarget},
                    onSelectionChanged: (Set<MaterialTarget> newSelection) {
                      setState(() {
                        _selectedTarget = newSelection.first;
                      });
                    },
                  ),
                ),
              ],
            ),
          ),

          const Divider(height: 1),

          // Material type selector (Color/Texture)
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                const Text(
                  'Material: ',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: SegmentedButton<MaterialType>(
                    segments: const [
                      ButtonSegment(
                        value: MaterialType.color,
                        label: Text('Color'),
                        icon: Icon(Icons.palette, size: 16),
                      ),
                      ButtonSegment(
                        value: MaterialType.texture,
                        label: Text('Texture'),
                        icon: Icon(Icons.texture, size: 16),
                      ),
                    ],
                    selected: {_selectedType},
                    onSelectionChanged: (Set<MaterialType> newSelection) {
                      setState(() {
                        _selectedType = newSelection.first;
                      });
                    },
                  ),
                ),
              ],
            ),
          ),

          const Divider(height: 1),

          // Color/Texture picker
          Container(
            height: 120,
            padding: const EdgeInsets.all(12),
            child: _selectedType == MaterialType.color
                ? _buildColorPicker()
                : _buildTexturePicker(),
          ),

          const Divider(height: 1),

          // Apply button
          Padding(
            padding: const EdgeInsets.all(12),
            child: SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: _applyMaterial,
                style: ElevatedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
                child: const Text('Apply Material'),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildColorPicker() {
    final colors = _selectedTarget == MaterialTarget.walls 
        ? _wallColors 
        : _floorColors;

    return GridView.builder(
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 8,
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
      ),
      itemCount: colors.length,
      itemBuilder: (context, index) {
        final color = colors[index];
        final isSelected = _selectedColor == color;

        return GestureDetector(
          onTap: () {
            setState(() {
              _selectedColor = color;
            });
          },
          child: Container(
            decoration: BoxDecoration(
              color: color,
              border: Border.all(
                color: isSelected ? Colors.blue : Colors.grey.shade300,
                width: isSelected ? 3 : 1,
              ),
              borderRadius: BorderRadius.circular(8),
              boxShadow: isSelected
                  ? [
                      BoxShadow(
                        color: Colors.blue.withValues(alpha: 0.3),
                        blurRadius: 4,
                        offset: const Offset(0, 2),
                      ),
                    ]
                  : null,
            ),
            child: isSelected
                ? const Icon(Icons.check, color: Colors.white, size: 16)
                : null,
          ),
        );
      },
    );
  }

  Widget _buildTexturePicker() {
    final textures = _selectedTarget == MaterialTarget.walls 
        ? _wallTextures 
        : _floorTextures;

    return ListView.builder(
      scrollDirection: Axis.horizontal,
      itemCount: textures.length,
      itemBuilder: (context, index) {
        final texture = textures[index];

        return Padding(
          padding: const EdgeInsets.only(right: 8),
          child: GestureDetector(
            onTap: () {
              _applyTexture(texture['asset']!);
            },
            child: Container(
              width: 100,
              decoration: BoxDecoration(
                color: Colors.grey.shade200,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.grey.shade300),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.texture,
                    size: 32,
                    color: Colors.grey.shade600,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    texture['name']!,
                    style: const TextStyle(fontSize: 12),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  void _applyMaterial() {
    if (_selectedType == MaterialType.color) {
      widget.onMaterialSelected(
        MaterialSelection(
          target: _selectedTarget,
          type: MaterialType.color,
          color: _selectedColor,
        ),
      );
    }
  }

  void _applyTexture(String textureName) {
    widget.onMaterialSelected(
      MaterialSelection(
        target: _selectedTarget,
        type: MaterialType.texture,
        textureName: textureName,
      ),
    );
  }
}

