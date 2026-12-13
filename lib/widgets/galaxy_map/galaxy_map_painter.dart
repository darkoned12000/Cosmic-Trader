import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:cosmic_trader/core/faction_colors.dart';
import 'package:cosmic_trader/data/models/npc_ship.dart';
import 'package:cosmic_trader/data/models/sector.dart';
import 'package:cosmic_trader/widgets/galaxy_map/galaxy_camera.dart';

/// Paints the main galaxy map: warp-route connections, sector nodes (with
/// fog-of-war for unvisited sectors), the current-sector pulse animation,
/// port/planet indicators, and NPC presence dots.
///
/// Painter only draws -- it never performs hit testing and never updates
/// state. Coordinate math for "what did the player click" lives in
/// GalaxyHitTester, fed the same [projections] this painter draws.
class GalaxyMapPainter extends CustomPainter {
  final List<Sector> sectors;
  final Map<int, Offset> positions;
  final Map<int, GalaxyProjection>? projections;
  final Set<int>? localSectorIds;
  final int? selectedSectorId;
  final int currentSectorId;
  final String searchQuery;
  final ColorScheme colors;
  final double nodeRadius;
  final List<NpcShip> npcs;

  final double pulseValue;
  final Set<int> visitedSectors;
  final int fedSpaceEnd;

  /// Sectors the player knows exist (adjacent to somewhere they have been)
  /// without having entered. Drawn as a dim id instead of a `?`.
  final Set<int> discoveredSectors;

  /// When non-null, only these sectors are drawn at full strength; the rest
  /// fade to near-nothing. Null means no filter is active.
  final Set<int>? visibleSectorIds;

  /// The camera that produced [projections], so background layers can be
  /// anchored to the map plane instead of the viewport. Null in the flat view,
  /// where the canvas itself is what pans.
  final GalaxyCamera? camera;

  GalaxyMapPainter({
    required this.sectors,
    required this.positions,
    this.projections,
    this.camera,
    this.localSectorIds,
    this.selectedSectorId,
    required this.currentSectorId,
    this.searchQuery = '',
    required this.colors,
    required this.nodeRadius,
    this.npcs = const [],
    required this.pulseValue,
    required this.visitedSectors,
    required this.fedSpaceEnd,
    this.discoveredSectors = const {},
    this.visibleSectorIds,
  });

  /// Projected screen position, or the raw 2D one when no camera is active.
  Offset _pos(int id) => projections?[id]?.screen ?? positions[id]!;

  /// Perspective + zoom factor; 1 in the flat view.
  double _scale(int id) => projections?[id]?.scale ?? 1.0;

  bool _has(int id) => positions.containsKey(id);

  void _drawDashedLine(Canvas canvas, Offset start, Offset end, Paint paint) {
    const dashLength = 6.0;
    const gapLength = 4.0;
    final dx = end.dx - start.dx;
    final dy = end.dy - start.dy;
    final totalDist = sqrt(dx * dx + dy * dy);
    if (totalDist == 0) return;
    final ux = dx / totalDist;
    final uy = dy / totalDist;
    var drawn = 0.0;
    while (drawn < totalDist) {
      final segEnd = min(drawn + dashLength, totalDist);
      canvas.drawLine(
        Offset(start.dx + ux * drawn, start.dy + uy * drawn),
        Offset(start.dx + ux * segEnd, start.dy + uy * segEnd),
        paint,
      );
      drawn = segEnd + gapLength;
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (sectors.isEmpty) return;

    _paintNebula(canvas, size);
    _paintConnections(canvas);
    _paintNodes(canvas);
  }

  /// Soft coloured clouds behind the graph.
  ///
  /// Static, cheap (three radial shaders) and drawn first, so it reads as
  /// distant gas rather than as something the sectors sit on. It also gives
  /// the dark background a horizon in 3D, which a pure black field does not.
  void _paintNebula(Canvas canvas, Size size) {
    final shortest = min(size.width, size.height);
    void blob(Offset centre, double radius, Color color, double alpha) {
      canvas.drawCircle(
        centre,
        radius,
        Paint()
          // Four stops rather than two: a linear fade to transparent still
          // reads as a disc with an edge, because the eye finds where the
          // gradient *stops falling*. Pulling the falloff in gives a cloud.
          ..shader = ui.Gradient.radial(
            centre,
            radius,
            [
              color.withValues(alpha: alpha),
              color.withValues(alpha: alpha * 0.55),
              color.withValues(alpha: alpha * 0.16),
              color.withValues(alpha: 0),
            ],
            const [0.0, 0.35, 0.7, 1.0],
          ),
      );
    }

    // Anchored in map space, not viewport space: in 3D the camera moves the
    // galaxy and the gas has to go with it, exactly as the 2D canvas does
    // under InteractiveViewer. A background pinned to the viewport reads as a
    // screen overlay the moment you orbit.
    blob(
        _nebulaCentre(size, const Offset(0.26, 0.30)),
        _nebulaRadius(size, const Offset(0.26, 0.30), shortest * 0.55),
        colors.primary,
        0.07);
    blob(
        _nebulaCentre(size, const Offset(0.76, 0.70)),
        _nebulaRadius(size, const Offset(0.76, 0.70), shortest * 0.50),
        colors.tertiary,
        0.055);
    blob(
        _nebulaCentre(size, const Offset(0.62, 0.20)),
        _nebulaRadius(size, const Offset(0.62, 0.20), shortest * 0.34),
        colors.secondary,
        0.04);
  }

  /// Where a nebula anchor lands on screen.
  Offset _nebulaCentre(Size size, Offset fraction) {
    final world = Offset(size.width * fraction.dx, size.height * fraction.dy);
    final camera = this.camera;
    if (camera == null) return world;
    return camera.project(world, canvasSize: size).screen;
  }

  /// The projected length of a world-space radius.
  ///
  /// Uses the projection's isotropic scale rather than projecting an x-offset:
  /// at a yaw near 90 degrees the x axis points almost straight at the viewer
  /// and its projected length collapses, which would shrink the nebula to
  /// nothing exactly when the map turns sideways. The shader is circular while
  /// the projection is not, which is fine for a background wash.
  double _nebulaRadius(Size size, Offset fraction, double radius) {
    final camera = this.camera;
    if (camera == null) return radius;
    final world = Offset(size.width * fraction.dx, size.height * fraction.dy);
    return max(1.0, camera.project(world, canvasSize: size).scale * radius);
  }

  void _paintConnections(Canvas canvas) {
    final drawnConnections = <String>{};

    for (final sector in sectors) {
      if (!_has(sector.id)) continue;
      final startPos = _pos(sector.id);

      for (final warpId in sector.warpRoutes) {
        if (!_has(warpId)) continue;
        final endPos = _pos(warpId);

        final key = sector.id < warpId
            ? '${sector.id}-$warpId'
            : '$warpId-${sector.id}';
        if (!drawnConnections.add(key)) continue;

        final isFedLane = sector.id <= fedSpaceEnd && warpId <= fedSpaceEnd;
        final depth = (_scale(sector.id) + _scale(warpId)) / 2;
        final baseAlpha = isFedLane ? 0.4 : 0.1;
        final paint = Paint()
          ..strokeWidth = (isFedLane ? 2.0 : 1.0) * depth
          ..color = (isFedLane ? colors.primary : colors.onSurface)
              .withValues(alpha: (baseAlpha * depth).clamp(0.02, 1.0));

        if (isFedLane) {
          canvas.drawLine(startPos, endPos, paint);
        } else {
          _drawDashedLine(canvas, startPos, endPos, paint);
        }

        _paintTraffic(canvas, startPos, endPos, depth, sector.id, warpId);
      }
    }
  }

  /// One travelling mote per lane.
  ///
  /// The cheapest motion that reads as a living galaxy: the lines already
  /// exist, and a dot on them costs two draws. Phased by a hash of the edge so
  /// every lane is not in lockstep, and it needs no state of its own -- the
  /// pulse controller that already repaints the map drives it.
  void _paintTraffic(Canvas canvas, Offset start, Offset end, double depth,
      int fromId, int toId) {
    final delta = end - start;
    final len = delta.distance;
    if (len < 24) return;
    final dir = delta / len;
    final hash = ((fromId * 31 + toId * 17) % 100) / 100.0;
    final phase = (pulseValue + hash) % 1.0;
    final p = start + dir * (len * phase);
    final alpha = (0.30 * depth).clamp(0.05, 0.5);

    canvas.drawLine(
      p - dir * min(6.0, len * phase),
      p,
      Paint()
        ..color = Colors.cyanAccent.withValues(alpha: alpha * 0.45)
        ..strokeWidth = 1
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(
      p,
      1.4 * depth.clamp(0.5, 1.5),
      Paint()..color = Colors.cyanAccent.withValues(alpha: alpha),
    );
  }

  void _paintNodes(Canvas canvas) {
    if (projections != null) _paintElevationStems(canvas);

    // Far to near, so a nearer node's glow covers a farther one. Skipped in
    // 2D: with every scale equal, sorting would only risk reordering the
    // draw without changing a pixel.
    final ordered = projections == null
        ? sectors
        : ([...sectors]..sort((a, b) => _scale(a.id).compareTo(_scale(b.id))));

    for (final sector in ordered) {
      if (!_has(sector.id)) continue;
      _drawSector(canvas, sector);
    }
  }

  /// A faint dashed drop line from each sector to its place on the map plane.
  ///
  /// This is what makes the cloud read as layered while it pivots: without it,
  /// depth is only a size difference, and a size difference between separate
  /// circles is exactly what a flat map looks like. The dot is the sector's
  /// shadow, so a cluster's height variation is legible at a glance.
  ///
  /// **Dashed, not solid.** The first version was a solid line, and it read as
  /// a warp lane to nowhere: a solid stroke between a node and a dot is the
  /// same visual grammar as a route. Dashes plus a hollow shadow say
  /// "projection", which is the thing that was meant.
  void _paintElevationStems(Canvas canvas) {
    final projected = projections;
    if (projected == null) return;
    for (final e in projected.entries) {
      if (!_has(e.key)) continue;
      final node = e.value.screen;
      final plane = e.value.planeScreen;
      final delta = node - plane;
      final length = delta.distance;
      if (length < 3) continue;
      final alpha = (0.04 + length / 700).clamp(0.04, 0.13);
      final direction = delta / length;
      final paint = Paint()
        ..color = colors.onSurface.withValues(alpha: alpha)
        ..strokeWidth = 1;

      const dash = 3.0;
      const gap = 5.0;
      for (var s = 0.0; s < length; s += dash + gap) {
        final end = min(s + dash, length);
        canvas.drawLine(plane + direction * s, plane + direction * end, paint);
      }
      canvas.drawCircle(
        plane,
        1.6,
        Paint()
          ..color = colors.onSurface.withValues(alpha: alpha * 1.6)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1,
      );
    }
  }

  void _drawSector(Canvas canvas, Sector sector) {
    final pos = _pos(sector.id);
    final s = _scale(sector.id);
    // A 3.5% breath, phased per sector: enough to look alive, small enough
    // that the tap target and the drawn disc stay the same thing.
    final breathe =
        1 + 0.035 * sin((pulseValue + (sector.id % 10) / 10) * 2 * pi);
    final r = nodeRadius * s * breathe;

    final dimmed = visibleSectorIds != null &&
        !visibleSectorIds!.contains(sector.id) &&
        sector.id != currentSectorId;
    if (dimmed) {
      canvas.drawCircle(
        pos,
        r,
        Paint()..color = colors.onSurface.withValues(alpha: 0.05),
      );
      return;
    }

    final isCurrent = sector.id == currentSectorId;
    final isVisited = visitedSectors.contains(sector.id);

    if (!isVisited) {
      // Discovered-but-unvisited: the id is already public (the warp
      // console lists adjacent sectors by number), so showing it leaks
      // nothing. Nothing else about the sector is drawn.
      final discovered = discoveredSectors.contains(sector.id);
      canvas.drawCircle(
        pos,
        r,
        Paint()
          ..color = colors.onSurface.withValues(alpha: discovered ? 0.2 : 0.15),
      );

      final textPainter = TextPainter(
        text: TextSpan(
          text: discovered ? sector.id.toString() : '?',
          style: TextStyle(
            color: colors.onSurface.withValues(alpha: discovered ? 0.45 : 0.3),
            fontSize: discovered ? max(6.5, r * 0.75) : max(8.0, r),
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      textPainter.paint(
          canvas,
          Offset(
              pos.dx - textPainter.width / 2, pos.dy - textPainter.height / 2));
      return;
    }

    final isSelected = sector.id == selectedSectorId;
    final isHighlighted = searchQuery.isNotEmpty &&
        (sector.name.toLowerCase().contains(searchQuery.toLowerCase()) ||
            sector.id.toString().contains(searchQuery));

    const currentSectorColor = Color(0xFFFFC107); // Amber stands out well
    final fedSpaceColor = colors.primary;
    final otherSectorColor = colors.onSurface.withValues(alpha: 0.4);
    final selectedColor = colors.secondary;
    final highlightColor = colors.secondaryContainer;

    Color nodeColor;
    if (isCurrent) {
      nodeColor = currentSectorColor;
    } else if (isSelected) {
      nodeColor = selectedColor;
    } else if (isHighlighted) {
      nodeColor = highlightColor;
    } else if (sector.id <= fedSpaceEnd) {
      nodeColor = fedSpaceColor;
    } else {
      nodeColor = otherSectorColor;
    }

    canvas.drawCircle(pos, r, Paint()..color = nodeColor);

    // Animated pulse on current sector
    if (isCurrent) {
      final pulseScale = 1.0 + 0.3 * sin(pulseValue * 2 * pi);
      final pulseAlpha = 0.3 + 0.2 * sin(pulseValue * 2 * pi);
      canvas.drawCircle(
        pos,
        r * pulseScale + 8 * s,
        Paint()
          ..color = currentSectorColor.withValues(alpha: pulseAlpha)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );

      final pulseScale2 = 1.0 + 0.3 * sin(pulseValue * 2 * pi + pi);
      final pulseAlpha2 = 0.2 + 0.15 * sin(pulseValue * 2 * pi + pi);
      canvas.drawCircle(
        pos,
        r * pulseScale2 + 14 * s,
        Paint()
          ..color = currentSectorColor.withValues(alpha: pulseAlpha2)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
    }

    if (isSelected && !isCurrent) {
      canvas.drawCircle(
        pos,
        r + 4 * s,
        Paint()
          ..color = selectedColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }

    final textPainter = TextPainter(
      text: TextSpan(
        text: sector.id.toString(),
        style: TextStyle(
          color: isCurrent ? Colors.black87 : Colors.white,
          fontSize: projections == null ? max(8.0, r * 0.9) : max(6.5, r * 0.9),
          fontWeight: FontWeight.bold,
        ),
      ),
      textDirection: TextDirection.ltr,
      textAlign: TextAlign.center,
    )..layout();
    textPainter.paint(
        canvas,
        Offset(
            pos.dx - textPainter.width / 2, pos.dy - textPainter.height / 2));

    // Port indicator (diamond)
    if (sector.hasPort) {
      final portPos = Offset(pos.dx + r + 4 * s, pos.dy - r - 4 * s);
      final d = max(2.0, 4 * s);
      final path = Path()
        ..moveTo(portPos.dx, portPos.dy - d)
        ..lineTo(portPos.dx + d * 0.75, portPos.dy)
        ..lineTo(portPos.dx, portPos.dy + d)
        ..lineTo(portPos.dx - d * 0.75, portPos.dy)
        ..close();
      canvas.drawPath(path, Paint()..color = Colors.greenAccent);
    }

    // Planet indicator (circled dot)
    if (sector.hasPlanet) {
      final planetPos = Offset(pos.dx - r - 4 * s, pos.dy - r - 4 * s);
      canvas.drawCircle(planetPos, 4 * s, Paint()..color = Colors.brown);
      canvas.drawCircle(
        planetPos,
        6 * s,
        Paint()
          ..color = Colors.brown.withValues(alpha: 0.4)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1,
      );
    }

    // NPC presence dots
    final npcsHere =
        npcs.where((n) => n.currentSectorId == sector.id && !n.isDestroyed);
    if (npcsHere.isNotEmpty) {
      int dotIndex = 0;
      const dotOffsets = [
        Offset(4, -4),
        Offset(-4, -4),
        Offset(4, 4),
        Offset(-4, 4)
      ];
      for (final npc in npcsHere) {
        if (dotIndex >= dotOffsets.length) break;
        final npcColor = factionColor(npc.faction);
        final dotPos = pos + dotOffsets[dotIndex] * s;
        canvas.drawCircle(dotPos, max(1.5, 2.5 * s), Paint()..color = npcColor);
        dotIndex++;
      }
    }
  }

  @override
  bool shouldRepaint(GalaxyMapPainter oldDelegate) {
    return oldDelegate.positions != positions ||
        oldDelegate.projections != projections ||
        oldDelegate.camera != camera ||
        oldDelegate.localSectorIds != localSectorIds ||
        oldDelegate.selectedSectorId != selectedSectorId ||
        oldDelegate.currentSectorId != currentSectorId ||
        oldDelegate.searchQuery != searchQuery ||
        oldDelegate.nodeRadius != nodeRadius ||
        oldDelegate.npcs.length != npcs.length ||
        oldDelegate.pulseValue != pulseValue ||
        oldDelegate.visitedSectors != visitedSectors ||
        !setEquals(oldDelegate.discoveredSectors, discoveredSectors) ||
        !setEquals(oldDelegate.visibleSectorIds, visibleSectorIds);
  }
}
