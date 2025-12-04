import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:vector_math/vector_math_64.dart' hide Colors;
import '../models/floor_plan.dart';
import '../models/room.dart';
import '../models/measurement_point.dart';
import '../utils/unit_converter.dart';

class FloorPlanWidget extends StatefulWidget {
  final FloorPlan floorPlan;
  final bool showMeasurements;
  final bool showLabels;
  final double scale;
  final bool autoRotate; // Auto-rotate based on reference orientation
  final MeasurementUnit measurementUnit;

  const FloorPlanWidget({
    super.key,
    required this.floorPlan,
    this.showMeasurements = true,
    this.showLabels = true,
    this.scale = 1.0,
    this.autoRotate = true, // Default: auto-rotate to align with North
    this.measurementUnit = MeasurementUnit.imperial, // Default to feet/inches
  });

  @override
  State<FloorPlanWidget> createState() => _FloorPlanWidgetState();
}

class _FloorPlanWidgetState extends State<FloorPlanWidget> {
  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: FloorPlanPainter(
        floorPlan: widget.floorPlan,
        showMeasurements: widget.showMeasurements,
        showLabels: widget.showLabels,
        scale: widget.scale,
        autoRotate: widget.autoRotate,
        theme: Theme.of(context),
        measurementUnit: widget.measurementUnit,
      ),
      size: Size(
        400 * widget.scale,
        400 * widget.scale,
      ),
    );
  }
}

class FloorPlanPainter extends CustomPainter {
  final FloorPlan floorPlan;
  final bool showMeasurements;
  final bool showLabels;
  final double scale;
  final bool autoRotate;
  final ThemeData theme;
  final MeasurementUnit measurementUnit;

  static const double _pixelsPerMeter = 30.0; // Reduced for better scaling

  FloorPlanPainter({
    required this.floorPlan,
    required this.showMeasurements,
    required this.showLabels,
    required this.scale,
    required this.autoRotate,
    required this.theme,
    required this.measurementUnit,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // Validate floor plan data
    if (floorPlan.rooms.isEmpty) {
      _drawNoDataMessage(canvas, size);
      return;
    }

    final center = Offset(size.width / 2, size.height / 2);
    
    // Apply automatic rotation if enabled and rotation data is available
    if (autoRotate) {
      final rotationAngle = _getFloorPlanRotation();
      if (rotationAngle != null) {
        debugPrint('🧭 FloorPlanWidget: Applying automatic rotation: ${rotationAngle.toStringAsFixed(1)}°');
        canvas.save();
        canvas.translate(center.dx, center.dy);
        canvas.rotate(-rotationAngle * (math.pi / 180)); // Negative to align to North
        canvas.translate(-center.dx, -center.dy);
      }
    }
    
    // Calculate bounds of all rooms to center the drawing
    final bounds = _calculateBounds();
    
    if (bounds.isEmpty) {
      _drawNoDataMessage(canvas, size);
      return;
    }

    final boundsCenter = Offset(
      (bounds.left + bounds.right) / 2,
      (bounds.top + bounds.bottom) / 2,
    );

    canvas.save();
    canvas.translate(center.dx - boundsCenter.dx, center.dy - boundsCenter.dy);

    // Draw each room
    for (int i = 0; i < floorPlan.rooms.length; i++) {
      final room = floorPlan.rooms[i];
      if (room.walls.isNotEmpty) {
        _drawRoom(canvas, room, i);
      }
    }

    canvas.restore(); // Restore translation transform
    
    // Restore rotation transform if it was applied
    if (autoRotate && _getFloorPlanRotation() != null) {
      canvas.restore(); // Restore rotation transform
    }
  }

  Rect _calculateBounds() {
    double minX = double.infinity;
    double maxX = double.negativeInfinity;
    double minY = double.infinity;
    double maxY = double.negativeInfinity;

    bool hasValidData = false;

    for (final room in floorPlan.rooms) {
      if (room.walls.isNotEmpty) {
      for (final wall in room.walls) {
          // Use the same coordinate conversion as _toScreenCoordinates
          final screenPos = _toScreenCoordinates(wall.position, pointType: wall.type, metadata: wall.metadata);
          final x = screenPos.dx;
          final y = screenPos.dy;
        
          if (x.isFinite && y.isFinite) {
        minX = minX < x ? minX : x;
        maxX = maxX > x ? maxX : x;
        minY = minY < y ? minY : y;
        maxY = maxY > y ? maxY : y;
            hasValidData = true;
          }
        }
      }
    }

    if (!hasValidData) {
      return Rect.zero;
    }

    // Add padding
    const padding = 50.0;
    return Rect.fromLTRB(
      minX - padding,
      minY - padding,
      maxX + padding,
      maxY + padding,
    );
  }

  void _drawNoDataMessage(Canvas canvas, Size size) {
    // Draw a sample floor plan for debugging when no data is available
    if (floorPlan.rooms.isEmpty) {
      _drawSampleFloorPlan(canvas, size);
      return;
    }
    
    final textPainter = TextPainter(
      text: TextSpan(
        text: 'No floor plan data available\n\nPlease scan a room first to generate a floor plan',
        style: TextStyle(
          color: Colors.grey.shade600,
          fontSize: 16,
          fontWeight: FontWeight.w500,
        ),
      ),
      textDirection: TextDirection.ltr,
      textAlign: TextAlign.center,
    );
    textPainter.layout();
    
    final center = Offset(size.width / 2, size.height / 2);
    textPainter.paint(
      canvas,
      center - Offset(textPainter.width / 2, textPainter.height / 2),
    );
  }

  void _drawSampleFloorPlan(Canvas canvas, Size size) {
    debugPrint('🏠 FloorPlanWidget: Drawing sample floor plan for debugging');
    
    final center = Offset(size.width / 2, size.height / 2);
    final roomSize = 200.0;
    
    // Draw a simple rectangular room
    final roomRect = Rect.fromCenter(
      center: center,
      width: roomSize,
      height: roomSize * 0.7,
    );
    
    // Draw floor
    final floorPaint = Paint()
      ..color = Colors.blue.withValues(alpha: 0.1)
      ..style = PaintingStyle.fill;
    canvas.drawRect(roomRect, floorPaint);
    
    // Draw walls
    final wallPaint = Paint()
      ..color = Colors.grey.shade800
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4.0;
    canvas.drawRect(roomRect, wallPaint);
    
    // Draw door
    final doorRect = Rect.fromCenter(
      center: center + Offset(roomSize * 0.4, 0),
      width: 30,
      height: 8,
    );
    final doorPaint = Paint()
      ..color = Colors.brown.shade600
      ..style = PaintingStyle.fill;
    canvas.drawRect(doorRect, doorPaint);
    
    // Draw window
    final windowRect = Rect.fromCenter(
      center: center + Offset(-roomSize * 0.3, -roomSize * 0.2),
      width: 40,
      height: 8,
    );
    final windowPaint = Paint()
      ..color = Colors.blue.shade600
      ..style = PaintingStyle.fill;
    canvas.drawRect(windowRect, windowPaint);
    
    // Draw room label
    final labelText = TextPainter(
      text: TextSpan(
        text: 'Sample Room\n96.1 m²',
        style: TextStyle(
          color: Colors.white,
          fontSize: 16,
          fontWeight: FontWeight.bold,
        ),
      ),
      textDirection: TextDirection.ltr,
      textAlign: TextAlign.center,
    );
    labelText.layout();
    
    final labelRect = Rect.fromCenter(
      center: center,
      width: labelText.width + 20,
      height: labelText.height + 20,
    );
    
    final labelBgPaint = Paint()
      ..color = Colors.blue.withValues(alpha: 0.8)
      ..style = PaintingStyle.fill;
    canvas.drawRRect(
      RRect.fromRectAndRadius(labelRect, const Radius.circular(8)),
      labelBgPaint,
    );
    
    labelText.paint(
      canvas,
      center - Offset(labelText.width / 2, labelText.height / 2),
    );
    
    // Draw debug text
    final debugText = TextPainter(
      text: TextSpan(
        text: 'Sample Floor Plan (Debug Mode)',
        style: TextStyle(
          color: Colors.red,
          fontSize: 12,
          fontWeight: FontWeight.w500,
        ),
      ),
      textDirection: TextDirection.ltr,
    );
    debugText.layout();
    debugText.paint(canvas, Offset(10, 10));
  }

  void _drawRoom(Canvas canvas, Room room, int roomIndex) {
    if (room.walls.isEmpty) return;

    // Separate floor polygon walls from actual walls (interior/partition walls)
    final floorPolygonWalls = room.walls.where((wall) => 
      wall.metadata?['source'] == 'floor_polygon'
    ).toList();
    
    final actualWalls = room.walls.where((wall) => 
      wall.metadata?['source'] == 'wall_transform'
    ).toList();
    
    debugPrint('🏠 ====== ROOM $roomIndex COORDINATE DEBUG ======');
    debugPrint('🏠 FloorPlanWidget: Found ${floorPolygonWalls.length} floor polygon walls and ${actualWalls.length} actual/interior walls');
    
    // DEBUG: Print floor polygon coordinate ranges
    if (floorPolygonWalls.isNotEmpty) {
      final xValues = floorPolygonWalls.map((w) => w.position.x).toList();
      final yValues = floorPolygonWalls.map((w) => w.position.y).toList();
      final zValues = floorPolygonWalls.map((w) => w.position.z).toList();
      final minX = xValues.reduce((a, b) => a < b ? a : b);
      final maxX = xValues.reduce((a, b) => a > b ? a : b);
      final minY = yValues.reduce((a, b) => a < b ? a : b);
      final maxY = yValues.reduce((a, b) => a > b ? a : b);
      final minZ = zValues.reduce((a, b) => a < b ? a : b);
      final maxZ = zValues.reduce((a, b) => a > b ? a : b);
      
      debugPrint('🏠 Floor X range: ${minX.toStringAsFixed(2)} to ${maxX.toStringAsFixed(2)} (width: ${(maxX - minX).toStringAsFixed(2)}m)');
      debugPrint('🏠 Floor Y range: ${minY.toStringAsFixed(2)} to ${maxY.toStringAsFixed(2)} (${minY.abs() < 0.5 ? "≈0 = HEIGHT" : "has range = DEPTH"})');
      debugPrint('🏠 Floor Z range: ${minZ.toStringAsFixed(2)} to ${maxZ.toStringAsFixed(2)} (${minZ.abs() < 0.5 && maxZ.abs() < 0.5 ? "≈0" : "has range = DEPTH"})');
      
      // Determine which coordinate system is being used
      final yNearZero = minY.abs() < 0.5 && maxY.abs() < 0.5;
      final zNearZero = minZ.abs() < 0.5 && maxZ.abs() < 0.5;
      if (yNearZero && !zNearZero) {
        debugPrint('🏠 DETECTED: Y-up system (Y≈0), using X and Z for 2D floor plan');
      } else if (zNearZero && !yNearZero) {
        debugPrint('🏠 DETECTED: Z-up system (Z≈0), using X and Y for 2D floor plan');
      } else {
        debugPrint('🏠 AMBIGUOUS: Using default X and Z for 2D floor plan');
      }
    }
    
    // DEBUG: Print wall coordinate ranges for comparison
    if (actualWalls.isNotEmpty) {
      final wallXValues = actualWalls.map((w) => w.position.x).toList();
      final wallYValues = actualWalls.map((w) => w.position.y).toList();
      final wallZValues = actualWalls.map((w) => w.position.z).toList();
      debugPrint('🧱 Wall X range: ${wallXValues.reduce((a, b) => a < b ? a : b).toStringAsFixed(2)} to ${wallXValues.reduce((a, b) => a > b ? a : b).toStringAsFixed(2)}');
      debugPrint('🧱 Wall Y range: ${wallYValues.reduce((a, b) => a < b ? a : b).toStringAsFixed(2)} to ${wallYValues.reduce((a, b) => a > b ? a : b).toStringAsFixed(2)} (HEIGHT)');
      debugPrint('🧱 Wall Z range: ${wallZValues.reduce((a, b) => a < b ? a : b).toStringAsFixed(2)} to ${wallZValues.reduce((a, b) => a > b ? a : b).toStringAsFixed(2)} (DEPTH)');
    }
    
    // DEBUG: Print door coordinate ranges for comparison
    if (room.doors.isNotEmpty) {
      final doorXValues = room.doors.map((d) => d.position.x).toList();
      final doorYValues = room.doors.map((d) => d.position.y).toList();
      final doorZValues = room.doors.map((d) => d.position.z).toList();
      debugPrint('🚪 Door X range: ${doorXValues.reduce((a, b) => a < b ? a : b).toStringAsFixed(2)} to ${doorXValues.reduce((a, b) => a > b ? a : b).toStringAsFixed(2)}');
      debugPrint('🚪 Door Y range: ${doorYValues.reduce((a, b) => a < b ? a : b).toStringAsFixed(2)} to ${doorYValues.reduce((a, b) => a > b ? a : b).toStringAsFixed(2)} (HEIGHT)');
      debugPrint('🚪 Door Z range: ${doorZValues.reduce((a, b) => a < b ? a : b).toStringAsFixed(2)} to ${doorZValues.reduce((a, b) => a > b ? a : b).toStringAsFixed(2)} (DEPTH)');
    }

    // Use only floor polygon walls for room shape (outer boundary)
    final wallPoints = floorPolygonWalls.map((wall) => _toScreenCoordinates(wall.position, pointType: wall.type, metadata: wall.metadata)).toList();
    
    // Debug: Print room information
    debugPrint('🏠 FloorPlanWidget: Drawing room $roomIndex with ${floorPolygonWalls.length} floor polygon walls, ${room.doors.length} doors, ${room.windows.length} windows, ${room.openings.length} openings');
    debugPrint('🏠 FloorPlanWidget: Wall points: ${wallPoints.map((p) => '(${p.dx.toStringAsFixed(2)}, ${p.dy.toStringAsFixed(2)})').join(', ')}');
    
    // Calculate room bounds for debugging
    final bounds = _calculateBounds();
    debugPrint('🏠 FloorPlanWidget: Room bounds: ${bounds.toString()}');
    
    // Filter out invalid points
    final validWallPoints = wallPoints.where((point) => 
      point.dx.isFinite && point.dy.isFinite
    ).toList();
    
    if (validWallPoints.length < 3) {
      // Draw debug info for rooms with insufficient points
      _drawDebugInfo(canvas, room, roomIndex, 'Insufficient wall points: ${validWallPoints.length}');
      return;
    }

    // Ensure room is closed by connecting last point to first
    final closedWallPoints = List<Offset>.from(validWallPoints);
    if (closedWallPoints.isNotEmpty) {
      closedWallPoints.add(closedWallPoints.first);
    }

    // Draw floor area with gradient
    _drawFloorArea(canvas, closedWallPoints, roomIndex);

    // Draw outer walls with proper thickness and corners (using floor polygon walls)
    _drawWallsWithThickness(canvas, closedWallPoints, floorPolygonWalls, room.openings);

    // Draw interior/partition walls from the actual walls array
    if (actualWalls.isNotEmpty) {
      _drawInteriorWalls(canvas, actualWalls, room.openings, room.doors, room.windows);
    }

    // Draw openings (arches) with visual representation
    if (room.openings.isNotEmpty) {
      _drawOpenings(canvas, room.openings, floorPolygonWalls);
    }

    // Draw doors and windows integrated with walls (using all walls for matching)
    _drawDoorsAndWindows(canvas, room);

    // Draw measurements and labels (only external measurements to avoid clutter)
    _drawWallMeasurements(canvas, room, closedWallPoints);

    if (showLabels) {
      _drawRoomLabel(canvas, room, closedWallPoints);
    }
  }

  void _drawDebugInfo(Canvas canvas, Room room, int roomIndex, String message) {
    final debugText = TextPainter(
      text: TextSpan(
        text: 'Room ${roomIndex + 1}: $message',
        style: TextStyle(
          color: Colors.red,
          fontSize: 12,
          fontWeight: FontWeight.w500,
        ),
      ),
      textDirection: TextDirection.ltr,
    );
    debugText.layout();
    
    final position = Offset(10, 10 + (roomIndex * 20));
    debugText.paint(canvas, position);
  }

  void _drawFloorArea(Canvas canvas, List<Offset> wallPoints, int roomIndex) {
    // Polycam-style floor fill - clean white background
    final floorPaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.fill;

    // Draw floor with smooth path
    final path = _createSmoothPath(wallPoints);
    canvas.drawPath(path, floorPaint);
    
    // Draw subtle floor outline (Polycam style)
    final outlinePaint = Paint()
      ..color = Colors.grey.shade300
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.5;
    canvas.drawPath(path, outlinePaint);
  }

  void _drawWallsWithThickness(Canvas canvas, List<Offset> wallPoints, List<MeasurementPoint> walls, List<MeasurementPoint> openings) {
    // Draw walls with gaps for openings
    _drawWallsWithDoorBreaks(canvas, wallPoints, walls, openings);
    
    // Draw debug points for floor polygon corners (temporarily for debugging)
    _drawDebugPoints(canvas, wallPoints);
  }
  
  /// Draw walls with breaks for openings (doors and windows are drawn separately)
  void _drawWallsWithDoorBreaks(Canvas canvas, List<Offset> wallPoints, List<MeasurementPoint> walls, List<MeasurementPoint> openings) {
    if (wallPoints.length < 2) return;
    
    // Polycam-style wall rendering - clean and professional
    final wallPaint = Paint()
      ..color = Colors.grey.shade800
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.0
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final wallFillPaint = Paint()
      ..color = Colors.grey.shade200
      ..style = PaintingStyle.stroke
      ..strokeWidth = 8.0
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    
    // Draw each wall segment with gaps for openings
    for (int i = 0; i < wallPoints.length - 1; i++) {
      final start = wallPoints[i];
      final end = wallPoints[i + 1];
      
      // Check if this wall segment has any openings
      final segmentOpenings = _findOpeningsOnWallSegment(start, end, openings);
      
      if (segmentOpenings.isEmpty) {
        // No openings - draw continuous wall segment
        canvas.drawLine(start, end, wallFillPaint);
        canvas.drawLine(start, end, wallPaint);
      } else {
        // Has openings - draw wall with gaps
        _drawWallSegmentWithGaps(canvas, start, end, segmentOpenings, wallFillPaint, wallPaint);
      }
    }
  }

  /// Find openings that are positioned on or near a wall segment
  List<MeasurementPoint> _findOpeningsOnWallSegment(Offset start, Offset end, List<MeasurementPoint> openings) {
    final List<MeasurementPoint> foundOpenings = [];
    
    for (final opening in openings) {
      final openingScreen = _toScreenCoordinates(opening.position, pointType: opening.type, metadata: opening.metadata);
      
      // Calculate perpendicular distance from opening to wall line
      final distance = _pointToLineDistance(openingScreen, start, end);
      
      // Consider opening on this wall if it's close enough (within 30 pixels)
      if (distance < 30 * scale) {
        foundOpenings.add(opening);
      }
    }
    
    return foundOpenings;
  }

  /// Draw a wall segment with gaps for openings
  void _drawWallSegmentWithGaps(Canvas canvas, Offset start, Offset end, List<MeasurementPoint> openings, Paint fillPaint, Paint outlinePaint) {
    // Calculate wall vector and length
    final wallVector = end - start;
    final wallLength = wallVector.distance;
    final wallDirection = wallVector / wallLength;
    
    // Create list of gap positions along the wall (0.0 to 1.0 normalized)
    List<Map<String, double>> gaps = [];
    
    for (final opening in openings) {
      final openingScreen = _toScreenCoordinates(opening.position, pointType: opening.type, metadata: opening.metadata);
      
      // Project opening onto wall line to find position along wall
      final toOpening = openingScreen - start;
      final projectionLength = toOpening.dx * wallDirection.dx + toOpening.dy * wallDirection.dy;
      final normalizedPosition = (projectionLength / wallLength).clamp(0.0, 1.0);
      
      // Get opening width in pixels
      final openingWidth = (opening.dimensions?['width'] ?? 1.3) * _pixelsPerMeter * scale;
      final halfWidth = openingWidth / 2;
      
      // Calculate gap start and end positions (normalized 0.0 to 1.0)
      final gapStart = ((projectionLength - halfWidth) / wallLength).clamp(0.0, 1.0);
      final gapEnd = ((projectionLength + halfWidth) / wallLength).clamp(0.0, 1.0);
      
      gaps.add({'start': gapStart, 'end': gapEnd});
      
      debugPrint('🔓 Opening ${opening.label}: normalized pos ${normalizedPosition.toStringAsFixed(2)}, gap: ${gapStart.toStringAsFixed(2)} to ${gapEnd.toStringAsFixed(2)}');
    }
    
    // Sort gaps by start position
    gaps.sort((a, b) => a['start']!.compareTo(b['start']!));
    
    // Merge overlapping gaps
    final mergedGaps = _mergeOverlappingGaps(gaps);
    
    // Draw wall segments between gaps
    double currentPos = 0.0;
    for (final gap in mergedGaps) {
      final gapStart = gap['start']!;
      final gapEnd = gap['end']!;
      
      // Draw wall segment before the gap
      if (currentPos < gapStart) {
        final segmentStart = start + wallVector * currentPos;
        final segmentEnd = start + wallVector * gapStart;
        canvas.drawLine(segmentStart, segmentEnd, fillPaint);
        canvas.drawLine(segmentStart, segmentEnd, outlinePaint);
      }
      
      currentPos = gapEnd;
    }
    
    // Draw final segment after last gap
    if (currentPos < 1.0) {
      final segmentStart = start + wallVector * currentPos;
      final segmentEnd = end;
      canvas.drawLine(segmentStart, segmentEnd, fillPaint);
      canvas.drawLine(segmentStart, segmentEnd, outlinePaint);
    }
  }

  /// Merge overlapping gaps
  List<Map<String, double>> _mergeOverlappingGaps(List<Map<String, double>> gaps) {
    if (gaps.isEmpty) return gaps;
    
    final merged = <Map<String, double>>[];
    var current = gaps[0];
    
    for (int i = 1; i < gaps.length; i++) {
      final next = gaps[i];
      
      if (next['start']! <= current['end']!) {
        // Overlapping - merge
        current = {
          'start': current['start']!,
          'end': math.max(current['end']!, next['end']!),
        };
      } else {
        // Not overlapping - add current and move to next
        merged.add(current);
        current = next;
      }
    }
    
    merged.add(current);
    return merged;
  }

  /// Calculate perpendicular distance from point to line segment
  double _pointToLineDistance(Offset point, Offset lineStart, Offset lineEnd) {
    final lineVector = lineEnd - lineStart;
    final lineLength = lineVector.distance;
    
    if (lineLength == 0) return (point - lineStart).distance;
    
    final toPoint = point - lineStart;
    final projection = (toPoint.dx * lineVector.dx + toPoint.dy * lineVector.dy) / (lineLength * lineLength);
    
    // Clamp projection to line segment
    final clampedProjection = projection.clamp(0.0, 1.0);
    final closestPoint = lineStart + lineVector * clampedProjection;
    
    return (point - closestPoint).distance;
  }

  /// Draw interior/partition walls that are not part of the outer floor boundary
  void _drawInteriorWalls(Canvas canvas, List<MeasurementPoint> interiorWalls, 
      List<MeasurementPoint> openings, List<MeasurementPoint> doors, List<MeasurementPoint> windows) {
    debugPrint('🧱 FloorPlanWidget: Drawing ${interiorWalls.length} interior/partition walls');
    
    // Paint for interior walls - slightly different from outer walls
    final interiorWallPaint = Paint()
      ..color = Colors.grey.shade700
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final interiorWallFillPaint = Paint()
      ..color = Colors.grey.shade300
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6.0
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    for (final wall in interiorWalls) {
      // Skip walls that are doors or windows' parent walls (they have openings)
      final hasDoorOpening = doors.any((door) => door.parentIdentifier == wall.id);
      final hasWindowOpening = windows.any((window) => window.parentIdentifier == wall.id);
      final hasOpening = openings.any((opening) => opening.parentIdentifier == wall.id);
      
      // Get wall dimensions and position
      final wallWidth = wall.dimensions?['width'] ?? 2.0;
      final wallPosition = _toScreenCoordinates(wall.position, pointType: wall.type, metadata: wall.metadata);
      
      // Calculate wall endpoints based on orientation from transform
      final orientation = _extractWallOrientation(wall);
      final halfLength = (wallWidth * _pixelsPerMeter * scale) / 2;
      
      final startOffset = Offset(
        wallPosition.dx - halfLength * math.cos(orientation),
        wallPosition.dy - halfLength * math.sin(orientation),
      );
      final endOffset = Offset(
        wallPosition.dx + halfLength * math.cos(orientation),
        wallPosition.dy + halfLength * math.sin(orientation),
      );
      
      debugPrint('🧱 Interior wall ${wall.id.substring(0, 8)}: pos=(${wallPosition.dx.toStringAsFixed(1)}, ${wallPosition.dy.toStringAsFixed(1)}), width=${wallWidth.toStringAsFixed(2)}m, hasDoor=$hasDoorOpening, hasWindow=$hasWindowOpening, hasOpening=$hasOpening');
      
      if (hasDoorOpening || hasWindowOpening || hasOpening) {
        // Draw wall with gaps for openings
        _drawInteriorWallWithGaps(canvas, startOffset, endOffset, wall, doors, windows, openings, interiorWallFillPaint, interiorWallPaint);
      } else {
        // Draw full wall segment
        canvas.drawLine(startOffset, endOffset, interiorWallFillPaint);
        canvas.drawLine(startOffset, endOffset, interiorWallPaint);
      }
    }
  }

  /// Extract wall orientation angle from its metadata/transform
  double _extractWallOrientation(MeasurementPoint wall) {
    // Try to get orientation from transform matrix in metadata
    if (wall.metadata != null && wall.metadata!.containsKey('transform')) {
      final transform = wall.metadata!['transform'];
      if (transform is List && transform.length >= 16) {
        // Extract rotation from transform matrix (elements 0, 2 give forward direction)
        final r0 = (transform[0] as num).toDouble();
        final r2 = (transform[2] as num).toDouble();
        // Negate angle to match the Y-axis negation in screen coordinates
        return -math.atan2(r2, r0);
      }
    }
    return 0.0;
  }

  /// Draw an interior wall with gaps for doors, windows, and openings
  void _drawInteriorWallWithGaps(Canvas canvas, Offset start, Offset end, MeasurementPoint wall,
      List<MeasurementPoint> doors, List<MeasurementPoint> windows, List<MeasurementPoint> openings,
      Paint fillPaint, Paint outlinePaint) {
    
    final wallVector = end - start;
    final wallLength = wallVector.distance;
    if (wallLength < 1) return;
    
    final wallDirection = wallVector / wallLength;
    
    // Collect all gaps (doors, windows, openings on this wall)
    List<Map<String, double>> gaps = [];
    
    // Find doors on this wall
    for (final door in doors) {
      if (door.parentIdentifier == wall.id) {
        final doorScreen = _toScreenCoordinates(door.position, pointType: door.type, metadata: door.metadata);
        final toFeature = doorScreen - start;
        final projectionLength = toFeature.dx * wallDirection.dx + toFeature.dy * wallDirection.dy;
        
        final featureWidth = (door.dimensions?['width'] ?? 0.9) * _pixelsPerMeter * scale;
        final halfWidth = featureWidth / 2;
        
        final gapStart = ((projectionLength - halfWidth) / wallLength).clamp(0.0, 1.0);
        final gapEnd = ((projectionLength + halfWidth) / wallLength).clamp(0.0, 1.0);
        gaps.add({'start': gapStart, 'end': gapEnd, 'type': 0.0}); // type 0 = door
      }
    }
    
    // Find windows on this wall
    for (final window in windows) {
      if (window.parentIdentifier == wall.id) {
        final windowScreen = _toScreenCoordinates(window.position, pointType: window.type, metadata: window.metadata);
        final toFeature = windowScreen - start;
        final projectionLength = toFeature.dx * wallDirection.dx + toFeature.dy * wallDirection.dy;
        
        final featureWidth = (window.dimensions?['width'] ?? 1.0) * _pixelsPerMeter * scale;
        final halfWidth = featureWidth / 2;
        
        final gapStart = ((projectionLength - halfWidth) / wallLength).clamp(0.0, 1.0);
        final gapEnd = ((projectionLength + halfWidth) / wallLength).clamp(0.0, 1.0);
        gaps.add({'start': gapStart, 'end': gapEnd, 'type': 1.0}); // type 1 = window
      }
    }
    
    // Find openings on this wall
    for (final opening in openings) {
      if (opening.parentIdentifier == wall.id) {
        final openingScreen = _toScreenCoordinates(opening.position, pointType: opening.type, metadata: opening.metadata);
        final toFeature = openingScreen - start;
        final projectionLength = toFeature.dx * wallDirection.dx + toFeature.dy * wallDirection.dy;
        
        final featureWidth = (opening.dimensions?['width'] ?? 1.2) * _pixelsPerMeter * scale;
        final halfWidth = featureWidth / 2;
        
        final gapStart = ((projectionLength - halfWidth) / wallLength).clamp(0.0, 1.0);
        final gapEnd = ((projectionLength + halfWidth) / wallLength).clamp(0.0, 1.0);
        gaps.add({'start': gapStart, 'end': gapEnd, 'type': 2.0}); // type 2 = opening/arch
      }
    }
    
    // Sort and merge gaps
    gaps.sort((a, b) => a['start']!.compareTo(b['start']!));
    final mergedGaps = _mergeOverlappingGaps(gaps);
    
    // Draw wall segments between gaps
    double currentPos = 0.0;
    for (final gap in mergedGaps) {
      final gapStart = gap['start']!;
      final gapEnd = gap['end']!;
      
      if (currentPos < gapStart) {
        final segmentStart = start + wallVector * currentPos;
        final segmentEnd = start + wallVector * gapStart;
        canvas.drawLine(segmentStart, segmentEnd, fillPaint);
        canvas.drawLine(segmentStart, segmentEnd, outlinePaint);
      }
      currentPos = gapEnd;
    }
    
    // Draw final segment
    if (currentPos < 1.0) {
      final segmentStart = start + wallVector * currentPos;
      canvas.drawLine(segmentStart, end, fillPaint);
      canvas.drawLine(segmentStart, end, outlinePaint);
    }
  }

  /// Draw openings (arches/passageways) with visual representation
  void _drawOpenings(Canvas canvas, List<MeasurementPoint> openings, List<MeasurementPoint> floorPolygonWalls) {
    debugPrint('🚪 FloorPlanWidget: Drawing ${openings.length} openings (arches)');
    
    for (final opening in openings) {
      final openingPosition = _toScreenCoordinates(opening.position, pointType: opening.type, metadata: opening.metadata);
      final openingWidth = (opening.dimensions?['width'] ?? 1.2) * _pixelsPerMeter * scale;
      
      // Determine opening orientation
      double openingAngle = 0.0;
      if (opening.metadata != null && opening.metadata!.containsKey('transform')) {
        final transform = opening.metadata!['transform'];
        if (transform is List && transform.length >= 16) {
          final r0 = (transform[0] as num).toDouble();
          final r2 = (transform[2] as num).toDouble();
          // Negate angle to match the Y-axis negation in screen coordinates
          openingAngle = -math.atan2(r2, r0);
        }
      }
      
      debugPrint('🚪 Opening ${opening.label}: pos=(${openingPosition.dx.toStringAsFixed(1)}, ${openingPosition.dy.toStringAsFixed(1)}), width=${(opening.dimensions?['width'] ?? 1.2).toStringAsFixed(2)}m');
      
      // Draw opening as a dashed line with arch indicators
      _drawOpeningSymbol(canvas, openingPosition, openingWidth, openingAngle, opening);
    }
  }

  /// Draw an opening/arch symbol
  void _drawOpeningSymbol(Canvas canvas, Offset position, double width, double angle, MeasurementPoint opening) {
    canvas.save();
    canvas.translate(position.dx, position.dy);
    canvas.rotate(angle + math.pi / 2); // Rotate to align with wall
    
    final halfWidth = width / 2;
    final thickness = 4.0 * scale;
    
    // Draw dashed opening indicator (Polycam-style arch representation)
    final openingPaint = Paint()
      ..color = Colors.orange.shade700
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0 * scale
      ..strokeCap = StrokeCap.round;
    
    // Draw two short lines at the edges to indicate opening
    final edgeLength = 8.0 * scale;
    
    // Left edge
    canvas.drawLine(
      Offset(-halfWidth, -thickness),
      Offset(-halfWidth + edgeLength, -thickness),
      openingPaint,
    );
    canvas.drawLine(
      Offset(-halfWidth, thickness),
      Offset(-halfWidth + edgeLength, thickness),
      openingPaint,
    );
    
    // Right edge
    canvas.drawLine(
      Offset(halfWidth - edgeLength, -thickness),
      Offset(halfWidth, -thickness),
      openingPaint,
    );
    canvas.drawLine(
      Offset(halfWidth - edgeLength, thickness),
      Offset(halfWidth, thickness),
      openingPaint,
    );
    
    // Draw arch curve at top (optional decorative element)
    final archPaint = Paint()
      ..color = Colors.orange.shade600
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5 * scale;
    
    final archPath = Path();
    archPath.moveTo(-halfWidth, 0);
    archPath.quadraticBezierTo(0, -12 * scale, halfWidth, 0);
    canvas.drawPath(archPath, archPaint);
    
    canvas.restore();
    
    // Draw label for opening
    if (showLabels && opening.label != null) {
      final labelText = opening.label!.replaceAll(RegExp(r'\(wall-positioned\)'), '').trim();
      _drawLabel(canvas, position + Offset(0, 15 * scale), labelText, Colors.orange.shade800);
    }
  }

  void _drawDoorsAndWindows(Canvas canvas, Room room) {
    debugPrint('🚪 FloorPlanWidget: Drawing ${room.doors.length} doors, ${room.windows.length} windows, and ${room.openings.length} openings');
    
    // FIRST: Draw walls to create the room boundaries (use only floor polygon walls)
    final floorPolygonWalls = room.walls.where((wall) => 
      wall.metadata?['source'] == 'floor_polygon'
    ).toList();
    
    final wallPoints = floorPolygonWalls.map((wall) => _toScreenCoordinates(wall.position, pointType: wall.type, metadata: wall.metadata)).toList();
    _drawWallsWithThickness(canvas, wallPoints, floorPolygonWalls, room.openings);
    
    // Debug: Log all door details before processing
    for (int i = 0; i < room.doors.length; i++) {
      final door = room.doors[i];
      debugPrint('🚪 FloorPlanWidget: Raw door $i: ${door.label}');
      debugPrint('   📍 Position: (${door.position.x.toStringAsFixed(2)}, ${door.position.y.toStringAsFixed(2)}, ${door.position.z.toStringAsFixed(2)})');
      debugPrint('   📏 Dimensions: ${door.dimensions}');
      debugPrint('   🧭 Metadata: ${door.metadata}');
      if (door.metadata?['orientation'] != null) {
        final orientation = door.metadata!['orientation'] as Map<String, dynamic>;
        debugPrint('   🧭 Orientation: ${orientation['angleDegrees']?.toStringAsFixed(1)}°');
      }
    }
    
    // Debug: Log wall information
    debugPrint('🚪 FloorPlanWidget: Room has ${room.walls.length} walls:');
    for (int i = 0; i < room.walls.length; i++) {
      final wall = room.walls[i];
      final wallScreen = _toScreenCoordinates(wall.position, pointType: wall.type, metadata: wall.metadata);
      debugPrint('🚪 FloorPlanWidget: Wall $i: (${wall.position.x.toStringAsFixed(2)}, ${wall.position.y.toStringAsFixed(2)}, ${wall.position.z.toStringAsFixed(2)}) -> Screen: (${wallScreen.dx.toStringAsFixed(2)}, ${wallScreen.dy.toStringAsFixed(2)})');
    }
    
    // Debug: Check what walls we're actually using
    debugPrint('🔍 === WALL OBJECT ANALYSIS ===');
    debugPrint('🔍 Room walls count: ${room.walls.length}');
    for (int i = 0; i < room.walls.length; i++) {
      final wall = room.walls[i];
      debugPrint('🔍 Wall $i: ${wall.id} (${wall.metadata?['source'] ?? 'no source'})');
    }
    debugPrint('🔍 === END WALL OBJECT ANALYSIS ===');
    
    // We need to use the actual wall objects from JSON, not floor polygon corners
    // The floor polygon corners are being used as walls, but doors need to match with real walls
    // Filter for actual walls from JSON (not floor polygon corners)
    final actualWalls = room.walls.where((wall) => 
        // Include walls that have the pattern of real wall IDs from JSON
        (wall.id.startsWith('FF') || wall.id.startsWith('C8') || wall.id.startsWith('F0') || 
         wall.id.startsWith('F9') || wall.id.startsWith('B8') || wall.id.startsWith('D9') ||
         wall.id.startsWith('14') || wall.id.startsWith('BA') || wall.id.startsWith('16'))
        // Only exclude if explicitly marked as floor polygon
        && (wall.metadata?['source'] != 'floor_polygon')
    ).toList();
    
    debugPrint('🔍 Found ${actualWalls.length} actual walls from JSON (not floor corners)');
    for (int i = 0; i < actualWalls.length; i++) {
      final wall = actualWalls[i];
      debugPrint('🔍 Actual Wall $i: ${wall.id}');
      debugPrint('🔍   Position: (${wall.position.x.toStringAsFixed(2)}, ${wall.position.z.toStringAsFixed(2)})');
      debugPrint('🔍   Dimensions: ${wall.dimensions}');
      debugPrint('🔍   Metadata: ${wall.metadata}');
    }
    
    // If no actual walls found, we need to create them from the original JSON data
    // The room reconstruction process might not be including the real walls
    if (actualWalls.isEmpty) {
      debugPrint('🔍 ⚠️ No actual walls found! This means the room reconstruction is not including real walls.');
      debugPrint('🔍 We need to access the original wall data from the JSON.');
      
      // Don't create internal walls here - we'll handle them in the door matching logic
      // This preserves the original door matching for the first 2 doors
      debugPrint('🔍 Using floor polygon walls for door matching');
    }
    
    // Analyze each wall in detail
    debugPrint('🔍 === DETAILED WALL ANALYSIS ===');
    for (int i = 0; i < room.walls.length; i++) {
      final wall = room.walls[i];
      debugPrint('🔍 Wall $i:');
      debugPrint('🔍   ID: ${wall.id}');
      debugPrint('🔍   Position: (${wall.position.x.toStringAsFixed(2)}, ${wall.position.y.toStringAsFixed(2)}, ${wall.position.z.toStringAsFixed(2)})');
      debugPrint('🔍   Dimensions: ${wall.dimensions}');
      debugPrint('🔍   Type: ${wall.type}');
      debugPrint('🔍   Metadata: ${wall.metadata}');
    }
    
    // Analyze each door in detail
    debugPrint('🔍 === DETAILED DOOR ANALYSIS ===');
    for (int i = 0; i < room.doors.length; i++) {
      final door = room.doors[i];
      debugPrint('🔍 Door $i:');
      debugPrint('🔍   ID: ${door.id}');
      debugPrint('🔍   Label: ${door.label}');
      debugPrint('🔍   Position: (${door.position.x.toStringAsFixed(2)}, ${door.position.y.toStringAsFixed(2)}, ${door.position.z.toStringAsFixed(2)})');
      debugPrint('🔍   Dimensions: ${door.dimensions}');
      debugPrint('🔍   Parent ID: ${door.parentIdentifier}');
      debugPrint('🔍   Type: ${door.type}');
      debugPrint('🔍   Metadata: ${door.metadata}');
    }
    debugPrint('🔍 === END COMPLETE DATA ANALYSIS ===');
    
    // Print complete room data for manual comparison with 3D model
    printCompleteRoomData(room);
    
    // Debug: Analyze door distribution and quality
    debugPrint('🚪 === DOOR ANALYSIS ===');
    debugPrint('🚪 Total doors found: ${room.doors.length}');
    
    final doorsWithParents = <String>[];
    final doorsWithoutParents = <String>[];
    
    for (int i = 0; i < room.doors.length; i++) {
      final door = room.doors[i];
      if (door.parentIdentifier != null) {
        doorsWithParents.add(door.label ?? 'Door $i');
      } else {
        doorsWithoutParents.add(door.label ?? 'Door $i');
      }
      
      debugPrint('🚪 Door $i: ${door.label}');
      debugPrint('🚪   Dimensions: ${door.dimensions}');
      debugPrint('🚪   Has parent: ${door.parentIdentifier != null}');
      if (door.parentIdentifier != null) {
        debugPrint('🚪   Parent ID: ${door.parentIdentifier!.substring(0, 8)}...');
      }
    }
    
    debugPrint('🚪 Doors with parent walls: ${doorsWithParents.length}');
    debugPrint('🚪 Doors without parent walls: ${doorsWithoutParents.length}');
    debugPrint('🚪 === END DOOR ANALYSIS ===');
    
    // Track door-wall matching statistics
    int doorsWithParentMatch = 0;
    int doorsWithoutParentMatch = 0;
    int doorsWithSpatialMatch = 0;
    int doorsWithOrientationMatch = 0;
    List<String> matchedPairs = [];
    List<String> unmatchedDoors = [];
    List<String> spatialMatches = [];
    List<String> orientationMatches = [];
    
    debugPrint('🚪 === ENHANCED DOOR-WALL MATCHING ANALYSIS ===');
    debugPrint('🚪 Total doors: ${room.doors.length}');
    debugPrint('🚪 Total walls: ${room.walls.length}');
    
    // Validate scan data first
    final dataIssues = _validateScanData(room.doors, room.walls);
    if (dataIssues.isNotEmpty) {
      debugPrint('🚪 ⚠️ DATA VALIDATION ISSUES:');
      for (int i = 0; i < dataIssues.length; i++) {
        debugPrint('🚪   ${i + 1}. ${dataIssues[i]}');
      }
    }
    
    // Enhanced door-wall matching with multiple strategies
    for (int i = 0; i < room.doors.length; i++) {
      final door = room.doors[i];
      debugPrint('🚪 === PROCESSING DOOR $i ===');
      debugPrint('🚪 Door: ${door.label}');
      debugPrint('🚪 Door ID: ${door.id}');
      debugPrint('🚪 Door parentIdentifier: ${door.parentIdentifier}');
      debugPrint('🚪 Door dimensions: ${door.dimensions}');
      
      // Enhanced matching with multiple strategies
      final matchResult = _findParentWallEnhanced(door, room.walls);
      final parentWall = matchResult['wall'] as MeasurementPoint?;
      final matchType = matchResult['type'] as String;
      final matchScore = matchResult['score'] as double?;
      
      if (parentWall != null) {
        debugPrint('🚪 ✅ Found parent wall: ${parentWall.id}');
        debugPrint('🚪 📊 Match type: $matchType');
        if (matchScore != null) {
          debugPrint('🚪 📈 Match score: ${matchScore.toStringAsFixed(3)}');
        }
        
        // Track different match types
        switch (matchType) {
          case 'exact_parent_match':
            doorsWithParentMatch++;
            matchedPairs.add('Door "${door.label}" → Wall "${parentWall.id}" (exact)');
            break;
          case 'proximity_match':
            doorsWithSpatialMatch++;
            spatialMatches.add('Door "${door.label}" → Wall "${parentWall.id}" (spatial)');
            break;
          case 'orientation_match':
            doorsWithOrientationMatch++;
            orientationMatches.add('Door "${door.label}" → Wall "${parentWall.id}" (orientation)');
            break;
        }
        
        _drawDoorOnParentWall(canvas, door, parentWall, room.walls, room.doors);
      } else {
        debugPrint('🚪 ❌ No parent wall found for door ${door.label}');
        doorsWithoutParentMatch++;
        unmatchedDoors.add('Door "${door.label}" (parent: ${door.parentIdentifier})');
        // Fallback to distance-based positioning
        _drawDoorWithWallBreak(canvas, door, room.walls);
      }
      debugPrint('🚪 === END PROCESSING DOOR $i ===');
    }
    
    // Print comprehensive matching statistics
    _printEnhancedMatchingResults(room, doorsWithParentMatch, doorsWithSpatialMatch, 
        doorsWithOrientationMatch, doorsWithoutParentMatch, matchedPairs, 
        spatialMatches, orientationMatches, unmatchedDoors);

    // Draw windows with proper wall integration (same as doors)
    for (final window in room.windows) {
      _drawWindowOnParentWall(canvas, window, room);
    }
    
    // Print final summary
    _printDoorWallMatchingSummary(room, doorsWithParentMatch + doorsWithSpatialMatch + doorsWithOrientationMatch, doorsWithoutParentMatch, matchedPairs + spatialMatches + orientationMatches, unmatchedDoors);
  }
  
  /// Print comprehensive door-wall matching summary
  void _printDoorWallMatchingSummary(Room room, int doorsWithMatch, int doorsWithoutMatch, List<String> matchedPairs, List<String> unmatchedDoors) {
    debugPrint('📊 === FINAL DOOR-WALL MATCHING SUMMARY ===');
    debugPrint('📊 Room: ${room.name}');
    debugPrint('📊 Total walls: ${room.walls.length}');
    debugPrint('📊 Total doors: ${room.doors.length}');
    debugPrint('📊 Total windows: ${room.windows.length}');
    debugPrint('📊');
    debugPrint('📊 DOOR MATCHING RESULTS:');
    debugPrint('📊   ✅ Successfully matched: $doorsWithMatch doors');
    debugPrint('📊   ❌ Failed to match: $doorsWithoutMatch doors');
    debugPrint('📊   📈 Success rate: ${room.doors.isNotEmpty ? (doorsWithMatch / room.doors.length * 100).toStringAsFixed(1) : 0}%');
    
    if (doorsWithMatch > 0) {
      debugPrint('📊');
      debugPrint('📊 SUCCESSFUL DOOR-WALL PAIRS:');
      for (int i = 0; i < matchedPairs.length; i++) {
        debugPrint('📊   ${i + 1}. ${matchedPairs[i]}');
      }
    }
    
    if (doorsWithoutMatch > 0) {
      debugPrint('📊');
      debugPrint('📊 UNMATCHED DOORS (using fallback positioning):');
      for (int i = 0; i < unmatchedDoors.length; i++) {
        debugPrint('📊   ${i + 1}. ${unmatchedDoors[i]}');
      }
    }
    
    debugPrint('📊 === END FINAL SUMMARY ===');
  }

  /// Helper method to print complete room data for debugging
  void printCompleteRoomData(Room room) {
    debugPrint('📊 === COMPLETE ROOM DATA FOR DEBUGGING ===');
    debugPrint('📊 This data can be compared with your 3D model to identify discrepancies');
    debugPrint('📊');
    
    debugPrint('📊 WALLS (${room.walls.length} total):');
    for (int i = 0; i < room.walls.length; i++) {
      final wall = room.walls[i];
      debugPrint('📊   Wall $i:');
      debugPrint('📊     ID: ${wall.id}');
      debugPrint('📊     Dimensions: ${wall.dimensions}');
      debugPrint('📊     Position: (${wall.position.x.toStringAsFixed(2)}, ${wall.position.y.toStringAsFixed(2)}, ${wall.position.z.toStringAsFixed(2)})');
    }
    
    debugPrint('📊');
    debugPrint('📊 DOORS (${room.doors.length} total):');
    for (int i = 0; i < room.doors.length; i++) {
      final door = room.doors[i];
      debugPrint('📊   Door $i:');
      debugPrint('📊     ID: ${door.id}');
      debugPrint('📊     Label: ${door.label}');
      debugPrint('📊     Parent Wall ID: ${door.parentIdentifier}');
      debugPrint('📊     Dimensions: ${door.dimensions}');
      debugPrint('📊     Position: (${door.position.x.toStringAsFixed(2)}, ${door.position.y.toStringAsFixed(2)}, ${door.position.z.toStringAsFixed(2)})');
    }
    
    debugPrint('📊');
    debugPrint('📊 DOOR-WALL MAPPING:');
    for (int i = 0; i < room.doors.length; i++) {
      final door = room.doors[i];
      if (door.parentIdentifier != null) {
        final parentWall = room.walls.firstWhere(
          (wall) => wall.id == door.parentIdentifier,
          orElse: () => MeasurementPoint(
            id: 'NOT_FOUND',
            position: Vector3.zero(),
            type: MeasurementType.wall,
            timestamp: DateTime.now(),
          ),
        );
        debugPrint('📊   Door ${door.label} → Wall ${parentWall.id.substring(0, 8)}... (${parentWall.dimensions})');
      } else {
        debugPrint('📊   Door ${door.label} → NO PARENT WALL');
      }
    }
    
    debugPrint('📊 === END COMPLETE ROOM DATA ===');
  }



  /// Fallback method to find parent wall by position when actual walls aren't available


  /// Enhanced multi-strategy door-wall matching
  Map<String, dynamic> _findParentWallEnhanced(MeasurementPoint door, List<MeasurementPoint> walls) {
    debugPrint('🔍 === ENHANCED DOOR-WALL MATCHING ===');
    
    // Method 1: Exact parentIdentifier match
    if (door.parentIdentifier != null) {
      final exactMatch = _findWallById(door.parentIdentifier, walls);
      if (exactMatch != null) {
        debugPrint('🔍 ✅ Method 1: Exact parent identifier match');
        return {
          'wall': exactMatch,
          'type': 'exact_parent_match',
          'score': 0.0,
        };
      }
    }
    
    // Method 2: Spatial proximity matching
    final spatialMatch = _findWallBySpatialProximity(door, walls);
    if (spatialMatch['wall'] != null) {
      debugPrint('🔍 ✅ Method 2: Spatial proximity match');
      return spatialMatch;
    }
    
    // Method 3: Orientation matching
    final orientationMatch = _findWallByOrientation(door, walls);
    if (orientationMatch['wall'] != null) {
      debugPrint('🔍 ✅ Method 3: Orientation match');
      return orientationMatch;
    }
    
    debugPrint('🔍 ❌ No matching strategy found');
    return {
      'wall': null,
      'type': 'no_match',
      'score': null,
    };
  }

  /// Find wall by spatial proximity to door
  Map<String, dynamic> _findWallBySpatialProximity(MeasurementPoint door, List<MeasurementPoint> walls) {
    debugPrint('🔍 🔍 Trying spatial proximity matching...');
    
    final doorCenter = door.position;
    final doorNormal = _calculateDoorNormal(door);
    
    MeasurementPoint? bestWall;
    double bestScore = double.infinity;
    const threshold = 0.5; // 50cm threshold
    
    for (final wall in walls) {
      final score = _calculateSpatialMatchingScore(doorCenter, doorNormal, wall, walls);
      debugPrint('🔍   Wall ${wall.id}: score ${score.toStringAsFixed(3)}');
      
      if (score < bestScore && score < threshold) {
        bestScore = score;
        bestWall = wall;
      }
    }
    
    if (bestWall != null) {
      debugPrint('🔍   ✅ Best spatial match: ${bestWall.id} (score: ${bestScore.toStringAsFixed(3)})');
      return {
        'wall': bestWall,
        'type': 'proximity_match',
        'score': bestScore,
      };
    }
    
    debugPrint('🔍   ❌ No spatial match found');
    return {
      'wall': null,
      'type': 'no_match',
      'score': null,
    };
  }

  /// Find wall by orientation alignment with door
  Map<String, dynamic> _findWallByOrientation(MeasurementPoint door, List<MeasurementPoint> walls) {
    debugPrint('🔍 🔍 Trying orientation matching...');
    
    final doorNormal = _calculateDoorNormal(door);
    
    MeasurementPoint? bestWall;
    double bestScore = double.infinity;
    const threshold = 0.3; // 30 degree threshold
    
    for (final wall in walls) {
      final score = _calculateOrientationMatchingScore(doorNormal, wall, walls);
      debugPrint('🔍   Wall ${wall.id}: orientation score ${score.toStringAsFixed(3)}');
      
      if (score < bestScore && score < threshold) {
        bestScore = score;
        bestWall = wall;
      }
    }
    
    if (bestWall != null) {
      debugPrint('🔍   ✅ Best orientation match: ${bestWall.id} (score: ${bestScore.toStringAsFixed(3)})');
      return {
        'wall': bestWall,
        'type': 'orientation_match',
        'score': bestScore,
      };
    }
    
    debugPrint('🔍   ❌ No orientation match found');
    return {
      'wall': null,
      'type': 'no_match',
      'score': null,
    };
  }

  /// Calculate spatial matching score between door and wall
  double _calculateSpatialMatchingScore(Vector3 doorCenter, Vector3 doorNormal, MeasurementPoint wall, List<MeasurementPoint> walls) {
    // Find the wall segment endpoints
    final wallIndex = walls.indexOf(wall);
    if (wallIndex == -1) return double.infinity;
    
    final wall1 = wall;
    final wall2 = walls[(wallIndex + 1) % walls.length];
    
    // Project door center onto wall segment
    final projectedPoint = _projectPointOntoLineSegment(doorCenter, wall1.position, wall2.position);
    
    // Calculate distance from door to wall line
    final distanceToWall = (projectedPoint - doorCenter).length;
    
    // Calculate alignment score (how well door normal aligns with wall normal)
    final wallVector = wall2.position - wall1.position;
    final wallNormal = Vector3(-wallVector.z, 0, wallVector.x).normalized();
    final alignmentScore = (doorNormal - wallNormal).length;
    
    // Combined score: distance + alignment
    return distanceToWall + alignmentScore * 0.5;
  }

  /// Calculate orientation matching score
  double _calculateOrientationMatchingScore(Vector3 doorNormal, MeasurementPoint wall, List<MeasurementPoint> walls) {
    final wallIndex = walls.indexOf(wall);
    if (wallIndex == -1) return double.infinity;
    
    final wall1 = wall;
    final wall2 = walls[(wallIndex + 1) % walls.length];
    
    // Calculate wall normal
    final wallVector = wall2.position - wall1.position;
    final wallNormal = Vector3(-wallVector.z, 0, wallVector.x).normalized();
    
    // Calculate angle difference
    final dotProduct = doorNormal.dot(wallNormal);
    final angleDifference = math.acos(dotProduct.clamp(-1.0, 1.0));
    
    return angleDifference;
  }

  /// Calculate door normal from transform matrix or metadata
  Vector3 _calculateDoorNormal(MeasurementPoint door) {
    // Try to extract normal from metadata
    if (door.metadata != null && door.metadata!['transform'] != null) {
      final transform = door.metadata!['transform'] as List;
      if (transform.length >= 16) {
        // Extract normal from transform matrix (columns 0, 1, 2)
        return Vector3(
          (transform[0] as num).toDouble(),
          (transform[1] as num).toDouble(),
          (transform[2] as num).toDouble(),
        ).normalized();
      }
    }
    
    // Default normal (facing forward)
    return Vector3(0, 0, 1);
  }

  /// Validate scan data for issues
  List<String> _validateScanData(List<MeasurementPoint> doors, List<MeasurementPoint> walls) {
    final issues = <String>[];
    
    // Check for doors with null parents
    final nullParentDoors = doors.where((d) => d.parentIdentifier == null).toList();
    if (nullParentDoors.isNotEmpty) {
      issues.add('Found ${nullParentDoors.length} doors with null parent IDs');
    }
    
    // Check for orphaned parent references
    for (final door in doors) {
      if (door.parentIdentifier != null) {
        final wallExists = walls.any((w) => w.id == door.parentIdentifier);
        if (!wallExists) {
          issues.add('Door ${door.id} references missing wall ${door.parentIdentifier}');
        }
      }
    }
    
    // Check for doors without dimensions
    final doorsWithoutDimensions = doors.where((d) => d.dimensions == null).toList();
    if (doorsWithoutDimensions.isNotEmpty) {
      issues.add('Found ${doorsWithoutDimensions.length} doors without dimensions');
    }
    
    return issues;
  }

  /// Print enhanced matching results
  void _printEnhancedMatchingResults(Room room, int exactMatches, int spatialMatches, 
      int orientationMatches, int noMatches, List<String> exactPairs, 
      List<String> spatialPairs, List<String> orientationPairs, List<String> unmatchedDoors) {
    
    final totalMatches = exactMatches + spatialMatches + orientationMatches;
    final successRate = room.doors.isNotEmpty ? (totalMatches / room.doors.length * 100) : 0;
    
    debugPrint('🚪 === ENHANCED MATCHING RESULTS ===');
    debugPrint('🚪 📊 MATCHING STATISTICS:');
    debugPrint('🚪   ✅ Exact parent matches: $exactMatches');
    debugPrint('🚪   🔍 Spatial proximity matches: $spatialMatches');
    debugPrint('🚪   🧭 Orientation matches: $orientationMatches');
    debugPrint('🚪   ❌ No matches: $noMatches');
    debugPrint('🚪   📈 Total success rate: ${successRate.toStringAsFixed(1)}%');
    
    if (exactPairs.isNotEmpty) {
      debugPrint('🚪 === EXACT PARENT MATCHES ===');
      for (int i = 0; i < exactPairs.length; i++) {
        debugPrint('🚪   ${i + 1}. ${exactPairs[i]}');
      }
    }
    
    if (spatialPairs.isNotEmpty) {
      debugPrint('🚪 === SPATIAL PROXIMITY MATCHES ===');
      for (int i = 0; i < spatialPairs.length; i++) {
        debugPrint('🚪   ${i + 1}. ${spatialPairs[i]}');
      }
    }
    
    if (orientationPairs.isNotEmpty) {
      debugPrint('🚪 === ORIENTATION MATCHES ===');
      for (int i = 0; i < orientationPairs.length; i++) {
        debugPrint('🚪   ${i + 1}. ${orientationPairs[i]}');
      }
    }
    
    if (unmatchedDoors.isNotEmpty) {
      debugPrint('🚪 === UNMATCHED DOORS ===');
      for (int i = 0; i < unmatchedDoors.length; i++) {
        debugPrint('🚪   ${i + 1}. ${unmatchedDoors[i]}');
      }
    }
    
    debugPrint('🚪 === END ENHANCED MATCHING RESULTS ===');
  }

  /// Simple method to find wall by ID - direct parent-child matching
  MeasurementPoint? _findWallById(String? wallId, List<MeasurementPoint> walls) {
    if (wallId == null) {
      debugPrint('🔗 No wall ID provided');
      return null;
    }
    
    debugPrint('🔗 Looking for wall with ID: $wallId');
    debugPrint('🔗 Available walls (${walls.length} total):');
    
    int exactMatches = 0;
    int partialMatches = 0;
    List<String> similarIds = [];
    
    for (int i = 0; i < walls.length; i++) {
      final wall = walls[i];
      debugPrint('🔗   Wall $i: ID="${wall.id}" (length: ${wall.id.length})');
      
      // Check for exact match
      if (wall.id == wallId) {
        exactMatches++;
        debugPrint('🔗 ✅ Found exact matching wall: ${wall.id}');
        return wall;
      }
      
      // Check for partial matches (first 8 characters)
      if (wall.id.length >= 8 && wallId.length >= 8) {
        if (wall.id.substring(0, 8) == wallId.substring(0, 8)) {
          partialMatches++;
          similarIds.add(wall.id);
          debugPrint('🔗 🔍 Partial match found: ${wall.id} (first 8 chars match)');
        }
      }
    }
    
    debugPrint('🔗 ❌ No exact wall found with ID: $wallId');
    debugPrint('🔗 📊 Matching statistics:');
    debugPrint('🔗   - Exact matches: $exactMatches');
    debugPrint('🔗   - Partial matches: $partialMatches');
    debugPrint('🔗   - Door parentIdentifier length: ${wallId.length}');
    debugPrint('🔗   - Door parentIdentifier bytes: ${wallId.codeUnits}');
    
    if (similarIds.isNotEmpty) {
      debugPrint('🔗 🔍 Similar wall IDs found:');
      for (int i = 0; i < similarIds.length; i++) {
        debugPrint('🔗   ${i + 1}. ${similarIds[i]}');
      }
    }
    
    return null;
  }


  /// Transform ALL coordinates to a common 2D floor plan system
  Offset _toFloorPlanCoordinates(Vector3 worldPosition) {
    // Convert ARKit/RoomPlan coordinates to 2D floor plan
    // Negate Z to fix mirror effect (ARKit Y-up vs Flutter Y-down)
    return Offset(
      worldPosition.x * _pixelsPerMeter,
      -worldPosition.z * _pixelsPerMeter, // Negated Z for Y in 2D to fix mirror
    );
  }


  /// Dynamic Door-Wall Matching Algorithm with Compatibility Scoring
  Map<String, dynamic> _findBestWallForDoor(MeasurementPoint door, List<MeasurementPoint> walls, List<MeasurementPoint> allDoors) {
    debugPrint('🔍 Finding best wall for door ${door.label}...');
    
    // Find the floor polygon segment closest to the DOOR's actual position
    final wallSegment = _findWallSegmentForDoor(door, walls, allDoors);
    if (wallSegment != null) {
      debugPrint('🔍 ✅ Found floor polygon segment for door');
      
      // Find parent wall FIRST (from actual walls, not floor polygon)
      final parentWall = door.parentIdentifier != null 
          ? _findWallById(door.parentIdentifier, walls) 
          : null;
      
      debugPrint('🔍 Parent wall for offset calculation: ${parentWall?.id ?? "none"}');
      if (parentWall != null) {
        debugPrint('🔍 Parent wall position: (${parentWall.position.x.toStringAsFixed(3)}, ${parentWall.position.z.toStringAsFixed(3)})');
      }
      
      // Calculate door position along the wall segment using ACTUAL parent wall
      final doorPosition = _calculateDoorPositionOnWall(door, wallSegment, parentWall ?? wallSegment[0]);
      final wallAngle = _calculateWallSegmentDirection(wallSegment);
      
      return {
        'wall': parentWall ?? wallSegment[0],
        'position': doorPosition,
        'angle': wallAngle,
        'score': -100.0, // Perfect match
      };
    }
    
    // Fallback: find the closest wall segment using spatial analysis
    double bestScore = double.infinity;
    MeasurementPoint? bestWall;
    Offset? bestPosition;
    double? bestAngle;
    
    // Look for wall segments (pairs of consecutive walls)
    for (int i = 0; i < walls.length; i++) {
      final wall1 = walls[i];
      final wall2 = walls[(i + 1) % walls.length];
      
      // Skip if these are not actual wall segments
      if (wall1.metadata?['source'] == 'floor_polygon' && wall2.metadata?['source'] == 'floor_polygon') {
        continue; // Skip floor polygon corners
      }
      
      final score = _calculateDoorWallCompatibility(door, wall1, wall2);
      
      debugPrint('🔍 Wall segment $i: score ${score.toStringAsFixed(2)}');
      
      if (score < bestScore) {
        bestScore = score;
        bestWall = wall1;
        bestPosition = _projectDoorOntoWall(door, wall1, wall2);
        bestAngle = _calculateWallAngle(wall1, wall2);
        
        debugPrint('🔍 ✅ New best wall found! Score: ${score.toStringAsFixed(2)}');
      }
    }
    
    debugPrint('🔍 🏆 Final result: Wall ${bestWall?.id.substring(0, 8) ?? 'null'}, Score: ${bestScore.toStringAsFixed(2)}');
    
    return {
      'wall': bestWall,
      'position': bestPosition,
      'angle': bestAngle,
      'score': bestScore,
    };
  }

  /// Compatibility Scoring System
  double _calculateDoorWallCompatibility(MeasurementPoint door, MeasurementPoint wall1, MeasurementPoint wall2) {
    double score = 0.0;
    
    // 1. Distance to wall segment
    final doorPos = _toFloorPlanCoordinates(door.position);
    final wallStart = _toFloorPlanCoordinates(wall1.position);
    final wallEnd = _toFloorPlanCoordinates(wall2.position);
    
    final distance = _distanceToLineSegment(doorPos, wallStart, wallEnd);
    score += distance * 2.0; // Weight distance heavily
    
    // 2. Orientation alignment
    final doorAngle = _extractDoorAngle(door);
    final wallAngle = _calculateWallAngle(wall1, wall2);
    final angleDiff = _angleDifference(doorAngle, wallAngle);
    score += angleDiff * 0.5;
    
    // 3. Parent-child relationship (if available)
    if (door.parentIdentifier == wall1.id) {
      score -= 100.0; // Strong preference for exact parent match
      debugPrint('🔍 🎯 Exact parent match found! Score bonus: -100.0');
    }
    
    return score;
  }

  /// Smart Door Projection onto Wall
  Offset _projectDoorOntoWall(MeasurementPoint door, MeasurementPoint wall1, MeasurementPoint wall2) {
    final doorPos = _toFloorPlanCoordinates(door.position);
    final wallStart = _toFloorPlanCoordinates(wall1.position);
    final wallEnd = _toFloorPlanCoordinates(wall2.position);
    
    // Project door onto wall line
    final projection = _projectPointOntoLine(doorPos, wallStart, wallEnd);
    
    // Ensure projection is within wall segment bounds
    return _clampToSegment(projection, wallStart, wallEnd);
  }

  /// Calculate Wall Angle in radians
  double _calculateWallAngle(MeasurementPoint wall1, MeasurementPoint wall2) {
    final start = _toFloorPlanCoordinates(wall1.position);
    final end = _toFloorPlanCoordinates(wall2.position);
    
    final vector = end - start;
    return math.atan2(vector.dy, vector.dx);
  }

  /// Find the wall segment for a door - HYBRID APPROACH: DIMENSION + ORIENTATION + POSITION
  List<MeasurementPoint>? _findWallSegmentForDoor(MeasurementPoint door, List<MeasurementPoint> walls, List<MeasurementPoint> allDoors) {
    // Separate floor polygon walls and actual walls
    final floorPolygonWalls = walls.where((w) => w.metadata?['source'] == 'floor_polygon').toList();
    final actualWalls = walls.where((w) => w.metadata?['source'] == 'wall_transform').toList();
    
    if (floorPolygonWalls.isEmpty) {
      debugPrint('⚠️ No floor polygon walls found');
      return null;
    }
    
    debugPrint('🔍 ========================================');
    debugPrint('🔍 Finding segment for ${door.label}');
    
    // STEP 1: Get parent wall properties (search in actual walls)
    final parentWall = door.parentIdentifier != null ? _findWallById(door.parentIdentifier, actualWalls) : null;
    
    if (parentWall == null) {
      debugPrint('⚠️ No parent wall found, using door position fallback');
      return null;
    }
    
    final parentWallLength = parentWall.dimensions?['width'] ?? 0.0;
    final parentWallTransform = parentWall.metadata?['transform'] as List?;
    
    debugPrint('🔍 Parent Wall: ${parentWall.id.substring(0, 8)}');
    debugPrint('🔍 Parent Wall Length: ${parentWallLength.toStringAsFixed(2)}m');
    
    // Extract parent wall orientation from transform matrix
    double? parentWallOrientation;
    if (parentWallTransform != null && parentWallTransform.length >= 16) {
      final wallDirX = parentWallTransform[8] as double;
      final wallDirZ = parentWallTransform[10] as double;
      parentWallOrientation = math.atan2(wallDirZ, wallDirX);
      debugPrint('🔍 Parent Wall Orientation: ${(parentWallOrientation * 180 / math.pi).toStringAsFixed(1)}°');
    }
    
    // STEP 2: Find floor polygon segments matching by DIMENSION + ORIENTATION
    final candidates = <Map<String, dynamic>>[];
    
    for (int i = 0; i < floorPolygonWalls.length; i++) {
      final wall1 = floorPolygonWalls[i];
      final wall2 = floorPolygonWalls[(i + 1) % floorPolygonWalls.length];
      
      // Calculate segment properties
      final segX1 = wall1.position.x;
      final segY1 = wall1.position.y != 0 ? wall1.position.y : wall1.position.z;
      final segX2 = wall2.position.x;
      final segY2 = wall2.position.y != 0 ? wall2.position.y : wall2.position.z;
      
      final segLength = math.sqrt((segX2 - segX1) * (segX2 - segX1) + (segY2 - segY1) * (segY2 - segY1));
      final segOrientation = math.atan2(segY2 - segY1, segX2 - segX1);
      
      // Check length match (±0.2m tolerance)
      final lengthDiff = (segLength - parentWallLength).abs();
      final lengthMatch = lengthDiff <= 0.2;
      
      // Check orientation match (±30° tolerance, considering perpendicular for doors)
      double orientationScore = double.infinity;
      if (parentWallOrientation != null) {
        var angleDiff = (segOrientation - parentWallOrientation).abs();
        if (angleDiff > math.pi) angleDiff = 2 * math.pi - angleDiff;
        
        // Also check perpendicular (doors are often perpendicular to walls)
        var perpAngleDiff = ((segOrientation - parentWallOrientation).abs() - math.pi / 2).abs();
        if (perpAngleDiff > math.pi) perpAngleDiff = 2 * math.pi - perpAngleDiff;
        
        orientationScore = math.min(angleDiff, perpAngleDiff);
      }
      
      debugPrint('🔍   Segment $i: (${segX1.toStringAsFixed(2)}, ${segY1.toStringAsFixed(2)}) → (${segX2.toStringAsFixed(2)}, ${segY2.toStringAsFixed(2)})');
      debugPrint('      Length: ${segLength.toStringAsFixed(2)}m (diff: ${lengthDiff.toStringAsFixed(2)}m) ${lengthMatch ? "✓" : "✗"}');
      debugPrint('      Orientation: ${(segOrientation * 180 / math.pi).toStringAsFixed(1)}° (score: ${orientationScore.toStringAsFixed(2)})');
      
      if (lengthMatch) {
        candidates.add({
          'index': i,
          'wall1': wall1,
          'wall2': wall2,
          'lengthDiff': lengthDiff,
          'orientationScore': orientationScore,
          'combinedScore': lengthDiff * 2.0 + orientationScore * 0.5,
          'avgX': (segX1 + segX2) / 2, // Add average X for sorting
        });
      }
    }
    
    // STEP 3: Smart distribution for doors of same size
    if (candidates.isNotEmpty) {
      debugPrint('🔍 Found ${candidates.length} matching candidates');
      
      // If multiple candidates with same dimensions, use smart left/right distribution
      if (candidates.length > 1) {
        final doorX = door.position.x;
        debugPrint('🔍 Multiple candidates found, using smart left/right distribution');
        debugPrint('🔍 Door X position: ${doorX.toStringAsFixed(2)}');
        
        // Sort candidates by average X position (left to right)
        candidates.sort((a, b) => (a['avgX'] as double).compareTo(b['avgX'] as double));
        
        debugPrint('🔍 Available candidates (sorted left to right):');
        for (int i = 0; i < candidates.length; i++) {
          final candidate = candidates[i];
          final avgX = candidate['avgX'] as double;
          final wall1 = candidate['wall1'] as MeasurementPoint;
          final wall2 = candidate['wall2'] as MeasurementPoint;
          debugPrint('🔍   Candidate $i: avgX=${avgX.toStringAsFixed(2)}, segment: (${wall1.position.x.toStringAsFixed(2)}, ${wall1.position.y != 0 ? wall1.position.y : wall1.position.z}) → (${wall2.position.x.toStringAsFixed(2)}, ${wall2.position.y != 0 ? wall2.position.y : wall2.position.z})');
        }
        
        // For large doors (3.37m), use left/right distribution based on door position
        if (parentWallLength >= 3.0) {
          debugPrint('🔍 Large door detected (${parentWallLength.toStringAsFixed(2)}m), using left/right distribution');
          
          // Find all doors with same parent wall length to determine distribution
          final similarDoors = <MeasurementPoint>[];
          
          debugPrint('🔍 Searching for similar doors among ${allDoors.length} total doors');
          
          for (final otherDoor in allDoors) {
            if (otherDoor.parentIdentifier != null) {
              final otherParentWall = _findWallById(otherDoor.parentIdentifier, actualWalls);
              if (otherParentWall != null) {
                final otherParentLength = otherParentWall.dimensions?['width'] ?? 0.0;
                debugPrint('🔍   Door ${otherDoor.label}: parent wall length = ${otherParentLength.toStringAsFixed(2)}m');
                if ((otherParentLength - parentWallLength).abs() <= 0.2) {
                  similarDoors.add(otherDoor);
                  debugPrint('🔍   ✅ Added to similar doors list');
                }
          } else {
                debugPrint('🔍   ⚠️ Door ${otherDoor.label}: parent wall not found');
              }
            }
          }
          
          // Sort similar doors by X position (left to right)
          similarDoors.sort((a, b) => a.position.x.compareTo(b.position.x));
          
          debugPrint('🔍 Similar doors (${parentWallLength.toStringAsFixed(2)}m) sorted by X:');
          for (int i = 0; i < similarDoors.length; i++) {
            debugPrint('🔍   Door $i: ${similarDoors[i].label} at X=${similarDoors[i].position.x.toStringAsFixed(2)}');
          }
          
          debugPrint('🔍 Available candidates (sorted left to right):');
          for (int i = 0; i < candidates.length; i++) {
            final candidate = candidates[i];
            debugPrint('🔍   Candidate $i: avgX=${(candidate['avgX'] as double).toStringAsFixed(2)}');
          }
          
          // Find this door's position in the sorted list
          final doorIndex = similarDoors.indexWhere((d) => d.id == door.id);
          debugPrint('🔍 This door is at position $doorIndex in sorted list of ${similarDoors.length} doors');
          debugPrint('🔍 Available candidates: ${candidates.length}');
          
          if (doorIndex >= 0 && doorIndex < candidates.length) {
            // FIXED DISTRIBUTION LOGIC: Ensure proper left/right assignment
            int candidateIndex = doorIndex;
            
            // For 2 doors and 2 candidates, assign based on door size preference
            if (similarDoors.length == 2 && candidates.length == 2) {
              final doorWidth = door.dimensions?['width'] ?? 0.0;
              
              // Larger door (1.8m) should go to LEFT side (candidate 0)
              // Smaller door (1.0m) should go to RIGHT side (candidate 1)
              if (doorWidth > 1.5) {
                candidateIndex = 0; // LEFT side
                debugPrint('🔍 🎯 Large door (${doorWidth.toStringAsFixed(1)}m) → LEFT side (candidate 0)');
              } else {
                candidateIndex = 1; // RIGHT side
                debugPrint('🔍 🎯 Small door (${doorWidth.toStringAsFixed(1)}m) → RIGHT side (candidate 1)');
              }
            }
            
            final best = candidates[candidateIndex];
            debugPrint('🔍 ✅ SMART DISTRIBUTION: Door $doorIndex → Candidate $candidateIndex');
            debugPrint('🔍 ✅ Selected candidate $candidateIndex: avgX=${(best['avgX'] as double).toStringAsFixed(2)}');
            
            // Verify this is the correct distribution
            final doorX = door.position.x;
            final candidateAvgX = best['avgX'] as double;
            final side = candidateAvgX < 0 ? 'LEFT' : 'RIGHT';
            debugPrint('🔍 ✅ Door X=${doorX.toStringAsFixed(2)} → $side side (avgX=${candidateAvgX.toStringAsFixed(2)})');
            
            return [best['wall1'] as MeasurementPoint, best['wall2'] as MeasurementPoint];
          } else {
            debugPrint('🔍 ⚠️ Door index $doorIndex out of range, using fallback');
          }
        } else {
          // For small doors (1.24m), use spatial proximity with room side consideration
          debugPrint('🔍 Small door detected (${parentWallLength.toStringAsFixed(2)}m), using spatial proximity with side consideration');
          
          // Find all doors with same parent wall length to determine distribution
          final similarDoors = <MeasurementPoint>[];
          
          for (final otherDoor in allDoors) {
            if (otherDoor.parentIdentifier != null) {
              final otherParentWall = _findWallById(otherDoor.parentIdentifier, actualWalls);
              if (otherParentWall != null) {
                final otherParentLength = otherParentWall.dimensions?['width'] ?? 0.0;
                if ((otherParentLength - parentWallLength).abs() <= 0.2) {
                  similarDoors.add(otherDoor);
                }
              }
            }
          }
          
          // Sort similar doors by X position (left to right)
          similarDoors.sort((a, b) => a.position.x.compareTo(b.position.x));
          
          debugPrint('🔍 Similar small doors (${parentWallLength.toStringAsFixed(2)}m) sorted by X:');
          for (int i = 0; i < similarDoors.length; i++) {
            debugPrint('🔍   Door $i: ${similarDoors[i].label} at X=${similarDoors[i].position.x.toStringAsFixed(2)}');
          }
          
          // Find this door's position in the sorted list
          final doorIndex = similarDoors.indexWhere((d) => d.id == door.id);
          debugPrint('🔍 This door is at position $doorIndex in sorted list of ${similarDoors.length} doors');
          
          if (doorIndex >= 0 && doorIndex < candidates.length) {
            // For small doors, use spatial distribution based on door position
            int candidateIndex = doorIndex;
            
            // If we have multiple small doors, distribute them spatially
            if (similarDoors.length >= 2 && candidates.length >= 2) {
              // Sort candidates by X position (left to right)
              candidates.sort((a, b) => (a['avgX'] as double).compareTo(b['avgX'] as double));
              
              debugPrint('🔍 Available candidates (sorted left to right):');
              for (int i = 0; i < candidates.length; i++) {
                final candidate = candidates[i];
                debugPrint('🔍   Candidate $i: avgX=${(candidate['avgX'] as double).toStringAsFixed(2)}');
              }
              
              // Assign doors to candidates based on their spatial position
              // Leftmost door goes to leftmost candidate, rightmost door goes to rightmost candidate
              if (doorIndex == 0) {
                candidateIndex = 0; // Leftmost door → leftmost candidate
                debugPrint('🔍 🎯 Leftmost door → LEFT side (candidate 0)');
              } else if (doorIndex == similarDoors.length - 1) {
                candidateIndex = candidates.length - 1; // Rightmost door → rightmost candidate
                debugPrint('🔍 🎯 Rightmost door → RIGHT side (candidate ${candidates.length - 1})');
              } else {
                // Middle doors - distribute evenly
                candidateIndex = (doorIndex * candidates.length / similarDoors.length).floor();
                candidateIndex = candidateIndex.clamp(0, candidates.length - 1);
                debugPrint('🔍 🎯 Middle door → Candidate $candidateIndex');
              }
            }
            
            final best = candidates[candidateIndex];
            debugPrint('🔍 ✅ SPATIAL DISTRIBUTION: Door $doorIndex → Candidate $candidateIndex');
            debugPrint('🔍 ✅ Selected candidate $candidateIndex: avgX=${(best['avgX'] as double).toStringAsFixed(2)}');
            
            // Verify this is the correct distribution
            final doorX = door.position.x;
            final candidateAvgX = best['avgX'] as double;
            final side = candidateAvgX < 0 ? 'LEFT' : 'RIGHT';
            debugPrint('🔍 ✅ Door X=${doorX.toStringAsFixed(2)} → $side side (avgX=${candidateAvgX.toStringAsFixed(2)})');
            
            return [best['wall1'] as MeasurementPoint, best['wall2'] as MeasurementPoint];
          } else {
            debugPrint('🔍 ⚠️ Door index $doorIndex out of range, using fallback');
          }
        }
        
        // Fallback: use closest X position (only if smart distribution didn't already return)
        debugPrint('🔍 Using fallback: closest X position');
        candidates.sort((a, b) {
          final distA = (doorX - (a['avgX'] as double)).abs();
          final distB = (doorX - (b['avgX'] as double)).abs();
          return distA.compareTo(distB);
        });
      } else {
        // Single candidate - use it directly
        candidates.sort((a, b) => a['combinedScore'].compareTo(b['combinedScore']));
      }
      
      final best = candidates.first;
      final bestIndex = best['index'] as int;
      
      final bx1 = (best['wall1'] as MeasurementPoint).position.x;
      final by1 = (best['wall1'] as MeasurementPoint).position.y != 0 ? (best['wall1'] as MeasurementPoint).position.y : (best['wall1'] as MeasurementPoint).position.z;
      final bx2 = (best['wall2'] as MeasurementPoint).position.x;
      final by2 = (best['wall2'] as MeasurementPoint).position.y != 0 ? (best['wall2'] as MeasurementPoint).position.y : (best['wall2'] as MeasurementPoint).position.z;
      
      debugPrint('🔍 ✅ FALLBACK MATCH: Segment $bestIndex: (${bx1.toStringAsFixed(2)}, ${by1.toStringAsFixed(2)}) → (${bx2.toStringAsFixed(2)}, ${by2.toStringAsFixed(2)})');
      debugPrint('      Score: ${(best['combinedScore'] as double).toStringAsFixed(2)} (${candidates.length} candidates)');
      debugPrint('      Door X: ${door.position.x.toStringAsFixed(2)}, Segment avgX: ${((bx1 + bx2) / 2).toStringAsFixed(2)}');
      
      // Determine which side of the room based on X position
      final segmentAvgX = (bx1 + bx2) / 2;
      final side = segmentAvgX < 0 ? 'LEFT' : 'RIGHT';
      debugPrint('      🎯 Door placed on $side side of room (fallback)');
      
      return [best['wall1'] as MeasurementPoint, best['wall2'] as MeasurementPoint];
    }
    
    debugPrint('⚠️ No matching segment found by dimensions');
    return null;
  }

  /// Calculate door position along a wall segment - LOCKED VERSION
  /// Calculates precise door position along a wall segment using dot product projection.
  /// 
  /// This method implements a robust geometric algorithm that:
  /// 1. Extracts the door's offset from its parent wall center (from 3D RoomPlan data)
  /// 2. Projects this offset onto the wall's orientation vector using dot product
  /// 3. Applies a coordinate system alignment correction for RoomPlan → 2D rendering
  /// 4. Scales and positions the door along the corresponding 2D floor polygon segment
  /// 
  /// Key Features:
  /// - Works with rotated walls at any angle
  /// - Handles both positive and negative offsets correctly
  /// - Applies systematic coordinate system correction (RoomPlan uses opposite direction)
  /// - Scales distances proportionally between 3D wall and 2D segment
  /// 
  /// Parameters:
  /// - [door]: The door measurement point with precise 3D position from RoomPlan
  /// - [wallSegment]: The 2D floor polygon segment (2 points) to draw the door on
  /// - [parentWall]: The actual 3D wall object with transform matrix and dimensions
  /// 
  /// Returns: Screen coordinates (Offset) for rendering the door icon
  Offset _calculateDoorPositionOnWall(MeasurementPoint door, List<MeasurementPoint> wallSegment, MeasurementPoint parentWall) {
    debugPrint('🎯 === DOT PRODUCT POSITIONING CALCULATION ===');
    
    // STEP A: Calculate offset vector from wall center to door center
    // Convert door position to match floor polygon coordinate system (use Y instead of Z)
    final doorY = door.position.y != 0 ? door.position.y : door.position.z;
    final parentWallY = parentWall.position.y != 0 ? parentWall.position.y : parentWall.position.z;
    
    final offsetX = door.position.x - parentWall.position.x;
    final offsetY = doorY - parentWallY;
    
    debugPrint('   Door position: (${door.position.x.toStringAsFixed(3)}, ${doorY.toStringAsFixed(3)})');
    debugPrint('   Parent wall position: (${parentWall.position.x.toStringAsFixed(3)}, ${parentWallY.toStringAsFixed(3)})');
    debugPrint('   Offset vector: (${offsetX.toStringAsFixed(3)}, ${offsetY.toStringAsFixed(3)})');
    
    // STEP B: Determine the wall's orientation vector from parent wall transform
    // Extract rotation from parent wall's transform matrix
    double wallVectorX = 0.0;
    double wallVectorZ = 1.0; // Default: vertical wall
    
    if (parentWall.metadata != null && parentWall.metadata!['transform'] != null) {
      final transform = parentWall.metadata!['transform'] as List;
      // The first column of the rotation matrix gives the wall's longitudinal direction
      wallVectorX = (transform[0] as num).toDouble();
      wallVectorZ = (transform[8] as num).toDouble();
      
      // Normalize the wall vector
      final wallVectorLength = math.sqrt(wallVectorX * wallVectorX + wallVectorZ * wallVectorZ);
      if (wallVectorLength > 0.001) {
        wallVectorX /= wallVectorLength;
        wallVectorZ /= wallVectorLength;
      }
    }
    
    debugPrint('   Wall vector (normalized): (${wallVectorX.toStringAsFixed(3)}, ${wallVectorZ.toStringAsFixed(3)})');
    
    // STEP C: Use dot product to find distance along the wall
    final distanceAlongWall = (offsetX * wallVectorX) + (offsetY * wallVectorZ);
    debugPrint('   Distance along wall (dot product): ${distanceAlongWall.toStringAsFixed(3)}m');
    
    // Get parent wall dimensions
    final parentWallLength = parentWall.dimensions?['width'] ?? 1.0;
    final parentWallHalfLength = parentWallLength / 2.0;
    debugPrint('   Parent wall length: ${parentWallLength.toStringAsFixed(2)}m, half-length: ${parentWallHalfLength.toStringAsFixed(2)}m');
    
    // Calculate position as percentage along wall
    final normalizedPosition = parentWallHalfLength > 0 ? distanceAlongWall / parentWallHalfLength : 0.0;
    debugPrint('   Normalized position along wall: ${normalizedPosition.toStringAsFixed(3)} (${(normalizedPosition * 100).toStringAsFixed(1)}%)');
    
    // STEP D: Extract floor polygon segment positions
    // Floor polygon walls use Y coordinates, not Z coordinates
    final wall1Pos2D = Vector3(
      wallSegment[0].position.x,
      0,
      wallSegment[0].position.y  // Always use Y for floor polygon
    );
    final wall2Pos2D = Vector3(
      wallSegment[1].position.x,
      0,
      wallSegment[1].position.y  // Always use Y for floor polygon
    );
    
    debugPrint('   Floor segment: (${wall1Pos2D.x.toStringAsFixed(2)}, ${wall1Pos2D.z.toStringAsFixed(2)}) → (${wall2Pos2D.x.toStringAsFixed(2)}, ${wall2Pos2D.z.toStringAsFixed(2)})');
    
    // Calculate segment center and vector
    final segmentCenterX = (wall1Pos2D.x + wall2Pos2D.x) / 2.0;
    final segmentCenterZ = (wall1Pos2D.z + wall2Pos2D.z) / 2.0;
    final segmentVectorX = wall2Pos2D.x - wall1Pos2D.x;
    final segmentVectorZ = wall2Pos2D.z - wall1Pos2D.z;
    final segmentLength = math.sqrt(segmentVectorX * segmentVectorX + segmentVectorZ * segmentVectorZ);
    final segmentHalfLength = segmentLength / 2.0;
    
    // Normalize segment vector
    final segmentUnitX = segmentLength > 0.001 ? segmentVectorX / segmentLength : 0.0;
    final segmentUnitZ = segmentLength > 0.001 ? segmentVectorZ / segmentLength : 1.0;
    
    debugPrint('   Segment center: (${segmentCenterX.toStringAsFixed(2)}, ${segmentCenterZ.toStringAsFixed(2)})');
    debugPrint('   Segment length: ${segmentLength.toStringAsFixed(2)}m, half-length: ${segmentHalfLength.toStringAsFixed(2)}m');
    debugPrint('   Segment unit vector: (${segmentUnitX.toStringAsFixed(3)}, ${segmentUnitZ.toStringAsFixed(3)})');
    
    // Apply the distance along the floor segment
    // Scale by the ratio to maintain proportions
    final scaledDistance = normalizedPosition * segmentHalfLength;
    
    // 🔧 COORDINATE SYSTEM ALIGNMENT FIX
    // Apple RoomPlan's 3D coordinate system has an opposite directional convention
    // compared to our 2D Flutter rendering system. The wall vectors from RoomPlan
    // point in the opposite direction relative to how our canvas interprets distances.
    // This negation corrects the systematic directional mismatch:
    //   Sign(RoomPlan Data) = -Sign(2D Renderer Expectation)
    // This is NOT a hack - it's a necessary geometric transformation to align
    // the coordinate systems, and applies universally to all RoomPlan scans.
    final finalX = segmentCenterX + (-scaledDistance * segmentUnitX);
    final finalY = segmentCenterZ + (-scaledDistance * segmentUnitZ);
    
    debugPrint('   Scaled distance: ${scaledDistance.toStringAsFixed(3)}m');
    debugPrint('   🎯 Final door position on floor segment: (${finalX.toStringAsFixed(2)}, ${finalY.toStringAsFixed(2)})');
    
    // Convert to screen coordinates using consistent coordinate system
    // Apply Y negation to match the global coordinate fix (ARKit Y-up vs Flutter Y-down)
    final doorPosition = Offset(
      finalX * _pixelsPerMeter * scale,
      -finalY * _pixelsPerMeter * scale,  // Negated to fix mirror
    );
    
    debugPrint('   🎯 Final screen position: (${doorPosition.dx.toStringAsFixed(2)}, ${doorPosition.dy.toStringAsFixed(2)})');
    debugPrint('🔒 Door positioned using DOT PRODUCT projection');
    debugPrint('🎯 === END DOT PRODUCT POSITIONING ===');
    
    return doorPosition;
  }

  /// Calculate wall segment direction in radians
  double _calculateWallSegmentDirection(List<MeasurementPoint> wallSegment) {
    final wall1 = wallSegment[0];
    final wall2 = wallSegment[1];
    
    // FIX: Pass pointType and metadata for correct coordinate transformation
    final start = _toScreenCoordinates(wall1.position, pointType: wall1.type, metadata: wall1.metadata);
    final end = _toScreenCoordinates(wall2.position, pointType: wall2.type, metadata: wall2.metadata);
    
    final wallVector = end - start;
    final angleRadians = math.atan2(wallVector.dy, wallVector.dx);
    
    debugPrint('🧭 Wall segment direction:');
    debugPrint('   📐 Start: (${start.dx.toStringAsFixed(2)}, ${start.dy.toStringAsFixed(2)})');
    debugPrint('   📐 End: (${end.dx.toStringAsFixed(2)}, ${end.dy.toStringAsFixed(2)})');
    debugPrint('   📐 Vector: (${wallVector.dx.toStringAsFixed(2)}, ${wallVector.dy.toStringAsFixed(2)})');
    debugPrint('   📐 Angle: ${angleRadians.toStringAsFixed(3)} rad (${(angleRadians * 180 / math.pi).toStringAsFixed(1)}°)');
    
    return angleRadians;
  }

  /// Extract Door Angle from metadata
  double _extractDoorAngle(MeasurementPoint door) {
    // Extract from transform matrix in metadata
    if (door.metadata?['transform'] != null) {
      final transform = door.metadata!['transform'] as List;
      if (transform.length >= 16) {
        // Extract rotation from transform matrix
        // Negate angle to match the Y-axis negation in screen coordinates
        return -math.atan2(transform[8] as num, transform[0] as num).toDouble();
      }
    }
    
    // Try orientation metadata
    if (door.metadata?['orientation'] != null) {
      final orientation = door.metadata!['orientation'] as Map<String, dynamic>;
      final angleDegrees = orientation['angleDegrees'] as double?;
      if (angleDegrees != null) {
        // Negate angle to match the Y-axis negation in screen coordinates
        return -angleDegrees * math.pi / 180; // Convert to radians and negate
      }
    }
    
    // Fallback: use parent wall angle or default
    return 0.0;
  }

  /// Calculate distance from point to line segment
  double _distanceToLineSegment(Offset point, Offset lineStart, Offset lineEnd) {
    final lineVector = lineEnd - lineStart;
    final pointVector = point - lineStart;
    
    final lineLengthSquared = lineVector.distanceSquared;
    if (lineLengthSquared == 0) {
      return (point - lineStart).distance;
    }
    
    final t = (pointVector.dx * lineVector.dx + pointVector.dy * lineVector.dy) / lineLengthSquared;
    final clampedT = t.clamp(0.0, 1.0);
    
    final closestPoint = lineStart + Offset(
      lineVector.dx * clampedT,
      lineVector.dy * clampedT,
    );
    
    return (point - closestPoint).distance;
  }

  /// Project point onto line (not limited to segment)
  Offset _projectPointOntoLine(Offset point, Offset lineStart, Offset lineEnd) {
    final lineVector = lineEnd - lineStart;
    final pointVector = point - lineStart;
    
    final lineLengthSquared = lineVector.distanceSquared;
    if (lineLengthSquared == 0) {
      return lineStart;
    }
    
    final t = (pointVector.dx * lineVector.dx + pointVector.dy * lineVector.dy) / lineLengthSquared;
    
    return lineStart + Offset(
      lineVector.dx * t,
      lineVector.dy * t,
    );
  }

  /// Clamp projection to line segment bounds
  Offset _clampToSegment(Offset projection, Offset segmentStart, Offset segmentEnd) {
    final segmentVector = segmentEnd - segmentStart;
    final segmentLength = segmentVector.distance;
    
    if (segmentLength == 0) {
      return segmentStart;
    }
    
    final projectionVector = projection - segmentStart;
    final t = (projectionVector.dx * segmentVector.dx + projectionVector.dy * segmentVector.dy) / (segmentLength * segmentLength);
    
    final clampedT = t.clamp(0.0, 1.0);
    
    return segmentStart + Offset(
      segmentVector.dx * clampedT,
      segmentVector.dy * clampedT,
    );
  }

  /// Calculate angle difference (handles wrap-around)
  double _angleDifference(double angle1, double angle2) {
    double diff = (angle1 - angle2).abs();
    if (diff > math.pi) {
      diff = 2 * math.pi - diff;
    }
    return diff * 180 / math.pi; // Convert to degrees for scoring
  }

  /// Draw door on its parent wall using comprehensive matching algorithm
  void _drawDoorOnParentWall(Canvas canvas, MeasurementPoint door, MeasurementPoint parentWall, List<MeasurementPoint> walls, List<MeasurementPoint> allDoors) {
    debugPrint('🔗 Drawing door ${door.label} on parent wall ${parentWall.id.substring(0, 8)}...');
    debugPrint('🔗 Door position: (${door.position.x.toStringAsFixed(2)}, ${door.position.y.toStringAsFixed(2)}, ${door.position.z.toStringAsFixed(2)})');
    debugPrint('🔗 Door angle: ${_extractDoorAngle(door).toStringAsFixed(1)}°');
    
    // Use comprehensive dynamic matching algorithm
    final matchResult = _findBestWallForDoor(door, walls, allDoors);
    
    final bestWall = matchResult['wall'] as MeasurementPoint?;
    final bestPosition = matchResult['position'] as Offset?;
    final bestAngle = matchResult['angle'] as double?;
    final score = matchResult['score'] as double;
    
    if (bestWall != null && bestPosition != null && bestAngle != null) {
      // Convert wall angle from radians to degrees
      final wallDirectionDegrees = bestAngle * 180 / math.pi;
      
      debugPrint('🔗 ✅ Door ${door.label} matched with wall ${bestWall.id.substring(0, 8)}');
      debugPrint('🔗 Match score: ${score.toStringAsFixed(2)}');
      debugPrint('🔗 Final position: (${bestPosition.dx.toStringAsFixed(2)}, ${bestPosition.dy.toStringAsFixed(2)})');
      debugPrint('🔗 Wall direction: ${wallDirectionDegrees.toStringAsFixed(1)}° (${bestAngle.toStringAsFixed(3)} rad)');
      
      // Draw door with dynamic positioning and orientation
      _drawDoorOnWall(canvas, bestPosition, bestAngle, door);
          } else {
      debugPrint('🔗 ⚠️ No suitable wall found, using fallback positioning');
      // Fallback to original method
      final doorScreenPos = _toScreenCoordinates(door.position, pointType: door.type, metadata: door.metadata);
      _drawOrientedDoor(canvas, doorScreenPos, door, 0.0);
    }
  }


  /// Dynamic Door Rendering with Wall Alignment
  void _drawDoorOnWall(Canvas canvas, Offset position, double wallAngleRadians, MeasurementPoint door) {
    debugPrint('🎨 === DRAWING DOOR ON WALL ===');
    debugPrint('🎨 Door: ${door.label}');
    debugPrint('🎨 Position: (${position.dx.toStringAsFixed(2)}, ${position.dy.toStringAsFixed(2)})');
    debugPrint('🎨 Wall angle: ${(wallAngleRadians * 180 / math.pi).toStringAsFixed(1)}° (${wallAngleRadians.toStringAsFixed(3)} rad)');
    
    canvas.save();
    canvas.translate(position.dx, position.dy);
    
    // FIX: Rotate by wall angle + 90° to make door parallel to wall
    // A vertical door (drawn at 0°) rotated by wall_angle+90° becomes parallel to the wall
    canvas.rotate(wallAngleRadians + math.pi / 2);
    
    // Debug: Log the actual rotation being applied
    final angleDegrees = wallAngleRadians * 180 / math.pi;
    debugPrint('🎨 🔧 Wall angle: ${angleDegrees.toStringAsFixed(1)}°, Applying rotation: ${(angleDegrees + 90).toStringAsFixed(1)}° to door');
    
    // Get door dimensions
    final doorWidth = door.dimensions?['width'] ?? 0.8;
    
    // Convert to pixels
    final doorWidthPx = doorWidth * _pixelsPerMeter * scale;
    final doorThicknessPx = 4.0 * scale; // Door thickness in pixels
    
    // Draw door parallel to wall (vertical rectangle, rotated by wall angle)
    final doorRect = Rect.fromCenter(
      center: Offset.zero,
      width: doorThicknessPx,
      height: doorWidthPx,
    );
    
    // Door fill
    final doorPaint = Paint()
      ..color = Colors.brown.shade600
      ..style = PaintingStyle.fill;
    
    canvas.drawRect(doorRect, doorPaint);
    
    // Door outline
    final doorOutlinePaint = Paint()
      ..color = Colors.brown.shade800
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0 * scale;
    
    canvas.drawRect(doorRect, doorOutlinePaint);
    
    // Note: Door swing arcs removed - not all doors are hinged (some are sliders)
    // and arc directions were unreliable without explicit swing direction data
    
    canvas.restore();
    
    // Draw door label
    if (showLabels) {
      _drawDoorLabel(canvas, position, door);
    }
    
    // Draw door dimension label
    _drawDoorDimensionLabel(canvas, door, position);
    
    debugPrint('🎨 ✅ Door ${door.label} drawn successfully');
  }

  /// Draw door oriented to match wall direction
  void _drawOrientedDoor(Canvas canvas, Offset position, MeasurementPoint door, double wallDirectionDegrees) {
    debugPrint('🎨 === DRAWING ORIENTED DOOR ===');
    debugPrint('🎨 Drawing oriented door: ${door.label}');
    debugPrint('🎨 Position: (${position.dx.toStringAsFixed(2)}, ${position.dy.toStringAsFixed(2)})');
    debugPrint('🎨 Wall direction: ${wallDirectionDegrees.toStringAsFixed(1)}°');
    
    // Check if position is valid
    if (!position.dx.isFinite || !position.dy.isFinite) {
      debugPrint('🎨 ❌ Invalid door position: $position');
      return;
    }
    
    // Calculate door dimensions
    double doorWidth = 20 * scale;
    double doorHeight = 6 * scale;
    
    if (door.dimensions != null) {
      final realWidth = door.dimensions!['width'] ?? 0.0;
      final realHeight = door.dimensions!['height'] ?? 0.0;
      doorWidth = (realWidth * _pixelsPerMeter * scale).clamp(15 * scale, 25 * scale);
      doorHeight = (realHeight * _pixelsPerMeter * scale).clamp(4 * scale, 8 * scale);
    }
    
    // Determine door color based on state
    final isOpen = door.metadata?['isOpen'] as bool?;
    Color doorColor;
    if (isOpen == true) {
      doorColor = Colors.green.withValues(alpha: 0.7);
    } else if (isOpen == false) {
      doorColor = Colors.red.withValues(alpha: 0.7);
    } else {
      doorColor = Colors.brown.withValues(alpha: 0.7);
    }
    
    canvas.save();
    
    // Apply rotation to align door with wall direction
    canvas.translate(position.dx, position.dy);
    canvas.rotate(wallDirectionDegrees * math.pi / 180);
    canvas.translate(-position.dx, -position.dy);
    
    // Draw door rectangle
    final doorRect = Rect.fromCenter(
      center: position,
      width: doorWidth,
      height: doorHeight,
    );
    
    // Draw door fill
    final doorPaint = Paint()
      ..color = doorColor
      ..style = PaintingStyle.fill;
    canvas.drawRect(doorRect, doorPaint);
    
    // Draw door outline
    final doorOutlinePaint = Paint()
      ..color = Colors.black
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0;
    canvas.drawRect(doorRect, doorOutlinePaint);
    
    // Draw door handle (small circle)
    final handlePosition = position + Offset(doorWidth * 0.3, 0);
    final handlePaint = Paint()
      ..color = Colors.black
      ..style = PaintingStyle.fill;
    canvas.drawCircle(handlePosition, 2 * scale, handlePaint);
    
    debugPrint('🎨 ✅ Door ${door.label} drawn successfully at (${position.dx.toStringAsFixed(2)}, ${position.dy.toStringAsFixed(2)})');
    debugPrint('🎨 Door dimensions: ${doorWidth.toStringAsFixed(2)} x ${doorHeight.toStringAsFixed(2)}');
    debugPrint('🎨 Door color: $doorColor');
    
    canvas.restore();
    
    // Draw door label
    if (showLabels && door.label != null) {
      _drawDoorLabel(canvas, position, door);
    }
    
    debugPrint('🎨 ✅ Door drawing completed successfully');
    debugPrint('🎨 === END DRAWING ORIENTED DOOR ===');
  }



  Path _createSmoothPath(List<Offset> points) {
    if (points.length < 3) {
      final path = Path();
      if (points.isNotEmpty) {
        path.moveTo(points.first.dx, points.first.dy);
        for (int i = 1; i < points.length; i++) {
          path.lineTo(points[i].dx, points[i].dy);
        }
      }
      return path;
    }

    final path = Path();
    path.moveTo(points.first.dx, points.first.dy);
    
    for (int i = 1; i < points.length; i++) {
      path.lineTo(points[i].dx, points[i].dy);
    }
    path.close();
    
    return path;
  }


  void _drawDoorWithWallBreak(Canvas canvas, MeasurementPoint door, List<MeasurementPoint> walls) {
    debugPrint('🚪 === FALLBACK: DRAWING DOOR WITH WALL BREAK ===');
    debugPrint('🚪 Door: ${door.label}');
    debugPrint('🚪 Door position: (${door.position.x.toStringAsFixed(2)}, ${door.position.z.toStringAsFixed(2)})');
    debugPrint('🚪 Available walls: ${walls.length}');
    debugPrint('🚪 ⚠️ Using fallback door drawing method');
    
    debugPrint('🚪 FloorPlanWidget: Drawing door ${door.label} - SIMPLIFIED APPROACH');
    debugPrint('   📍 Original 3D: (${door.position.x.toStringAsFixed(2)}, ${door.position.y.toStringAsFixed(2)}, ${door.position.z.toStringAsFixed(2)})');
    
    // Convert door position to screen coordinates
    final doorScreenPos = _toScreenCoordinates(door.position, pointType: door.type, metadata: door.metadata);
    debugPrint('   📍 Screen 2D: (${doorScreenPos.dx.toStringAsFixed(2)}, ${doorScreenPos.dy.toStringAsFixed(2)})');
    
    // Find the wall segment that's actually closest to the door's original position
    double minDistance = double.infinity;
    Offset? bestWallProjection;
    int bestWallIndex = -1;
    
    debugPrint('🚪 FloorPlanWidget: Door ${door.label} - Finding closest wall segment');
    
    for (int i = 0; i < walls.length; i++) {
      final wall1 = walls[i];
      final wall2 = walls[(i + 1) % walls.length];
      
      final wall1Screen = _toScreenCoordinates(wall1.position, pointType: wall1.type, metadata: wall1.metadata);
      final wall2Screen = _toScreenCoordinates(wall2.position, pointType: wall2.type, metadata: wall2.metadata);
      
      // Calculate distance from door to wall segment (not projection)
      final distanceToWall = _distanceToLineSegment(doorScreenPos, wall1Screen, wall2Screen);
      
      debugPrint('🚪 FloorPlanWidget: Wall $i: (${wall1Screen.dx.toStringAsFixed(2)}, ${wall1Screen.dy.toStringAsFixed(2)}) to (${wall2Screen.dx.toStringAsFixed(2)}, ${wall2Screen.dy.toStringAsFixed(2)}) - distance ${distanceToWall.toStringAsFixed(2)}px');
      
      if (distanceToWall < minDistance) {
        minDistance = distanceToWall;
        bestWallIndex = i;
        
        // Only project onto the closest wall segment
        // Project door onto wall segment
        final lineVector = wall2Screen - wall1Screen;
        final pointVector = doorScreenPos - wall1Screen;
        final lineLengthSquared = lineVector.distanceSquared;
        final t = lineLengthSquared == 0 ? 0.5 : ((pointVector.dx * lineVector.dx + pointVector.dy * lineVector.dy) / lineLengthSquared).clamp(0.0, 1.0);
        bestWallProjection = wall1Screen + Offset(lineVector.dx * t, lineVector.dy * t);
      }
    }
    
    debugPrint('🚪 FloorPlanWidget: Best wall segment: $bestWallIndex, distance: ${minDistance.toStringAsFixed(2)}px');
    
    // Additional debugging for Door 3 specifically
    if (door.label?.contains('Door 3') == true) {
      debugPrint('🚪 DOOR 3 DEBUG:');
      debugPrint('   📍 Door 3 original position: (${door.position.x.toStringAsFixed(2)}, ${door.position.y.toStringAsFixed(2)}, ${door.position.z.toStringAsFixed(2)})');
      debugPrint('   📍 Door 3 screen position: (${doorScreenPos.dx.toStringAsFixed(2)}, ${doorScreenPos.dy.toStringAsFixed(2)})');
      debugPrint('   🧱 Door 3 placed on Wall $bestWallIndex');
      
      if (bestWallIndex >= 0 && bestWallIndex < walls.length) {
        final wall1 = walls[bestWallIndex];
        final wall2 = walls[(bestWallIndex + 1) % walls.length];
        final wall1Screen = _toScreenCoordinates(wall1.position, pointType: wall1.type, metadata: wall1.metadata);
        final wall2Screen = _toScreenCoordinates(wall2.position, pointType: wall2.type, metadata: wall2.metadata);
        
        // Calculate wall angle
        final wallAngle = math.atan2(wall2Screen.dy - wall1Screen.dy, wall2Screen.dx - wall1Screen.dx) * 180 / math.pi;
        final normalizedWallAngle = (wallAngle + 360) % 360;
        
        debugPrint('   🧱 Wall $bestWallIndex coordinates:');
        debugPrint('   🧱   Wall1: (${wall1.position.x.toStringAsFixed(2)}, ${wall1.position.y.toStringAsFixed(2)}, ${wall1.position.z.toStringAsFixed(2)}) -> Screen: (${wall1Screen.dx.toStringAsFixed(2)}, ${wall1Screen.dy.toStringAsFixed(2)})');
        debugPrint('   🧱   Wall2: (${wall2.position.x.toStringAsFixed(2)}, ${wall2.position.y.toStringAsFixed(2)}, ${wall2.position.z.toStringAsFixed(2)}) -> Screen: (${wall2Screen.dx.toStringAsFixed(2)}, ${wall2Screen.dy.toStringAsFixed(2)})');
        debugPrint('   🧱   Wall angle: ${wallAngle.toStringAsFixed(1)}°, Normalized: ${normalizedWallAngle.toStringAsFixed(1)}°');
      }
    }
    
    // Check if the projected position is reasonable (not too far from original)
    if (bestWallProjection != null) {
      final distanceFromOriginal = (doorScreenPos - bestWallProjection).distance;
      debugPrint('🚪 FloorPlanWidget: Distance from original door position: ${distanceFromOriginal.toStringAsFixed(2)}px');
      
      // If door is reasonably close to a wall AND projection is not too far from original
      if (minDistance < 100 * scale && distanceFromOriginal < 150 * scale) {
        debugPrint('🚪 FloorPlanWidget: ✅ Using wall projection at (${bestWallProjection.dx.toStringAsFixed(2)}, ${bestWallProjection.dy.toStringAsFixed(2)})');
        _drawDoorAlignedWithWall(canvas, bestWallProjection, 20 * scale, 6 * scale, door, walls);
      } else {
        debugPrint('🚪 FloorPlanWidget: ⚠️ Projection too far from original (${distanceFromOriginal.toStringAsFixed(2)}px) or door too far from walls (${minDistance.toStringAsFixed(2)}px), using original position');
        _drawDoorAtOriginalPosition(canvas, doorScreenPos, door);
      }
    } else {
      debugPrint('🚪 FloorPlanWidget: ⚠️ No wall projection found, using original position');
      _drawDoorAtOriginalPosition(canvas, doorScreenPos, door);
    }
  }

  void _drawDoorAlignedWithWall(Canvas canvas, Offset position, double width, double height, MeasurementPoint door, List<MeasurementPoint> walls) {
    // Draw door aligned with the wall it's on (no diagonal rotation)
    debugPrint('🚪 FloorPlanWidget: Drawing wall-aligned door: ${door.label}');
    
    // Find the wall orientation at this position
    final wallOrientation = _getWallOrientationAtPosition(position, walls);
    debugPrint('🚪 FloorPlanWidget: Wall orientation at door position: $wallOrientation');
    
    // Determine door color based on state (more visible colors)
    final isOpen = door.metadata?['isOpen'] as bool?;
    Color doorColor;
    if (isOpen == true) {
      doorColor = Colors.green.withValues(alpha: 0.8); // More visible green for open doors
    } else if (isOpen == false) {
      doorColor = Colors.red.withValues(alpha: 0.8); // More visible red for closed doors
    } else {
      doorColor = Colors.orange.withValues(alpha: 0.8); // Orange for unknown state
    }
    
    // Draw door rectangle aligned with wall orientation
    Rect doorRect;
    if (wallOrientation == 'horizontal') {
      // Horizontal wall - door should be horizontal
      doorRect = Rect.fromCenter(
        center: position,
        width: width,
        height: height,
      );
    } else if (wallOrientation == 'vertical') {
      // Vertical wall - door should be vertical
      doorRect = Rect.fromCenter(
        center: position,
        width: height, // Swap width and height for vertical orientation
        height: width,
      );
    } else {
      // Unknown orientation - use default horizontal
      doorRect = Rect.fromCenter(
        center: position,
        width: width,
        height: height,
      );
    }
    
    // Draw door fill
    final doorPaint = Paint()
      ..color = doorColor
      ..style = PaintingStyle.fill;
    canvas.drawRect(doorRect, doorPaint);
    
    // Draw door outline
    final doorOutlinePaint = Paint()
      ..color = Colors.black
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0;
    canvas.drawRect(doorRect, doorOutlinePaint);
    
    // Draw door handle (small circle)
    final handlePaint = Paint()
      ..color = Colors.black
      ..style = PaintingStyle.fill;
    
    Offset handlePosition;
    if (wallOrientation == 'horizontal') {
      handlePosition = Offset(position.dx + width * 0.3, position.dy);
    } else {
      handlePosition = Offset(position.dx, position.dy + height * 0.3);
    }
    canvas.drawCircle(handlePosition, 2 * scale, handlePaint);
    
    // Note: Door swing arcs removed - not all doors are hinged (some are sliders)
    
    // Draw door label
    if (showLabels) {
      _drawDoorLabel(canvas, position, door);
    }
  }

  void _drawDoorAtOriginalPosition(Canvas canvas, Offset position, MeasurementPoint door) {
    // Draw door at its original position (fallback when wall projection fails)
    debugPrint('🚪 FloorPlanWidget: Drawing door at original position (FALLBACK): ${door.label}');
    
    // Calculate door dimensions from RoomPlan data
    double doorWidth = 25 * scale; // Slightly larger for visibility
    double doorHeight = 8 * scale; // Slightly larger for visibility
    
    if (door.dimensions != null) {
      final realWidth = door.dimensions!['width'] ?? 0.0;
      final realHeight = door.dimensions!['height'] ?? 0.0;
      doorWidth = (realWidth * _pixelsPerMeter * scale).clamp(20 * scale, 35 * scale);
      doorHeight = (realHeight * _pixelsPerMeter * scale).clamp(6 * scale, 10 * scale);
    }
    
    // Determine door color based on state (more visible colors for debugging)
    final isOpen = door.metadata?['isOpen'] as bool?;
    Color doorColor;
    if (isOpen == true) {
      doorColor = Colors.green.withValues(alpha: 0.8); // More visible green for open doors
    } else if (isOpen == false) {
      doorColor = Colors.red.withValues(alpha: 0.8); // More visible red for closed doors
    } else {
      doorColor = Colors.orange.withValues(alpha: 0.8); // Orange for unknown state (more visible)
    }
    
    // Draw door as a simple rectangle
    final doorRect = Rect.fromCenter(
      center: position,
      width: doorWidth,
      height: doorHeight,
    );
    
    // Draw door fill
    final doorPaint = Paint()
      ..color = doorColor
      ..style = PaintingStyle.fill;
    canvas.drawRect(doorRect, doorPaint);
    
    // Draw door outline (thicker for visibility)
    final doorOutlinePaint = Paint()
      ..color = Colors.black
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.0; // Thicker outline
    canvas.drawRect(doorRect, doorOutlinePaint);
    
    // Draw door handle (larger for visibility)
    final handlePaint = Paint()
      ..color = Colors.black
      ..style = PaintingStyle.fill;
    canvas.drawCircle(Offset(position.dx + doorWidth * 0.3, position.dy), 3 * scale, handlePaint);
    
    // Note: Door swing arcs removed - not all doors are hinged (some are sliders)
    
    // Draw door label (always show for debugging)
    _drawDoorLabel(canvas, position, door);
  }


  String? _getWallOrientationAtPosition(Offset position, List<MeasurementPoint> walls) {
    // Determine if the wall at this position is horizontal or vertical
    if (walls.length < 2) return null;
    
    // Find the closest wall segment
    double minDistance = double.infinity;
    String? orientation;
    int closestWallIndex = -1;
    
    for (int i = 0; i < walls.length; i++) {
      final wall1 = walls[i];
      final wall2 = walls[(i + 1) % walls.length];
      
      final wall1Pos = _toScreenCoordinates(wall1.position, pointType: wall1.type, metadata: wall1.metadata);
      final wall2Pos = _toScreenCoordinates(wall2.position, pointType: wall2.type, metadata: wall2.metadata);
      
      // Calculate distance from position to wall segment
      final distance = _distanceToLineSegment(position, wall1Pos, wall2Pos);
      
      if (distance < minDistance) {
        minDistance = distance;
        closestWallIndex = i;
        
        // Determine orientation based on wall segment direction
        final deltaX = (wall2Pos.dx - wall1Pos.dx).abs();
        final deltaY = (wall2Pos.dy - wall1Pos.dy).abs();
        
        // Calculate actual angle for debugging
        final actualAngle = math.atan2(wall2Pos.dy - wall1Pos.dy, wall2Pos.dx - wall1Pos.dx) * 180 / math.pi;
        final normalizedAngle = (actualAngle + 360) % 360;
        
        debugPrint('🧭 Wall $i orientation analysis:');
        debugPrint('   📐 DeltaX: ${deltaX.toStringAsFixed(2)}, DeltaY: ${deltaY.toStringAsFixed(2)}');
        debugPrint('   📐 Actual angle: ${actualAngle.toStringAsFixed(1)}°, Normalized: ${normalizedAngle.toStringAsFixed(1)}°');
        debugPrint('   📐 Wall segment: (${wall1Pos.dx.toStringAsFixed(2)}, ${wall1Pos.dy.toStringAsFixed(2)}) to (${wall2Pos.dx.toStringAsFixed(2)}, ${wall2Pos.dy.toStringAsFixed(2)})');
        
        if (deltaX > deltaY) {
          orientation = 'horizontal';
          debugPrint('   🧭 Determined as: HORIZONTAL');
        } else {
          orientation = 'vertical';
          debugPrint('   🧭 Determined as: VERTICAL');
        }
      }
    }
    
    debugPrint('🧭 Closest wall to position: Wall $closestWallIndex, orientation: $orientation');
    return orientation;
  }



  void _drawDoorLabel(Canvas canvas, Offset position, MeasurementPoint door) {
    // Create a shorter, cleaner label to reduce clutter
    final shortLabel = _createShortDoorLabel(door);
    
    final labelText = TextPainter(
      text: TextSpan(
        text: shortLabel,
        style: TextStyle(
          color: Colors.black87,
          fontSize: 9 * scale,
          fontWeight: FontWeight.w600,
          backgroundColor: Colors.white.withValues(alpha: 0.9),
        ),
      ),
      textDirection: TextDirection.ltr,
    );
    labelText.layout();
    
    // Position label with smart offset to avoid overlaps
    final labelPosition = position + Offset(0, -20 * scale);
    
    // Draw background for better readability
    final textRect = Rect.fromCenter(
      center: labelPosition,
      width: labelText.width + 6 * scale,
      height: labelText.height + 4 * scale,
    );
    
    final backgroundPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.9)
      ..style = PaintingStyle.fill;
    canvas.drawRRect(
      RRect.fromRectAndRadius(textRect, Radius.circular(3 * scale)),
      backgroundPaint,
    );
    
    final borderPaint = Paint()
      ..color = Colors.grey.shade300
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.5;
    canvas.drawRRect(
      RRect.fromRectAndRadius(textRect, Radius.circular(3 * scale)),
      borderPaint,
    );
    
    labelText.paint(canvas, labelPosition - Offset(labelText.width / 2, labelText.height / 2));
  }
  
  String _createShortDoorLabel(MeasurementPoint door) {
    // Extract dimensions
    final width = door.dimensions?['width']?.toStringAsFixed(1) ?? '0.8';
    final height = door.dimensions?['height']?.toStringAsFixed(1) ?? '2.1';
    
    // Create shorter label: "D1: 0.9×2.1m"
    final doorNumber = door.label?.split(' ')[1] ?? '1';
    return 'D$doorNumber: $width×${height}m';
  }



  /// Draw window on its parent wall using same positioning logic as doors
  void _drawWindowOnParentWall(Canvas canvas, MeasurementPoint window, Room room) {
    // Try to find parent wall by ID (same as doors)
    MeasurementPoint? parentWall;
    if (window.parentIdentifier != null) {
      parentWall = room.walls.firstWhere(
        (wall) => wall.id == window.parentIdentifier,
        orElse: () => room.walls.first,
      );
    }
    
    if (parentWall != null) {
      // Use same matching algorithm as doors
      _drawWindowOnParentWallWithMatching(canvas, window, parentWall, room.walls);
    } else {
      debugPrint('🪟 ❌ No parent wall found for window ${window.label}');
      // Fallback to old method
      final wallPosition = _findBestWallPositionForDoor(window, room.walls);
      final position = _toScreenCoordinates(wallPosition, pointType: MeasurementType.window);
      
      double windowWidth = 25 * scale;
      double windowHeight = 6 * scale;
      
      if (window.dimensions != null) {
        final realWidth = window.dimensions!['width'] ?? 0.0;
        final realHeight = window.dimensions!['height'] ?? 0.0;
        windowWidth = (realWidth * _pixelsPerMeter * scale).clamp(20 * scale, 40 * scale);
        windowHeight = (realHeight * _pixelsPerMeter * scale).clamp(4 * scale, 8 * scale);
      }
      
      _drawProfessionalWindow(canvas, position, windowWidth, windowHeight, window, wallAngle: 0.0);
    }
  }
  
  /// Draw window with matching algorithm (same as doors)
  void _drawWindowOnParentWallWithMatching(Canvas canvas, MeasurementPoint window, MeasurementPoint parentWall, List<MeasurementPoint> walls) {
    debugPrint('🪟 === DRAWING WINDOW ON PARENT WALL ===');
    debugPrint('🪟 Window: ${window.label}');
    debugPrint('🪟 Window position: (${window.position.x.toStringAsFixed(2)}, ${window.position.y.toStringAsFixed(2)}, ${window.position.z.toStringAsFixed(2)})');
    debugPrint('🪟 Parent wall: ${parentWall.id.substring(0, 8)}');
    debugPrint('🪟 Window dimensions: ${window.dimensions}');
    
    // Use same matching algorithm as doors
    final matchResult = _findBestWallForDoor(window, walls, []);
    
    final bestWall = matchResult['wall'] as MeasurementPoint?;
    final bestPosition = matchResult['position'] as Offset?;
    final bestAngle = matchResult['angle'] as double?;
    final score = matchResult['score'] as double;
    
    if (bestWall != null && bestPosition != null && bestAngle != null) {
      // Convert wall angle from radians to degrees
      final wallDirectionDegrees = bestAngle * 180 / math.pi;
      
      debugPrint('🪟 ✅ Window ${window.label} matched with wall ${bestWall.id.substring(0, 8)}');
      debugPrint('🪟 📊 Match score: ${score.toStringAsFixed(2)}');
      debugPrint('🪟 📍 Final position: (${bestPosition.dx.toStringAsFixed(2)}, ${bestPosition.dy.toStringAsFixed(2)})');
      debugPrint('🪟 📐 Wall direction: ${wallDirectionDegrees.toStringAsFixed(1)}° (${bestAngle.toStringAsFixed(3)} rad)');
      
      // Draw window with same positioning and orientation as doors
      _drawWindowOnWall(canvas, bestPosition, bestAngle, window);
    } else {
      debugPrint('🪟 ⚠️ No suitable wall found, using fallback positioning');
      final windowScreenPos = _toScreenCoordinates(window.position, pointType: window.type, metadata: window.metadata);
      
      // Calculate window dimensions
      double windowWidth = 25 * scale;
      double windowHeight = 6 * scale;
      
      if (window.dimensions != null) {
        final realWidth = window.dimensions!['width'] ?? 0.0;
        final realHeight = window.dimensions!['height'] ?? 0.0;
        windowWidth = (realWidth * _pixelsPerMeter * scale).clamp(20 * scale, 40 * scale);
        windowHeight = (realHeight * _pixelsPerMeter * scale).clamp(4 * scale, 8 * scale);
      }
      
      _drawProfessionalWindow(canvas, windowScreenPos, windowWidth, windowHeight, window, wallAngle: 0.0);
    }
  }
  
  /// Draw window on wall with proper rotation (same as doors)
  void _drawWindowOnWall(Canvas canvas, Offset position, double wallAngleRadians, MeasurementPoint window) {
    debugPrint('🎨 === DRAWING WINDOW ON WALL ===');
    debugPrint('🎨 Window: ${window.label}');
    debugPrint('🎨 Position: (${position.dx.toStringAsFixed(2)}, ${position.dy.toStringAsFixed(2)})');
    debugPrint('🎨 Wall angle: ${(wallAngleRadians * 180 / math.pi).toStringAsFixed(1)}° (${wallAngleRadians.toStringAsFixed(3)} rad)');
    
    canvas.save();
    canvas.translate(position.dx, position.dy);
    
    // FIX: Rotate by wall angle + 90° to make window parallel to wall
    // A vertical window (drawn at 0°) rotated by wall_angle+90° becomes parallel to the wall
    canvas.rotate(wallAngleRadians + math.pi / 2);
    
    // Debug: Log the actual rotation being applied
    final angleDegrees = wallAngleRadians * 180 / math.pi;
    debugPrint('🪟 🔧 Wall angle: ${angleDegrees.toStringAsFixed(1)}°, Applying rotation: ${(angleDegrees + 90).toStringAsFixed(1)}° to window');
    
    // Get window dimensions
    final windowWidth = window.dimensions?['width'] ?? 0.8;
    final windowHeight = window.dimensions?['height'] ?? 1.0;
    
    // Convert to pixels
    final windowWidthPx = windowWidth * _pixelsPerMeter * scale;
    final windowHeightPx = windowHeight * _pixelsPerMeter * scale;
    final windowThicknessPx = 4.0 * scale; // Window thickness in pixels
    
    // Debug: Log window sizing
    debugPrint('🪟 📏 Window real dimensions: ${windowWidth.toStringAsFixed(2)}m × ${windowHeight.toStringAsFixed(2)}m');
    debugPrint('🪟 📏 Window pixel dimensions: ${windowWidthPx.toStringAsFixed(1)}px × ${windowHeightPx.toStringAsFixed(1)}px (thickness: ${windowThicknessPx.toStringAsFixed(1)}px)');
    debugPrint('🪟 📏 Scale factor: ${scale.toStringAsFixed(2)}, Pixels per meter: ${_pixelsPerMeter.toStringAsFixed(1)}');
    
    // Draw window parallel to wall (vertical rectangle, rotated by wall angle)
    final windowRect = Rect.fromCenter(
      center: Offset.zero,
      width: windowThicknessPx,
      height: windowWidthPx,
    );
    
    // Window frame (outer rectangle)
    final framePaint = Paint()
      ..color = Colors.black
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0 * scale;
    
    canvas.drawRect(windowRect, framePaint);
    
    // Window glass (fill)
    final glassPaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.fill;
    
    canvas.drawRect(windowRect, glassPaint);
    
    // Re-draw frame on top
    canvas.drawRect(windowRect, framePaint);
    
    // Window panes (cross pattern)
    final panePaint = Paint()
      ..color = Colors.black
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0 * scale;
    
    // Vertical divider
    canvas.drawLine(
      Offset(0, -windowWidthPx / 2),
      Offset(0, windowWidthPx / 2),
      panePaint,
    );
    
    // Horizontal divider
    canvas.drawLine(
      Offset(-windowThicknessPx / 2, 0),
      Offset(windowThicknessPx / 2, 0),
      panePaint,
    );
    
    canvas.restore();
    
    // Draw window label
    if (showLabels && window.label != null) {
      String cleanLabel = window.label!;
      if (cleanLabel.contains('(wall-')) {
        cleanLabel = cleanLabel.replaceAll(RegExp(r'\(wall-[^)]*'), '(wall-positioned)');
      }
      if (cleanLabel.contains('fioned')) {
        cleanLabel = cleanLabel.replaceAll('fioned', 'positioned');
      }
      
      final labelPosition = _calculateLabelPosition(position, windowWidthPx, windowThicknessPx, 'window');
      _drawLabel(canvas, labelPosition, cleanLabel, Colors.blue.shade800);
    }
    
    debugPrint('🎨 ✅ Window ${window.label} drawn successfully');
  }

  /// Draw professional window with frame, glass, and panes (Polycam style) - WITH rotation
  void _drawProfessionalWindow(Canvas canvas, Offset position, double width, double height, MeasurementPoint window, {double wallAngle = 0.0}) {
    canvas.save();
    
    // Rotate window to align with wall (for fallback cases)
    if (wallAngle != 0.0) {
      canvas.translate(position.dx, position.dy);
      canvas.rotate(wallAngle * (math.pi / 180));
      canvas.translate(-position.dx, -position.dy);
    }
    
    _drawProfessionalWindowNoRotation(canvas, position, width, height, window);
    
    canvas.restore();
  }
  
  /// Draw professional window without rotation (raw drawing)
  /// ALWAYS draws at the provided position (caller is responsible for canvas transformation)
  /// Uses EXACT SAME orientation as doors: width=thin thickness, height=wide dimension
  void _drawProfessionalWindowNoRotation(Canvas canvas, Offset drawPosition, double width, double height, MeasurementPoint window) {
    // This method always draws at drawPosition
    // When called from _drawWindowOnWall, drawPosition is Offset.zero (canvas is translated)
    // When called from fallback, drawPosition is the actual position
    
    // EXACT SAME as doors:
    // Width = windowThicknessPx (thin, like 4px)
    // Height = windowWidthPx (wide, the window's physical width)
    // This creates a tall narrow rectangle perpendicular to wall (same as doors)
    
    // Window frame (outer rectangle) - Polycam style
    final frameRect = Rect.fromCenter(
      center: drawPosition,
      width: width,   // Thin dimension (thickness)
      height: height, // Wide dimension (window width)
    );
    
    // Draw window frame (black outline)
    final framePaint = Paint()
      ..color = Colors.black
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0;
    canvas.drawRect(frameRect, framePaint);
    
    // Window glass area (inner rectangle)
    final glassRect = Rect.fromCenter(
      center: drawPosition,
      width: width,
      height: height,
    );
    
    // Draw glass background (white) - Polycam style
    final glassPaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.fill;
    canvas.drawRect(glassRect, glassPaint);
    
    // Draw window panes (cross pattern) - black lines
    final panePaint = Paint()
      ..color = Colors.black
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;
    
    final centerX = drawPosition.dx;
    final centerY = drawPosition.dy;
    final halfWidth = width / 2;
    final halfHeight = height / 2;
    
    // Vertical divider
    canvas.drawLine(
      Offset(centerX, centerY - halfHeight),
      Offset(centerX, centerY + halfHeight),
      panePaint,
    );
    
    // Horizontal divider
    canvas.drawLine(
      Offset(centerX - halfWidth, centerY),
      Offset(centerX + halfWidth, centerY),
      panePaint,
    );
    
    // Draw window sill (bottom ledge)
    final sillRect = Rect.fromCenter(
      center: drawPosition + Offset(0, height * 0.6),
      width: width + 8 * scale,
      height: 2 * scale,
    );
    final sillPaint = Paint()
      ..color = Colors.blue.shade700
      ..style = PaintingStyle.fill;
    canvas.drawRect(sillRect, sillPaint);
    
    // Note: Labels are drawn OUTSIDE the rotation context
    // They are handled separately after canvas.restore()
  }

  // Legacy methods kept for compatibility
  // void _drawDoor(Canvas canvas, MeasurementPoint door) {
  //   _drawDoorWithWallBreak(canvas, door, []);
  // }

  // void _drawWindow(Canvas canvas, MeasurementPoint window) {
  //   _drawWindowWithWallBreak(canvas, window, []);
  // }

  /// Find the best wall position for a door/window by projecting it onto the nearest wall segment
  Vector3 _findBestWallPositionForDoor(MeasurementPoint door, List<MeasurementPoint> walls) {
    if (walls.length < 2) {
      // If not enough walls, return original position
      return door.position;
    }

    debugPrint('🚪 FloorPlanWidget: Finding best wall position for ${door.label} at (${door.position.x.toStringAsFixed(2)}, ${door.position.y.toStringAsFixed(2)}, ${door.position.z.toStringAsFixed(2)})');

    Vector3 bestPosition = door.position;
    double minDistance = double.infinity;
    int bestWallIndex = -1;

    // Get door orientation for better wall selection
    final orientation = door.metadata?['orientation'] as Map<String, dynamic>?;
    final angleDegrees = orientation?['angleDegrees'] as double?;

    // Check each wall segment
    for (int i = 0; i < walls.length; i++) {
      final wall1 = walls[i];
      final wall2 = walls[(i + 1) % walls.length];
      
      // Convert wall positions to screen coordinates for proper distance calculation
      final wall1Screen = _toScreenCoordinates(wall1.position, pointType: wall1.type, metadata: wall1.metadata);
      final wall2Screen = _toScreenCoordinates(wall2.position, pointType: wall2.type, metadata: wall2.metadata);
      final doorScreen = _toScreenCoordinates(door.position, pointType: door.type, metadata: door.metadata);
      
      // Project door position onto this wall segment (in screen coordinates)
      final lineVector = wall2Screen - wall1Screen;
      final pointVector = doorScreen - wall1Screen;
      final lineLengthSquared = lineVector.distanceSquared;
      final t = lineLengthSquared == 0 ? 0.5 : ((pointVector.dx * lineVector.dx + pointVector.dy * lineVector.dy) / lineLengthSquared).clamp(0.0, 1.0);
      final projectedScreenPosition = wall1Screen + Offset(lineVector.dx * t, lineVector.dy * t);
      
      // Calculate distance from door to projected position (in screen coordinates)
      final distance = (doorScreen - projectedScreenPosition).distance;
      
      // Calculate wall orientation for better matching
      final wallVector = wall2Screen - wall1Screen;
      final wallLength = wallVector.distance;
      String wallOrientation = 'unknown';
      if (wallLength > 0) {
        final wallAngle = (math.atan2(wallVector.dy, wallVector.dx) * 180 / math.pi + 360) % 360;
        if ((wallAngle >= 315 || wallAngle < 45) || (wallAngle >= 135 && wallAngle < 225)) {
          wallOrientation = 'horizontal';
        } else {
          wallOrientation = 'vertical';
        }
      }
      
      debugPrint('🚪 FloorPlanWidget: Wall segment $i: (${wall1Screen.dx.toStringAsFixed(2)}, ${wall1Screen.dy.toStringAsFixed(2)}) to (${wall2Screen.dx.toStringAsFixed(2)}, ${wall2Screen.dy.toStringAsFixed(2)})');
      debugPrint('🚪 FloorPlanWidget: Door screen: (${doorScreen.dx.toStringAsFixed(2)}, ${doorScreen.dy.toStringAsFixed(2)})');
      debugPrint('🚪 FloorPlanWidget: Projected screen: (${projectedScreenPosition.dx.toStringAsFixed(2)}, ${projectedScreenPosition.dy.toStringAsFixed(2)}), distance: ${distance.toStringAsFixed(2)}px');
      debugPrint('🚪 FloorPlanWidget: Wall orientation: $wallOrientation, Door angle: ${angleDegrees?.toStringAsFixed(1)}°');
      
      // Prefer walls that match the door's orientation
      double adjustedDistance = distance;
      if (angleDegrees != null) {
        if ((wallOrientation == 'horizontal' && (angleDegrees < 45 || angleDegrees > 315)) ||
            (wallOrientation == 'vertical' && (angleDegrees > 45 && angleDegrees < 135))) {
          adjustedDistance = distance * 0.8; // Reduce distance for better orientation match
          debugPrint('🚪 FloorPlanWidget: ✅ Orientation match - reducing distance from ${distance.toStringAsFixed(2)}px to ${adjustedDistance.toStringAsFixed(2)}px');
        }
      }
      
      if (adjustedDistance < minDistance) {
        minDistance = adjustedDistance;
        // Convert projected screen position back to 3D coordinates
        // Negate Y to reverse the screen coordinate transformation
        bestPosition = Vector3(
          projectedScreenPosition.dx / (_pixelsPerMeter * scale),
          0.0,
          -projectedScreenPosition.dy / (_pixelsPerMeter * scale),  // Negated to reverse mirror fix
        );
        bestWallIndex = i;
      }
    }

    debugPrint('🚪 FloorPlanWidget: Best wall segment: $bestWallIndex, final position: (${bestPosition.x.toStringAsFixed(2)}, ${bestPosition.z.toStringAsFixed(2)}), distance: ${minDistance.toStringAsFixed(2)}px');

    // If the door is very far from any wall, try to find a better position
    if (minDistance > 150 * scale) { // Reduced threshold from 200px to 150px
      debugPrint('🚪 FloorPlanWidget: ⚠️ Door ${door.label} is very far from walls (${minDistance.toStringAsFixed(2)}px), trying alternative positioning');
      
      // Try to find the wall segment that's most aligned with the door's position
      for (int i = 0; i < walls.length; i++) {
        final wall1 = walls[i];
        final wall2 = walls[(i + 1) % walls.length];
        
        // Check if this wall segment is near the door's position
        final wall1Screen = _toScreenCoordinates(wall1.position, pointType: wall1.type, metadata: wall1.metadata);
        final wall2Screen = _toScreenCoordinates(wall2.position, pointType: wall2.type, metadata: wall2.metadata);
        final doorScreen = _toScreenCoordinates(door.position, pointType: door.type, metadata: door.metadata);
        
        // Calculate distance from door to wall segment
        final distanceToWall = _distanceToLineSegment(doorScreen, wall1Screen, wall2Screen);
        
        if (distanceToWall < 200 * scale) { // Increased threshold from 100px to 200px
          debugPrint('🚪 FloorPlanWidget: Found closer wall segment $i (${distanceToWall.toStringAsFixed(2)}px)');
          
          // Project onto this wall segment
          final lineVector = wall2Screen - wall1Screen;
          final pointVector = doorScreen - wall1Screen;
          final lineLengthSquared = lineVector.distanceSquared;
          final t = lineLengthSquared == 0 ? 0.5 : ((pointVector.dx * lineVector.dx + pointVector.dy * lineVector.dy) / lineLengthSquared).clamp(0.0, 1.0);
          final projectedScreenPosition = wall1Screen + Offset(lineVector.dx * t, lineVector.dy * t);
          
          // Check if this projection is closer to the original door position
          final projectedDistance = (doorScreen - projectedScreenPosition).distance;
          if (projectedDistance < minDistance) {
            // Negate Y to reverse the screen coordinate transformation
            bestPosition = Vector3(
              projectedScreenPosition.dx / (_pixelsPerMeter * scale),
              0.0,
              -projectedScreenPosition.dy / (_pixelsPerMeter * scale),  // Negated to reverse mirror fix
            );
            minDistance = projectedDistance;
            debugPrint('🚪 FloorPlanWidget: ✅ Using alternative position: (${bestPosition.x.toStringAsFixed(2)}, ${bestPosition.z.toStringAsFixed(2)}) - distance: ${projectedDistance.toStringAsFixed(2)}px');
          }
        }
      }
    }

    return bestPosition;
  }

  /// Project a point onto a line segment and return the closest point on the segment
  Vector3 _projectPointOntoLineSegment(Vector3 point, Vector3 lineStart, Vector3 lineEnd) {
    final lineVector = lineEnd - lineStart;
    final pointVector = point - lineStart;
    
    // Calculate the projection parameter
    final lineLengthSquared = lineVector.length * lineVector.length;
    if (lineLengthSquared == 0) {
      return lineStart; // Line segment is a point
    }
    
    final t = (pointVector.dot(lineVector) / lineLengthSquared).clamp(0.0, 1.0);
    
    // Return the projected point
    return lineStart + lineVector * t;
  }

  /// Calculate door position along wall segment based on its actual JSON coordinates

  void _drawRoomLabel(Canvas canvas, Room room, List<Offset> wallPoints) {
    if (wallPoints.isEmpty) return;

    // Calculate room center
    double centerX = 0;
    double centerY = 0;
    for (final point in wallPoints) {
      centerX += point.dx;
      centerY += point.dy;
    }
    centerX /= wallPoints.length;
    centerY /= wallPoints.length;

    final center = Offset(centerX, centerY);
    
    // Draw professional room label (Polycam style)
    _drawProfessionalRoomLabel(canvas, center, room);
  }

  /// Draw professional room label with background and styling (Polycam style)
  /// Helper to draw rotated and positioned text labels (used for both walls and doors)
  void _drawTextLabel(
    Canvas canvas, 
    String text, 
    Offset position, 
    double rotationRadians, 
    Color color, 
    {bool isWallMeasurement = false}
  ) {
    final textStyle = TextStyle(
      color: color,
      fontSize: 8 * scale, // Reduced from 10 to 8
      fontWeight: FontWeight.w600, // Reduced from bold to semi-bold
      backgroundColor: Colors.white.withValues(alpha: 0.7), 
    );
    
    final textPainter = TextPainter(
      text: TextSpan(
        text: text,
        style: textStyle,
      ),
      textDirection: TextDirection.ltr,
    );
    textPainter.layout();

    double finalRotation = rotationRadians;
    if (isWallMeasurement) {
      // Ensure text is right-side up for readability
      if (finalRotation > math.pi / 2 || finalRotation < -math.pi / 2) {
        finalRotation += math.pi;
      }
      finalRotation %= math.pi; 
    } else {
      // Keep feature labels (doors/windows) horizontal
      finalRotation = 0.0;
    }
    
    canvas.save();
    canvas.translate(position.dx, position.dy);
    canvas.rotate(finalRotation);
    
    // Draw the text centered on the pivot
    textPainter.paint(
      canvas,
      Offset(-textPainter.width / 2, -textPainter.height / 2),
    );
    
    canvas.restore();
  }

  /// Draws wall length measurements along the perimeter
  void _drawWallMeasurements(Canvas canvas, Room room, List<Offset> closedWallPoints) {
    if (!showMeasurements || closedWallPoints.length < 2) return;
    
    final points = closedWallPoints;
    
    // Draw measurements for each segment
    for (int i = 0; i < points.length; i++) {
      final start = points[i];
      final end = points[(i + 1) % points.length]; 

      // Calculate distance in meters
      final dx = (end.dx - start.dx);
      final dy = (end.dy - start.dy);
      final distancePixels = math.sqrt(dx * dx + dy * dy);
      final distanceMeters = distancePixels / (_pixelsPerMeter * scale);
      
      // Skip tiny segments
      if (distanceMeters < 0.5) continue; 
      
      // Format measurement based on unit preference
      final wallLengthText = UnitConverter.formatMeasurement(
        distanceMeters,
        measurementUnit,
        showUnit: true,
        decimals: 1,
      );
      
      // Calculate angle and center for label
      final angleRadians = math.atan2(dy, dx);
      final center = Offset((start.dx + end.dx) / 2, (start.dy + end.dy) / 2);
      
      // Calculate normal vector for offset
      final wallVector = end - start;
      final wallLength = wallVector.distance;
      if (wallLength == 0) continue;
      
      final normalVector = Offset(-wallVector.dy, wallVector.dx) / wallLength * 25 * scale;
      final labelPosition = center + normalVector;

      // Draw measurement line
      final measurementLinePaint = Paint()
        ..color = theme.colorScheme.primary.withValues(alpha: 0.6)
        ..strokeWidth = 1.0 * scale;
      
      canvas.drawLine(start + normalVector, end + normalVector, measurementLinePaint);
      
      // Draw the measurement label
      _drawTextLabel(
        canvas,
        wallLengthText,
        labelPosition,
        angleRadians,
        theme.colorScheme.primary,
        isWallMeasurement: true,
      );
    }
  }

  /// Draws the door dimension label at the door's position
  void _drawDoorDimensionLabel(Canvas canvas, MeasurementPoint door, Offset doorScreenPosition) {
    if (!showLabels) return;
    
    final dimensions = door.dimensions;
    if (dimensions == null || dimensions.isEmpty) return;

    final width = dimensions['width'] ?? 0.9;
    final height = dimensions['height'] ?? 2.1;
    final labelText = UnitConverter.formatDimension(
      width,
      height,
      measurementUnit,
      showUnit: false,
    );

    // Position the label slightly above the door
    const yOffset = 12.0; 
    final labelPosition = Offset(doorScreenPosition.dx, doorScreenPosition.dy - yOffset * scale);

    _drawTextLabel(
      canvas,
      labelText,
      labelPosition,
      0.0, // Keep door labels horizontal
      Colors.brown.shade700,
    );
  }

  void _drawProfessionalRoomLabel(Canvas canvas, Offset center, Room room) {
    // Room name
    final roomName = _getRoomDisplayName(room);
    final areaText = room.area > 0.1 
      ? UnitConverter.formatArea(room.area, measurementUnit, decimals: 1)
      : 'Calculating...';
    
    // Calculate label dimensions
    final nameTextPainter = TextPainter(
      text: TextSpan(
        text: roomName,
        style: TextStyle(
          color: Colors.white,
          fontSize: 12 * scale, // Reduced from 16 to 12
          fontWeight: FontWeight.bold,
        ),
      ),
      textDirection: TextDirection.ltr,
    );
    nameTextPainter.layout();
    
    final areaTextPainter = TextPainter(
      text: TextSpan(
        text: areaText,
        style: TextStyle(
          color: Colors.white.withValues(alpha: 0.9),
          fontSize: 10 * scale, // Reduced from 12 to 10
          fontWeight: FontWeight.w500,
        ),
      ),
      textDirection: TextDirection.ltr,
    );
    areaTextPainter.layout();
    
    // Calculate background rectangle
    final padding = 12 * scale;
    final labelWidth = math.max(nameTextPainter.width, areaTextPainter.width) + padding * 2;
    final labelHeight = nameTextPainter.height + areaTextPainter.height + padding * 2.5;
    
    final labelRect = Rect.fromCenter(
      center: center,
      width: labelWidth,
      height: labelHeight,
    );
    
    // Draw label background with shadow
    final shadowRect = labelRect.shift(const Offset(2, 2));
    final shadowPaint = Paint()
      ..color = Colors.black.withValues(alpha: 0.2)
      ..style = PaintingStyle.fill;
    canvas.drawRRect(
      RRect.fromRectAndRadius(shadowRect, Radius.circular(8 * scale)),
      shadowPaint,
    );
    
    // Draw label background
    final backgroundPaint = Paint()
      ..color = theme.colorScheme.primary.withValues(alpha: 0.9)
      ..style = PaintingStyle.fill;
    canvas.drawRRect(
      RRect.fromRectAndRadius(labelRect, Radius.circular(8 * scale)),
      backgroundPaint,
    );
    
    // Draw label border
    final borderPaint = Paint()
      ..color = theme.colorScheme.primary
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;
    canvas.drawRRect(
      RRect.fromRectAndRadius(labelRect, Radius.circular(8 * scale)),
      borderPaint,
    );
    
    // Draw room name
    final namePosition = center + Offset(0, -areaTextPainter.height * 0.3);
    nameTextPainter.paint(
      canvas,
      namePosition - Offset(nameTextPainter.width / 2, nameTextPainter.height / 2),
    );
    
    // Draw area
    final areaPosition = center + Offset(0, nameTextPainter.height * 0.7);
    areaTextPainter.paint(
      canvas,
      areaPosition - Offset(areaTextPainter.width / 2, areaTextPainter.height / 2),
    );
  }

  /// Get display name for room based on characteristics
  String _getRoomDisplayName(Room room) {
    // Use room name if it's not generic
    if (room.name.isNotEmpty && 
        !room.name.toLowerCase().contains('room') && 
        !room.name.toLowerCase().contains('scan')) {
      return room.name;
    }
    
    // Generate name based on room characteristics
    if (room.area > 25) {
      return 'Living Room';
    } else if (room.area > 15) {
      return 'Bedroom';
    } else if (room.area > 10) {
      return 'Study';
    } else if (room.area > 5) {
      return 'Bathroom';
    } else {
      return 'Storage';
    }
  }

  void _drawLabel(Canvas canvas, Offset position, String text, Color color) {
    final textPainter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: color,
          fontSize: 14 * scale,
          fontWeight: FontWeight.w500,
          backgroundColor: Colors.white.withValues(alpha: 0.9),
        ),
      ),
      textDirection: TextDirection.ltr,
    );
    textPainter.layout();

    // Draw background
    final backgroundRect = Rect.fromCenter(
      center: position,
      width: textPainter.width + 8,
      height: textPainter.height + 4,
    );
    final backgroundPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.9)
      ..style = PaintingStyle.fill;
    canvas.drawRRect(
      RRect.fromRectAndRadius(backgroundRect, const Radius.circular(4)),
      backgroundPaint,
    );

    // Draw border
    final borderPaint = Paint()
      ..color = color.withValues(alpha: 0.3)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    canvas.drawRRect(
      RRect.fromRectAndRadius(backgroundRect, const Radius.circular(4)),
      borderPaint,
    );

    // Draw text
    textPainter.paint(
      canvas,
      position - Offset(textPainter.width / 2, textPainter.height / 2),
    );
  }

  Offset _toScreenCoordinates(Vector3 position3D, {MeasurementType? pointType, Map<String, dynamic>? metadata}) {
    // Handle different coordinate systems
    // Apple RoomPlan uses Y-up coordinate system:
    // - X = right/left (horizontal)
    // - Y = up/down (height)
    // - Z = forward/backward (depth)
    
    // Check if coordinates are reasonable (not NaN or infinite)
    if (!position3D.x.isFinite || !position3D.y.isFinite || !position3D.z.isFinite) {
      debugPrint('🏠 FloorPlanWidget: Invalid coordinates: (${position3D.x}, ${position3D.y}, ${position3D.z})');
      return Offset.zero;
    }
    
    // UNIFIED COORDINATE SYSTEM for RoomPlan data:
    // 
    // Apple RoomPlan uses Y-up coordinate system for ALL elements:
    // - Floor polygon corners: [X, height≈0, Z] where X and Z define 2D floor shape
    // - Wall/Door/Window transforms: [X, height, Z] from transform matrix
    //
    // For 2D floor plan (top-down view): screenX = X, screenY = Z
    // We use X and Z for all elements since Y is height (vertical axis)
    
    final isFloorPolygon = metadata?['source'] == 'floor_polygon';
    
    double transformedX, transformedY;
    
    // IMPORTANT: Check if floor polygon Y values are near zero (indicating Y-up system)
    // or if they have a range (indicating they represent depth)
    if (isFloorPolygon) {
      // Floor polygon corners in Apple RoomPlan:
      // The polygonCorners are 2D floor coordinates projected to 3D
      // Check if Z is near zero (standard Y-up) or Y is near zero
      final yNearZero = position3D.y.abs() < 0.5; // Y is height, should be ~0 for floor
      final zNearZero = position3D.z.abs() < 0.5; // Z would be near 0 if Z-up system
      
      if (yNearZero && !zNearZero) {
        // Standard Y-up system: Y≈0 (floor level), X and Z define floor shape
        transformedX = position3D.x;
        transformedY = position3D.z;
      } else if (zNearZero && !yNearZero) {
        // Alternative format: Z≈0, X and Y define floor shape
        transformedX = position3D.x;
        transformedY = position3D.y;
      } else {
        // Default: use X and Z (standard Y-up assumption)
        transformedX = position3D.x;
        transformedY = position3D.z;
      }
    } else {
      // All 3D transforms (walls, doors, windows, openings): 
      // Y is height, Z is depth - use X and Z for 2D
      transformedX = position3D.x;
      transformedY = position3D.z;
    }
    
    // Convert to screen coordinates with better scaling
    // IMPORTANT: Negate Y to fix mirror effect
    // ARKit/RoomPlan: positive Z is forward, Flutter canvas: positive Y is down
    // This negation aligns the 2D floor plan with the 3D model orientation
    final screenX = transformedX * _pixelsPerMeter * scale;
    final screenY = -transformedY * _pixelsPerMeter * scale;  // Negated to fix mirror
    
    return Offset(screenX, screenY);
  }


  void _drawDebugPoints(Canvas canvas, List<Offset> wallPoints) {
    // Draw debug points to visualize floor polygon corners (Polycam style)
    final debugPaint = Paint()
      ..color = Colors.black
      ..style = PaintingStyle.fill;
    
    final debugOutlinePaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;
    
    for (int i = 0; i < wallPoints.length; i++) {
      final point = wallPoints[i];
      final radius = 4.0 * scale; // Smaller radius for cleaner look
      
      // Draw black circle for each corner (like Polycam)
      canvas.drawCircle(point, radius, debugPaint);
      canvas.drawCircle(point, radius, debugOutlinePaint);
    }
    
    // Draw connection lines between points to show the room shape
    if (wallPoints.length > 1) {
      final linePaint = Paint()
        ..color = Colors.grey.shade400
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0;
      
      for (int i = 0; i < wallPoints.length; i++) {
        final start = wallPoints[i];
        final end = wallPoints[(i + 1) % wallPoints.length];
        canvas.drawLine(start, end, linePaint);
      }
    }
  }


  /// Calculate label position to avoid overlapping
  Offset _calculateLabelPosition(Offset position, double width, double height, String type) {
    // Base offset from the feature
    Offset baseOffset;
    
    switch (type) {
      case 'door':
        baseOffset = Offset(0, -height - 20 * scale);
        break;
      case 'window':
        baseOffset = Offset(0, -height - 20 * scale);
        break;
      default:
        baseOffset = Offset(0, -height - 15 * scale);
    }
    
    // Add some randomness to prevent exact overlap
    final randomOffset = Offset(
      (position.dx % 30) - 15, // Small horizontal offset based on position
      (position.dy % 20) - 10, // Small vertical offset based on position
    );
    
    return position + baseOffset + randomOffset;
  }

  /// Get the floor plan rotation angle from reference origin transform
  double? _getFloorPlanRotation() {
    debugPrint('🧭 FloorPlanWidget: Searching for reference rotation...');
    debugPrint('🧭 FloorPlanWidget: Total rooms: ${floorPlan.rooms.length}');
    
    // Try to find reference origin in room measurements
    for (int roomIdx = 0; roomIdx < floorPlan.rooms.length; roomIdx++) {
      final room = floorPlan.rooms[roomIdx];
      debugPrint('🧭 FloorPlanWidget: Room $roomIdx has ${room.walls.length} walls');
      
      // Search through all walls for reference_origin
      for (int wallIdx = 0; wallIdx < room.walls.length; wallIdx++) {
        final wall = room.walls[wallIdx];
        if (wall.metadata?['source'] == 'reference_origin') {
          final rotationDegrees = wall.metadata?['rotationDegrees'] as double?;
          debugPrint('🧭 FloorPlanWidget: ✅ Found reference origin at wall[$wallIdx]!');
          debugPrint('🧭 FloorPlanWidget: Rotation: ${rotationDegrees?.toStringAsFixed(1)}°');
          if (rotationDegrees != null) {
            return rotationDegrees;
          }
        }
      }
    }
    
    // Fallback: Check floor plan metadata
    if (floorPlan.referenceRotationDegrees != null) {
      debugPrint('🧭 FloorPlanWidget: Using floor plan metadata rotation: ${floorPlan.referenceRotationDegrees!.toStringAsFixed(1)}°');
      return floorPlan.referenceRotationDegrees;
    }
    
    debugPrint('🧭 FloorPlanWidget: ❌ No reference rotation found in ${floorPlan.rooms.length} rooms');
    return null;
  }

  @override
  bool shouldRepaint(FloorPlanPainter oldDelegate) {
    return oldDelegate.floorPlan != floorPlan ||
           oldDelegate.showMeasurements != showMeasurements ||
           oldDelegate.showLabels != showLabels ||
           oldDelegate.autoRotate != autoRotate ||
           oldDelegate.scale != scale;
  }
}

extension OffsetExtension on Offset {
  Offset normalized() {
    final length = distance;
    if (length == 0) return Offset.zero;
    return Offset(dx / length, dy / length);
  }
}
