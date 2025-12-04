/// Polycam-style 2D Floor Plan Widget
/// 
/// A production-ready, professional floor plan visualization widget
/// inspired by Polycam's clean and modern design.
/// 
/// Features:
/// - Professional architectural rendering with proper symbols
/// - Smooth zoom and pan gestures
/// - Customizable themes (light, dark, blueprint, minimal)
/// - Wall measurements and room labels
/// - Door swing arcs and window symbols
/// - Opening/arch representations
/// - Interactive room and feature selection
/// 
/// Usage:
/// ```dart
/// import 'package:ar_measurement/widgets/polycam_floor_plan/polycam_floor_plan.dart';
/// 
/// // Using with existing FloorPlan model
/// PolycamFloorPlanWidget(
///   floorPlan: myFloorPlan.toFloorPlanData(),
///   theme: FloorPlanTheme.light,
///   showMeasurements: true,
///   showLabels: true,
/// )
/// 
/// // Or create FloorPlanData directly
/// final data = FloorPlanData(
///   id: 'plan_1',
///   name: 'My Home',
///   rooms: [
///     FloorRoom(
///       id: 'room_1',
///       name: 'Living Room',
///       polygon: [
///         FloorPoint(0, 0),
///         FloorPoint(5, 0),
///         FloorPoint(5, 4),
///         FloorPoint(0, 4),
///       ],
///       doors: [
///         WallFeature(
///           id: 'door_1',
///           type: WallFeatureType.door,
///           position: FloorPoint(2.5, 0),
///           width: 0.9,
///         ),
///       ],
///     ),
///   ],
/// );
/// ```

library polycam_floor_plan;

export 'floor_plan_data.dart';
export 'floor_plan_theme.dart';
export 'floor_plan_painter.dart';
export 'floor_plan_converter.dart';
export 'polycam_floor_plan_widget.dart';

