import 'dart:collection';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:cosmic_trader/data/models/player.dart';
import 'package:cosmic_trader/data/models/sector.dart';
import 'package:cosmic_trader/data/models/sector_knowledge.dart';
import 'package:cosmic_trader/services/sector_knowledge_service.dart';
import 'package:cosmic_trader/widgets/galaxy_map/galaxy_camera.dart';
import 'package:cosmic_trader/widgets/sector_knowledge/sector_intel_summary.dart';
import 'package:cosmic_trader/widgets/sector_knowledge/sector_knowledge_style.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Map filters
// ─────────────────────────────────────────────────────────────────────────────

/// Map filters. Alternatives (any match shows), and every one only reveals
/// something the player already knows.
enum GalaxyFilter {
  bookmarked('Bookmarked', Icons.bookmark_rounded),
  unexplored('Unexplored', Icons.help_outline_rounded),
  port('Ports', Icons.store_rounded),
  hazard('Hazards', Icons.warning_amber_rounded),
  ownedPort('Owned ports', Icons.verified_user_rounded),
  mission('Mission', Icons.flag_rounded);

  const GalaxyFilter(this.label, this.icon);
  final String label;
  final IconData icon;
}

/// Whether [sector] satisfies [filter] for a pilot with [knowledge].
///
/// Pure and public so the fog-of-war rule can be tested without pumping the
/// map: `ports`/`hazards`/`owned` require a visit, because a filter that
/// revealed which unexplored sector holds a port would hand out the galaxy
/// through a convenience control.
bool galaxyFilterMatches(
    GalaxyFilter filter, Sector sector, SectorKnowledge? knowledge) {
  final visited = knowledge?.visited ?? false;
  final intel = knowledge?.intel;
  return switch (filter) {
    GalaxyFilter.bookmarked => knowledge?.bookmarked ?? false,
    GalaxyFilter.unexplored => !visited,
    GalaxyFilter.port =>
      visited && (sector.hasPort || (intel?.hasPort ?? false)),
    GalaxyFilter.hazard => visited &&
        (sector.navHaz ||
            sector.anomaly != null ||
            (intel?.hasHazard ?? false)),
    GalaxyFilter.ownedPort =>
      visited && (sector.port?.isOwned ?? intel?.ownedPort ?? false),
    GalaxyFilter.mission =>
      knowledge?.tags.contains(SectorTag.mission) ?? false,
  };
}

// ─────────────────────────────────────────────────────────────────────────────
// Route plotting (BFS over warp routes)
// ─────────────────────────────────────────────────────────────────────────────

class GalaxyRoute {
  /// Shortest path (fewest jumps) from [from] to [to], inclusive of both.
  /// Returns an empty list if there is no path.
  static List<int> find(Map<int, Sector> index, int from, int to) {
    if (from == to) return [from];
    final prev = <int, int>{};
    final seen = <int>{from};
    final queue = Queue<int>()..add(from);
    while (queue.isNotEmpty) {
      final cur = queue.removeFirst();
      final sector = index[cur];
      if (sector == null) continue;
      for (final next in sector.warpRoutes) {
        if (!seen.add(next)) continue;
        prev[next] = cur;
        if (next == to) {
          final path = <int>[to];
          var step = to;
          while (prev.containsKey(step)) {
            step = prev[step]!;
            path.add(step);
          }
          return path.reversed.toList();
        }
        queue.add(next);
      }
    }
    return const [];
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Overlay painter: glow, animated route, bookmark/mission flags, note markers
// Sits ABOVE GalaxyMapPainter, inside the InteractiveViewer, so it shares the
// same pan/zoom. Your existing painters are untouched.
// ─────────────────────────────────────────────────────────────────────────────

class GalaxyOverlayPainter extends CustomPainter {
  GalaxyOverlayPainter({
    required this.positions,
    required this.sectors,
    required this.knowledge,
    required this.route,
    required this.currentSectorId,
    required this.fedSpaceEnd,
    required this.nodeRadius,
    required this.t,
    required this.colors,
    this.projections,
  });

  final Map<int, Offset> positions;
  final Map<int, Sector> sectors;
  final Map<int, SectorKnowledge> knowledge;
  final List<int> route;
  final int currentSectorId;
  final int fedSpaceEnd;
  final double nodeRadius;

  /// The same projection the main painter drew with. Markers and the route
  /// must land on the nodes they describe, so they cannot do their own math.
  final Map<int, GalaxyProjection>? projections;

  /// 0..1 looping animation value (reuse your pulse controller).
  final double t;
  final ColorScheme colors;

  static const _amber = Color(0xFFFFC107);

  @override
  void paint(Canvas canvas, Size size) {
    _paintGlow(canvas);
    _paintRoute(canvas);
    _paintMarkers(canvas);
  }

  /// Screen position for [id], projected when the camera is active.
  Offset? _pos(int id) => projections?[id]?.screen ?? positions[id];

  double _scale(int id) => projections?[id]?.scale ?? 1.0;

  void _paintGlow(Canvas canvas) {
    for (final e in positions.entries) {
      final id = e.key;
      final known = knowledge[id];
      if (known == null || !known.visited) continue;
      final sector = sectors[id];
      if (sector == null) continue;
      final pos = _pos(id);
      if (pos == null) continue;
      final s = _scale(id);

      final isCurrent = id == currentSectorId;
      Color? c;
      if (isCurrent) {
        c = _amber;
      } else if (sector.hasPort) {
        c = Colors.greenAccent;
      } else if (id <= fedSpaceEnd) {
        c = colors.primary;
      }
      if (c == null) continue;

      final strength = isCurrent ? 0.35 + 0.1 * sin(t * 2 * pi) : 0.16;
      final radius = nodeRadius * (isCurrent ? 2.6 : 1.9) * s;
      final blur = nodeRadius * (isCurrent ? 1.2 : 0.9) * s;
      canvas.drawCircle(
        pos,
        radius,
        Paint()
          ..color = c.withValues(alpha: strength)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, blur),
      );
    }
  }

  void _paintRoute(Canvas canvas) {
    if (route.length < 2) return;

    final glow = Paint()
      ..color = Colors.cyanAccent.withValues(alpha: 0.35)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 7
      ..strokeCap = StrokeCap.round
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4);
    final dash = Paint()
      ..color = Colors.cyanAccent
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round;

    const period = 14.0; // dash 8 + gap 6
    // t loops 0..1; 3 periods per loop => seamless, ~28px/s at 1.5s loop.
    final phase = t * period * 3;

    for (var i = 0; i < route.length - 1; i++) {
      final a = _pos(route[i]);
      final b = _pos(route[i + 1]);
      if (a == null || b == null) continue; // segment off the local map
      canvas.drawLine(a, b, glow);
      _marching(canvas, a, b, dash, phase);
    }

    final dest = _pos(route.last);
    if (dest != null) {
      final s = _scale(route.last);
      canvas.drawCircle(
        dest,
        (nodeRadius + 8 + 3 * sin(t * 2 * pi)) * s,
        Paint()
          ..color = Colors.cyanAccent.withValues(alpha: 0.8)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }
  }

  void _marching(Canvas canvas, Offset a, Offset b, Paint paint, double phase) {
    const dashLen = 8.0;
    const period = 14.0;
    final d = b - a;
    final len = d.distance;
    if (len == 0) return;
    final u = d / len;
    for (var s = (phase % period) - period; s < len; s += period) {
      final s0 = max(s, 0.0);
      final s1 = min(s + dashLen, len);
      if (s1 > s0) canvas.drawLine(a + u * s0, a + u * s1, paint);
    }
  }

  void _paintMarkers(Canvas canvas) {
    for (final k in knowledge.values) {
      final pos = _pos(k.sectorId);
      if (pos == null) continue;
      final s = _scale(k.sectorId);

      final tags = k.orderedTags;
      final tagColor = tags.isEmpty ? null : tags.first.color;

      if (tagColor != null) {
        canvas.drawCircle(
          pos,
          (nodeRadius + 2.5) * s,
          Paint()
            ..color = tagColor.withValues(alpha: 0.9)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2,
        );
      }
      if (k.bookmarked) {
        _flag(canvas, pos + Offset(0, (-nodeRadius - 3) * s), _amber, s);
      }
      if (k.tags.contains(SectorTag.mission)) {
        // A second flag, offset so a mission that is also bookmarked stays two
        // readable marks rather than one drawn over the other.
        _flag(
          canvas,
          pos + Offset(k.bookmarked ? 10 * s : 0, (-nodeRadius - 3) * s),
          SectorTag.mission.color,
          s,
        );
      }
      if (k.notes.trim().isNotEmpty) {
        _noteGlyph(canvas,
            pos + Offset((nodeRadius + 3) * s, (nodeRadius + 2) * s), s);
      }
    }
  }

  void _flag(Canvas canvas, Offset base, Color color, [double s = 1]) {
    canvas.drawLine(
      base,
      base + Offset(0, -12 * s),
      Paint()
        ..color = Colors.white70
        ..strokeWidth = 1.5,
    );
    final path = Path()
      ..moveTo(base.dx, base.dy - 12 * s)
      ..lineTo(base.dx + 8 * s, base.dy - 9 * s)
      ..lineTo(base.dx, base.dy - 6 * s)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  void _noteGlyph(Canvas canvas, Offset p, [double s = 1]) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(
          Rect.fromLTWH(p.dx, p.dy, 9 * s, 7 * s), Radius.circular(1.5 * s)),
      Paint()..color = const Color(0xFFFFE082),
    );
    final line = Paint()
      ..color = Colors.black54
      ..strokeWidth = 1;
    canvas.drawLine(Offset(p.dx + 2 * s, p.dy + 2.5 * s),
        Offset(p.dx + 7 * s, p.dy + 2.5 * s), line);
    canvas.drawLine(Offset(p.dx + 2 * s, p.dy + 4.5 * s),
        Offset(p.dx + 6 * s, p.dy + 4.5 * s), line);
  }

  @override
  bool shouldRepaint(GalaxyOverlayPainter old) => true; // animated
}

// ─────────────────────────────────────────────────────────────────────────────
// Sector knowledge card (bookmark + tags + notes + intel).
// Give it a ValueKey(sectorId).
// ─────────────────────────────────────────────────────────────────────────────

class SectorKnowledgeCard extends StatefulWidget {
  const SectorKnowledgeCard({
    super.key,
    required this.sectorId,
    this.sectorName,
    this.player,
  });

  final int sectorId;
  final String? sectorName;
  final Player? player;

  @override
  State<SectorKnowledgeCard> createState() => _SectorKnowledgeCardState();
}

class _SectorKnowledgeCardState extends State<SectorKnowledgeCard> {
  final _service = SectorKnowledgeService.instance;
  late final TextEditingController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: _service[widget.sectorId]?.notes ?? '');
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: ListenableBuilder(
          listenable: _service,
          builder: (context, _) {
            final k = _service[widget.sectorId];
            final bookmarked = k?.bookmarked ?? false;
            final tags = k?.tags ?? const <SectorTag>{};
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.radar_rounded, size: 22),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        widget.sectorName == null
                            ? 'Sector log'
                            : 'Sector log · ${widget.sectorName}',
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.bold),
                      ),
                    ),
                    IconButton(
                      tooltip: bookmarked ? 'Remove bookmark' : 'Bookmark',
                      icon: Icon(
                        bookmarked ? Icons.bookmark : Icons.bookmark_border,
                        color: bookmarked ? const Color(0xFFFFC107) : null,
                      ),
                      onPressed: () => _service.toggleBookmark(widget.sectorId),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final tag in SectorTag.values)
                      FilterChip(
                        avatar: Icon(tag.icon,
                            size: 16,
                            color: tags.contains(tag) ? tag.color : null),
                        label: Text(tag.label),
                        selected: tags.contains(tag),
                        onSelected: (_) =>
                            _service.toggleTag(widget.sectorId, tag),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _ctrl,
                  minLines: 2,
                  maxLines: 5,
                  maxLength: 500,
                  onChanged: (v) => _service.setNotes(widget.sectorId, v),
                  decoration: InputDecoration(
                    hintText: 'Add a note about this sector…',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
                const Divider(height: 16),
                if (k == null)
                  Text(
                    'No intel yet.',
                    style: TextStyle(
                      fontSize: 12,
                      color: cs.onSurface.withValues(alpha: 0.5),
                    ),
                  )
                else
                  SectorIntelSummary(knowledge: k, player: widget.player),
              ],
            );
          },
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Bookmarks sheet. Returns the tapped sector id.
// ─────────────────────────────────────────────────────────────────────────────

Future<int?> showBookmarksSheet(
  BuildContext context, {
  required Map<int, Sector> sectorIndex,
  required int currentSectorId,
  required Map<int, SectorKnowledge> knowledge,
}) {
  final rows = <({SectorKnowledge entry, int jumps})>[
    for (final k in knowledge.values)
      if (k.bookmarked || k.notes.trim().isNotEmpty || k.tags.isNotEmpty)
        (
          entry: k,
          jumps: () {
            final p =
                GalaxyRoute.find(sectorIndex, currentSectorId, k.sectorId);
            return p.isEmpty ? -1 : p.length - 1;
          }(),
        ),
  ]..sort((a, b) {
      if (a.entry.bookmarked != b.entry.bookmarked) {
        return a.entry.bookmarked ? -1 : 1;
      }
      final ja = a.jumps < 0 ? 9999 : a.jumps;
      final jb = b.jumps < 0 ? 9999 : b.jumps;
      return ja.compareTo(jb);
    });

  return showModalBottomSheet<int>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    constraints: const BoxConstraints(maxWidth: 560),
    builder: (ctx) {
      if (rows.isEmpty) {
        return const SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(24, 8, 24, 32),
            child: Text(
              'No bookmarks or notes yet.\n'
              'Select a sector and tap Bookmark, or write a note.',
              textAlign: TextAlign.center,
            ),
          ),
        );
      }
      return SafeArea(
        child: ListView.separated(
          shrinkWrap: true,
          itemCount: rows.length,
          separatorBuilder: (_, __) => const Divider(height: 1),
          itemBuilder: (ctx, i) {
            final k = rows[i].entry;
            final jumps = rows[i].jumps;
            final known = k.visited;
            final name = known
                ? (sectorIndex[k.sectorId]?.name ?? 'Sector')
                : 'Unexplored sector';
            final tags = k.tags.toList()
              ..sort((a, b) => a.index.compareTo(b.index));
            return ListTile(
              leading: Icon(
                k.bookmarked
                    ? Icons.bookmark
                    : tags.isNotEmpty
                        ? tags.first.icon
                        : Icons.sticky_note_2_outlined,
                color: k.bookmarked
                    ? const Color(0xFFFFC107)
                    : tags.isNotEmpty
                        ? tags.first.color
                        : null,
              ),
              title: Row(
                children: [
                  Flexible(
                    child: Text('#${k.sectorId}  $name',
                        overflow: TextOverflow.ellipsis),
                  ),
                  for (final tag in tags.take(3))
                    Padding(
                      padding: const EdgeInsets.only(left: 4),
                      child: Icon(tag.icon, size: 13, color: tag.color),
                    ),
                ],
              ),
              subtitle: k.notes.trim().isEmpty
                  ? null
                  : Text(k.notes, maxLines: 2, overflow: TextOverflow.ellipsis),
              trailing: Text(jumps == 0
                  ? 'here'
                  : jumps > 0
                      ? '$jumps jump${jumps == 1 ? '' : 's'}'
                      : '—'),
              onTap: () => Navigator.pop(ctx, k.sectorId),
            );
          },
        ),
      );
    },
  );
}
