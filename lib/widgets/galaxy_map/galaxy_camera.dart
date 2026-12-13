import 'dart:math' as math;
import 'dart:ui';

/// One sector's place on screen after the 3D camera has projected it.
class GalaxyProjection {
  const GalaxyProjection({
    required this.screen,
    required this.planeScreen,
    required this.scale,
    required this.depth,
  });

  /// Where to draw it, in viewport space.
  final Offset screen;

  /// Where the same sector would sit with no height. The gap between this and
  /// [screen] is the sector's elevation, drawn as a stem so the cloud reads as
  /// layered rather than as a flat picture of one.
  final Offset planeScreen;

  /// Perspective + zoom scale. Larger is nearer, so a node's drawn radius and
  /// a marker's offset both multiply by this.
  final double scale;

  /// Rotated depth in world units. Positive is farther from the viewer.
  final double depth;
}

/// An orbit camera over the flat galaxy layout.
///
/// **The layout is not 3D and does not need to be.** Sector positions stay the
/// 2D force layout the map has always computed; this rotates and projects that
/// plane, and a small per-sector `z` offset (supplied by the caller) turns the
/// disc into a shallow cloud. That keeps every id-based behaviour -- selection,
/// filters, fog, routes, bookmarks -- untouched, because none of them ever
/// consumed a position.
///
/// Pure and Flutter-widget-free so the projection can be tested directly, and
/// so the painter and the hit tester are guaranteed to agree: they both get
/// their screen positions from here rather than each doing the trigonometry.
class GalaxyCamera {
  const GalaxyCamera({
    this.yaw = -0.35,
    this.pitch = 0.95,
    this.zoom = 1.0,
    this.pan = Offset.zero,
  });

  /// Rotation around the vertical axis, radians.
  final double yaw;

  /// Tilt: 0 is edge-on, pi/2 is straight down.
  final double pitch;

  final double zoom;

  /// Screen-space pan, in pixels.
  final Offset pan;

  /// Below ~5 degrees the disc degenerates to a line; above ~80 it is
  /// indistinguishable from the flat map.
  static const double minPitch = 0.08;
  static const double maxPitch = 1.40;

  static const double minZoom = 0.35;
  static const double maxZoom = 4.0;

  /// Perspective distance in world units. Large enough that a node's
  /// neighbours stay recognisably adjacent, small enough that near and far
  /// rings differ in size.
  static const double focalLength = 1100;

  static const double _orbitSensitivity = 0.006;
  static const double _pitchSensitivity = 0.005;

  GalaxyCamera copyWith({
    double? yaw,
    double? pitch,
    double? zoom,
    Offset? pan,
  }) =>
      GalaxyCamera(
        yaw: yaw ?? this.yaw,
        pitch: pitch ?? this.pitch,
        zoom: zoom ?? this.zoom,
        pan: pan ?? this.pan,
      );

  /// Drag-to-orbit. Dragging right spins the galaxy right; dragging down
  /// tilts toward a top-down view.
  GalaxyCamera orbit({required double dx, required double dy}) => copyWith(
        yaw: _wrap(yaw - dx * _orbitSensitivity),
        pitch: (pitch + dy * _pitchSensitivity).clamp(minPitch, maxPitch),
      );

  GalaxyCamera zoomBy(double factor) =>
      copyWith(zoom: (zoom * factor).clamp(minZoom, maxZoom));

  GalaxyCamera panBy(Offset delta) => copyWith(pan: pan + delta);

  GalaxyCamera reset() => const GalaxyCamera();

  /// Projects [world] (a canvas-space point from the 2D layout) onto screen.
  ///
  /// [z] lifts the point out of the plane; the caller supplies a small stable
  /// offset per sector. [canvasSize] is the viewport the layout was computed
  /// for, so the rotation pivots around its centre. [zoomOverride] exists so a
  /// caller can ask "where would this be at zoom 1" without constructing a
  /// second camera -- used to centre on a sector without the pan feeding back
  /// into itself.
  GalaxyProjection project(
    Offset world, {
    required Size canvasSize,
    double z = 0,
    double? zoomOverride,
  }) {
    final centre = Offset(canvasSize.width / 2, canvasSize.height / 2);
    final x = world.dx - centre.dx;
    final y = world.dy - centre.dy;

    // Yaw around the vertical axis.
    final cosY = math.cos(yaw);
    final sinY = math.sin(yaw);
    final x1 = x * cosY + z * sinY;
    final z1 = -x * sinY + z * cosY;

    // Pitch around the horizontal axis.
    final cosP = math.cos(pitch);
    final sinP = math.sin(pitch);
    final y2 = y * cosP - z1 * sinP;
    final depth = y * sinP + z1 * cosP;

    // The same point with no elevation, for the ground-plane stem.
    final x1p = x * cosY;
    final z1p = -x * sinY;
    final y2p = y * cosP - z1p * sinP;
    final depthP = y * sinP + z1p * cosP;

    final zoom = zoomOverride ?? this.zoom;

    // Positive depth is farther away, so it divides.
    final perspective = focalLength / (focalLength + depth);
    final scale = perspective * zoom;
    final planeScale = focalLength / (focalLength + depthP) * zoom;

    return GalaxyProjection(
      screen: centre + pan + Offset(x1 * scale, y2 * scale),
      planeScreen: centre + pan + Offset(x1p * planeScale, y2p * planeScale),
      scale: scale,
      depth: depth,
    );
  }

  /// A camera that frames [bounds] inside [canvasSize].
  ///
  /// [bounds] is what the content occupies at zoom 1 with no pan, which is the
  /// only frame in which the projection is linear in zoom (perspective does
  /// not depend on it). Used when entering 3D and by Reset View, so the whole
  /// local map is reachable without hunting for it by dragging.
  GalaxyCamera fitTo(
    Rect bounds, {
    required Size canvasSize,
    double margin = 0.85,
  }) {
    if (canvasSize.isEmpty) return this;
    // A degenerate bounds (all nodes on one line) is still framable: the
    // axis that has no extent must not divide by zero, and it imposes no
    // constraint.
    final width = math.max(bounds.width, 1.0);
    final height = math.max(bounds.height, 1.0);
    final zoom = (math.min(
              canvasSize.width / width,
              canvasSize.height / height,
            ) *
            margin)
        .clamp(minZoom, maxZoom);
    final centre = Offset(canvasSize.width / 2, canvasSize.height / 2);
    final fromCentre = bounds.center - centre;
    return copyWith(zoom: zoom, pan: -fromCentre * zoom);
  }

  static double _wrap(double angle) {
    const twoPi = math.pi * 2;
    var a = angle % twoPi;
    if (a > math.pi) a -= twoPi;
    if (a < -math.pi) a += twoPi;
    return a;
  }
}
