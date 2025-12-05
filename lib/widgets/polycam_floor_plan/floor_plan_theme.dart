import 'package:flutter/material.dart';

/// Professional theme configuration for Polycam-style floor plans
class FloorPlanTheme {
  // Wall colors
  final Color exteriorWallColor;
  final Color interiorWallColor;
  final Color wallFillColor;
  
  // Feature colors
  final Color doorColor;
  final Color doorOpenColor;
  final Color doorClosedColor;
  final Color windowColor;
  final Color openingColor;
  
  // Floor colors
  final Color floorColor;
  final Color floorBorderColor;
  
  // Measurement colors
  final Color measurementLineColor;
  final Color measurementTextColor;
  final Color measurementBackgroundColor;
  
  // Label colors
  final Color roomLabelColor;
  final Color roomAreaColor;
  final Color featureLabelColor;
  
  // Dimensions
  final double exteriorWallThickness;
  final double interiorWallThickness;
  final double doorThickness;
  final double windowThickness;
  final double openingThickness;
  final double measurementLineWidth;
  final double cornerRadius;
  final double doorHandleRadius;
  final double doorSwingLineWidth;
  final double measurementTickLength;
  final double measurementOffset;
  final double labelPadding;
  final double labelSpacing;
  final double viewPadding;
  final double gridLineWidth;
  final double floorBorderWidth;
  
  // Typography
  final String fontFamily;
  final double roomLabelFontSize;
  final double areaFontSize;
  final double measurementFontSize;
  final double featureLabelFontSize;
  
  // Shadows
  final bool enableShadows;
  final Color shadowColor;
  final double shadowBlur;
  final Offset shadowOffset;
  
  // Feature labels
  final bool showFeatureLabels;

  const FloorPlanTheme({
    // Wall colors
    this.exteriorWallColor = const Color(0xFF000000),
    this.interiorWallColor = const Color(0xFF636E72),
    this.wallFillColor = const Color(0xFF000000),
    
    // Feature colors
    this.doorColor = const Color(0x800984E3),
    this.doorOpenColor = const Color(0x8000B894),
    this.doorClosedColor = const Color(0x80E17055),
    this.windowColor = const Color(0xFF74B9FF),
    this.openingColor = const Color(0xFFFDCB6E),
    
    // Floor colors
    this.floorColor = const Color(0xFFFAFAFA),
    this.floorBorderColor = const Color(0xFFE0E0E0),
    
    // Measurement colors
    this.measurementLineColor = const Color(0xFF0984E3),
    this.measurementTextColor = const Color(0xFF2D3436),
    this.measurementBackgroundColor = const Color(0xFFFFFFFF),
    
    // Label colors
    this.roomLabelColor = const Color(0xFF2D3436),
    this.roomAreaColor = const Color(0xFF636E72),
    this.featureLabelColor = const Color(0xFF636E72),
    
    // Dimensions
    this.exteriorWallThickness = 6.0,
    this.interiorWallThickness = 3.0,
    this.doorThickness = 2.5,
    this.windowThickness = 2.5,
    this.openingThickness = 2.5,
    this.measurementLineWidth = 1.2,
    this.cornerRadius = 2.0,
    this.doorHandleRadius = 2.5,
    this.doorSwingLineWidth = 1.5,
    this.measurementTickLength = 6.0,
    this.measurementOffset = 20.0,
    this.labelPadding = 12.0,
    this.labelSpacing = 4.0,
    this.viewPadding = 60.0,
    this.gridLineWidth = 0.5,
    this.floorBorderWidth = 1.0,
    
    // Typography
    this.fontFamily = 'SF Pro Display',
    this.roomLabelFontSize = 14.0,
    this.areaFontSize = 11.0,
    this.measurementFontSize = 9.0,
    this.featureLabelFontSize = 8.0,
    
    // Shadows
    this.enableShadows = true,
    this.shadowColor = const Color(0x1A000000),
    this.shadowBlur = 8.0,
    this.shadowOffset = const Offset(0, 2),
    
    // Feature labels
    this.showFeatureLabels = false,
  });

  /// Light theme - clean white background (default)
  static const FloorPlanTheme light = FloorPlanTheme();

  /// Dark theme - for dark mode
  static const FloorPlanTheme dark = FloorPlanTheme(
    exteriorWallColor: Color(0xFFDFE6E9),
    interiorWallColor: Color(0xFFB2BEC3),
    wallFillColor: Color(0xFF3D4852),
    
    doorColor: Color(0xFF74B9FF),
    doorOpenColor: Color(0xFF55EFC4),
    doorClosedColor: Color(0xFFFF7675),
    windowColor: Color(0xFF81ECEC),
    openingColor: Color(0xFFFEFE9E),
    
    floorColor: Color(0xFF2D3436),
    floorBorderColor: Color(0xFF4A5568),
    
    measurementLineColor: Color(0xFF74B9FF),
    measurementTextColor: Color(0xFFDFE6E9),
    measurementBackgroundColor: Color(0xFF3D4852),
    
    roomLabelColor: Color(0xFFDFE6E9),
    roomAreaColor: Color(0xFFB2BEC3),
    featureLabelColor: Color(0xFFB2BEC3),
    
    shadowColor: Color(0x40000000),
  );

  /// Blueprint theme - architectural blue style
  static const FloorPlanTheme blueprint = FloorPlanTheme(
    exteriorWallColor: Color(0xFFFFFFFF),
    interiorWallColor: Color(0xFFB8D4E8),
    wallFillColor: Color(0xFF1E3A5F),
    
    doorColor: Color(0xFF74B9FF),
    doorOpenColor: Color(0xFF81ECEC),
    doorClosedColor: Color(0xFFFF7675),
    windowColor: Color(0xFF81ECEC),
    openingColor: Color(0xFFFEFE9E),
    
    floorColor: Color(0xFF0A2540),
    floorBorderColor: Color(0xFF1E3A5F),
    
    measurementLineColor: Color(0xFF74B9FF),
    measurementTextColor: Color(0xFFFFFFFF),
    measurementBackgroundColor: Color(0xFF1E3A5F),
    
    roomLabelColor: Color(0xFFFFFFFF),
    roomAreaColor: Color(0xFFB8D4E8),
    featureLabelColor: Color(0xFFB8D4E8),
  );

  /// Minimal theme - ultra clean with subtle colors
  static const FloorPlanTheme minimal = FloorPlanTheme(
    exteriorWallColor: Color(0xFF1A1A1A),
    interiorWallColor: Color(0xFF4A4A4A),
    wallFillColor: Color(0xFFF5F5F5),
    
    doorColor: Color(0xFF1A1A1A),
    doorOpenColor: Color(0xFF4CAF50),
    doorClosedColor: Color(0xFFE53935),
    windowColor: Color(0xFF2196F3),
    openingColor: Color(0xFFFF9800),
    
    floorColor: Color(0xFFFFFFFF),
    floorBorderColor: Color(0xFFEEEEEE),
    
    measurementLineColor: Color(0xFF757575),
    measurementTextColor: Color(0xFF424242),
    measurementBackgroundColor: Color(0xFFFFFFFF),
    
    roomLabelColor: Color(0xFF212121),
    roomAreaColor: Color(0xFF757575),
    featureLabelColor: Color(0xFF9E9E9E),
    
    enableShadows: false,
  );

  FloorPlanTheme copyWith({
    Color? exteriorWallColor,
    Color? interiorWallColor,
    Color? wallFillColor,
    Color? doorColor,
    Color? doorOpenColor,
    Color? doorClosedColor,
    Color? windowColor,
    Color? openingColor,
    Color? floorColor,
    Color? floorBorderColor,
    Color? measurementLineColor,
    Color? measurementTextColor,
    Color? measurementBackgroundColor,
    Color? roomLabelColor,
    Color? roomAreaColor,
    Color? featureLabelColor,
    double? exteriorWallThickness,
    double? interiorWallThickness,
    double? doorThickness,
    double? windowThickness,
    double? openingThickness,
    double? measurementLineWidth,
    double? cornerRadius,
    double? doorHandleRadius,
    double? doorSwingLineWidth,
    double? measurementTickLength,
    double? measurementOffset,
    double? labelPadding,
    double? labelSpacing,
    double? viewPadding,
    double? gridLineWidth,
    double? floorBorderWidth,
    String? fontFamily,
    double? roomLabelFontSize,
    double? areaFontSize,
    double? measurementFontSize,
    double? featureLabelFontSize,
    bool? enableShadows,
    Color? shadowColor,
    double? shadowBlur,
    Offset? shadowOffset,
    bool? showFeatureLabels,
  }) {
    return FloorPlanTheme(
      exteriorWallColor: exteriorWallColor ?? this.exteriorWallColor,
      interiorWallColor: interiorWallColor ?? this.interiorWallColor,
      wallFillColor: wallFillColor ?? this.wallFillColor,
      doorColor: doorColor ?? this.doorColor,
      doorOpenColor: doorOpenColor ?? this.doorOpenColor,
      doorClosedColor: doorClosedColor ?? this.doorClosedColor,
      windowColor: windowColor ?? this.windowColor,
      openingColor: openingColor ?? this.openingColor,
      floorColor: floorColor ?? this.floorColor,
      floorBorderColor: floorBorderColor ?? this.floorBorderColor,
      measurementLineColor: measurementLineColor ?? this.measurementLineColor,
      measurementTextColor: measurementTextColor ?? this.measurementTextColor,
      measurementBackgroundColor: measurementBackgroundColor ?? this.measurementBackgroundColor,
      roomLabelColor: roomLabelColor ?? this.roomLabelColor,
      roomAreaColor: roomAreaColor ?? this.roomAreaColor,
      featureLabelColor: featureLabelColor ?? this.featureLabelColor,
      exteriorWallThickness: exteriorWallThickness ?? this.exteriorWallThickness,
      interiorWallThickness: interiorWallThickness ?? this.interiorWallThickness,
      doorThickness: doorThickness ?? this.doorThickness,
      windowThickness: windowThickness ?? this.windowThickness,
      openingThickness: openingThickness ?? this.openingThickness,
      measurementLineWidth: measurementLineWidth ?? this.measurementLineWidth,
      cornerRadius: cornerRadius ?? this.cornerRadius,
      doorHandleRadius: doorHandleRadius ?? this.doorHandleRadius,
      doorSwingLineWidth: doorSwingLineWidth ?? this.doorSwingLineWidth,
      measurementTickLength: measurementTickLength ?? this.measurementTickLength,
      measurementOffset: measurementOffset ?? this.measurementOffset,
      labelPadding: labelPadding ?? this.labelPadding,
      labelSpacing: labelSpacing ?? this.labelSpacing,
      viewPadding: viewPadding ?? this.viewPadding,
      gridLineWidth: gridLineWidth ?? this.gridLineWidth,
      floorBorderWidth: floorBorderWidth ?? this.floorBorderWidth,
      fontFamily: fontFamily ?? this.fontFamily,
      roomLabelFontSize: roomLabelFontSize ?? this.roomLabelFontSize,
      areaFontSize: areaFontSize ?? this.areaFontSize,
      measurementFontSize: measurementFontSize ?? this.measurementFontSize,
      featureLabelFontSize: featureLabelFontSize ?? this.featureLabelFontSize,
      enableShadows: enableShadows ?? this.enableShadows,
      shadowColor: shadowColor ?? this.shadowColor,
      shadowBlur: shadowBlur ?? this.shadowBlur,
      shadowOffset: shadowOffset ?? this.shadowOffset,
      showFeatureLabels: showFeatureLabels ?? this.showFeatureLabels,
    );
  }
}

