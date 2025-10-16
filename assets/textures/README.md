# Texture Assets for Paint Feature

## Directory Structure

This directory contains texture images used for the Paint feature in the AR Measurement app.

### Wall Textures
- `wall_white.jpg` - White paint texture
- `wall_brick.jpg` - Brick wall texture
- `wall_wood.jpg` - Wood panel texture
- `wall_concrete.jpg` - Concrete wall texture

### Floor Textures
- `floor_wood.jpg` - Hardwood floor texture
- `floor_tile.jpg` - Ceramic tile texture
- `floor_carpet.jpg` - Carpet texture
- `floor_marble.jpg` - Marble floor texture

## Usage

These textures are referenced in:
- `lib/widgets/material_picker_widget.dart` - UI display
- `ios/Runner/AppDelegate.swift` - Material application in SceneKit

## Adding New Textures

1. Add image file to this directory (JPG or PNG format recommended)
2. Update `pubspec.yaml` to include the asset
3. Add texture reference to `MaterialPickerWidget`
4. Implement texture loading in `USDZPaintViewer` Swift code

## Notes

- **Current Status**: Placeholder - actual texture images need to be added
- Recommended image dimensions: 1024x1024px or 2048x2048px
- Seamless/tileable textures work best for realistic appearance

