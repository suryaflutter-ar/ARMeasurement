import 'package:shared_preferences/shared_preferences.dart';
import '../utils/unit_converter.dart';

/// Service for managing app preferences
class PreferencesService {
  static const String _keyMeasurementUnit = 'measurement_unit';
  
  static SharedPreferences? _prefs;
  
  /// Initialize preferences
  static Future<void> initialize() async {
    _prefs = await SharedPreferences.getInstance();
  }
  
  /// Get current measurement unit (default: imperial/feet)
  static Future<MeasurementUnit> getMeasurementUnit() async {
    await _ensureInitialized();
    final value = _prefs!.getString(_keyMeasurementUnit);
    
    if (value == null) {
      // Default to imperial (feet/inches)
      return MeasurementUnit.imperial;
    }
    
    return value == 'imperial' 
      ? MeasurementUnit.imperial 
      : MeasurementUnit.metric;
  }
  
  /// Set measurement unit
  static Future<void> setMeasurementUnit(MeasurementUnit unit) async {
    await _ensureInitialized();
    await _prefs!.setString(
      _keyMeasurementUnit, 
      unit == MeasurementUnit.imperial ? 'imperial' : 'metric',
    );
  }
  
  /// Ensure preferences are initialized
  static Future<void> _ensureInitialized() async {
    _prefs ??= await SharedPreferences.getInstance();
  }
  
  /// Clear all preferences
  static Future<void> clearAll() async {
    await _ensureInitialized();
    await _prefs!.clear();
  }
}

