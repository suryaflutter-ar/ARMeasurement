import 'dart:math' as math;
import 'package:flutter/material.dart';

import 'floor_plan_data.dart';
import 'floor_plan_theme.dart';
import '../../utils/unit_converter.dart';

/// Production-ready Polycam-style floor plan painter
class FloorPlanPainter extends CustomPainter {
  final FloorPlanData floorPlan;
  final FloorPlanTheme theme;
  final double scale;
  final Offset offset;
  final bool showMeasurements;
  final bool showLabels;
  final bool showGrid;
  final String? selectedRoomId;
  final String? selectedFeatureId;
  final double rotationDegrees;
  final MeasurementUnit measurementUnit;

  // Cached paints for performance
  late final Paint _exteriorWallPaint;
  late final Paint _interiorWallPaint;
  late final Paint _wallFillPaint;
  late final Paint _floorPaint;
  late final Paint _floorBorderPaint;
  late final Paint _measurementLinePaint;
  late final Paint _gridPaint;
  late final Paint _shadowPaint;

  // Scale factor: pixels per meter
  static const double _basePixelsPerMeter = 100.0;

  FloorPlanPainter({
    required this.floorPlan,
    this.theme = FloorPlanTheme.light,
    this.scale = 1.0,
    this.offset = Offset.zero,
    this.showMeasurements = true,
    this.showLabels = true,
    this.showGrid = false,
    this.selectedRoomId,
    this.selectedFeatureId,
    this.rotationDegrees = 0,
    this.measurementUnit = MeasurementUnit.metric,
  }) {
    _initPaints();
  }

  void _initPaints() {
    // Note: stroke widths don't use 'scale' because canvas transform handles scaling
    _exteriorWallPaint = Paint()
      ..color = theme.exteriorWallColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = theme.exteriorWallThickness
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    _interiorWallPaint = Paint()
      ..color = theme.interiorWallColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = theme.interiorWallThickness
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    _wallFillPaint = Paint()
      ..color = theme.wallFillColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = (theme.exteriorWallThickness + 4)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    _floorPaint = Paint()
      ..color = theme.floorColor
      ..style = PaintingStyle.fill;

    _floorBorderPaint = Paint()
      ..color = theme.floorBorderColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = theme.floorBorderWidth;

    _measurementLinePaint = Paint()
      ..color = theme.measurementLineColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = theme.measurementLineWidth;

    _gridPaint = Paint()
      ..color = theme.floorBorderColor.withOpacity(0.3)
      ..style = PaintingStyle.stroke
      ..strokeWidth = theme.gridLineWidth;

    _shadowPaint = Paint()
      ..color = theme.shadowColor
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, theme.shadowBlur);
  }

  // Note: _basePixelsPerMeter is used everywhere since canvas transform handles zoom scaling

  @override
  void paint(Canvas canvas, Size size) {
    // Save canvas state
    canvas.save();

    // Apply transformation to center and scale the floor plan
    _applyTransformation(canvas, size);

    // Draw background grid if enabled
    if (showGrid) {
      _drawGrid(canvas, size);
    }

    // Draw floor plan layers in order
    for (final room in floorPlan.rooms) {
      // 1. Draw floor shadow (optional)
      if (theme.enableShadows) {
        _drawFloorShadow(canvas, room);
      }

      // 2. Draw floor fill
      _drawFloorFill(canvas, room);
    }

    // 3. Draw all walls (exterior first, then interior)
    _drawAllWalls(canvas);

    // 4. Draw features (doors, windows, openings)
    for (final room in floorPlan.rooms) {
      _drawDoors(canvas, room);
      _drawWindows(canvas, room);
      _drawOpenings(canvas, room);
    }

    // 4.5 Draw feature labels if enabled
    if (theme.showFeatureLabels && showLabels) {
      for (final room in floorPlan.rooms) {
        _drawFeatureLabels(canvas, room);
      }
    }

    // 5. Draw measurements
    if (showMeasurements) {
      _drawAllMeasurements(canvas);
    }

    // Restore canvas state
    canvas.restore();
  }

  void _applyTransformation(Canvas canvas, Size size) {
    // Get floor plan bounds
    final bounds = floorPlan.bounds;
    if (bounds.isEmpty) return;

    // Calculate the scale to fit the floor plan in the view with padding
    final padding = theme.viewPadding;
    final availableWidth = size.width - padding * 2;
    final availableHeight = size.height - padding * 2;

    // Use base pixels per meter for sizing (not scaled)
    final floorPlanWidth = bounds.width * _basePixelsPerMeter;
    final floorPlanHeight = bounds.height * _basePixelsPerMeter;

    final fitScale = math.min(
      availableWidth / floorPlanWidth,
      availableHeight / floorPlanHeight,
    ).clamp(0.1, 10.0);

    // Calculate center offset
    final centerX = size.width / 2;
    final centerY = size.height / 2;
    final floorPlanCenterX = (bounds.left + bounds.right) / 2 * _basePixelsPerMeter;
    final floorPlanCenterY = (bounds.top + bounds.bottom) / 2 * _basePixelsPerMeter;

    // Apply transformations:
    // 1. Move to center of view + user offset (for panning)
    canvas.translate(centerX + offset.dx, centerY + offset.dy);
    
    // 2. Apply both fit scale and user zoom scale
    final totalScale = fitScale * scale;
    canvas.scale(totalScale, totalScale);
    
    // 3. Apply rotation if specified
    if (rotationDegrees != 0) {
      canvas.rotate(rotationDegrees * math.pi / 180);
    }
    
    // 4. Center on floor plan
    canvas.translate(-floorPlanCenterX, -floorPlanCenterY);
  }

  void _drawGrid(Canvas canvas, Size size) {
    final bounds = floorPlan.bounds;
    if (bounds.isEmpty) return;

    // Draw 1-meter grid
    final gridSpacing = _basePixelsPerMeter;
    final startX = (bounds.left * _basePixelsPerMeter / gridSpacing).floor() * gridSpacing;
    final endX = (bounds.right * _basePixelsPerMeter / gridSpacing).ceil() * gridSpacing;
    final startY = (bounds.top * _basePixelsPerMeter / gridSpacing).floor() * gridSpacing;
    final endY = (bounds.bottom * _basePixelsPerMeter / gridSpacing).ceil() * gridSpacing;

    for (double x = startX; x <= endX; x += gridSpacing) {
      canvas.drawLine(
        Offset(x, startY - gridSpacing),
        Offset(x, endY + gridSpacing),
        _gridPaint,
      );
    }

    for (double y = startY; y <= endY; y += gridSpacing) {
      canvas.drawLine(
        Offset(startX - gridSpacing, y),
        Offset(endX + gridSpacing, y),
        _gridPaint,
      );
    }
  }

  void _drawFloorShadow(Canvas canvas, FloorRoom room) {
    if (room.polygon.isEmpty) return;

    final path = Path();
    final points = room.polygon.map((p) => _toScreen(p)).toList();
    
    path.moveTo(points.first.dx + theme.shadowOffset.dx, 
                points.first.dy + theme.shadowOffset.dy);
    for (int i = 1; i < points.length; i++) {
      path.lineTo(points[i].dx + theme.shadowOffset.dx, 
                  points[i].dy + theme.shadowOffset.dy);
    }
    path.close();

    canvas.drawPath(path, _shadowPaint);
  }

  void _drawFloorFill(Canvas canvas, FloorRoom room) {
    if (room.polygon.isEmpty) return;

    final path = Path();
    final points = room.polygon.map((p) => _toScreen(p)).toList();
    
    path.moveTo(points.first.dx, points.first.dy);
    for (int i = 1; i < points.length; i++) {
      path.lineTo(points[i].dx, points[i].dy);
    }
    path.close();

    // Draw floor fill
    canvas.drawPath(path, _floorPaint);
    
    // Draw subtle border
    canvas.drawPath(path, _floorBorderPaint);
  }

  void _drawAllWalls(Canvas canvas) {
    // Collect all walls
    final exteriorWalls = <FloorWall>[];
    final interiorWalls = <FloorWall>[];

    for (final room in floorPlan.rooms) {
      for (final wall in room.walls) {
        if (wall.isExterior) {
          exteriorWalls.add(wall);
        } else {
          interiorWalls.add(wall);
        }
      }
    }

    // If no explicit walls, draw from polygon edges
    if (exteriorWalls.isEmpty && interiorWalls.isEmpty) {
      for (final room in floorPlan.rooms) {
        _drawWallsFromPolygon(canvas, room);
      }
      return;
    }

    // Draw interior walls first (behind exterior)
    for (final wall in interiorWalls) {
      _drawWall(canvas, wall, isExterior: false);
    }

    // Draw exterior walls on top
    for (final wall in exteriorWalls) {
      _drawWall(canvas, wall, isExterior: true);
    }
  }

  void _drawWallsFromPolygon(Canvas canvas, FloorRoom room) {
    if (room.polygon.length < 2) return;

    final points = room.polygon.map((p) => _toScreen(p)).toList();
    
    // Collect all features that create gaps in walls
    final allFeatures = [...room.doors, ...room.windows, ...room.openings];

    // Draw each wall segment
    for (int i = 0; i < points.length; i++) {
      final start = points[i];
      final end = points[(i + 1) % points.length];
      
      final worldStart = room.polygon[i];
      final worldEnd = room.polygon[(i + 1) % room.polygon.length];
      
      // Find features on this wall segment
      final wallFeatures = _findFeaturesOnWallSegment(
        worldStart, worldEnd, allFeatures
      );

      if (wallFeatures.isEmpty) {
        // Draw solid wall
        _drawWallSegment(canvas, start, end, isExterior: true);
      } else {
        // Draw wall with gaps for features
        _drawWallWithGaps(canvas, start, end, worldStart, worldEnd, wallFeatures);
      }
    }
  }

  List<WallFeature> _findFeaturesOnWallSegment(
    FloorPoint wallStart, 
    FloorPoint wallEnd, 
    List<WallFeature> features
  ) {
    final result = <WallFeature>[];
    final wallLength = wallStart.distanceTo(wallEnd);
    if (wallLength == 0) return result;

    for (final feature in features) {
      // Calculate distance from feature center to wall line
      final wallVec = wallEnd - wallStart;
      final featureVec = feature.position - wallStart;
      final t = featureVec.dot(wallVec) / wallVec.dot(wallVec);
      
      if (t >= -0.1 && t <= 1.1) {
        final projectedPoint = FloorPoint(
          wallStart.x + wallVec.x * t,
          wallStart.y + wallVec.y * t,
        );
        final distance = feature.position.distanceTo(projectedPoint);
        
        // Feature is on this wall if close enough (within 0.3m)
        if (distance < 0.3) {
          result.add(feature);
        }
      }
    }

    return result;
  }

  void _drawWallWithGaps(
    Canvas canvas,
    Offset screenStart,
    Offset screenEnd,
    FloorPoint worldStart,
    FloorPoint worldEnd,
    List<WallFeature> features,
  ) {
    final wallVec = worldEnd - worldStart;
    final wallLength = wallVec.magnitude;
    if (wallLength == 0) return;

    // Calculate gap positions (normalized 0-1 along wall)
    final gaps = <Map<String, double>>[];
    
    for (final feature in features) {
      final featureVec = feature.position - worldStart;
      final t = featureVec.dot(wallVec) / wallVec.dot(wallVec);
      final halfWidth = (feature.width / 2) / wallLength;
      
      gaps.add({
        'start': (t - halfWidth).clamp(0.0, 1.0),
        'end': (t + halfWidth).clamp(0.0, 1.0),
      });
    }

    // Sort and merge overlapping gaps
    gaps.sort((a, b) => a['start']!.compareTo(b['start']!));
    final mergedGaps = _mergeGaps(gaps);

    // Draw wall segments between gaps
    final screenVec = screenEnd - screenStart;
    double currentPos = 0.0;

    for (final gap in mergedGaps) {
      final gapStart = gap['start']!;
      final gapEnd = gap['end']!;

      if (currentPos < gapStart) {
        final segmentStart = screenStart + screenVec * currentPos;
        final segmentEnd = screenStart + screenVec * gapStart;
        _drawWallSegment(canvas, segmentStart, segmentEnd, isExterior: true);
      }
      currentPos = gapEnd;
    }

    // Draw remaining segment after last gap
    if (currentPos < 1.0) {
      final segmentStart = screenStart + screenVec * currentPos;
      _drawWallSegment(canvas, segmentStart, screenEnd, isExterior: true);
    }
  }

  List<Map<String, double>> _mergeGaps(List<Map<String, double>> gaps) {
    if (gaps.isEmpty) return gaps;

    final merged = <Map<String, double>>[];
    var current = Map<String, double>.from(gaps.first);

    for (int i = 1; i < gaps.length; i++) {
      final next = gaps[i];
      if (next['start']! <= current['end']! + 0.01) {
        current['end'] = math.max(current['end']!, next['end']!);
      } else {
        merged.add(current);
        current = Map<String, double>.from(next);
      }
    }
    merged.add(current);

    return merged;
  }

  void _drawWall(Canvas canvas, FloorWall wall, {required bool isExterior}) {
    final start = _toScreen(wall.start);
    final end = _toScreen(wall.end);
    _drawWallSegment(canvas, start, end, isExterior: isExterior);
  }

  void _drawWallSegment(Canvas canvas, Offset start, Offset end, {required bool isExterior}) {
    // Draw wall fill (lighter background)
    canvas.drawLine(start, end, _wallFillPaint);
    
    // Draw wall outline
    final paint = isExterior ? _exteriorWallPaint : _interiorWallPaint;
    canvas.drawLine(start, end, paint);
  }

  void _drawDoors(Canvas canvas, FloorRoom room) {
    for (final door in room.doors) {
      _drawDoor(canvas, door, room);
    }
  }

  void _drawDoor(Canvas canvas, WallFeature door, FloorRoom room) {
    final position = _toScreen(door.position);
    final width = door.width * _basePixelsPerMeter;
    final leafThickness = theme.doorThickness * 4;  // Canvas transform handles scaling

    // Find the wall angle for this door
    final wallAngle = _findWallAngleForFeature(door, room);

    canvas.save();
    canvas.translate(position.dx, position.dy);
    canvas.rotate(wallAngle);

    // Door color based on state - use different colors for open/closed
    final doorColor = door.isOpen ? theme.doorOpenColor : theme.doorClosedColor;
    final doorPaint = Paint()
      ..color = doorColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = theme.doorThickness  // Canvas transform handles scaling
      ..strokeCap = StrokeCap.round;

    final doorFillPaint = Paint()
      ..color = doorColor.withOpacity(0.3)
      ..style = PaintingStyle.fill;

    // Draw door opening (gap in wall)
    final gapPaint = Paint()
      ..color = theme.floorColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = theme.exteriorWallThickness + 2;  // Canvas transform handles scaling
    canvas.drawLine(
      Offset(-width / 2, 0),
      Offset(width / 2, 0),
      gapPaint,
    );

    if (door.isOpen) {
      // === OPEN DOOR: Show door leaf at 90° angle with swing arc ===
      
      // Determine hinge position based on swing direction
      final hingeX = door.doorSwing == DoorSwing.left ? -width / 2 : width / 2;
      final swingDirection = door.doorSwing == DoorSwing.left ? 1.0 : -1.0;
      
      // Draw door swing arc (quarter circle)
      if (door.doorSwing != DoorSwing.sliding && door.doorSwing != DoorSwing.none) {
        _drawDoorSwing(canvas, door, width);
      }
      
      // Draw door leaf at 90° angle (perpendicular to wall)
      final leafEndX = hingeX;
      final leafEndY = swingDirection * width * 0.9;  // 90% of door width
      
      // Door leaf line
      final leafPaint = Paint()
        ..color = doorColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = leafThickness
        ..strokeCap = StrokeCap.round;
      
      canvas.drawLine(
        Offset(hingeX, 0),
        Offset(leafEndX, leafEndY),
        leafPaint,
      );
      
      // Draw door handle on the open leaf
      final handleY = swingDirection * width * 0.7;
      canvas.drawCircle(Offset(hingeX, handleY), theme.doorHandleRadius, doorPaint);
      
    } else {
      // === CLOSED DOOR: Show door leaf flush with wall (as rectangle) ===
      
      // Draw door leaf as rectangle centered on opening
      final doorRect = Rect.fromCenter(
        center: Offset.zero,
        width: width,
        height: leafThickness,
      );
      canvas.drawRect(doorRect, doorFillPaint);
      canvas.drawRect(doorRect, doorPaint);

      // Draw door handle centered
      final handleOffset = door.doorSwing == DoorSwing.left 
          ? Offset(-width * 0.35, 0)
          : Offset(width * 0.35, 0);
      canvas.drawCircle(handleOffset, theme.doorHandleRadius, doorPaint);
    }

    canvas.restore();
  }

  void _drawDoorSwing(Canvas canvas, WallFeature door, double width) {
    final swingRadius = width * 0.85;
    final swingPaint = Paint()
      ..color = theme.doorColor.withOpacity(0.4)
      ..style = PaintingStyle.stroke
      ..strokeWidth = theme.doorSwingLineWidth;

    // Determine swing direction
    double startAngle, sweepAngle;
    if (door.doorSwing == DoorSwing.left) {
      startAngle = -math.pi / 2;
      sweepAngle = math.pi / 2;
    } else if (door.doorSwing == DoorSwing.double_door) {
      // Draw both sides
      canvas.drawArc(
        Rect.fromCenter(
          center: Offset(-width / 2, 0),
          width: swingRadius * 2,
          height: swingRadius * 2,
        ),
        -math.pi / 2,
        -math.pi / 2,
        false,
        swingPaint,
      );
      canvas.drawArc(
        Rect.fromCenter(
          center: Offset(width / 2, 0),
          width: swingRadius * 2,
          height: swingRadius * 2,
        ),
        -math.pi / 2,
        math.pi / 2,
        false,
        swingPaint,
      );
      return;
    } else {
      startAngle = -math.pi / 2;
      sweepAngle = -math.pi / 2;
    }

    final hingeX = door.doorSwing == DoorSwing.left ? -width / 2 : width / 2;
    canvas.drawArc(
      Rect.fromCenter(
        center: Offset(hingeX, 0),
        width: swingRadius * 2,
        height: swingRadius * 2,
      ),
      startAngle,
      sweepAngle,
      false,
      swingPaint,
    );
  }

  void _drawWindows(Canvas canvas, FloorRoom room) {
    for (final window in room.windows) {
      _drawWindow(canvas, window, room);
    }
  }

  void _drawWindow(Canvas canvas, WallFeature window, FloorRoom room) {
    final position = _toScreen(window.position);
    final width = window.width * _basePixelsPerMeter;
    final wallAngle = _findWallAngleForFeature(window, room);

    canvas.save();
    canvas.translate(position.dx, position.dy);
    canvas.rotate(wallAngle);

    final windowPaint = Paint()
      ..color = theme.windowColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = theme.windowThickness  // Canvas transform handles scaling
      ..strokeCap = StrokeCap.butt;

    final windowFillPaint = Paint()
      ..color = theme.windowColor.withOpacity(0.2)
      ..style = PaintingStyle.fill;

    // Draw window opening (gap in wall)
    final gapPaint = Paint()
      ..color = theme.floorColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = theme.exteriorWallThickness + 2;  // Canvas transform handles scaling
    canvas.drawLine(
      Offset(-width / 2, 0),
      Offset(width / 2, 0),
      gapPaint,
    );

    // Draw architectural window symbol (three parallel lines)
    final halfWidth = width / 2;
    final lineSpacing = theme.exteriorWallThickness * 0.4;  // Canvas transform handles scaling

    // Outer lines
    canvas.drawLine(
      Offset(-halfWidth, -lineSpacing),
      Offset(halfWidth, -lineSpacing),
      windowPaint,
    );
    canvas.drawLine(
      Offset(-halfWidth, lineSpacing),
      Offset(halfWidth, lineSpacing),
      windowPaint,
    );

    // Glass fill
    final glassRect = Rect.fromLTRB(
      -halfWidth, -lineSpacing,
      halfWidth, lineSpacing,
    );
    canvas.drawRect(glassRect, windowFillPaint);

    // Center line (window frame)
    canvas.drawLine(
      Offset(-halfWidth, 0),
      Offset(halfWidth, 0),
      windowPaint..strokeWidth = theme.windowThickness * 0.5,  // Canvas transform handles scaling
    );

    // End caps
    canvas.drawLine(
      Offset(-halfWidth, -lineSpacing - 2),
      Offset(-halfWidth, lineSpacing + 2),
      windowPaint..strokeWidth = theme.windowThickness,  // Canvas transform handles scaling
    );
    canvas.drawLine(
      Offset(halfWidth, -lineSpacing - 2),
      Offset(halfWidth, lineSpacing + 2),
      windowPaint,
    );

    canvas.restore();
  }

  void _drawOpenings(Canvas canvas, FloorRoom room) {
    for (final opening in room.openings) {
      _drawOpening(canvas, opening, room);
    }
  }

  void _drawOpening(Canvas canvas, WallFeature opening, FloorRoom room) {
    final position = _toScreen(opening.position);
    final width = opening.width * _basePixelsPerMeter;
    final wallAngle = _findWallAngleForFeature(opening, room);

    canvas.save();
    canvas.translate(position.dx, position.dy);
    canvas.rotate(wallAngle);

    final openingPaint = Paint()
      ..color = theme.openingColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = theme.openingThickness
      ..strokeCap = StrokeCap.round;

    // Draw opening (gap in wall)
    final gapPaint = Paint()
      ..color = theme.floorColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = theme.exteriorWallThickness + 4;  // Canvas transform handles scaling
    canvas.drawLine(
      Offset(-width / 2, 0),
      Offset(width / 2, 0),
      gapPaint,
    );

    // Draw arch symbol
    final archHeight = width * 0.25;
    final archPath = Path()
      ..moveTo(-width / 2, 0)
      ..quadraticBezierTo(0, -archHeight, width / 2, 0);

    canvas.drawPath(archPath, openingPaint);

    // Draw small decorative lines at ends
    final endLinePaint = Paint()
      ..color = theme.openingColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = theme.openingThickness * 0.8;

    canvas.drawLine(
      Offset(-width / 2, -4),
      Offset(-width / 2, 4),
      endLinePaint,
    );
    canvas.drawLine(
      Offset(width / 2, -4),
      Offset(width / 2, 4),
      endLinePaint,
    );

    canvas.restore();
  }

  double _findWallAngleForFeature(WallFeature feature, FloorRoom room) {
    // If feature has explicit angle, use it
    if (feature.angle != 0) {
      return feature.angle;
    }

    // Find the closest wall and return its angle
    double minDistance = double.infinity;
    double bestAngle = 0;

    // Check polygon edges
    for (int i = 0; i < room.polygon.length; i++) {
      final start = room.polygon[i];
      final end = room.polygon[(i + 1) % room.polygon.length];
      
      final wallVec = end - start;
      final featureVec = feature.position - start;
      final wallLengthSq = wallVec.dot(wallVec);
      
      if (wallLengthSq > 0) {
        final t = (featureVec.dot(wallVec) / wallLengthSq).clamp(0.0, 1.0);
        final projection = FloorPoint(
          start.x + wallVec.x * t,
          start.y + wallVec.y * t,
        );
        final distance = feature.position.distanceTo(projection);
        
        if (distance < minDistance) {
          minDistance = distance;
          bestAngle = math.atan2(wallVec.y, wallVec.x);
        }
      }
    }

    // Also check explicit walls
    for (final wall in room.walls) {
      final distance = wall.distanceToPoint(feature.position);
      if (distance < minDistance) {
        minDistance = distance;
        bestAngle = wall.angle;
      }
    }

    return bestAngle;
  }

  void _drawAllMeasurements(Canvas canvas) {
    for (final room in floorPlan.rooms) {
      _drawRoomMeasurements(canvas, room);
    }
  }

  void _drawRoomMeasurements(Canvas canvas, FloorRoom room) {
    if (room.polygon.length < 2) return;

    // Draw measurements for each wall segment
    for (int i = 0; i < room.polygon.length; i++) {
      final start = room.polygon[i];
      final end = room.polygon[(i + 1) % room.polygon.length];
      
      final length = start.distanceTo(end);
      if (length < 0.3) continue; // Skip very short segments

      _drawMeasurement(canvas, start, end, length);
    }
  }

  void _drawMeasurement(Canvas canvas, FloorPoint worldStart, FloorPoint worldEnd, double length) {
    final start = _toScreen(worldStart);
    final end = _toScreen(worldEnd);
    final midpoint = Offset((start.dx + end.dx) / 2, (start.dy + end.dy) / 2);
    
    // Calculate perpendicular offset for measurement line
    final wallDir = FloorPoint(end.dx - start.dx, end.dy - start.dy).normalized;
    final perpDir = wallDir.perpendicular;
    final offset = theme.measurementOffset;

    final measureStart = Offset(
      start.dx + perpDir.x * offset,
      start.dy + perpDir.y * offset,
    );
    final measureEnd = Offset(
      end.dx + perpDir.x * offset,
      end.dy + perpDir.y * offset,
    );
    final measureMidpoint = Offset(
      midpoint.dx + perpDir.x * offset,
      midpoint.dy + perpDir.y * offset,
    );

    // Draw measurement line
    canvas.drawLine(measureStart, measureEnd, _measurementLinePaint);

    // Draw end ticks
    final tickLength = theme.measurementTickLength;
    canvas.drawLine(
      Offset(measureStart.dx - perpDir.x * tickLength / 2, measureStart.dy - perpDir.y * tickLength / 2),
      Offset(measureStart.dx + perpDir.x * tickLength / 2, measureStart.dy + perpDir.y * tickLength / 2),
      _measurementLinePaint,
    );
    canvas.drawLine(
      Offset(measureEnd.dx - perpDir.x * tickLength / 2, measureEnd.dy - perpDir.y * tickLength / 2),
      Offset(measureEnd.dx + perpDir.x * tickLength / 2, measureEnd.dy + perpDir.y * tickLength / 2),
      _measurementLinePaint,
    );

    // Draw measurement text with proper unit
    final formattedLength = UnitConverter.formatMeasurement(length, measurementUnit, decimals: 2);
    _drawMeasurementLabel(canvas, measureMidpoint, formattedLength, math.atan2(wallDir.y, wallDir.x));
  }

  void _drawMeasurementLabel(Canvas canvas, Offset position, String text, double angle) {
    final textStyle = TextStyle(
      color: theme.measurementTextColor,
      fontSize: theme.measurementFontSize,  // Canvas transform handles scaling
      fontWeight: FontWeight.w500,
      fontFamily: theme.fontFamily,
    );

    final textSpan = TextSpan(text: text, style: textStyle);
    final textPainter = TextPainter(
      text: textSpan,
      textDirection: TextDirection.ltr,
    )..layout();

    // Ensure text is readable (not upside down)
    var adjustedAngle = angle;
    if (angle > math.pi / 2 || angle < -math.pi / 2) {
      adjustedAngle += math.pi;
    }

    canvas.save();
    canvas.translate(position.dx, position.dy);
    canvas.rotate(adjustedAngle);

    // Draw background
    final padding = theme.labelSpacing;
    final bgRect = Rect.fromCenter(
      center: Offset.zero,
      width: textPainter.width + padding * 2,
      height: textPainter.height + padding,
    );
    
    final bgPaint = Paint()
      ..color = theme.measurementBackgroundColor
      ..style = PaintingStyle.fill;
    
    canvas.drawRRect(
      RRect.fromRectAndRadius(bgRect, Radius.circular(theme.cornerRadius)),
      bgPaint,
    );

    // Draw text
    textPainter.paint(
      canvas,
      Offset(-textPainter.width / 2, -textPainter.height / 2),
    );

    canvas.restore();
  }

  void _drawFeatureLabels(Canvas canvas, FloorRoom room) {
    // Draw door labels
    for (final door in room.doors) {
      if (door.label != null && door.label!.isNotEmpty) {
        _drawFeatureLabel(canvas, door.position, door.label!, door.angle);
      }
    }
    
    // Draw window labels
    for (final window in room.windows) {
      if (window.label != null && window.label!.isNotEmpty) {
        _drawFeatureLabel(canvas, window.position, window.label!, window.angle);
      }
    }
    
    // Draw opening labels
    for (final opening in room.openings) {
      if (opening.label != null && opening.label!.isNotEmpty) {
        _drawFeatureLabel(canvas, opening.position, opening.label!, opening.angle);
      }
    }
  }

  void _drawFeatureLabel(Canvas canvas, FloorPoint position, String text, double angle) {
    final screenPos = _toScreen(position);
    
    final textStyle = TextStyle(
      color: theme.featureLabelColor,
      fontSize: theme.featureLabelFontSize,
      fontWeight: FontWeight.w500,
      fontFamily: theme.fontFamily,
    );

    final textSpan = TextSpan(text: text, style: textStyle);
    final textPainter = TextPainter(
      text: textSpan,
      textDirection: TextDirection.ltr,
    )..layout();

    // Offset label perpendicular to feature angle
    final perpX = -math.sin(angle) * 15;
    final perpY = math.cos(angle) * 15;
    final labelPos = Offset(screenPos.dx + perpX, screenPos.dy + perpY);

    // Draw background
    final padding = theme.labelSpacing;
    final bgRect = Rect.fromCenter(
      center: labelPos,
      width: textPainter.width + padding * 2,
      height: textPainter.height + padding,
    );

    final bgPaint = Paint()
      ..color = theme.floorColor.withOpacity(0.9)
      ..style = PaintingStyle.fill;

    canvas.drawRRect(
      RRect.fromRectAndRadius(bgRect, Radius.circular(theme.cornerRadius)),
      bgPaint,
    );

    // Draw text
    textPainter.paint(
      canvas,
      Offset(labelPos.dx - textPainter.width / 2, labelPos.dy - textPainter.height / 2),
    );
  }

  /// Convert world coordinates to screen coordinates
  Offset _toScreen(FloorPoint point) {
    // Use base pixels per meter since canvas transform handles scaling
    return Offset(point.x * _basePixelsPerMeter, point.y * _basePixelsPerMeter);
  }

  @override
  bool shouldRepaint(FloorPlanPainter oldDelegate) {
    return oldDelegate.floorPlan != floorPlan ||
        oldDelegate.theme != theme ||
        oldDelegate.scale != scale ||
        oldDelegate.offset != offset ||
        oldDelegate.showMeasurements != showMeasurements ||
        oldDelegate.showLabels != showLabels ||
        oldDelegate.showGrid != showGrid ||
        oldDelegate.selectedRoomId != selectedRoomId ||
        oldDelegate.selectedFeatureId != selectedFeatureId ||
        oldDelegate.rotationDegrees != rotationDegrees;
  }
}

