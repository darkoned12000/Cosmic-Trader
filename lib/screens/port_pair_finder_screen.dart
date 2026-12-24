import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:cosmic_trader/data/models/commodity.dart';
import 'package:cosmic_trader/data/models/player.dart';
import 'package:cosmic_trader/data/models/port_trade_route.dart';
import 'package:cosmic_trader/data/models/sector.dart';
import 'package:cosmic_trader/data/models/sector_knowledge.dart';
import 'package:cosmic_trader/services/game_clock.dart';
import 'package:cosmic_trader/services/port_pair_finder.dart';
import 'package:cosmic_trader/services/sector_knowledge_service.dart';
import 'package:cosmic_trader/widgets/sector_knowledge/sector_knowledge_style.dart';
import 'package:cosmic_trader/widgets/sector_path_dialog.dart';

enum _PortAction { bookmark, path, travel, report }

class PortPairFinderScreen extends StatefulWidget {
  final Player player;
  final List<Sector> sectors;
  final VoidCallback? onBack;

  /// Opens the Port Report focused on a sector, when the host can switch tools.
  final void Function(int sectorId)? onOpenPortReport;

  /// Starts travel to a sector (the shell decides how).
  final void Function(int sectorId)? onTravelTo;

  /// Stores a route on the player so the Port screen's route planner sees it.
  final void Function(PortTradeRoute route)? onSaveTradeRoute;

  const PortPairFinderScreen({
    super.key,
    required this.player,
    required this.sectors,
    this.onBack,
    this.onOpenPortReport,
    this.onTravelTo,
    this.onSaveTradeRoute,
  });

  @override
  State<PortPairFinderScreen> createState() => PortPairFinderScreenState();
}

class PortPairFinderScreenState extends State<PortPairFinderScreen> {
  String? _commodityFilter;
  PortPairSort _sortBy = PortPairSort.twoWay;
  bool _twoWayOnly = false;
  int? _maxHopsBetween;
  bool _knownIntelOnly = false;
  List<PortPair> _allPairs = [];
  BestTrade? _bestTrade;
  bool _computing = true;

  static const _commodityLabels = {
    'minerals': 'Minerals',
    'organics': 'Organics',
    'industrial': 'Industrial',
  };

  int get _availableHolds =>
      math.max(0, widget.player.maxCargo - widget.player.cargoUsed);

  @override
  void initState() {
    super.initState();
    _compute();
  }

  @override
  void didUpdateWidget(covariant PortPairFinderScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sectors != widget.sectors ||
        oldWidget.player.currentSectorId != widget.player.currentSectorId ||
        oldWidget.player.maxCargo != widget.player.maxCargo ||
        oldWidget.player.cargoUsed != widget.player.cargoUsed ||
        oldWidget.player.credits != widget.player.credits ||
        oldWidget.player.faction != widget.player.faction ||
        oldWidget.player.factionStandings != widget.player.factionStandings) {
      _compute();
    }
  }

  Future<void> _compute() async {
    setState(() => _computing = true);
    await Future<void>.delayed(Duration.zero);
    final knowledge = SectorKnowledgeService.instance.all;
    final pairs = PortPairFinderService.findPairs(
      sectors: widget.sectors,
      currentSectorId: widget.player.currentSectorId,
      knowledge: knowledge,
      knownIntelOnly: _knownIntelOnly,
      player: widget.player,
    );
    final best = PortPairFinderService.bestTradeFromPairs(
      pairs: pairs,
      sectors: widget.sectors,
      currentSectorId: widget.player.currentSectorId,
      availableHolds: _availableHolds,
      credits: widget.player.credits,
    );
    if (!mounted) return;
    setState(() {
      _allPairs = pairs;
      _bestTrade = best;
      _computing = false;
    });
  }

  List<PortPair> _visiblePairs() {
    return PortPairFinderService.filterAndSort(
      pairs: _allPairs,
      twoWayOnly: _twoWayOnly,
      maxHopsBetween: _maxHopsBetween,
      commodityFilter: _commodityFilter,
      sortBy: _sortBy,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final allPairs = _computing ? const <PortPair>[] : _visiblePairs();
    final pairs = allPairs.length > 50 ? allPairs.sublist(0, 50) : allPairs;

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: widget.onBack ?? () => Navigator.of(context).pop(),
        ),
        title: const Text('Trade Finder'),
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
                _buildControls(theme, cs),
                if (_bestTrade != null) _bestTradeCard(cs, _bestTrade!),
                Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                  child: Row(
                    children: [
                      Text(
                        allPairs.length > pairs.length
                            ? 'Showing ${pairs.length} of ${allPairs.length} pairs'
                            : '${pairs.length} pair${pairs.length == 1 ? '' : 's'}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: cs.onSurface.withValues(alpha: 0.6),
                        ),
                      ),
                      const Spacer(),
                      Text(
                        'Cargo: $_availableHolds/${widget.player.maxCargo}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: cs.onSurface.withValues(alpha: 0.6),
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(child: _pairsList(theme, cs, pairs)),
              ],
            ),
    );
  }

  Widget _pairsList(ThemeData theme, ColorScheme cs, List<PortPair> pairs) {
    if (pairs.isEmpty) {
      return Center(
        child: Text(
          'No port pairs found.\nTry changing filters or exploring more ports.',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: cs.onSurface.withValues(alpha: 0.5),
          ),
        ),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      itemCount: pairs.length,
      itemBuilder: (context, index) => _pairCard(theme, cs, pairs[index]),
    );
  }

  Widget _buildControls(ThemeData theme, ColorScheme cs) {
    final muted = TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: cs.onSurface.withValues(alpha: 0.6));
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              FilterChip(
                selected: _knownIntelOnly,
                avatar: Icon(
                  _knownIntelOnly
                      ? Icons.visibility_rounded
                      : Icons.public_rounded,
                  size: 15,
                ),
                label: const Text('Known intel only',
                    style: TextStyle(fontSize: 12)),
                onSelected: (v) {
                  setState(() => _knownIntelOnly = v);
                  _compute();
                },
                visualDensity: VisualDensity.compact,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _knownIntelOnly
                      ? 'Prices and ports are your log only.'
                      : 'Prices are live universe data.',
                  style: TextStyle(
                      fontSize: 11,
                      color: cs.onSurface.withValues(alpha: 0.55)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              FilterChip(
                selected: _twoWayOnly,
                label: const Text('2-way only', style: TextStyle(fontSize: 12)),
                onSelected: (v) => setState(() => _twoWayOnly = v),
                visualDensity: VisualDensity.compact,
              ),
              Text('Commodity:', style: muted),
              _choiceChip(cs, 'All', _commodityFilter == null,
                  () => setState(() => _commodityFilter = null)),
              ...CommodityRegistry.names.map((c) => _choiceChip(
                    cs,
                    _commodityLabels[c] ?? c,
                    _commodityFilter == c,
                    () => setState(() => _commodityFilter = c),
                  )),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Text('Sort:', style: muted),
              const SizedBox(width: 8),
              Flexible(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _choiceChip(
                          cs,
                          'Best Pair',
                          _sortBy == PortPairSort.twoWay,
                          () => setState(() => _sortBy = PortPairSort.twoWay)),
                      _choiceChip(
                          cs,
                          'Round Trip',
                          _sortBy == PortPairSort.roundTrip,
                          () =>
                              setState(() => _sortBy = PortPairSort.roundTrip)),
                      _choiceChip(
                          cs,
                          'Profit/Hop',
                          _sortBy == PortPairSort.profitPerHop,
                          () => setState(
                              () => _sortBy = PortPairSort.profitPerHop)),
                      _choiceChip(
                          cs,
                          'Nearby',
                          _sortBy == PortPairSort.hopsBetween,
                          () => setState(
                              () => _sortBy = PortPairSort.hopsBetween)),
                      _choiceChip(
                          cs,
                          'Closest',
                          _sortBy == PortPairSort.hopsFromCurrent,
                          () => setState(
                              () => _sortBy = PortPairSort.hopsFromCurrent)),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Text('Pair distance:', style: muted),
              const SizedBox(width: 8),
              Flexible(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _choiceChip(cs, 'Any', _maxHopsBetween == null,
                          () => setState(() => _maxHopsBetween = null)),
                      for (final h in const [1, 2, 3, 5, 10])
                        _choiceChip(cs, '≤$h', _maxHopsBetween == h,
                            () => setState(() => _maxHopsBetween = h)),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const Divider(height: 16),
        ],
      ),
    );
  }

  Widget _choiceChip(
      ColorScheme cs, String label, bool selected, VoidCallback onSelected) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: ChoiceChip(
        selected: selected,
        label: Text(label, style: const TextStyle(fontSize: 12)),
        onSelected: (_) => onSelected(),
        visualDensity: VisualDensity.compact,
      ),
    );
  }

  // ── Best trade ──────────────────────────────────────────────────────────

  Widget _bestTradeCard(ColorScheme cs, BestTrade best) {
    final leg = best.leg;
    return Card(
      elevation: 0,
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 4),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: Colors.green.withValues(alpha: 0.4)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.trending_up_rounded,
                    size: 16, color: Colors.green.shade400),
                const SizedBox(width: 6),
                Text('BEST TRADE FROM HERE',
                    style: TextStyle(
                      fontSize: 11,
                      letterSpacing: 1,
                      fontWeight: FontWeight.bold,
                      color: Colors.green.shade400,
                    )),
                const Spacer(),
                Text('${best.profit.toStringAsFixed(0)} cr',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                      color: Colors.green.shade400,
                    )),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Buy ${_commodityLabel(leg.commodity)} ×${best.units} at '
              '#${leg.source.sectorId} ${leg.source.portName} '
              '(${leg.unitCost.toStringAsFixed(0)} cr)',
              style: const TextStyle(fontSize: 12),
            ),
            Text(
              'Sell at #${leg.target.sectorId} ${leg.target.portName} '
              '(${leg.unitRevenue.toStringAsFixed(0)} cr) · '
              '${best.totalHops} hop${best.totalHops == 1 ? '' : 's'}',
              style: const TextStyle(fontSize: 12),
            ),
            const SizedBox(height: 6),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (best.hopsToSource > 0)
                  _smallAction(
                    Icons.navigation_rounded,
                    'Travel to buy port',
                    () => widget.onTravelTo?.call(leg.source.sectorId),
                    enabled: widget.onTravelTo != null,
                  ),
                if (best.hopsToSource == 0)
                  _smallAction(
                    Icons.navigation_rounded,
                    'Travel to sell port',
                    () => widget.onTravelTo?.call(leg.target.sectorId),
                    enabled: widget.onTravelTo != null,
                  ),
                _smallAction(
                  Icons.bookmark_border_rounded,
                  'Bookmark target',
                  () => _toggleBookmark(leg.target.sectorId),
                ),
                _smallAction(
                  Icons.route_rounded,
                  'Show path',
                  () => _showPath(leg.source.sectorId),
                ),
                _smallAction(
                  Icons.alt_route_rounded,
                  'Save route',
                  () => _saveRoute(PortTradeRoute(
                    fromSectorId: leg.source.sectorId,
                    toSectorId: leg.target.sectorId,
                    commodities: [leg.commodity],
                  )),
                  enabled: widget.onSaveTradeRoute != null,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _smallAction(IconData icon, String label, VoidCallback onTap,
      {bool enabled = true}) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: TextButton.icon(
        onPressed: enabled ? onTap : null,
        icon: Icon(icon, size: 14),
        label: Text(label, style: const TextStyle(fontSize: 11)),
        style: TextButton.styleFrom(
          visualDensity: VisualDensity.compact,
          padding: const EdgeInsets.symmetric(horizontal: 8),
        ),
      ),
    );
  }

  // ── Pair card ──────────────────────────────────────────────────────────

  Widget _pairCard(ThemeData theme, ColorScheme cs, PortPair pair) {
    final holds = _availableHolds;
    final roundTripTotal = pair.roundTripProfitFor(holds);
    final isIdeal =
        pair.isTwoWay && pair.aToBLegs.isNotEmpty && pair.bToALegs.isNotEmpty;

    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: isIdeal
            ? BorderSide(color: Colors.green.withValues(alpha: 0.4))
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
                  pair.isTwoWay ? '2-WAY' : '1-WAY',
                  pair.isTwoWay ? Colors.green : Colors.orange,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${pair.hopsBetween} hop${pair.hopsBetween == 1 ? '' : 's'} apart · ${pair.hopsFromCurrent} from you',
                    style: TextStyle(
                      fontSize: 12,
                      color: cs.onSurface.withValues(alpha: 0.7),
                    ),
                  ),
                ),
                Text(
                  '${pair.roundTripProfitPerUnit.toStringAsFixed(0)} cr/hold RT',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: Colors.green.shade400,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            _portHeader(theme, cs, pair.portA, 'A'),
            const SizedBox(height: 4),
            _portHeader(theme, cs, pair.portB, 'B'),
            const SizedBox(height: 10),
            ..._buildLegs(theme, cs, pair, holds),
            const Divider(height: 16),
            Wrap(
              spacing: 16,
              runSpacing: 4,
              children: [
                _stat(cs, 'RT profit/hop',
                    '${pair.roundTripProfitPerHop.toStringAsFixed(1)} cr'),
                _stat(cs, 'Est. RT total',
                    '${roundTripTotal.toStringAsFixed(0)} cr',
                    valueColor: Colors.green.shade400),
                _stat(cs, 'Cargo', '$holds holds'),
                if (pair.stockLimitedFor(holds))
                  _stat(cs, 'Limited by', 'port stock',
                      valueColor: Colors.orange.shade300),
              ],
            ),
            const SizedBox(height: 4),
            Wrap(
              spacing: 4,
              children: [
                _smallAction(
                  Icons.alt_route_rounded,
                  'Save as trade route',
                  () => _saveRoute(PortTradeRoute(
                    fromSectorId: pair.portA.sectorId,
                    toSectorId: pair.portB.sectorId,
                    commodities:
                        (pair.legs.map((l) => l.commodity).toSet().toList()
                          ..sort()),
                  )),
                  enabled: widget.onSaveTradeRoute != null,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _saveRoute(PortTradeRoute route) {
    widget.onSaveTradeRoute?.call(route);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text('Trade route saved: #${route.fromSectorId} ↔ '
          '#${route.toSectorId}'),
      duration: const Duration(seconds: 2),
    ));
  }

  Widget _portHeader(
      ThemeData theme, ColorScheme cs, PortQuote quote, String label) {
    return Row(
      children: [
        Container(
          width: 22,
          height: 22,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: cs.primary.withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text(label,
              style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: cs.primary)),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            'Sector ${quote.sectorId}: ${quote.portName}',
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            overflow: TextOverflow.ellipsis,
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: cs.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(4),
          ),
          child: Text(
            quote.portType ?? quote.portClassLabel,
            style: const TextStyle(
                fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1),
          ),
        ),
        const SizedBox(width: 4),
        _sourceBadge(cs, quote),
        const SizedBox(width: 4),
        PopupMenuButton<_PortAction>(
          tooltip: 'Port actions',
          iconSize: 18,
          padding: EdgeInsets.zero,
          onSelected: (action) => _onPortAction(quote, action),
          itemBuilder: (context) {
            final bookmarked =
                SectorKnowledgeService.instance.isBookmarked(quote.sectorId);
            return [
              PopupMenuItem(
                value: _PortAction.bookmark,
                child: Text(bookmarked ? 'Remove bookmark' : 'Bookmark'),
              ),
              const PopupMenuItem(
                value: _PortAction.path,
                child: Text('Show path'),
              ),
              PopupMenuItem(
                value: _PortAction.travel,
                enabled: widget.onTravelTo != null,
                child: const Text('Travel here'),
              ),
              PopupMenuItem(
                value: _PortAction.report,
                enabled: widget.onOpenPortReport != null,
                child: const Text('Open port report'),
              ),
            ];
          },
        ),
      ],
    );
  }

  Widget _sourceBadge(ColorScheme cs, PortQuote quote) {
    if (quote.sectorId == widget.player.currentSectorId) {
      return _badge('LIVE', Colors.green);
    }
    switch (quote.source) {
      case PortQuoteSource.intel:
        final knowledge = SectorKnowledgeService.instance[quote.sectorId];
        final freshness =
            knowledge?.freshnessAt(GameClock.tick) ?? IntelFreshness.unknown;
        final age = knowledge?.intelAgeAt(GameClock.tick);
        return IntelFreshnessChip(
          freshness: freshness,
          ageLabel: age == null ? null : GameClock.format(age),
          compact: true,
        );
      case PortQuoteSource.visitedNoSnapshot:
        return _badge('NO SNAPSHOT', Colors.orange);
      case PortQuoteSource.live:
        return _badge('UNSEEN', cs.onSurface.withValues(alpha: 0.4));
    }
  }

  void _onPortAction(PortQuote quote, _PortAction action) {
    switch (action) {
      case _PortAction.bookmark:
        _toggleBookmark(quote.sectorId);
      case _PortAction.path:
        _showPath(quote.sectorId);
      case _PortAction.travel:
        widget.onTravelTo?.call(quote.sectorId);
      case _PortAction.report:
        widget.onOpenPortReport?.call(quote.sectorId);
    }
  }

  void _toggleBookmark(int sectorId) {
    final service = SectorKnowledgeService.instance;
    final was = service.isBookmarked(sectorId);
    service.toggleBookmark(sectorId);
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(was
          ? 'Bookmark removed from Sector #$sectorId'
          : 'Sector #$sectorId bookmarked'),
      duration: const Duration(seconds: 1),
    ));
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

  // ── Legs and small pieces ─────────────────────────────────────────────

  List<Widget> _buildLegs(
      ThemeData theme, ColorScheme cs, PortPair pair, int holds) {
    final widgets = <Widget>[];
    for (final leg in pair.aToBLegs) {
      widgets.add(_legRow(cs, leg, 'A', 'B', holds));
    }
    for (final leg in pair.bToALegs) {
      widgets.add(_legRow(cs, leg, 'B', 'A', holds));
    }
    if (widgets.isEmpty) {
      widgets.add(Text('No profitable legs',
          style: TextStyle(
              fontSize: 12, color: cs.onSurface.withValues(alpha: 0.5))));
    }
    return widgets;
  }

  Widget _legRow(
      ColorScheme cs, TradeLeg leg, String from, String to, int holds) {
    final units = leg.unitsFor(holds);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Icon(Icons.arrow_forward_rounded,
              size: 14, color: Colors.green.shade400),
          const SizedBox(width: 4),
          Text('$from→$to ',
              style: TextStyle(
                  fontSize: 12, color: cs.onSurface.withValues(alpha: 0.7))),
          Expanded(
            child: Text(
              _commodityLabel(leg.commodity),
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
            ),
          ),
          Text(
            '${leg.unitCost.toStringAsFixed(0)} → ${leg.unitRevenue.toStringAsFixed(0)}',
            style: TextStyle(
                fontSize: 11, color: cs.onSurface.withValues(alpha: 0.6)),
          ),
          const SizedBox(width: 8),
          Text(
            '+${leg.profitPerUnit.toStringAsFixed(0)} ×$units',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              color: Colors.green.shade400,
            ),
          ),
        ],
      ),
    );
  }

  static String _commodityLabel(String commodity) {
    if (commodity.isEmpty) return commodity;
    return commodity[0].toUpperCase() + commodity.substring(1);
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

  Widget _stat(ColorScheme cs, String label, String value,
      {Color? valueColor}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label,
            style: TextStyle(
                fontSize: 10, color: cs.onSurface.withValues(alpha: 0.5))),
        Text(value,
            style: TextStyle(
                fontSize: 12, fontWeight: FontWeight.w600, color: valueColor)),
      ],
    );
  }
}
