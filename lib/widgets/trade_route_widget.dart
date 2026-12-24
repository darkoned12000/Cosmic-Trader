import 'package:flutter/material.dart';
import 'package:cosmic_trader/data/models/commodity.dart';
import 'package:cosmic_trader/data/models/player.dart';
import 'package:cosmic_trader/data/models/port.dart';
import 'package:cosmic_trader/data/models/port_trade_route.dart';
import 'package:cosmic_trader/data/models/sector.dart';
import 'package:cosmic_trader/services/energy_service.dart';
import 'package:cosmic_trader/services/game_clock.dart';
import 'package:cosmic_trader/services/npc_ai/pathfinding_service.dart';
import 'package:cosmic_trader/services/sector_knowledge_service.dart';
import 'package:cosmic_trader/services/trade_route_service.dart';

/// How fast the executor paces itself. The rules are identical; this only
/// changes the visible delays between steps.
enum TradeSpeed {
  fast('Fast', 0.2),
  normal('Normal', 1.0),
  visible('Visible', 2.5);

  const TradeSpeed(this.label, this.pauseScale);
  final String label;
  final double pauseScale;
}

class TradeRouteConfig {
  final int toSectorId;
  final List<String> commodities;
  final int iterations; // 0 = until can't trade
  final int holdsToUse;
  final bool untilCantTrade;

  // Guardrails. Defaults are the safe end so a caller that forgets one still
  // gets a bounded run.
  final int minProfitPerUnit;
  final int maxRuntimeMinutes; // 0 = no limit
  final int hullFloorPercent;
  final int shieldFloorPercent;
  final bool stopOnHostile;
  final TradeSpeed speed;

  const TradeRouteConfig({
    required this.toSectorId,
    required this.commodities,
    required this.iterations,
    required this.holdsToUse,
    required this.untilCantTrade,
    this.minProfitPerUnit = 0,
    this.maxRuntimeMinutes = 0,
    this.hullFloorPercent = 0,
    this.shieldFloorPercent = 0,
    this.stopOnHostile = false,
    this.speed = TradeSpeed.normal,
  });
}

class TradeRouteWidget extends StatefulWidget {
  final Port currentPort;
  final int currentSectorId;
  final Player player;
  final Function(Player) onPlayerUpdate;
  final List<Sector> allSectors;
  final void Function(TradeRouteConfig config)? onExecute;

  const TradeRouteWidget({
    super.key,
    required this.currentPort,
    required this.currentSectorId,
    required this.player,
    required this.onPlayerUpdate,
    required this.allSectors,
    this.onExecute,
  });

  @override
  State<TradeRouteWidget> createState() => _TradeRouteWidgetState();
}

class _TradeRouteWidgetState extends State<TradeRouteWidget> {
  final TextEditingController _sectorController = TextEditingController();
  final TextEditingController _iterationsController =
      TextEditingController(text: '1');
  final TextEditingController _holdsController = TextEditingController();
  late Set<String> _selectedCommodities;
  String? _error;
  Sector? _targetSector;
  bool _untilCantTrade = false;
  int _minProfit = 0;
  int _maxRuntimeMinutes = 0;
  int _hullFloor = 30;
  int _shieldFloor = 10;
  bool _stopOnHostile = true;
  TradeSpeed _speed = TradeSpeed.normal;

  static const _commodityLabels = {
    'minerals': 'Minerals',
    'organics': 'Organics',
    'industrial': 'Industrial',
  };

  @override
  void initState() {
    super.initState();
    _selectedCommodities = CommodityRegistry.names.toSet();
    _holdsController.text = widget.player.maxCargo.clamp(0, 999999).toString();
    _iterationsController.addListener(_onRouteInputsChanged);
    _loadExistingRoute();
  }

  void _onRouteInputsChanged() {
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(covariant TradeRouteWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.player.tradeRoutes != widget.player.tradeRoutes ||
        oldWidget.currentSectorId != widget.currentSectorId) {
      _loadExistingRoute();
    }
  }

  void _loadExistingRoute() {
    final existing = _existingRoute();
    if (existing != null) {
      _sectorController.text = existing.toSectorId.toString();
      _selectedCommodities = existing.commodities.toSet();
      _targetSector = _findSector(existing.toSectorId);
    } else {
      _targetSector = null;
    }
  }

  PortTradeRoute? _existingRoute() {
    for (final r in widget.player.tradeRoutes) {
      if (r.fromSectorId == widget.currentSectorId) return r;
      if (r.toSectorId == widget.currentSectorId) {
        // Show it from the perspective of current port
        return PortTradeRoute(
          fromSectorId: widget.currentSectorId,
          toSectorId: r.fromSectorId == widget.currentSectorId
              ? r.toSectorId
              : r.fromSectorId,
          commodities: r.commodities,
          enabled: r.enabled,
        );
      }
    }
    return null;
  }

  Sector? _findSector(int id) {
    for (final s in widget.allSectors) {
      if (s.id == id) return s;
    }
    return null;
  }

  void _lookupTarget() {
    final text = _sectorController.text.trim();
    final id = int.tryParse(text);
    setState(() {
      _error = null;
      _targetSector = null;
      if (id == null) {
        _error = 'Enter a valid sector number.';
        return;
      }
      if (id == widget.currentSectorId) {
        _error = 'Destination must be a different sector.';
        return;
      }
      final sector = _findSector(id);
      if (sector == null) {
        _error = 'Sector $id not found.';
        return;
      }
      if (!sector.hasPort || sector.port == null) {
        _error = 'Sector $id has no port.';
        return;
      }
      _targetSector = sector;
    });
  }

  TradeRoutePreview? _preview() {
    final target = _targetSector;
    if (target?.port == null) return null;
    return TradeRouteService.preview(
      sectors: widget.allSectors,
      fromSectorId: widget.currentSectorId,
      toSectorId: target!.id,
      commodities: _selectedCommodities,
      holds:
          int.tryParse(_holdsController.text.trim()) ?? widget.player.maxCargo,
      player: widget.player,
      knowledge: SectorKnowledgeService.instance.all,
      nowTick: GameClock.tick,
    );
  }

  void _saveRoute() {
    final target = _targetSector;
    if (target?.port == null) {
      setState(() => _error = 'Select a valid destination port first.');
      return;
    }
    if (_selectedCommodities.isEmpty) {
      setState(() => _error = 'Select at least one commodity.');
      return;
    }
    final route = PortTradeRoute(
      fromSectorId: widget.currentSectorId,
      toSectorId: target!.id,
      commodities: _selectedCommodities.toList()..sort(),
      enabled: true,
    );
    final routes = widget.player.tradeRoutes.where((r) {
      final involvesCurrent = r.fromSectorId == widget.currentSectorId ||
          r.toSectorId == widget.currentSectorId;
      final involvesTarget =
          r.fromSectorId == target.id || r.toSectorId == target.id;
      return !(involvesCurrent && involvesTarget);
    }).toList();
    routes.add(route);
    widget.onPlayerUpdate(widget.player.copyWith(tradeRoutes: routes));
    setState(() => _error = null);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Trade route saved')),
    );
  }

  void _removeRoute() {
    final target = _targetSector;
    final existing = _existingRoute();
    if (existing == null) return;
    final routes = widget.player.tradeRoutes.where((r) {
      final matches = (r.fromSectorId == existing.fromSectorId &&
              r.toSectorId == existing.toSectorId) ||
          (r.fromSectorId == existing.toSectorId &&
              r.toSectorId == existing.fromSectorId);
      return !matches;
    }).toList();
    widget.onPlayerUpdate(widget.player.copyWith(tradeRoutes: routes));
    setState(() {
      _error = null;
      if (target == null) _sectorController.clear();
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Trade route removed')),
    );
  }

  ({int energy, int cycles, int hopsPerCycle})? _energyEstimate() {
    final target = _targetSector;
    if (target?.port == null) return null;
    final startId = widget.currentSectorId;
    final pathTo =
        PathfindingService.findPath(widget.allSectors, startId, target!.id);
    final pathBack =
        PathfindingService.findPath(widget.allSectors, target.id, startId);
    if (pathTo == null || pathBack == null) return null;
    final hopsPerCycle = (pathTo.length - 1) + (pathBack.length - 1);
    if (hopsPerCycle <= 0) return null;
    final cycles = _untilCantTrade
        ? 1
        : (int.tryParse(_iterationsController.text.trim()) ?? 1)
            .clamp(1, 999999);
    final costPerHop = EnergyService.warpCost(widget.player);
    return (
      energy: hopsPerCycle * costPerHop * cycles,
      cycles: cycles,
      hopsPerCycle: hopsPerCycle,
    );
  }

  void _executeRoute() {
    final target = _targetSector;
    if (target?.port == null) {
      setState(() => _error = 'Select a valid destination port first.');
      return;
    }
    if (_selectedCommodities.isEmpty) {
      setState(() => _error = 'Select at least one commodity.');
      return;
    }
    final holds = int.tryParse(_holdsController.text.trim());
    if (holds == null || holds <= 0) {
      setState(() => _error = 'Enter a valid number of holds to use.');
      return;
    }
    final iterations = _untilCantTrade
        ? 0
        : (int.tryParse(_iterationsController.text.trim()) ?? 0);
    if (!_untilCantTrade && iterations <= 0) {
      setState(() => _error = 'Enter a valid number of iterations.');
      return;
    }
    setState(() => _error = null);
    widget.onExecute?.call(TradeRouteConfig(
      toSectorId: target!.id,
      commodities: _selectedCommodities.toList()..sort(),
      iterations: iterations,
      holdsToUse: holds,
      untilCantTrade: _untilCantTrade,
      minProfitPerUnit: _minProfit,
      maxRuntimeMinutes: _maxRuntimeMinutes,
      hullFloorPercent: _hullFloor,
      shieldFloorPercent: _shieldFloor,
      stopOnHostile: _stopOnHostile,
      speed: _speed,
    ));
  }

  @override
  void dispose() {
    _iterationsController.removeListener(_onRouteInputsChanged);
    _sectorController.dispose();
    _iterationsController.dispose();
    _holdsController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final existing = _existingRoute();
    final preview = _preview();

    return Container(
      decoration: BoxDecoration(
        border: Border.all(color: cs.onSurface.withValues(alpha: 0.12)),
        borderRadius: BorderRadius.circular(12),
      ),
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.swap_horiz_rounded, size: 18, color: cs.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Set up a 2-port trade route by sector number.',
                  style: TextStyle(
                    fontSize: 12,
                    color: cs.onSurface.withValues(alpha: 0.7),
                  ),
                ),
              ),
              if (existing != null)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.green.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: const Text('SAVED',
                      style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          color: Colors.green)),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _sectorController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Destination sector #',
                    isDense: true,
                  ),
                  onSubmitted: (_) => _lookupTarget(),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.tonal(
                onPressed: _lookupTarget,
                child: const Text('Lookup'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: CommodityRegistry.names.map((c) {
              final selected = _selectedCommodities.contains(c);
              return FilterChip(
                selected: selected,
                label: Text(_commodityLabels[c] ?? c,
                    style: const TextStyle(fontSize: 12)),
                onSelected: (v) {
                  setState(() {
                    if (v) {
                      _selectedCommodities.add(c);
                    } else {
                      _selectedCommodities.remove(c);
                    }
                  });
                },
                visualDensity: VisualDensity.compact,
              );
            }).toList(),
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(_error!, style: TextStyle(fontSize: 12, color: cs.error)),
          ],
          if (_targetSector?.port != null && preview != null) ...[
            const SizedBox(height: 10),
            _previewCard(cs, _targetSector!, preview),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              FilledButton.icon(
                onPressed: _saveRoute,
                icon: const Icon(Icons.save_rounded, size: 18),
                label: const Text('Save Route'),
              ),
              const SizedBox(width: 8),
              if (existing != null)
                OutlinedButton.icon(
                  onPressed: _removeRoute,
                  icon: const Icon(Icons.delete_outline_rounded, size: 18),
                  label: const Text('Remove'),
                ),
            ],
          ),
          if (widget.onExecute != null) ...[
            const Divider(height: 24),
            Text('EXECUTE ROUTE',
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 1.1,
                    color: cs.onSurface.withValues(alpha: 0.7))),
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextField(
                    controller: _holdsController,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Holds to use',
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      TextField(
                        controller: _iterationsController,
                        enabled: !_untilCantTrade,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Iterations',
                          isDense: true,
                        ),
                      ),
                      if (!_untilCantTrade)
                        Builder(
                          builder: (context) {
                            final estimate = _energyEstimate();
                            if (estimate == null ||
                                estimate.energy <= widget.player.energy) {
                              return const SizedBox.shrink();
                            }
                            return Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(
                                'Warning: You will run out of fuel before completing ${estimate.cycles} iterations. Please alter your value.',
                                style: TextStyle(
                                  color: Colors.red.shade400,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            );
                          },
                        ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              controlAffinity: ListTileControlAffinity.leading,
              title: const Text(
                  "Run until you can't trade anymore (then return)",
                  style: TextStyle(fontSize: 13)),
              value: _untilCantTrade,
              onChanged: (v) => setState(() => _untilCantTrade = v ?? false),
            ),
            const SizedBox(height: 8),
            Text('GUARDRAILS',
                style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 1,
                    color: cs.onSurface.withValues(alpha: 0.6))),
            const SizedBox(height: 4),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _stepper('Min profit/unit', _minProfit, 5, 0, 500,
                    (v) => setState(() => _minProfit = v)),
                _stepper('Max minutes', _maxRuntimeMinutes, 5, 0, 240,
                    (v) => setState(() => _maxRuntimeMinutes = v)),
                _stepper('Hull floor', _hullFloor, 10, 0, 90,
                    (v) => setState(() => _hullFloor = v),
                    suffix: '%'),
                _stepper('Shield floor', _shieldFloor, 10, 0, 90,
                    (v) => setState(() => _shieldFloor = v),
                    suffix: '%'),
              ],
            ),
            const SizedBox(height: 4),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FilterChip(
                  selected: _stopOnHostile,
                  label: const Text('Stop on hostile',
                      style: TextStyle(fontSize: 12)),
                  onSelected: (v) => setState(() => _stopOnHostile = v),
                  visualDensity: VisualDensity.compact,
                ),
                Text('Speed:',
                    style: TextStyle(
                        fontSize: 12,
                        color: cs.onSurface.withValues(alpha: 0.6))),
                for (final speed in TradeSpeed.values)
                  ChoiceChip(
                    selected: _speed == speed,
                    label:
                        Text(speed.label, style: const TextStyle(fontSize: 12)),
                    onSelected: (_) => setState(() => _speed = speed),
                    visualDensity: VisualDensity.compact,
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  onPressed: _targetSector?.port != null ? _executeRoute : null,
                  icon: const Icon(Icons.play_arrow_rounded, size: 18),
                  label: const Text('Execute Trade Route'),
                ),
                if (_targetSector?.port == null)
                  const Text(
                    "NOTE: You must perform a 'Lookup' to enable this feature",
                    style: TextStyle(
                      color: Colors.amber,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _previewCard(
      ColorScheme cs, Sector target, TradeRoutePreview preview) {
    final port = target.port!;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest.withValues(alpha: 0.3),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Sector ${target.id}: ${port.name}',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              Text(port.portType ?? '???',
                  style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1)),
              const SizedBox(width: 8),
              _badge(
                preview.isTwoWay
                    ? '2-WAY'
                    : (preview.legs.isEmpty ? 'NO PAIR' : '1-WAY'),
                preview.isTwoWay
                    ? Colors.green
                    : (preview.legs.isEmpty ? Colors.grey : Colors.orange),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 14,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _metric(cs, 'Hops/cycle', '${preview.hopsPerCycle}'),
              _metric(cs, 'Energy/cycle', '${preview.energyPerCycle}'),
              _metric(cs, 'Profit/cycle',
                  '${preview.profitPerCycle.toStringAsFixed(0)} cr',
                  valueColor: Colors.green.shade400),
              _metric(
                  cs, 'Profit/hop', preview.profitPerHop.toStringAsFixed(1)),
              _metric(cs, 'Profit/energy',
                  preview.profitPerEnergy.toStringAsFixed(2)),
              _badge(
                preview.riskLabel,
                switch (preview.risk) {
                  TradeRisk.low => Colors.green,
                  TradeRisk.medium => Colors.amber,
                  TradeRisk.high => Colors.redAccent,
                },
              ),
            ],
          ),
          const SizedBox(height: 6),
          if (preview.legs.isEmpty)
            Text('No profitable trade for selected commodities.',
                style: TextStyle(
                    fontSize: 12, color: cs.onSurface.withValues(alpha: 0.6)))
          else
            ...preview.legs.map((l) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.arrow_forward_rounded,
                          size: 14, color: Colors.green.shade400),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          '-> (${l.buySectorId}) Buying (${l.buyAmount ?? '?'}) -> (${l.sellSectorId}) Selling (${l.sellAmount ?? '?'}) - ${TradeRouteService.commodityLabel(l.commodity)}',
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text('+${l.profitPerUnit.toStringAsFixed(0)} cr/u',
                          style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: Colors.green.shade400)),
                    ],
                  ),
                )),
          if (preview.warnings.isNotEmpty) ...[
            const SizedBox(height: 6),
            for (final warning in preview.warnings)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 1),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      warning.severe
                          ? Icons.error_outline_rounded
                          : Icons.warning_amber_rounded,
                      size: 13,
                      color: warning.severe ? Colors.redAccent : Colors.amber,
                    ),
                    const SizedBox(width: 4),
                    if (warning.sectorId != null)
                      Text('#${warning.sectorId} ',
                          style: const TextStyle(
                              fontSize: 11, fontWeight: FontWeight.bold)),
                    Expanded(
                      child: Text(warning.message,
                          style: const TextStyle(fontSize: 11)),
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _metric(ColorScheme cs, String label, String value,
      {Color? valueColor}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label,
            style: TextStyle(
                fontSize: 9, color: cs.onSurface.withValues(alpha: 0.5))),
        Text(value,
            style: TextStyle(
                fontSize: 12, fontWeight: FontWeight.w600, color: valueColor)),
      ],
    );
  }

  Widget _stepper(String label, int value, int step, int min, int max,
      ValueChanged<int> onChanged,
      {String suffix = ''}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      decoration: BoxDecoration(
        border: Border.all(color: Colors.grey.withValues(alpha: 0.3)),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: const TextStyle(fontSize: 11)),
          IconButton(
            visualDensity: VisualDensity.compact,
            constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
            padding: EdgeInsets.zero,
            icon: const Icon(Icons.remove_rounded, size: 14),
            onPressed: value <= min
                ? null
                : () => onChanged((value - step).clamp(min, max)),
          ),
          Text('$value$suffix',
              style:
                  const TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
          IconButton(
            visualDensity: VisualDensity.compact,
            constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
            padding: EdgeInsets.zero,
            icon: const Icon(Icons.add_rounded, size: 14),
            onPressed: value >= max
                ? null
                : () => onChanged((value + step).clamp(min, max)),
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
      child: Text(text,
          style: TextStyle(
              fontSize: 10, fontWeight: FontWeight.bold, color: color)),
    );
  }
}
