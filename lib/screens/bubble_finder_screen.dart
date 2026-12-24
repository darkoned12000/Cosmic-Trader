import 'package:flutter/material.dart';

import 'package:cosmic_trader/data/models/player.dart';
import 'package:cosmic_trader/data/models/sector.dart';
import 'package:cosmic_trader/services/bubble_finder.dart';
import 'package:cosmic_trader/services/sector_knowledge_service.dart';
import 'package:cosmic_trader/widgets/sector_path_dialog.dart';

/// The earned chart of dead ends and one-door pockets.
///
/// Its own Computer page rather than a tab on the trade finder: it answers a
/// different question ("where have I found a pocket?") and its rule is
/// different (nothing appears until the pilot has been at the gate or inside).
///
/// Ports inside a bubble come from the pilot's log only. The warp structure is
/// drawn on the galaxy map, but what a port pays is not something a finder may
/// know on the pilot's behalf.
class BubbleFinderScreen extends StatefulWidget {
  const BubbleFinderScreen({
    super.key,
    required this.player,
    required this.sectors,
    this.onBack,
    this.onTravelTo,
    this.onOpenPortReport,
  });

  final Player player;
  final List<Sector> sectors;
  final VoidCallback? onBack;
  final void Function(int sectorId)? onTravelTo;
  final void Function(int sectorId)? onOpenPortReport;

  @override
  State<BubbleFinderScreen> createState() => _BubbleFinderScreenState();
}

class _BubbleFinderScreenState extends State<BubbleFinderScreen> {
  List<SectorBubble> _bubbles = const [];
  bool _computing = true;

  @override
  void initState() {
    super.initState();
    SectorKnowledgeService.instance.attach(widget.player.id);
    _compute();
  }

  @override
  void didUpdateWidget(covariant BubbleFinderScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sectors != widget.sectors ||
        oldWidget.player.currentSectorId != widget.player.currentSectorId ||
        oldWidget.player.faction != widget.player.faction ||
        oldWidget.player.factionStandings != widget.player.factionStandings) {
      _compute();
    }
  }

  Future<void> _compute() async {
    setState(() => _computing = true);
    await Future<void>.delayed(Duration.zero);
    final bubbles = BubbleFinderService.findBubbles(
      sectors: widget.sectors,
      currentSectorId: widget.player.currentSectorId,
      knowledge: SectorKnowledgeService.instance.all,
      knownIntelOnly: true,
      player: widget.player,
    );
    if (!mounted) return;
    setState(() {
      _bubbles = bubbles;
      _computing = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: widget.onBack ?? () => Navigator.of(context).pop(),
        ),
        title: const Text('Bubble Finder'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'Recalculate',
            onPressed: _computing ? null : _compute,
          ),
        ],
      ),
      body: _computing
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                _intro(cs),
                Expanded(
                  child: _bubbles.isEmpty
                      ? _emptyState(theme, cs)
                      : ListView.builder(
                          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                          itemCount: _bubbles.length,
                          itemBuilder: (context, index) => _bubbleCard(
                              theme, cs, _bubbles[index], index + 1),
                        ),
                ),
              ],
            ),
    );
  }

  Widget _intro(ColorScheme cs) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Row(
        children: [
          Icon(Icons.hub_rounded, size: 16, color: cs.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Pockets of space with a fixed number of ways out. A bubble is '
              'charted once you visit its gate or a sector inside it.',
              style: TextStyle(
                fontSize: 11,
                color: cs.onSurface.withValues(alpha: 0.6),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _emptyState(ThemeData theme, ColorScheme cs) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.explore_off_rounded,
                size: 40, color: cs.onSurface.withValues(alpha: 0.3)),
            const SizedBox(height: 12),
            Text(
              'No bubbles charted yet.',
              style: theme.textTheme.titleMedium
                  ?.copyWith(color: cs.onSurface.withValues(alpha: 0.7)),
            ),
            const SizedBox(height: 8),
            Text(
              'Fly to a sector and look at where its warps lead. A neighbouring '
              'sector with no other way out becomes a dead end on this page, '
              'even before you enter it.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: cs.onSurface.withValues(alpha: 0.5),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _bubbleCard(
      ThemeData theme, ColorScheme cs, SectorBubble bubble, int rank) {
    final holds =
        (widget.player.maxCargo - widget.player.cargoUsed).clamp(0, 999999);
    final names = {for (final s in widget.sectors) s.id: s.name};
    final pair = bubble.bestPair;
    final here = bubble.contains(widget.player.currentSectorId);

    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: bubble.isChamber
            ? BorderSide(color: cs.primary.withValues(alpha: 0.35))
            : BorderSide.none,
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                _badge(
                  bubble.isDeadEnd
                      ? 'DEAD END'
                      : bubble.isChamber
                          ? 'ONE DOOR'
                          : bubble.isIsolated
                              ? 'ISLAND'
                              : '${bubble.exitCount} DOORS',
                  bubble.isChamber ? cs.primary : cs.onSurface,
                ),
                if (here) ...[
                  const SizedBox(width: 6),
                  _badge('YOU ARE INSIDE', Colors.amber),
                ],
                const Spacer(),
                Text(
                  '${bubble.size} sector${bubble.size == 1 ? '' : 's'} · '
                  '${bubble.hopsFromCurrent} hop${bubble.hopsFromCurrent == 1 ? '' : 's'} away',
                  style: TextStyle(
                      fontSize: 11, color: cs.onSurface.withValues(alpha: 0.6)),
                ),
              ],
            ),
            const SizedBox(height: 8),
            _chain(cs, bubble, names),
            if (bubble.exitCount > 1) ...[
              const SizedBox(height: 6),
              // With no single gate to name, the doors themselves are the
              // useful fact: they are where you can leave from.
              Wrap(
                spacing: 4,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text('Doors',
                      style: TextStyle(
                          fontSize: 10,
                          color: cs.onSurface.withValues(alpha: 0.5))),
                  for (final id in bubble.exitSectorIds)
                    _chip(cs, id, '?', visited: false),
                ],
              ),
            ],
            const SizedBox(height: 8),
            Wrap(
              spacing: 12,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (bubble.gateSectorId != null)
                  _fact(
                      cs, Icons.login_rounded, 'Gate #${bubble.gateSectorId}'),
                _fact(
                    cs,
                    Icons.logout_rounded,
                    bubble.exitCount == 0
                        ? 'no exits'
                        : '${bubble.exitCount} exit${bubble.exitCount == 1 ? '' : 's'}'),
                if (bubble.portCount > 0)
                  _fact(cs, Icons.store_rounded,
                      '${bubble.portCount} port${bubble.portCount == 1 ? '' : 's'}'),
                if (pair != null)
                  _fact(
                    cs,
                    Icons.swap_horiz_rounded,
                    '${bubble.bestRoundTripPerUnit.toStringAsFixed(0)} cr/hold RT '
                    '(${pair.roundTripProfitFor(holds).toStringAsFixed(0)} cr for $holds)',
                  ),
              ],
            ),
            if (bubble.gateSectorId != null) ...[
              const SizedBox(height: 4),
              Wrap(
                spacing: 4,
                children: [
                  _action(
                    cs,
                    Icons.route_rounded,
                    'Path',
                    () => _showPath(bubble.gateSectorId!),
                  ),
                  _action(
                    cs,
                    Icons.navigation_rounded,
                    'Travel to gate',
                    widget.onTravelTo == null || here
                        ? null
                        : () => widget.onTravelTo!(bubble.gateSectorId!),
                  ),
                ],
              ),
            ],
            if (bubble.portSectorIds.isNotEmpty) ...[
              const SizedBox(height: 4),
              Wrap(
                spacing: 4,
                children: [
                  for (final id in bubble.portSectorIds)
                    _action(
                      cs,
                      Icons.store_rounded,
                      'Port #$id',
                      widget.onOpenPortReport == null
                          ? null
                          : () => widget.onOpenPortReport!(id),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// `GATE #40 → #49 → #50 → #51`, with unvisited sectors shown by id only.
  Widget _chain(ColorScheme cs, SectorBubble bubble, Map<int, String> names) {
    final entries = <Widget>[];
    if (bubble.gateSectorId != null) {
      entries.add(_chip(cs, bubble.gateSectorId!, 'GATE', visited: true));
      entries.add(_arrow(cs));
    }
    for (var i = 0; i < bubble.chain.length; i++) {
      if (i > 0) entries.add(_arrow(cs));
      final id = bubble.chain[i];
      final visited = bubble.isVisited(id);
      entries.add(_chip(cs, id, visited ? names[id] : '?', visited: visited));
    }
    return Wrap(
      spacing: 2,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: entries,
    );
  }

  Widget _chip(ColorScheme cs, int id, String? label,
      {required bool visited, String? name}) {
    final text = name != null && name.isNotEmpty ? name : label;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: visited
            ? cs.primary.withValues(alpha: 0.15)
            : cs.onSurface.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: visited
              ? cs.primary.withValues(alpha: 0.4)
              : cs.onSurface.withValues(alpha: 0.12),
        ),
      ),
      child: Text(
        '#$id${text != null && text.isNotEmpty ? ' $text' : ''}',
        style: TextStyle(
          fontSize: 11,
          fontWeight: visited ? FontWeight.w600 : FontWeight.normal,
          color: visited ? cs.primary : cs.onSurface.withValues(alpha: 0.55),
        ),
      ),
    );
  }

  Widget _arrow(ColorScheme cs) => Icon(
        Icons.arrow_forward_rounded,
        size: 12,
        color: cs.onSurface.withValues(alpha: 0.35),
      );

  Widget _fact(ColorScheme cs, IconData icon, String text) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 12, color: cs.onSurface.withValues(alpha: 0.5)),
        const SizedBox(width: 4),
        Text(text,
            style: TextStyle(
                fontSize: 11, color: cs.onSurface.withValues(alpha: 0.7))),
      ],
    );
  }

  Widget _action(
      ColorScheme cs, IconData icon, String label, VoidCallback? onTap) {
    return TextButton.icon(
      onPressed: onTap,
      icon: Icon(icon, size: 14),
      label: Text(label, style: const TextStyle(fontSize: 11)),
      style: TextButton.styleFrom(
        visualDensity: VisualDensity.compact,
        padding: const EdgeInsets.symmetric(horizontal: 8),
      ),
    );
  }

  Widget _badge(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style:
            TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: color),
      ),
    );
  }

  Future<void> _showPath(int targetSectorId) async {
    final travel = await showSectorPathDialog(
      context,
      player: widget.player,
      sectors: widget.sectors,
      targetSectorId: targetSectorId,
      canTravel: widget.onTravelTo != null,
    );
    if (travel == true) widget.onTravelTo?.call(targetSectorId);
  }
}
