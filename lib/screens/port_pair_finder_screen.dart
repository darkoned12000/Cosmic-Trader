import 'package:flutter/material.dart';
import 'package:cosmic_trader/data/models/commodity.dart';
import 'package:cosmic_trader/data/models/player.dart';
import 'package:cosmic_trader/data/models/sector.dart';
import 'package:cosmic_trader/services/port_pair_finder.dart';

class PortPairFinderScreen extends StatefulWidget {
  final Player player;
  final List<Sector> sectors;
  final VoidCallback? onBack;

  const PortPairFinderScreen({
    super.key,
    required this.player,
    required this.sectors,
    this.onBack,
  });

  @override
  State<PortPairFinderScreen> createState() => PortPairFinderScreenState();
}

class PortPairFinderScreenState extends State<PortPairFinderScreen> {
  String? _commodityFilter;
  PortPairSort _sortBy = PortPairSort.twoWay;
  bool _twoWayOnly = false;
  int? _maxHopsBetween;
  List<PortPair> _allPairs = [];
  bool _computing = true;

  static const _commodityLabels = {
    'minerals': 'Minerals',
    'organics': 'Organics',
    'industrial': 'Industrial',
  };

  @override
  void initState() {
    super.initState();
    _computePairs();
  }

  @override
  void didUpdateWidget(covariant PortPairFinderScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sectors != widget.sectors ||
        oldWidget.player.currentSectorId != widget.player.currentSectorId) {
      _computePairs();
    }
  }

  Future<void> _computePairs() async {
    setState(() => _computing = true);
    await Future<void>.delayed(Duration.zero);
    final pairs = _findPairs();
    if (!mounted) return;
    setState(() {
      _allPairs = pairs;
      _computing = false;
    });
  }

  List<PortPair> _findPairs() {
    return PortPairFinderService.findPairs(
      sectors: widget.sectors,
      currentSectorId: widget.player.currentSectorId,
    );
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
    final availableHolds =
        (widget.player.maxCargo - widget.player.cargoUsed).clamp(0, 999999);

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: widget.onBack ?? () => Navigator.of(context).pop(),
        ),
        title: const Text('Port Pair Finder'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'Recalculate',
            onPressed: _computing ? null : _computePairs,
          ),
        ],
      ),
      body: _computing
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                _buildControls(theme, cs),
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
                        'Cargo: $availableHolds/${widget.player.maxCargo}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: cs.onSurface.withValues(alpha: 0.6),
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: pairs.isEmpty
                      ? Center(
                          child: Text(
                            'No port pairs found.\nTry changing filters or exploring more ports.',
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: cs.onSurface.withValues(alpha: 0.5),
                            ),
                          ),
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                          itemCount: pairs.length,
                          itemBuilder: (context, index) => _pairCard(
                              theme, cs, pairs[index], availableHolds),
                        ),
                ),
              ],
            ),
    );
  }

  Widget _buildControls(ThemeData theme, ColorScheme cs) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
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
              Text('Commodity:',
                  style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: cs.onSurface.withValues(alpha: 0.6))),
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
              Text('Sort:',
                  style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: cs.onSurface.withValues(alpha: 0.6))),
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
              Text('Pair distance:',
                  style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: cs.onSurface.withValues(alpha: 0.6))),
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

  Widget _pairCard(
      ThemeData theme, ColorScheme cs, PortPair pair, int availableHolds) {
    final roundTripTotal = pair.roundTripProfitPerUnit * availableHolds;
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
            ..._buildLegs(theme, cs, pair),
            const Divider(height: 16),
            Row(
              children: [
                _stat(cs, 'RT profit/hop',
                    '${pair.roundTripProfitPerHop.toStringAsFixed(1)} cr'),
                const SizedBox(width: 16),
                _stat(cs, 'Est. RT total',
                    '${roundTripTotal.toStringAsFixed(0)} cr',
                    valueColor: Colors.green.shade400),
                const SizedBox(width: 16),
                _stat(cs, 'Cargo', '$availableHolds holds'),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _portHeader(
      ThemeData theme, ColorScheme cs, Sector sector, String label) {
    final port = sector.port!;
    final type = port.portType ?? '???';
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
            'Sector ${sector.id}: ${port.name}',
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
            type,
            style: const TextStyle(
                fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1),
          ),
        ),
      ],
    );
  }

  List<Widget> _buildLegs(ThemeData theme, ColorScheme cs, PortPair pair) {
    final widgets = <Widget>[];
    for (final leg in pair.aToBLegs) {
      widgets.add(_legRow(cs, leg, 'A', 'B'));
    }
    for (final leg in pair.bToALegs) {
      widgets.add(_legRow(cs, leg, 'B', 'A'));
    }
    if (widgets.isEmpty) {
      widgets.add(Text('No profitable legs',
          style: TextStyle(
              fontSize: 12, color: cs.onSurface.withValues(alpha: 0.5))));
    }
    return widgets;
  }

  Widget _legRow(ColorScheme cs, TradeLeg leg, String from, String to) {
    final label = _commodityLabels[leg.commodity] ?? leg.commodity;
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
              label,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
            ),
          ),
          Text(
            'buy ${leg.buyPrice.toStringAsFixed(0)} → sell ${leg.sellPrice.toStringAsFixed(0)}',
            style: TextStyle(
                fontSize: 11, color: cs.onSurface.withValues(alpha: 0.6)),
          ),
          const SizedBox(width: 8),
          Text(
            '+${leg.profitPerUnit.toStringAsFixed(0)}',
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
