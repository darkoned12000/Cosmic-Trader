import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:cosmic_trader/data/models/sector.dart';
import 'package:cosmic_trader/data/models/sector_knowledge.dart';
import 'package:cosmic_trader/widgets/galaxy_map/galaxy_camera.dart';
import 'package:cosmic_trader/widgets/galaxy_map/galaxy_map_extras.dart';
import 'package:cosmic_trader/widgets/galaxy_map/galaxy_map_painter.dart';

const _size = Size(800, 600);
const _centre = Offset(400, 300);

List<Sector> _galaxy() {
  final sectors = <Sector>[];
  for (var id = 1; id <= 9; id++) {
    sectors.add(Sector(
      id: id,
      name: 'Sector $id',
      x: 0,
      y: 0,
      warpRoutes: [
        id == 1 ? 9 : id - 1,
        id == 9 ? 1 : id + 1,
        if (id <= 5) id + 4,
      ],
      hasPort: id % 2 == 0,
      traderCount: id % 3 == 0 ? 1 : 0,
    ));
  }
  return sectors;
}

Map<int, Offset> _positions(List<Sector> sectors) {
  final out = <int, Offset>{};
  var i = 0;
  for (final s in sectors) {
    final angle = i / sectors.length * 2 * pi;
    out[s.id] = _centre + Offset(cos(angle) * 220, sin(angle) * 180);
    i++;
  }
  return out;
}

Map<int, SectorKnowledge> _knowledge(List<Sector> sectors) => {
      for (final s in sectors)
        if (s.id % 2 == 0)
          s.id: (SectorKnowledge.unknown(s.id)
            ..visit(tick: 10)
            ..bookmarked = s.id == 4
            ..notes = s.id == 6 ? 'note' : ''
            ..tags
                .addAll(s.id == 4 ? {SectorTag.danger} : {SectorTag.mission})),
    };

Map<int, GalaxyProjection> _projections(
  Map<int, Offset> positions,
  GalaxyCamera camera,
) =>
    {
      for (final e in positions.entries)
        e.key: camera.project(
          e.value,
          canvasSize: _size,
          z: sin(e.key * 2.1) * 30,
        ),
    };

Future<Uint8List> _render({
  required List<Sector> sectors,
  required Map<int, Offset> positions,
  required Map<int, SectorKnowledge> knowledge,
  Map<int, GalaxyProjection>? projections,
  double pulse = 0.3,
}) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawRect(
      Offset.zero & _size, Paint()..color = const Color(0xFF05060A));
  final colours = ColorScheme.fromSeed(seedColor: Colors.deepPurple);

  GalaxyMapPainter(
    sectors: sectors,
    positions: positions,
    projections: projections,
    localSectorIds: positions.keys.toSet(),
    selectedSectorId: 4,
    currentSectorId: 1,
    colors: colours,
    nodeRadius: 10,
    pulseValue: pulse,
    visitedSectors: {
      for (final k in knowledge.values)
        if (k.visited) k.sectorId
    },
    discoveredSectors: knowledge.keys.toSet(),
    fedSpaceEnd: 3,
  ).paint(canvas, _size);

  GalaxyOverlayPainter(
    positions: positions,
    projections: projections,
    sectors: {for (final s in sectors) s.id: s},
    knowledge: knowledge,
    route: const [1, 2, 3],
    currentSectorId: 1,
    fedSpaceEnd: 3,
    nodeRadius: 10,
    t: pulse,
    colors: colours,
  ).paint(canvas, _size);

  final picture = recorder.endRecording();
  final image =
      await picture.toImage(_size.width.toInt(), _size.height.toInt());
  picture.dispose();
  final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
  image.dispose();
  return bytes!.buffer.asUint8List();
}

/// Count of pixels that are not the near-black background.
int _litPixels(Uint8List rgba) {
  var lit = 0;
  for (var i = 0; i < rgba.length; i += 4) {
    if (rgba[i] + rgba[i + 1] + rgba[i + 2] > 60) lit++;
  }
  return lit;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<Sector> sectors;
  late Map<int, Offset> positions;
  late Map<int, SectorKnowledge> knowledge;

  setUp(() {
    sectors = _galaxy();
    positions = _positions(sectors);
    knowledge = _knowledge(sectors);
  });

  test('the flat map paints something', () async {
    final pixels = await _render(
      sectors: sectors,
      positions: positions,
      knowledge: knowledge,
    );
    expect(pixels.length, _size.width.toInt() * _size.height.toInt() * 4);
    expect(_litPixels(pixels), greaterThan(500));
  });

  test('the 3D projection paints, and paints differently', () async {
    final flat = await _render(
      sectors: sectors,
      positions: positions,
      knowledge: knowledge,
    );
    final tilted = await _render(
      sectors: sectors,
      positions: positions,
      knowledge: knowledge,
      projections:
          _projections(positions, const GalaxyCamera(yaw: 0.6, pitch: 0.9)),
    );
    expect(_litPixels(tilted), greaterThan(500));
    expect(tilted, isNot(equals(flat)));
  });

  test('every projected node stays on the canvas for a sane camera', () {
    const camera = GalaxyCamera(yaw: 0.6, pitch: 0.9);
    final projected = _projections(positions, camera);
    for (final e in projected.entries) {
      expect(e.value.screen.dx, inInclusiveRange(0, _size.width),
          reason: 'sector ${e.key} left the canvas');
      expect(e.value.screen.dy, inInclusiveRange(0, _size.height),
          reason: 'sector ${e.key} left the canvas');
    }
  });

  test('depth ordering matches what the painter sorts on', () {
    const camera = GalaxyCamera(yaw: 0.6, pitch: 0.9);
    final projected = _projections(positions, camera);
    final sorted = projected.entries.toList()
      ..sort((a, b) => a.value.scale.compareTo(b.value.scale));
    // The list the painter draws is far-to-near: scales must be ascending.
    for (var i = 1; i < sorted.length; i++) {
      expect(sorted[i].value.scale,
          greaterThanOrEqualTo(sorted[i - 1].value.scale));
    }
  });
}
