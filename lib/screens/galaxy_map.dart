import 'dart:math';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cosmic_trader/core/faction_colors.dart';
import 'package:cosmic_trader/core/tw_layout.dart';
import 'package:cosmic_trader/data/models/npc_ship.dart';
import 'package:cosmic_trader/data/models/faction.dart';
import 'package:cosmic_trader/data/models/player.dart';
import 'package:cosmic_trader/data/models/sector.dart';
import 'package:cosmic_trader/data/models/sector_knowledge.dart';
import 'package:cosmic_trader/data/storage/universe_storage.dart';
import 'package:cosmic_trader/widgets/star_field.dart';
import 'package:cosmic_trader/services/sector_knowledge_service.dart';
import 'package:cosmic_trader/widgets/sector_knowledge/sector_knowledge_style.dart';
// TODO: adjust this path to wherever you place galaxy_hit_test.dart in your
// project. Following galaxymap_upgrade.md's proposed layout here:
import 'package:cosmic_trader/widgets/galaxy_map/galaxy_hit_test.dart';
// TODO: adjust these two paths to match wherever you place the extracted
// painter files in your project.
import 'package:cosmic_trader/widgets/galaxy_map/galaxy_camera.dart';
import 'package:cosmic_trader/widgets/galaxy_map/minimap_painter.dart';
import 'package:cosmic_trader/widgets/galaxy_map/galaxy_map_painter.dart';
// Drop galaxy_map_extras.dart next to the other galaxy_map files.
import 'package:cosmic_trader/widgets/galaxy_map/galaxy_map_extras.dart';

class GalaxyMap extends StatefulWidget {
  final int currentSectorId;
  final ValueChanged<int>? onSectorSelected;
  final List<NpcShip> npcs;

  /// Owning player for per-player exploration isolation (storage
  /// review H2). Empty scopes to the shared bucket (tests, early UI).
  final String playerId;

  /// Owning pilot, used to price stored intel at the current faction standing.
  /// Null in tests and early callers that do not need standing-adjusted prices.
  final Player? player;

  /// When false, every sector is drawn and detailed as visited. Defaults to
  /// true so a caller that forgets the setting keeps the historical view
  /// rather than accidentally revealing the galaxy.
  final bool fogOfWar;

  const GalaxyMap({
    super.key,
    required this.currentSectorId,
    this.onSectorSelected,
    this.npcs = const [],
    this.playerId = '',
    this.player,
    this.fogOfWar = true,
  });

  @override
  State<GalaxyMap> createState() => _GalaxyMapState();
}

class _GalaxyMapState extends State<GalaxyMap> with TickerProviderStateMixin {
  List<Sector> _sectors = [];
  // Sector Cache: O(1) id -> Sector lookup, rebuilt whenever _sectors
  // changes. Replaces repeated `_sectors.firstWhere((s) => s.id == x)`
  // scans, which were O(n) each and scattered across build methods.
  Map<int, Sector> _sectorIndex = {};
  bool _loading = true;
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  int? _selectedSectorId;
  bool _showForceLayout = true;
  int? _lastCenteredSectorId;
  bool _showStarfield = true;

  // Force-directed layout positions
  Map<int, Offset> _nodePositions = {};
  Set<int>? _localSectorIds;
  Size? _lastCanvasSize;
  double _scaledNodeRadius = 10;

  final TransformationController _transformationController =
      TransformationController();

  final GlobalKey _canvasKey = GlobalKey();
  late final AnimationController _starAnimController;

  // IMPROVEMENT: Added pulse controller for current sector animation
  late final AnimationController _pulseController;

  // IMPROVEMENT: Added async layout tracking
  bool _layoutInProgress = false;

  // IMPROVEMENT: Added search navigation state
  int _searchResultIndex = 0;
  List<Sector> _searchResults = [];

  // IMPROVEMENT: Added fog of war / exploration state
  Set<int> _visitedSectors = {};
  Set<int> _discoveredSectors = {};

  // Notes / bookmarks / route / camera animation
  final SectorKnowledgeService _knowledge = SectorKnowledgeService.instance;
  final Set<GalaxyFilter> _filters = {};
  Set<int>? _visibleSectorIds;
  List<int> _route = const [];
  Offset? _pointerDownPos;
  late final AnimationController _cameraController;
  double _camFromScale = 1, _camToScale = 1;
  Offset _camFromT = Offset.zero, _camToT = Offset.zero;

  static const int fedSpaceEnd = 9;

  // ── 3D view ──────────────────────────────────────────────────────────
  // The layout stays 2D; this camera only projects it. Every id-based
  // behaviour (selection, filters, fog, routes) is untouched.
  bool _is3D = false;
  GalaxyCamera _camera3D = const GalaxyCamera();
  Offset _lastFocalPoint = Offset.zero;
  double _lastGestureScale = 1;
  bool _gesturePan = false;

  /// Pointer currently dragging the camera with a secondary/middle mouse
  /// button. The scale recogniser only claims the primary button, so this is
  /// how a mouse pans without holding Shift.
  int? _panPointer;
  Offset _lastPanPoint = Offset.zero;

  @override
  void initState() {
    super.initState();
    _starAnimController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 4),
    )..repeat();

    // IMPROVEMENT: Initialize pulse controller
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    )..repeat();

    _cameraController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 550),
    )..addListener(_onCameraTick);
    _knowledge.addListener(_onKnowledgeChanged);

    // IMPROVEMENT: Initialize visited sectors (mock exploration for demo)
    _visitedSectors = {widget.currentSectorId};

    _loadSectors();
  }

  /// O(1) sector lookup by id, falling back to the first sector if the id
  /// isn't found (matches the previous firstWhere(... orElse: ...) behavior).
  Sector _sectorById(int? id) {
    return _sectorIndex[id] ?? _sectors.first;
  }

  /// Records that the pilot is in [sectorId], with a live intel snapshot.
  ///
  /// Knowledge is written by the shell on every sector change; this screen
  /// only mirrors that. Keeping a second writer here is what produced
  /// double-counted visits in the first place, so the map reads and never
  /// marks.
  void _refreshCurrentSectorKnowledge() {
    if (!widget.fogOfWar) {
      // Fog off is a display choice, not a rewrite of the pilot's log: the
      // stored knowledge is untouched and comes back when the toggle does.
      final all = {for (final s in _sectors) s.id, widget.currentSectorId};
      _visitedSectors = all;
      _discoveredSectors = all;
      return;
    }
    _visitedSectors = {..._knowledge.visitedSectors, widget.currentSectorId};
    _discoveredSectors = {
      for (final k in _knowledge.entries)
        if (k.discovered) k.sectorId,
    };
  }

  @override
  void dispose() {
    _starAnimController.dispose();
    _pulseController.dispose(); // IMPROVEMENT: Dispose pulse controller
    _knowledge.removeListener(_onKnowledgeChanged);
    _cameraController.dispose();
    _searchController.dispose();
    _transformationController.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(GalaxyMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.fogOfWar != oldWidget.fogOfWar) {
      setState(_refreshCurrentSectorKnowledge);
    }
    if (widget.currentSectorId != oldWidget.currentSectorId) {
      _lastCenteredSectorId = null; // force re-center
      _refreshCurrentSectorKnowledge();
      _centerOnCurrentSector();
    }
  }

  void _centerOnCurrentSector() {
    if (_nodePositions.isEmpty || _lastCanvasSize == null) {
      _lastCenteredSectorId = null;
      return;
    }
    _centerOnSector(widget.currentSectorId, animate: false);
  }

  Future<void> _loadSectors() async {
    try {
      // 1. Load persisted knowledge from disk (scoped to this player).
      await _knowledge.attach(widget.playerId);
      _refreshCurrentSectorKnowledge();

      // 2. Load universe.
      await UniverseStorage.instance.ensureUniverse();
      final sectors = await UniverseStorage.instance.loadUniverse();
      if (!mounted) return;
      setState(() {
        _sectors = sectors;
        _sectorIndex = {for (final s in sectors) s.id: s};
        _loading = false;
        _nodePositions = {};
        _lastCanvasSize = null;
        // After the sector list: with fog off, "everything is visited" can
        // only be answered once there is an everything.
        _refreshCurrentSectorKnowledge();
        _recomputeVisibleSectors();
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to load galaxy: $e'),
          backgroundColor: Colors.red.shade800,
        ),
      );
    }
  }

  void _ensurePositions(Size canvasSize) {
    if (_sectors.isEmpty || canvasSize.isEmpty || _layoutInProgress) return;
    if (_lastCanvasSize == canvasSize &&
        _nodePositions.isNotEmpty &&
        _lastCenteredSectorId == widget.currentSectorId) {
      return;
    }

    _lastCanvasSize = canvasSize;
    _scaledNodeRadius = max(8.0, min(canvasSize.width, canvasSize.height) / 50);

    // IMPROVEMENT: Trigger async layout instead of blocking UI
    _computeLayoutAsync(canvasSize);
  }

  // IMPROVEMENT: Async layout computation to prevent frame drops
  Future<void> _computeLayoutAsync(Size canvasSize) async {
    if (_layoutInProgress) return;
    _layoutInProgress = true;

    final localIds = <int>{};
    final queue = <int>[widget.currentSectorId];
    localIds.add(widget.currentSectorId);

    while (queue.isNotEmpty && localIds.length < 40) {
      final id = queue.removeAt(0);
      final sector = _sectorById(id);
      for (final warpId in sector.warpRoutes) {
        if (!localIds.contains(warpId) && localIds.length < 40) {
          localIds.add(warpId);
          queue.add(warpId);
        }
      }
    }

    if (localIds.length < 40) {
      final current = _sectorById(widget.currentSectorId);
      final sorted = _sectors.where((s) => !localIds.contains(s.id)).toList()
        ..sort((a, b) {
          final da = pow(a.x - current.x, 2) + pow(a.y - current.y, 2);
          final db = pow(b.x - current.x, 2) + pow(b.y - current.y, 2);
          return da.compareTo(db);
        });
      for (final s in sorted) {
        if (localIds.length >= 40) break;
        localIds.add(s.id);
      }
    }

    final center = Offset(canvasSize.width / 2, canvasSize.height / 2);
    final radius = min(canvasSize.width, canvasSize.height) * 0.35;
    final angleStep = 2 * pi / localIds.length;
    final newPositions = <int, Offset>{};
    var i = 0;
    for (final id in localIds) {
      final angle = angleStep * i++;
      newPositions[id] =
          center + Offset(cos(angle) * radius, sin(angle) * radius);
    }

    // Run force layout in chunks
    final scale = min(canvasSize.width, canvasSize.height) / 800.0;
    final connectionDist = 140.0 * scale;
    final repulsionStrength = 20000.0 * scale;
    final springStrength = 0.04;
    final damping = 0.85;
    const totalIterations = 150;
    const chunkSize = 30;

    final activeList = localIds.toList();
    var positions = Map<int, Offset>.from(newPositions);
    final velocities = <int, Offset>{};
    for (final id in localIds) {
      velocities[id] = Offset.zero;
    }

    for (var start = 0; start < totalIterations; start += chunkSize) {
      final end = min(start + chunkSize, totalIterations);
      for (var iter = start; iter < end; iter++) {
        final forces = <int, Offset>{};
        for (final id in localIds) {
          forces[id] = Offset.zero;
        }

        for (var ii = 0; ii < activeList.length; ii++) {
          for (var j = ii + 1; j < activeList.length; j++) {
            final id1 = activeList[ii];
            final id2 = activeList[j];
            final pos1 = positions[id1]!;
            final pos2 = positions[id2]!;
            final dx = pos2.dx - pos1.dx;
            final dy = pos2.dy - pos1.dy;
            final dist = sqrt(dx * dx + dy * dy);
            if (dist > 0) {
              final force = repulsionStrength / (dist * dist);
              final fx = (dx / dist) * force;
              final fy = (dy / dist) * force;
              forces[id1] = forces[id1]! - Offset(fx, fy);
              forces[id2] = forces[id2]! + Offset(fx, fy);
            }
          }
        }

        for (final sector in _sectors) {
          if (!localIds.contains(sector.id)) continue;
          for (final warpId in sector.warpRoutes) {
            if (!localIds.contains(warpId)) continue;
            final pos1 = positions[sector.id];
            final pos2 = positions[warpId];
            if (pos1 == null || pos2 == null) continue;
            final dx = pos2.dx - pos1.dx;
            final dy = pos2.dy - pos1.dy;
            final dist = sqrt(dx * dx + dy * dy);
            if (dist > 0) {
              final force = (dist - connectionDist) * springStrength;
              final fx = (dx / dist) * force;
              final fy = (dy / dist) * force;
              forces[sector.id] = forces[sector.id]! + Offset(fx, fy);
              forces[warpId] = forces[warpId]! - Offset(fx, fy);
            }
          }
        }

        for (final id in localIds) {
          final force = forces[id]!;
          final vel = velocities[id]!;
          velocities[id] = (vel + force) * damping;
          positions[id] = positions[id]! + velocities[id]!;
        }
      }
      // Yield to the framework between chunks
      await Future.delayed(Duration.zero);
      if (!mounted) return;
    }

    if (!mounted) return;
    setState(() {
      _nodePositions = positions;
      _localSectorIds = localIds;
    });

    _lastCenteredSectorId = widget.currentSectorId;
    _centerOnCurrentSector();
    _layoutInProgress = false;
  }

  /// Centers the camera on a sector. Keeps the current zoom unless [scale]
  /// is given, and glides there unless [animate] is false.
  void _centerOnSector(int sectorId, {bool animate = true, double? scale}) {
    final pos = _nodePositions[sectorId];
    if (pos == null || _lastCanvasSize == null) return;
    final size = _lastCanvasSize!;

    if (_is3D) {
      if (scale != null) {
        _camera3D = _camera3D.copyWith(
          zoom: scale.clamp(GalaxyCamera.minZoom, GalaxyCamera.maxZoom),
        );
      }
      // No setState: the map repaints from the pulse animation every frame,
      // and the camera is read there. A 3D jump has no InteractiveViewer
      // matrix to animate, so the next frame is the animation.
      final base = _camera3D.copyWith(pan: Offset.zero).project(
            pos,
            canvasSize: size,
            z: _depthFor(sectorId, size),
          );
      _camera3D = _camera3D.copyWith(
        pan: Offset(size.width / 2, size.height / 2) - base.screen,
      );
      return;
    }

    final m = _transformationController.value;
    final s = scale ?? m.getMaxScaleOnAxis();
    final target =
        Offset(size.width / 2 - pos.dx * s, size.height / 2 - pos.dy * s);

    if (!animate) {
      _cameraController.stop();
      _transformationController.value = Matrix4.diagonal3Values(s, s, 1)
        ..setTranslationRaw(target.dx, target.dy, 0);
      return;
    }
    _camFromScale = m.getMaxScaleOnAxis();
    _camFromT = Offset(m.storage[12], m.storage[13]);
    _camToScale = s;
    _camToT = target;
    _cameraController.forward(from: 0);
  }

  void _onCameraTick() {
    final t = Curves.easeInOutCubic.transform(_cameraController.value);
    final s = _camFromScale + (_camToScale - _camFromScale) * t;
    final o = Offset.lerp(_camFromT, _camToT, t)!;
    _transformationController.value = Matrix4.diagonal3Values(s, s, 1)
      ..setTranslationRaw(o.dx, o.dy, 0);
  }

  void _onKnowledgeChanged() {
    if (!mounted) return;
    setState(() {
      _refreshCurrentSectorKnowledge();
      _recomputeVisibleSectors();
    });
  }

  // ── 3D projection ───────────────────────────────────────────────────

  /// A small, stable lift out of the map plane, in world pixels.
  ///
  /// Decorative only: it makes the tilted disc read as a cloud rather than a
  /// sheet, and it deliberately does not change warp adjacency or the 2D
  /// layout. Deterministic from the sector id so the galaxy does not shimmer
  /// between frames or reshuffle between launches.
  double _depthFor(int id, Size size) {
    // 16% of the short side: enough that near and far sectors visibly differ
    // in size and the stems are legible when the disc is tilted, small enough
    // that warp adjacency is still readable.
    final amp = min(size.width, size.height) * 0.16;
    var h = (id * 2654435761) & 0x7fffffff;
    h = ((h ^ (h >> 13)) * 1274126177) & 0x7fffffff;
    final unit = (h % 1000) / 1000.0;
    return (unit * 2 - 1) * amp;
  }

  /// Projects every laid-out sector through [camera].
  ///
  /// The painter and the hit tester both consume this map, so the thing drawn
  /// and the thing tapped are the same point by construction.
  Map<int, GalaxyProjection> _projectAll(Size size, {GalaxyCamera? camera}) {
    final cam = camera ?? _camera3D;
    return {
      for (final id in _nodePositions.keys)
        id: cam.project(
          _nodePositions[id]!,
          canvasSize: size,
          z: _depthFor(id, size),
        ),
    };
  }

  void _toggle3D() {
    setState(() {
      _is3D = !_is3D;
      if (_is3D) {
        _camera3D = const GalaxyCamera();
        _fit3DToContent();
      }
    });
  }

  /// Frames the whole local map in the viewport.
  ///
  /// Without this, a tilted disc can put sectors off every edge at once and
  /// there is no drag that brings them all back. Called on entering 3D and by
  /// Reset View, which is the way out of any camera state.
  void _fit3DToContent() {
    final size = _lastCanvasSize;
    if (size == null || _nodePositions.isEmpty) return;
    final base = _camera3D.copyWith(pan: Offset.zero, zoom: 1);
    var minX = double.infinity, maxX = double.negativeInfinity;
    var minY = double.infinity, maxY = double.negativeInfinity;
    for (final id in _nodePositions.keys) {
      final p = base.project(
        _nodePositions[id]!,
        canvasSize: size,
        z: _depthFor(id, size),
      );
      minX = min(minX, p.screen.dx);
      maxX = max(maxX, p.screen.dx);
      minY = min(minY, p.screen.dy);
      maxY = max(maxY, p.screen.dy);
    }
    _camera3D = _camera3D.fitTo(
      Rect.fromLTRB(minX, minY, maxX, maxY),
      canvasSize: size,
    );
  }

  /// Reset view: in 3D it returns to the default orbit and reframes, because
  /// "reset" there means the camera, not just the pan.
  void _resetView() {
    if (_is3D) {
      _camera3D = const GalaxyCamera();
      _fit3DToContent();
      return;
    }
    _centerOnSector(widget.currentSectorId, scale: 1);
  }

  void _on3DScaleStart(ScaleStartDetails details) {
    _lastFocalPoint = details.localFocalPoint;
    _lastGestureScale = 1.0;
    _gesturePan = HardwareKeyboard.instance.isShiftPressed;
  }

  /// One finger orbits, two fingers pinch/pan, Shift-drag pans.
  ///
  /// Deliberately no `setState`: the map is inside the pulse `AnimatedBuilder`
  /// and repaints every frame, so the camera is read on the next frame without
  /// rebuilding the whole screen (a setState here would rebuild the search
  /// bar, minimap and legend at pointer rate).
  void _on3DScaleUpdate(ScaleUpdateDetails details) {
    final delta = details.localFocalPoint - _lastFocalPoint;
    _lastFocalPoint = details.localFocalPoint;
    if (details.pointerCount >= 2) {
      final factor =
          _lastGestureScale <= 0 ? 1.0 : details.scale / _lastGestureScale;
      _lastGestureScale = details.scale;
      _camera3D = _camera3D.zoomBy(factor).panBy(delta);
    } else if (_gesturePan) {
      _camera3D = _camera3D.panBy(delta);
    } else {
      _camera3D = _camera3D.orbit(dx: delta.dx, dy: delta.dy);
    }
  }

  void _on3DPointerSignal(PointerSignalEvent event) {
    if (event is PointerScrollEvent) {
      _camera3D = _camera3D.zoomBy(event.scrollDelta.dy > 0 ? 0.92 : 1.08);
    }
  }

  void _on3DPointerDown(PointerDownEvent event) {
    const panButtons = kSecondaryMouseButton | kMiddleMouseButton;
    if (event.kind == PointerDeviceKind.mouse &&
        event.buttons & panButtons != 0) {
      _panPointer = event.pointer;
      _lastPanPoint = event.localPosition;
    }
  }

  void _on3DPointerMove(PointerMoveEvent event) {
    if (_panPointer != event.pointer) return;
    _camera3D = _camera3D.panBy(event.localPosition - _lastPanPoint);
    _lastPanPoint = event.localPosition;
  }

  void _on3DPointerUp(PointerEvent event) {
    if (_panPointer == event.pointer) _panPointer = null;
  }

  /// Route to show: only while its destination is selected and the player
  /// hasn't moved since it was plotted.
  List<int> get _activeRoute => (_route.length > 1 &&
          _route.last == _selectedSectorId &&
          _route.first == widget.currentSectorId)
      ? _route
      : const [];

  void _plotCourse(int targetId) {
    final path =
        GalaxyRoute.find(_sectorIndex, widget.currentSectorId, targetId);
    setState(() => _route = path);
    if (path.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No known route to that sector.')),
      );
    }
  }

  Future<void> _openBookmarks() async {
    final id = await showBookmarksSheet(
      context,
      sectorIndex: _sectorIndex,
      currentSectorId: widget.currentSectorId,
      knowledge: _knowledge.all,
    );
    if (id == null || !mounted) return;
    setState(() => _selectedSectorId = id);
    if (_nodePositions.containsKey(id)) {
      _centerOnSector(id);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Sector #$id is outside the local map view.')),
      );
    }
  }

  /// Bookmark + Plot course buttons and the sector log card.
  Widget _sectorActions(Sector sector) {
    final isHere = sector.id == widget.currentSectorId;
    final routing = _activeRoute.isNotEmpty;
    final bookmarked = _knowledge.isBookmarked(sector.id);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => _knowledge.toggleBookmark(sector.id),
                icon: Icon(bookmarked ? Icons.bookmark : Icons.bookmark_border),
                label: Text(bookmarked ? 'Bookmarked' : 'Bookmark'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: isHere ? null : () => _plotCourse(sector.id),
                icon: const Icon(Icons.route),
                label: Text(routing
                    ? '${_activeRoute.length - 1} jump${_activeRoute.length == 2 ? '' : 's'}'
                    : 'Plot course'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        SectorKnowledgeCard(
          key: ValueKey(sector.id),
          sectorId: sector.id,
          sectorName: _visitedSectors.contains(sector.id) ? sector.name : null,
          player: widget.player,
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 16),
            Text('Loading galaxy data...'),
          ],
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth > TWLayout.largeScreenMinWidth) {
          return _buildLargeScreenLayout(constraints);
        }
        return _buildSmallScreenLayout();
      },
    );
  }

  Widget _buildSmallScreenLayout() {
    return Column(
      children: [
        _searchBar(),
        Expanded(
          child: Stack(
            children: [
              _galaxyMapView(),
              if (_selectedSectorId != null)
                Positioned(
                  bottom: 16,
                  left: 16,
                  right: 16,
                  child: _sectorDetailCard(_sectorById(_selectedSectorId)),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildLargeScreenLayout(BoxConstraints constraints) {
    return Row(
      children: [
        Expanded(
          flex: 3,
          child: Column(
            children: [
              _searchBar(),
              Expanded(
                child: Stack(
                  children: [
                    _galaxyMapView(),
                  ],
                ),
              ),
            ],
          ),
        ),
        const VerticalDivider(thickness: 1, width: 1),
        Expanded(
          flex: 2,
          child: _selectedSectorId != null
              ? _sectorDetailPanel(_sectorById(_selectedSectorId))
              : _emptyDetailPanel(),
        ),
      ],
    );
  }

  // IMPROVEMENT: Upgraded Search Bar with Navigation
  Widget _searchBar() {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchController,
                  decoration: InputDecoration(
                    hintText: 'Search sectors...',
                    prefixIcon: const Icon(Icons.search_rounded),
                    suffixIcon: _searchQuery.isNotEmpty
                        ? Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (_searchResults.length > 1) ...[
                                IconButton(
                                  icon: const Icon(Icons.keyboard_arrow_up,
                                      size: 20),
                                  onPressed: () {
                                    _searchResultIndex = (_searchResultIndex -
                                            1)
                                        .clamp(0, _searchResults.length - 1);
                                    _navigateToSearchResult();
                                  },
                                ),
                                IconButton(
                                  icon: const Icon(Icons.keyboard_arrow_down,
                                      size: 20),
                                  onPressed: () {
                                    _searchResultIndex = (_searchResultIndex +
                                            1)
                                        .clamp(0, _searchResults.length - 1);
                                    _navigateToSearchResult();
                                  },
                                ),
                              ],
                              IconButton(
                                icon: const Icon(Icons.clear_rounded),
                                onPressed: () {
                                  _searchController.clear();
                                  _updateSearch('');
                                },
                              ),
                            ],
                          )
                        : null,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onChanged: _updateSearch,
                ),
              ),
              const SizedBox(width: 4),
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: Icon(
                  _is3D
                      ? Icons.threed_rotation_rounded
                      : Icons.view_in_ar_rounded,
                  color: _is3D ? Theme.of(context).colorScheme.primary : null,
                ),
                onPressed: _toggle3D,
                tooltip: _is3D ? 'Switch to 2D map' : 'Switch to 3D view',
              ),
              const SizedBox(width: 4),
              IconButton(
                icon: Icon(
                    _showForceLayout ? Icons.auto_awesome : Icons.grid_view),
                onPressed: () {
                  setState(() {
                    _showForceLayout = !_showForceLayout;
                    _lastCanvasSize = null; // force recompute
                  });
                },
                tooltip: 'Toggle layout',
              ),
              IconButton(
                icon: const Icon(Icons.restore),
                onPressed: _resetView,
                tooltip: 'Reset view',
              ),
              ListenableBuilder(
                listenable: _knowledge,
                builder: (context, _) {
                  final n = _knowledge.bookmarkedSectors.length;
                  return IconButton(
                    icon: Badge(
                      isLabelVisible: n > 0,
                      label: Text('$n'),
                      child: const Icon(Icons.bookmarks_rounded),
                    ),
                    onPressed: _openBookmarks,
                    tooltip: 'Bookmarks & notes',
                  );
                },
              ),
              IconButton(
                icon: Icon(_showStarfield
                    ? Icons.stars_rounded
                    : Icons.stars_outlined),
                onPressed: () =>
                    setState(() => _showStarfield = !_showStarfield),
                tooltip: 'Toggle starfield',
              ),
            ],
          ),
          const SizedBox(height: 8),
          _filterChips(),
        ],
      ),
    );
  }

  /// Map filters. They only ever *hide things the player already knows*, so
  /// `ports`/`hazards`/`owned` never match an unvisited sector: a filter that
  /// revealed which unexplored sector holds a port would be a fog-of-war leak
  /// wearing a convenience's clothes.
  Widget _filterChips() {
    return SizedBox(
      height: 34,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          for (final f in GalaxyFilter.values)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: FilterChip(
                label: Text(f.label, style: const TextStyle(fontSize: 11)),
                avatar: Icon(f.icon, size: 14),
                selected: _filters.contains(f),
                visualDensity: VisualDensity.compact,
                onSelected: (on) => setState(() {
                  if (on) {
                    _filters.add(f);
                  } else {
                    _filters.remove(f);
                  }
                  _recomputeVisibleSectors();
                }),
              ),
            ),
        ],
      ),
    );
  }

  bool _matchesFilters(Sector s) {
    if (_filters.isEmpty) return true;
    final k = _knowledge[s.id];
    for (final f in _filters) {
      if (galaxyFilterMatches(f, s, k)) return true;
    }
    return false;
  }

  /// Recomputes the dimmed-node set once per change.
  ///
  /// The painter sits under the pulse `AnimatedBuilder`, so anything computed
  /// inline there runs at 60fps; matching every sector against every active
  /// filter on each frame is pure waste for a value that only changes when a
  /// filter, the universe or the log does.
  void _recomputeVisibleSectors() {
    _visibleSectorIds = _filters.isEmpty
        ? null
        : {
            for (final s in _sectors)
              if (_matchesFilters(s)) s.id,
          };
  }

  // IMPROVEMENT: Search Navigation Logic
  void _updateSearch(String query) {
    _searchQuery = query;
    if (query.isEmpty) {
      _searchResults = [];
      _searchResultIndex = 0;
    } else {
      final q = query.toLowerCase();
      _searchResults = _sectors
          .where((s) =>
              _nodePositions.containsKey(s.id) &&
              (s.id.toString().contains(query) ||
                  // names only searchable once visited (fog of war)
                  (_visitedSectors.contains(s.id) &&
                      s.name.toLowerCase().contains(q)) ||
                  _knowledgeMatches(s.id, q)))
          .toList();
      _searchResultIndex = 0;
      if (_searchResults.isNotEmpty) {
        _navigateToSearchResult();
      }
    }
    setState(() {});
  }

  /// Notes and tags are the player's own writing, so they are searchable even
  /// for a sector they have only marked from the map.
  bool _knowledgeMatches(int sectorId, String lowerQuery) {
    final k = _knowledge[sectorId];
    if (k == null) return false;
    return k.notes.toLowerCase().contains(lowerQuery) ||
        k.tags.any((t) => t.label.toLowerCase().contains(lowerQuery));
  }

  void _navigateToSearchResult() {
    if (_searchResults.isEmpty) return;
    final sector = _searchResults[_searchResultIndex];
    _centerOnSector(sector.id);
    setState(() {
      _selectedSectorId = sector.id;
      // Note: searching for a sector only selects/centers it on the map —
      // it does NOT mark it visited. Fog of war should only clear when the
      // player actually flies there (see didUpdateWidget).
    });
  }

  Widget _galaxyMapView() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final cs = Theme.of(context).colorScheme;
        final canvasSize = Size(constraints.maxWidth, constraints.maxHeight);

        _ensurePositions(canvasSize);

        return Stack(
          children: [
            if (_showStarfield)
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(
                    painter: StarfieldPainter(
                      size: canvasSize,
                      animation: _starAnimController,
                      starCount: 240,
                    ),
                  ),
                ),
              ),
            Positioned.fill(
              child: _is3D
                  ? _build3DMap(canvasSize, cs)
                  : _build2DMap(canvasSize, cs),
            ),
            if (_is3D)
              Positioned(
                left: 16,
                top: 16,
                child: IgnorePointer(
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: cs.surface.withValues(alpha: 0.8),
                      borderRadius: BorderRadius.circular(8),
                      border:
                          Border.all(color: cs.outline.withValues(alpha: 0.2)),
                    ),
                    child: Text(
                      'Drag to orbit · Scroll/pinch to zoom · '
                      'Shift-drag or right-drag to pan',
                      style: TextStyle(
                        fontSize: 10,
                        color: cs.onSurface.withValues(alpha: 0.6),
                      ),
                    ),
                  ),
                ),
              ),
            // IMPROVEMENT: Minimap Overlay
            if (_lastCanvasSize != null && _nodePositions.isNotEmpty)
              Positioned(
                top: 16,
                right: 16,
                child: Container(
                  width: 120,
                  height: 120,
                  decoration: BoxDecoration(
                    color: cs.surface.withValues(alpha: 0.8),
                    borderRadius: BorderRadius.circular(8),
                    border:
                        Border.all(color: cs.outline.withValues(alpha: 0.3)),
                  ),
                  child: ListenableBuilder(
                    listenable: _transformationController,
                    builder: (context, _) => CustomPaint(
                      painter: MinimapPainter(
                        positions: _nodePositions,
                        localSectorIds: _localSectorIds,
                        currentSectorId: widget.currentSectorId,
                        selectedSectorId: _selectedSectorId,
                        viewportTransform: _transformationController.value,
                        canvasSize: _lastCanvasSize!,
                        colors: cs,
                        // In 3D the minimap is a top-down overview, not a
                        // viewport rectangle: the camera is an orbit, so a
                        // rect of the 2D pan matrix would describe a view
                        // that no longer exists.
                        showViewport: !_is3D,
                      ),
                    ),
                  ),
                ),
              ),
            // IMPROVEMENT: Legend Overlay
            Positioned(
              bottom: 16,
              right: 16,
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: cs.surface.withValues(alpha: 0.9),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: cs.outline.withValues(alpha: 0.2)),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Legend',
                        style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: cs.onSurface.withValues(alpha: 0.6))),
                    const SizedBox(height: 6),
                    _legendItem(const Color(0xFFFFC107), 'Current Sector'),
                    _legendItem(cs.primary, 'FedSpace'),
                    _legendItem(
                        cs.onSurface.withValues(alpha: 0.4), 'Uncharted'),
                    _legendItem(
                        cs.onSurface.withValues(alpha: 0.55), 'Discovered'),
                    _legendItem(const Color(0xFFFFC107), '⚑ Bookmarked'),
                    _legendItem(SectorTag.mission.color, '⚑ Mission'),
                    _legendItem(Colors.greenAccent, '◆ Port'),
                    _legendItem(Colors.brown, '● Planet'),
                    _legendItem(factionColor(FactionClass.trader), '● Trader'),
                    _legendItem(factionColor(FactionClass.duran), '● Duran'),
                    _legendItem(factionColor(FactionClass.vinari), '● Vinari'),
                    _legendItem(factionColor(FactionClass.pirate), '● Pirate'),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _build2DMap(Size canvasSize, ColorScheme cs) {
    return Stack(
      children: [
        Focus(
          autofocus: true,
          onKeyEvent: _onMapKeyEvent,
          child: InteractiveViewer(
            boundaryMargin: const EdgeInsets.all(500),
            transformationController: _transformationController,
            minScale: 0.1,
            maxScale: 5.0,
            child: SizedBox(
              key: _canvasKey,
              width: canvasSize.width,
              height: canvasSize.height,
              child: AnimatedBuilder(
                animation: _pulseController,
                builder: (context, child) => _paintStack(canvasSize, cs, null),
              ),
            ),
          ),
        ),
        Positioned.fill(
          child: Listener(
            behavior: HitTestBehavior.translucent,
            // NOTE: `event.localPosition` here is relative to this
            // Listener itself, which sits beside the InteractiveViewer in
            // an inner Stack -- i.e. viewport space, untouched by the
            // pan/zoom transform. _handleTap converts that into
            // canvas-content space itself.
            onPointerDown: (e) {
              _pointerDownPos = e.localPosition;
              _cameraController.stop(); // let the user take over
            },
            onPointerCancel: (_) => _pointerDownPos = null,
            onPointerUp: (e) {
              final down = _pointerDownPos;
              _pointerDownPos = null;
              // Only a tap if the pointer barely moved (not a pan).
              if (down != null && (e.localPosition - down).distance < 8) {
                _handleTap(e.localPosition);
              }
            },
          ),
        ),
      ],
    );
  }

  Widget _build3DMap(Size canvasSize, ColorScheme cs) {
    // Clipped on purpose: the projector can place a far sector outside the
    // viewport, and without this the lanes paint over the navigation rail and
    // the side panel. The 2D path gets the same guarantee from
    // InteractiveViewer's default clip.
    return ClipRect(
      key: const ValueKey('galaxy-3d-clip'),
      child: Focus(
        autofocus: true,
        onKeyEvent: _onMapKeyEvent,
        child: Listener(
          onPointerSignal: _on3DPointerSignal,
          onPointerDown: _on3DPointerDown,
          onPointerMove: _on3DPointerMove,
          onPointerUp: _on3DPointerUp,
          onPointerCancel: _on3DPointerUp,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onScaleStart: _on3DScaleStart,
            onScaleUpdate: _on3DScaleUpdate,
            onTapUp: (details) => _handleTap(details.localPosition),
            child: AnimatedBuilder(
              animation: _pulseController,
              builder: (context, child) {
                final projections = _projectAll(canvasSize);
                return _paintStack(canvasSize, cs, projections);
              },
            ),
          ),
        ),
      ),
    );
  }

  /// Both painters for one frame.
  ///
  /// [projections] is null in the flat view, which keeps the original 2D
  /// draw exactly as it was; in 3D both painters (and the hit tester) consume
  /// the same projected map, so markers, routes and taps cannot disagree with
  /// what was drawn.
  Widget _paintStack(
    Size canvasSize,
    ColorScheme cs,
    Map<int, GalaxyProjection>? projections,
  ) {
    return Stack(
      children: [
        CustomPaint(
          size: canvasSize,
          painter: GalaxyMapPainter(
            sectors: _sectors,
            positions: _nodePositions,
            projections: projections,
            // Only in 3D: the flat canvas is itself what pans, and the
            // nebula is painted into it.
            camera: projections == null ? null : _camera3D,
            localSectorIds: _localSectorIds,
            selectedSectorId: _selectedSectorId,
            currentSectorId: widget.currentSectorId,
            searchQuery: _searchQuery,
            colors: cs,
            nodeRadius: _scaledNodeRadius,
            npcs: widget.npcs,
            pulseValue: _pulseController.value,
            visitedSectors: _visitedSectors,
            discoveredSectors: _discoveredSectors,
            fedSpaceEnd: fedSpaceEnd,
            visibleSectorIds: _visibleSectorIds,
          ),
        ),
        IgnorePointer(
          child: CustomPaint(
            size: canvasSize,
            painter: GalaxyOverlayPainter(
              positions: _nodePositions,
              projections: projections,
              sectors: _sectorIndex,
              knowledge: _knowledge.all,
              route: _activeRoute,
              currentSectorId: widget.currentSectorId,
              fedSpaceEnd: fedSpaceEnd,
              nodeRadius: _scaledNodeRadius,
              t: _pulseController.value,
              colors: cs,
            ),
          ),
        ),
      ],
    );
  }

  // IMPROVEMENT: Legend Item Helper
  Widget _legendItem(Color color, String label) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
          const SizedBox(width: 6),
          Text(label, style: TextStyle(fontSize: 11)),
        ],
      ),
    );
  }

  KeyEventResult _onMapKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent || _lastCanvasSize == null) {
      return KeyEventResult.ignored;
    }
    const step = 30.0;
    if (_is3D) {
      // Arrows orbit the camera; the pulse animation repaints it.
      switch (event.logicalKey) {
        case LogicalKeyboardKey.arrowUp:
          _camera3D = _camera3D.orbit(dx: 0, dy: -step);
        case LogicalKeyboardKey.arrowDown:
          _camera3D = _camera3D.orbit(dx: 0, dy: step);
        case LogicalKeyboardKey.arrowLeft:
          _camera3D = _camera3D.orbit(dx: -step, dy: 0);
        case LogicalKeyboardKey.arrowRight:
          _camera3D = _camera3D.orbit(dx: step, dy: 0);
        case LogicalKeyboardKey.equal:
        case LogicalKeyboardKey.add:
          _camera3D = _camera3D.zoomBy(1.1);
        case LogicalKeyboardKey.minus:
          _camera3D = _camera3D.zoomBy(0.9);
        default:
          return KeyEventResult.ignored;
      }
      return KeyEventResult.handled;
    }
    Offset pan;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowUp:
        pan = const Offset(0, step);
      case LogicalKeyboardKey.arrowDown:
        pan = const Offset(0, -step);
      case LogicalKeyboardKey.arrowLeft:
        pan = const Offset(step, 0);
      case LogicalKeyboardKey.arrowRight:
        pan = const Offset(-step, 0);
      default:
        return KeyEventResult.ignored;
    }
    final current = _transformationController.value.clone();
    current.translateByDouble(pan.dx, pan.dy, 0.0, 1.0);
    _transformationController.value = current;
    return KeyEventResult.handled;
  }

  // IMPROVEMENT: Tap detection delegated to GalaxyHitTester so coordinate
  // math lives in exactly one place. Tolerance (+4px) is folded into the
  // radius passed in, matching the old inline behavior — GalaxyHitTester
  // itself doesn't know about tap-tolerance, that's a GalaxyMap concern.
  //
  // `viewportPosition` is in viewport space (untransformed by pan/zoom —
  // see the Listener above). We invert the current InteractiveViewer
  // transform ourselves to map it into canvas-content space, which is the
  // space _nodePositions live in.
  void _handleTap(Offset viewportPosition) {
    if (_is3D) {
      final size = _lastCanvasSize;
      if (size == null) return;
      // The 3D layer has no InteractiveViewer transform, so the tap is
      // already in the space the projection produces. Both come from the same
      // map, which is why a tap cannot land on a different node than the one
      // drawn under it.
      final projected = _projectAll(size);
      final hitTester = GalaxyHitTester(
        nodeRadius: max(_scaledNodeRadius * _camera3D.zoom + 4, 18),
      );
      final hitSectorId = hitTester.hitTest(
        canvasPosition: viewportPosition,
        sectorPositions: {
          for (final e in projected.entries) e.key: e.value.screen,
        },
      );
      setState(() => _selectedSectorId = hitSectorId);
      return;
    }

    final inverse = Matrix4.inverted(_transformationController.value);
    final canvasPos = MatrixUtils.transformPoint(inverse, viewportPosition);

    final scale = _transformationController.value.getMaxScaleOnAxis();
    // At least ~18 screen px of tolerance, whatever the zoom.
    final hitTester =
        GalaxyHitTester(nodeRadius: max(_scaledNodeRadius + 4, 18 / scale));
    final hitSectorId = hitTester.hitTest(
      canvasPosition: canvasPos,
      sectorPositions: _nodePositions,
    );

    setState(() {
      _selectedSectorId = hitSectorId;
      // Note: tapping a node only selects it — it does NOT mark it
      // visited. Only actually flying to a sector should clear fog of
      // war (see didUpdateWidget).
    });
  }

  // IMPROVEMENT: Compact detail panel shown for sectors the player hasn't
  // actually flown to yet. Deliberately withholds name/ports/planets/NPCs —
  // only what's visible from the outside (id, and that it connects here)
  // should ever be shown for an unvisited sector.
  /// Label for a move control, carrying the plotted course when there is one.
  ///
  /// The course is only "active" while it still starts where the pilot is and
  /// ends at the selected sector, so this cannot advertise jumps for a route
  /// the pilot has already left.
  String _travelLabel(Sector sector) {
    if (sector.id == widget.currentSectorId) return 'You are here';
    final route = _activeRoute;
    if (route.length > 1 && route.last == sector.id) {
      final jumps = route.length - 1;
      return 'Travel · $jumps jump${jumps == 1 ? '' : 's'}';
    }
    return 'Move to Sector #${sector.id}';
  }

  Widget _unknownSectorPanel(Sector sector) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Card(
            elevation: 0,
            color: cs.surfaceContainerHighest.withValues(alpha: 0.3),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  Icon(Icons.help_outline,
                      size: 40, color: cs.onSurface.withValues(alpha: 0.4)),
                  const SizedBox(height: 12),
                  Text(
                    'Unknown Sector',
                    style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: cs.onSurface.withValues(alpha: 0.7)),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Sector #${sector.id}',
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(color: cs.onSurface.withValues(alpha: 0.5)),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'You haven\'t explored this sector yet. Fly here to '
                    'reveal what it holds.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        color: cs.onSurface.withValues(alpha: 0.6),
                        fontSize: 13),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          _sectorActions(sector),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: sector.id == widget.currentSectorId
                  ? null
                  : () => widget.onSectorSelected?.call(sector.id),
              icon: const Icon(Icons.navigation_rounded),
              label: Text(_travelLabel(sector)),
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 16),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectorDetailPanel(Sector sector) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    if (!_visitedSectors.contains(sector.id)) {
      return _unknownSectorPanel(sector);
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Card(
            elevation: 0,
            color: cs.primaryContainer.withValues(alpha: 0.3),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  Text(
                    sector.name,
                    style: theme.textTheme.headlineSmall
                        ?.copyWith(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Sector #${sector.id}',
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(color: cs.onSurface.withValues(alpha: 0.6)),
                  ),
                  const SizedBox(height: 8),
                  if (sector.id <= fedSpaceEnd)
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: cs.primary.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        'FedSpace',
                        style: TextStyle(
                            color: cs.primary,
                            fontSize: 12,
                            fontWeight: FontWeight.bold),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Card(
            elevation: 0,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Details',
                      style: theme.textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 12),
                  _detailRow(cs, 'Coordinates', sector.quadrant),
                  _detailRow(cs, 'Warp Routes',
                      '${sector.warpRoutes.length} connections'),
                  _detailRow(
                      cs,
                      'NPCs',
                      (sector.traderCount +
                              sector.duranCount +
                              sector.vinariCount +
                              sector.pirateCount)
                          .toString()),
                  _detailRow(cs, 'Port', sector.hasPort ? 'Yes' : 'No'),
                  if (sector.hasPlanet)
                    _detailRow(
                      cs,
                      sector.planets.length == 1
                          ? 'Planet'
                          : 'Planets (${sector.livingPlanets.length})',
                      sector.planets.length == 1
                          ? sector.planets.first.planetType
                          // More than one world: the types are the interesting
                          // fact, and a joined list of three is exactly what
                          // tells a player this sector is worth a stop.
                          : sector.livingPlanets
                              .map((p) => p.planetType)
                              .toSet()
                              .join(', '),
                    ),
                  if (sector.anomaly != null)
                    _detailRow(cs, 'Anomaly', sector.anomaly!),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          // IMPROVEMENT: Tappable Warp Connections
          Card(
            elevation: 0,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Warp Connections',
                      style: theme.textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  ...sector.warpRoutes.map((warpId) {
                    final targetSector = _sectorIndex[warpId] ?? sector;
                    final isFedTarget = targetSector.id <= fedSpaceEnd;
                    final known = _visitedSectors.contains(warpId);
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () {
                          setState(() => _selectedSectorId = warpId);
                          _centerOnSector(warpId);
                          // Note: browsing a neighboring warp connection only
                          // selects/centers it — it does NOT mark it visited.
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 4),
                          child: Row(
                            children: [
                              Container(
                                width: 8,
                                height: 8,
                                decoration: BoxDecoration(
                                  color: isFedTarget
                                      ? cs.primary
                                      : cs.onSurface.withValues(alpha: 0.4),
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text('#${targetSector.id}'),
                              const SizedBox(width: 4),
                              Expanded(
                                child: Text(
                                  known ? targetSector.name : 'Unexplored',
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                      color:
                                          cs.onSurface.withValues(alpha: 0.7)),
                                ),
                              ),
                              if (known && targetSector.hasPort)
                                Icon(Icons.store,
                                    size: 14, color: Colors.greenAccent),
                              if (known && targetSector.hasPlanet)
                                Icon(Icons.public,
                                    size: 14, color: Colors.cyanAccent),
                            ],
                          ),
                        ),
                      ),
                    );
                  }),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          _sectorActions(sector),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: sector.id == widget.currentSectorId
                  ? null
                  : () => widget.onSectorSelected?.call(sector.id),
              icon: const Icon(Icons.navigation_rounded),
              label: Text(_travelLabel(sector)),
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 16),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectorDetailCard(Sector sector) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Card(
      elevation: 4,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(sector.name,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.bold)),
                ),
                IconButton(
                  tooltip: _knowledge.isBookmarked(sector.id)
                      ? 'Remove bookmark'
                      : 'Bookmark',
                  icon: Icon(
                    _knowledge.isBookmarked(sector.id)
                        ? Icons.bookmark
                        : Icons.bookmark_border,
                    color: _knowledge.isBookmarked(sector.id)
                        ? const Color(0xFFFFC107)
                        : null,
                  ),
                  onPressed: () => _knowledge.toggleBookmark(sector.id),
                ),
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () => setState(() => _selectedSectorId = null),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Sector #${sector.id} • ${sector.warpRoutes.length} warps',
              style: theme.textTheme.bodyMedium
                  ?.copyWith(color: cs.onSurface.withValues(alpha: 0.6)),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: sector.id == widget.currentSectorId
                    ? null
                    : () => widget.onSectorSelected?.call(sector.id),
                icon: const Icon(Icons.navigation_rounded, size: 18),
                label: Text(_travelLabel(sector)),
                style: ElevatedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _detailRow(ColorScheme cs, String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label,
              style: TextStyle(
                  color: cs.onSurface.withValues(alpha: 0.6), fontSize: 13)),
          Text(value,
              style:
                  const TextStyle(fontWeight: FontWeight.w500, fontSize: 13)),
        ],
      ),
    );
  }

  Widget _emptyDetailPanel() {
    final cs = Theme.of(context).colorScheme;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.map_rounded,
              size: 64, color: cs.onSurface.withValues(alpha: 0.2)),
          const SizedBox(height: 16),
          Text('Select a sector to view details',
              style: TextStyle(
                  color: cs.onSurface.withValues(alpha: 0.5), fontSize: 16)),
        ],
      ),
    );
  }
}
