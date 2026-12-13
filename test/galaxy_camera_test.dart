import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:cosmic_trader/widgets/galaxy_map/galaxy_camera.dart';

const _size = Size(800, 600);
const _centre = Offset(400, 300);

void main() {
  group('GalaxyCamera', () {
    test('a flat camera at rest is the identity', () {
      const camera = GalaxyCamera(yaw: 0, pitch: 0, zoom: 1);
      final p = camera.project(const Offset(520, 360), canvasSize: _size);
      expect(p.screen.dx, closeTo(520, 1e-9));
      expect(p.screen.dy, closeTo(360, 1e-9));
      expect(p.scale, closeTo(1, 1e-9));
      expect(p.depth, closeTo(0, 1e-9));
    });

    test('pan translates and zoom scales about the centre', () {
      const camera =
          GalaxyCamera(yaw: 0, pitch: 0, zoom: 2, pan: Offset(10, -5));
      final centre = camera.project(_centre, canvasSize: _size);
      expect(centre.screen, const Offset(410, 295));

      final p = camera.project(const Offset(500, 300), canvasSize: _size);
      // 100 world px right of centre, doubled, plus pan.
      expect(p.screen.dx, closeTo(410 + 200, 1e-9));
      expect(p.screen.dy, closeTo(295, 1e-9));
      expect(p.scale, closeTo(2, 1e-9));
    });

    test('yaw turns the plane without changing the centre', () {
      const camera = GalaxyCamera(yaw: math.pi / 2, pitch: 0);
      final p = camera.project(const Offset(500, 300), canvasSize: _size);
      expect(p.screen.dx, closeTo(_centre.dx, 1e-9));
      expect(p.screen.dy, closeTo(_centre.dy, 1e-9));
      // The point swung toward the viewer: nearer than the pivot.
      expect(p.depth, lessThan(0));
      expect(p.scale, greaterThan(1));
    });

    test('pitch puts farther points higher and smaller', () {
      const camera = GalaxyCamera(yaw: 0, pitch: 0.9);
      final near = camera.project(const Offset(400, 200), canvasSize: _size);
      final far = camera.project(const Offset(400, 400), canvasSize: _size);
      expect(far.depth, greaterThan(near.depth));
      expect(far.scale, lessThan(near.scale));
      // Both still on the vertical centre line.
      expect(near.screen.dx, closeTo(_centre.dx, 1e-9));
      expect(far.screen.dx, closeTo(_centre.dx, 1e-9));
    });

    test('pitch clamps instead of flipping over', () {
      var camera = const GalaxyCamera(pitch: 0.5);
      camera = camera.orbit(dx: 0, dy: 100000);
      expect(camera.pitch, GalaxyCamera.maxPitch);
      camera = camera.orbit(dx: 0, dy: -100000);
      expect(camera.pitch, GalaxyCamera.minPitch);
    });

    test('zoom clamps', () {
      var camera = const GalaxyCamera();
      for (var i = 0; i < 20; i++) {
        camera = camera.zoomBy(2);
      }
      expect(camera.zoom, GalaxyCamera.maxZoom);
      for (var i = 0; i < 40; i++) {
        camera = camera.zoomBy(0.5);
      }
      expect(camera.zoom, GalaxyCamera.minZoom);
    });

    test('yaw wraps rather than growing without bound', () {
      var camera = const GalaxyCamera(yaw: 0);
      for (var i = 0; i < 100; i++) {
        camera = camera.orbit(dx: -1000, dy: 0);
      }
      expect(camera.yaw.abs(), lessThanOrEqualTo(math.pi + 1e-9));
    });

    test('projection is finite across the whole orbit range', () {
      for (final pitch in [
        GalaxyCamera.minPitch,
        0.5,
        0.95,
        GalaxyCamera.maxPitch
      ]) {
        for (final yaw in [-3.0, -1.0, 0.0, 1.0, 3.0]) {
          final camera = GalaxyCamera(yaw: yaw, pitch: pitch, zoom: 1);
          final p =
              camera.project(const Offset(100, 100), canvasSize: _size, z: 30);
          expect(p.screen.dx.isFinite, isTrue);
          expect(p.screen.dy.isFinite, isTrue);
          expect(p.scale.isFinite, isTrue);
          expect(p.scale, greaterThan(0));
        }
      }
    });

    test('a lifted point moves and scales differently from a flat one', () {
      const camera = GalaxyCamera(yaw: 0.7, pitch: 0.9);
      final flat = camera.project(const Offset(450, 320), canvasSize: _size);
      final lifted =
          camera.project(const Offset(450, 320), canvasSize: _size, z: 40);
      expect((lifted.screen - flat.screen).distance, greaterThan(1));
      expect(lifted.depth, isNot(closeTo(flat.depth, 1e-9)));
    });

    test('the plane point ignores elevation, and the stem closes at z=0', () {
      const camera = GalaxyCamera(yaw: 0.7, pitch: 0.9);
      final flat = camera.project(const Offset(450, 320), canvasSize: _size);
      final lifted =
          camera.project(const Offset(450, 320), canvasSize: _size, z: 60);
      // Same shadow whatever the height…
      expect(lifted.planeScreen, flat.planeScreen);
      // …and no stem at all for a point on the plane.
      expect((flat.screen - flat.planeScreen).distance, closeTo(0, 1e-9));
      expect((lifted.screen - lifted.planeScreen).distance, greaterThan(1));
    });

    test('fitTo frames every point inside the canvas', () {
      const camera = GalaxyCamera(yaw: 0.5, pitch: 0.9);
      const points = [
        Offset(100, 100),
        Offset(700, 150),
        Offset(200, 500),
        Offset(650, 520),
      ];
      final atRest = camera.copyWith(pan: Offset.zero, zoom: 1);
      var minX = double.infinity, maxX = double.negativeInfinity;
      var minY = double.infinity, maxY = double.negativeInfinity;
      for (final p in points) {
        final s = atRest.project(p, canvasSize: _size).screen;
        minX = math.min(minX, s.dx);
        maxX = math.max(maxX, s.dx);
        minY = math.min(minY, s.dy);
        maxY = math.max(maxY, s.dy);
      }
      final fitted = camera.fitTo(
        Rect.fromLTRB(minX, minY, maxX, maxY),
        canvasSize: _size,
      );
      for (final p in points) {
        final s = fitted.project(p, canvasSize: _size).screen;
        expect(s.dx, inInclusiveRange(0, _size.width));
        expect(s.dy, inInclusiveRange(0, _size.height));
      }
    });

    test('fitTo clamps and handles a degenerate bounds', () {
      const camera = GalaxyCamera();
      final fitted = camera.fitTo(
        const Rect.fromLTWH(399, 0, 0, 0),
        canvasSize: _size,
      );
      expect(fitted.zoom, GalaxyCamera.maxZoom);

      // All nodes on one line: the zero axis must not divide by zero.
      final line = camera.fitTo(
        const Rect.fromLTWH(400, 0, 0, 300),
        canvasSize: _size,
      );
      expect(line.zoom.isFinite, isTrue);
      expect(line.zoom, greaterThan(0));
    });
  });
}
