/// Unit conversion utilities for measurements
class UnitConverter {
  static const double metersToFeet = 3.28084;
  static const double feetToMeters = 0.3048;
  static const double metersToInches = 39.3701;
  
  /// Convert meters to feet and inches (e.g., "8' 2\"")
  static String metersToFeetInches(double meters, {bool showUnit = true}) {
    if (meters == 0) return showUnit ? "0'" : "0";
    
    final totalInches = meters * metersToInches;
    final feet = totalInches ~/ 12;
    final inches = (totalInches % 12).round();
    
    if (inches == 0) {
      return showUnit ? "$feet'" : "$feet";
    }
    
    return showUnit ? "$feet' $inches\"" : "$feet $inches";
  }
  
  /// Convert meters to square feet (e.g., "25.5 sq ft")
  static String metersSquaredToFeetSquared(double metersSquared, {int decimals = 1}) {
    final sqFeet = metersSquared * metersToFeet * metersToFeet;
    return "${sqFeet.toStringAsFixed(decimals)} sq ft";
  }
  
  /// Convert meters to feet with decimals (e.g., "8.2 ft")
  static String metersToFeetDecimal(double meters, {int decimals = 1}) {
    final feet = meters * metersToFeet;
    return "${feet.toStringAsFixed(decimals)} ft";
  }
  
  /// Format measurement based on unit preference
  static String formatMeasurement(
    double meters, 
    MeasurementUnit unit, {
    bool showUnit = true,
    int decimals = 1,
  }) {
    switch (unit) {
      case MeasurementUnit.imperial:
        return metersToFeetInches(meters, showUnit: showUnit);
      case MeasurementUnit.metric:
        return showUnit 
          ? "${meters.toStringAsFixed(decimals)}m" 
          : meters.toStringAsFixed(decimals);
    }
  }
  
  /// Format area based on unit preference
  static String formatArea(
    double metersSquared, 
    MeasurementUnit unit, {
    int decimals = 1,
  }) {
    switch (unit) {
      case MeasurementUnit.imperial:
        return metersSquaredToFeetSquared(metersSquared, decimals: decimals);
      case MeasurementUnit.metric:
        return "${metersSquared.toStringAsFixed(decimals)} m²";
    }
  }
  
  /// Format dimension (width × height) based on unit preference
  static String formatDimension(
    double width,
    double height,
    MeasurementUnit unit, {
    bool showUnit = true,
  }) {
    switch (unit) {
      case MeasurementUnit.imperial:
        final w = metersToFeetInches(width, showUnit: false);
        final h = metersToFeetInches(height, showUnit: false);
        return showUnit ? "$w × $h" : "$w × $h";
      case MeasurementUnit.metric:
        final w = width.toStringAsFixed(1);
        final h = height.toStringAsFixed(1);
        return showUnit ? "${w}m × ${h}m" : "$w × $h";
    }
  }
}

/// Measurement unit enum
enum MeasurementUnit {
  imperial, // Feet/Inches (US)
  metric,   // Meters (International)
}

extension MeasurementUnitExtension on MeasurementUnit {
  String get displayName {
    switch (this) {
      case MeasurementUnit.imperial:
        return 'Feet & Inches';
      case MeasurementUnit.metric:
        return 'Meters';
    }
  }
  
  String get shortName {
    switch (this) {
      case MeasurementUnit.imperial:
        return 'ft/in';
      case MeasurementUnit.metric:
        return 'm';
    }
  }
}

