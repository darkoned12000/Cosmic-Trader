import 'package:flutter/material.dart';

import 'package:cosmic_trader/data/models/player.dart';
import 'package:cosmic_trader/data/models/sector.dart';
import 'package:cosmic_trader/data/models/sector_knowledge.dart';
import 'package:cosmic_trader/services/game_clock.dart';
import 'package:cosmic_trader/services/navigation_intel.dart';
import 'package:cosmic_trader/services/sector_knowledge_service.dart';
import 'package:cosmic_trader/widgets/sector_knowledge/sector_intel_summary.dart';
import 'package:cosmic_trader/widgets/sector_knowledge/sector_knowledge_style.dart';

/// The Navigation Computer: the pilot's own chart, not the galaxy's truth.
///
/// Every panel here reads [SectorKnowledgeService] and obeys one fog rule:
/// ids and adjacency are public, names/contents/prices require a visit. That
/// rule is enforced in [NavigationIntel] rather than per widget, so a new panel
/// cannot accidentally leak a sector the pilot has never seen.
class NavigationComputerScreen extends StatefulWidget {
  const NavigationComputerScreen({
    super.key,
    required this.player,
    required this.sectors,
    required this.onBack,
    this.fedSpaceEnd = 9,
  });

  final Player player;
  final List<Sector> sectors;
  final VoidCallback onBack;
  final int fedSpaceEnd;

  @override
  State<NavigationComputerScreen> createState() =>
      _NavigationComputerScreenState();
}

class _NavigationComputerScreenState extends State<NavigationComputerScreen> {
  final _service = SectorKnowledgeService.instance;
  final _queryCtrl = TextEditingController();
  final Set<SectorTag> _tags = {};
  String _query = '';
  int? _selectedSectorId;
  NavigationIntel? _intel;

  @override
  void initState() {
    super.initState();
    _service.addListener(_onKnowledgeChanged);
    // Fire-and-forget: the Computer menu has no player scope of its own, and a
    // failed load must not block the screen (it just reads empty).
    _service.attach(widget.player.id);
  }

  @override
  void dispose() {
    _service.removeListener(_onKnowledgeChanged);
    _queryCtrl.dispose();
    super.dispose();
  }

  void _onKnowledgeChanged() {
    _intel = null;
    if (mounted) setState(() {});
  }

  NavigationIntel get _nav => _intel ??= NavigationIntel(
        sectors: widget.sectors,
        knowledge: _service.all,
        currentSectorId: widget.player.currentSectorId,
        fedSpaceEnd: widget.fedSpaceEnd,
      );

  void _select(int? id) => setState(() => _selectedSectorId = id);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final nav = _nav;
    final selected =
        _selectedSectorId == null ? null : nav.sectorById(_selectedSectorId!);

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: widget.onBack,
          tooltip: 'Back to Computer',
        ),
        title: const Text('Navigation Computer'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () => setState(() => _intel = null),
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 900),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
            children: [
              _overviewCard(nav, cs, theme),
              const SizedBox(height: 10),
              _nearestCard(nav, cs, theme),
              const SizedBox(height: 10),
              _searchCard(nav, cs, theme),
              if (selected != null) ...[
                const SizedBox(height: 10),
                _selectedCard(nav, selected, cs, theme),
              ],
              const SizedBox(height: 10),
              _recentCard(nav, cs, theme),
            ],
          ),
        ),
      ),
    );
  }

  // ── Overview ─────────────────────────────────────────────────────────────

  Widget _overviewCard(NavigationIntel nav, ColorScheme cs, ThemeData theme) {
    final percent = (nav.exploredFraction * 100);
    final bookmarked = _service.bookmarkedSectors.length;
    final missions = _service.missionTargets.length;
    return _card(
      cs,
      title: 'Chart overview',
      icon: Icons.explore_rounded,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '${nav.knownSectors} of ${nav.totalSectors} sectors charted',
                style: theme.textTheme.titleSmall
                    ?.copyWith(fontWeight: FontWeight.bold),
              ),
            ),
            Text(
              '${percent.toStringAsFixed(percent >= 10 ? 0 : 1)}%',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: cs.primary,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(
            value: nav.exploredFraction,
            minHeight: 8,
            backgroundColor: cs.surfaceContainerHighest,
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            _stat(cs, Icons.flight_takeoff_rounded,
                '${nav.visitedSectors} visited'),
            _stat(cs, Icons.bookmark_rounded, '$bookmarked bookmarked'),
            _stat(cs, Icons.flag_rounded, '$missions mission'),
            _stat(cs, Icons.notes_rounded,
                '${_service.withNotes().length} with notes'),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          'A sector\'s name, port and prices are only recorded once you have '
          'flown there. Intel ages in game time, not wall time.',
          style: TextStyle(
            fontSize: 11,
            color: cs.onSurface.withValues(alpha: 0.5),
          ),
        ),
        ..._recentDiscoveries(nav, cs),
      ],
    );
  }

  List<Widget> _recentDiscoveries(NavigationIntel nav, ColorScheme cs) {
    final rows = nav.recentDiscoveries(limit: 4);
    if (rows.isEmpty) return const [];
    return [
      const SizedBox(height: 8),
      Text(
        'Recent discoveries',
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w600,
          color: cs.onSurface.withValues(alpha: 0.5),
        ),
      ),
      const SizedBox(height: 4),
      Wrap(
        spacing: 6,
        runSpacing: 4,
        children: [
          for (final k in rows)
            ActionChip(
              label: Text(
                '#${k.sectorId} ${nav.isVisited(k.sectorId) ? (nav.sectorById(k.sectorId)?.name ?? '') : 'Unexplored'}',
                style: const TextStyle(fontSize: 10),
              ),
              visualDensity: VisualDensity.compact,
              onPressed: () => _select(k.sectorId),
            ),
        ],
      ),
    ];
  }

  // ── Nearest known ───────────────────────────────────────────────────────

  Widget _nearestCard(NavigationIntel nav, ColorScheme cs, ThemeData theme) {
    return _card(
      cs,
      title: 'Nearest known…',
      icon: Icons.near_me_rounded,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final kind in NearestKind.values) _nearestChip(nav, kind),
          ],
        ),
      ],
    );
  }

  Widget _nearestChip(NavigationIntel nav, NearestKind kind) {
    final id = nav.nearest(kind);
    final hops = id == null ? null : nav.hopsTo(id);
    final label = _nearestLabel(kind);
    return ActionChip(
      avatar: Icon(_nearestIcon(kind), size: 16),
      label: Text(
        id == null
            ? '$label: none known'
            : '$label: #$id${hops == null ? '' : ' · $hops hop${hops == 1 ? '' : 's'}'}',
        style: const TextStyle(fontSize: 11),
      ),
      onPressed: id == null ? null : () => _select(id),
    );
  }

  static String _nearestLabel(NearestKind kind) => switch (kind) {
        NearestKind.port => 'Port',
        NearestKind.hardwareEmporium => 'Emporium',
        NearestKind.unvisited => 'Unvisited',
        NearestKind.ownedPort => 'Owned port',
        NearestKind.safeZone => 'Safe zone',
      };

  static IconData _nearestIcon(NearestKind kind) => switch (kind) {
        NearestKind.port => Icons.store_rounded,
        NearestKind.hardwareEmporium => Icons.build_rounded,
        NearestKind.unvisited => Icons.explore_rounded,
        NearestKind.ownedPort => Icons.verified_user_rounded,
        NearestKind.safeZone => Icons.shield_rounded,
      };

  // ── Search ──────────────────────────────────────────────────────────────

  Widget _searchCard(NavigationIntel nav, ColorScheme cs, ThemeData theme) {
    final hits = nav.search(_query, tags: _tags);
    return _card(
      cs,
      title: 'Search the chart',
      icon: Icons.search_rounded,
      children: [
        TextField(
          controller: _queryCtrl,
          onChanged: (v) => setState(() => _query = v),
          decoration: InputDecoration(
            hintText: 'ID, name, note, port type, owner, hazard…',
            prefixIcon: const Icon(Icons.search_rounded),
            suffixIcon: _query.isEmpty
                ? null
                : IconButton(
                    icon: const Icon(Icons.clear_rounded),
                    onPressed: () {
                      _queryCtrl.clear();
                      setState(() => _query = '');
                    },
                  ),
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final tag in SectorTag.values)
              FilterChip(
                avatar: Icon(tag.icon, size: 15),
                label: Text(tag.label, style: const TextStyle(fontSize: 11)),
                selected: _tags.contains(tag),
                onSelected: (on) => setState(() {
                  if (on) {
                    _tags.add(tag);
                  } else {
                    _tags.remove(tag);
                  }
                }),
              ),
          ],
        ),
        const SizedBox(height: 8),
        if (_query.isEmpty && _tags.isEmpty)
          Text(
            'Type to search, or pick a tag.',
            style: TextStyle(
              fontSize: 12,
              color: cs.onSurface.withValues(alpha: 0.5),
            ),
          )
        else if (hits.isEmpty)
          Text(
            'Nothing in the chart matches.',
            style: TextStyle(
              fontSize: 12,
              color: cs.onSurface.withValues(alpha: 0.5),
            ),
          )
        else
          ...hits.take(20).map((hit) => _hitRow(hit, cs)),
      ],
    );
  }

  Widget _hitRow(NavigationHit hit, ColorScheme cs) {
    final visited = hit.knowledge?.visited ?? false;
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: CircleAvatar(
        radius: 14,
        backgroundColor: cs.primary.withValues(alpha: 0.12),
        child: Text(
          '${hit.sector.id}',
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.bold,
            color: cs.primary,
          ),
        ),
      ),
      title: Text(
        visited ? hit.sector.name : 'Unexplored sector',
        style: const TextStyle(fontSize: 13),
      ),
      subtitle: Text(
        '#${hit.sector.id} · ${hit.reason}'
        '${hit.hops == null ? '' : ' · ${hit.hops} hop${hit.hops == 1 ? '' : 's'}'}',
        style: const TextStyle(fontSize: 11),
      ),
      trailing: _markerIcons(hit.knowledge),
      onTap: () => _select(hit.sector.id),
    );
  }

  // ── Selected sector ─────────────────────────────────────────────────────

  Widget _selectedCard(
      NavigationIntel nav, Sector sector, ColorScheme cs, ThemeData theme) {
    final k = _service[sector.id];
    final visited = k?.visited ?? false;
    final route = nav.routeTo(sector.id, widget.player);
    return _card(
      cs,
      title: 'Sector #${sector.id}',
      icon: Icons.gps_fixed_rounded,
      trailing: IconButton(
        icon: const Icon(Icons.close_rounded, size: 18),
        onPressed: () => _select(null),
        tooltip: 'Close',
      ),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                visited ? sector.name : 'Unexplored sector',
                style: theme.textTheme.titleSmall
                    ?.copyWith(fontWeight: FontWeight.bold),
              ),
            ),
            if (k != null)
              IntelFreshnessChip(
                freshness: k.freshnessAt(GameClock.tick),
                ageLabel: k.intelAgeAt(GameClock.tick) == null
                    ? null
                    : GameClock.format(k.intelAgeAt(GameClock.tick)!),
              ),
            _markerIcons(k),
          ],
        ),
        const SizedBox(height: 8),
        if (k != null)
          SectorIntelSummary(knowledge: k, player: widget.player)
        else
          Text(
            'No log for this sector yet.',
            style: TextStyle(
              fontSize: 12,
              color: cs.onSurface.withValues(alpha: 0.5),
            ),
          ),
        const Divider(height: 20),
        if (sector.id == widget.player.currentSectorId)
          Text(
            'You are here.',
            style: TextStyle(
              fontSize: 12,
              color: cs.onSurface.withValues(alpha: 0.6),
            ),
          )
        else
          _routePreview(nav, route, cs, theme),
      ],
    );
  }

  Widget _routePreview(NavigationIntel nav, RoutePreview route, ColorScheme cs,
      ThemeData theme) {
    if (!route.isReachable) {
      return Text(
        'No warp route from here.',
        style: TextStyle(
          fontSize: 12,
          color: cs.onSurface.withValues(alpha: 0.5),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Route · ${route.hops} jump${route.hops == 1 ? '' : 's'}',
          style:
              theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 4),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (var i = 0; i < route.path.length; i++) ...[
              if (i > 0)
                Icon(Icons.chevron_right_rounded,
                    size: 14, color: cs.onSurface.withValues(alpha: 0.4)),
              Text(
                '#${route.path[i]}',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: i == route.path.length - 1
                      ? FontWeight.bold
                      : FontWeight.normal,
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Icon(Icons.bolt_rounded, size: 14, color: Colors.amber.shade600),
            const SizedBox(width: 4),
            Text(
              '${route.energyCost} energy for the route (engine-adjusted)',
              style: const TextStyle(fontSize: 12),
            ),
          ],
        ),
        if (route.warnings.isNotEmpty) ...[
          const SizedBox(height: 6),
          for (final w in route.warnings)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 1),
              child: Row(
                children: [
                  Icon(Icons.warning_amber_rounded,
                      size: 13, color: Colors.orange.shade700),
                  const SizedBox(width: 4),
                  Text('#${w.sectorId}',
                      style: const TextStyle(
                          fontSize: 11, fontWeight: FontWeight.bold)),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      w.message,
                      style: const TextStyle(fontSize: 11),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
        ] else
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              'No known hazards on this route.',
              style: TextStyle(
                fontSize: 11,
                color: cs.onSurface.withValues(alpha: 0.5),
              ),
            ),
          ),
      ],
    );
  }

  // ── Recent jumps ────────────────────────────────────────────────────────

  Widget _recentCard(NavigationIntel nav, ColorScheme cs, ThemeData theme) {
    final rows = nav.recentJumps(limit: 8);
    return _card(
      cs,
      title: 'Recent jumps',
      icon: Icons.history_rounded,
      children: [
        if (rows.isEmpty)
          Text(
            'No jumps recorded yet.',
            style: TextStyle(
              fontSize: 12,
              color: cs.onSurface.withValues(alpha: 0.5),
            ),
          )
        else
          for (final k in rows)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                Icons.place_rounded,
                size: 16,
                color: k.sectorId == widget.player.currentSectorId
                    ? const Color(0xFFFFC107)
                    : cs.onSurface.withValues(alpha: 0.5),
              ),
              title: Text(
                '#${k.sectorId}  ${_sectorName(k.sectorId)}',
                style: const TextStyle(fontSize: 12),
              ),
              subtitle: Text(
                [
                  'visited ${k.visitCount}×',
                  if (k.lastSeenTick != null)
                    'seen ${GameClock.format(GameClock.tick - k.lastSeenTick!)} ago'
                  else if (k.lastVisited != null)
                    _date(k.lastVisited!),
                ].join(' · '),
                style: const TextStyle(fontSize: 10),
              ),
              trailing: _markerIcons(k),
              onTap: () => _select(k.sectorId),
            ),
      ],
    );
  }

  String _sectorName(int id) {
    final sector = _nav.sectorById(id);
    if (sector == null) return '';
    return _nav.isVisited(id) ? sector.name : 'Unexplored';
  }

  static String _date(DateTime t) {
    final local = t.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${local.year}-${two(local.month)}-${two(local.day)} '
        '${two(local.hour)}:${two(local.minute)}';
  }

  Widget _markerIcons(SectorKnowledge? k) {
    if (k == null) return const SizedBox.shrink();
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (k.bookmarked)
          const Icon(Icons.bookmark, size: 14, color: Color(0xFFFFC107)),
        if (k.tags.contains(SectorTag.mission))
          Padding(
            padding: const EdgeInsets.only(left: 3),
            child: Icon(Icons.flag, size: 14, color: SectorTag.mission.color),
          ),
      ],
    );
  }

  // ── Small shared pieces ─────────────────────────────────────────────────

  Widget _stat(ColorScheme cs, IconData icon, String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: cs.onSurface.withValues(alpha: 0.6)),
          const SizedBox(width: 4),
          Text(text, style: const TextStyle(fontSize: 11)),
        ],
      ),
    );
  }

  Widget _card(
    ColorScheme cs, {
    required String title,
    required IconData icon,
    Widget? trailing,
    required List<Widget> children,
  }) {
    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: cs.outline.withValues(alpha: 0.2)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 16, color: cs.primary),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    title.toUpperCase(),
                    style: TextStyle(
                      fontSize: 11,
                      letterSpacing: 1.2,
                      fontWeight: FontWeight.bold,
                      color: cs.primary,
                    ),
                  ),
                ),
                if (trailing != null) trailing,
              ],
            ),
            const Divider(height: 14),
            ...children,
          ],
        ),
      ),
    );
  }
}
