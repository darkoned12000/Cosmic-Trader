import 'package:flutter/material.dart';
import 'package:cosmic_trader/core/number_format.dart';
import 'package:cosmic_trader/data/models/commodity.dart';
import 'package:cosmic_trader/data/models/faction.dart';
import 'package:cosmic_trader/data/models/player.dart';
import 'package:cosmic_trader/data/models/port.dart';
import 'package:cosmic_trader/data/models/port_trade_route.dart';
import 'package:cosmic_trader/data/models/sector.dart';
import 'package:cosmic_trader/data/models/sector_knowledge.dart';
import 'package:cosmic_trader/data/storage/universe_storage.dart';
import 'package:cosmic_trader/services/game_clock.dart';
import 'package:cosmic_trader/services/npc_ai/pathfinding_service.dart';
import 'package:cosmic_trader/screens/faction_rankings_screen.dart';
import 'package:cosmic_trader/screens/economy_report_screen.dart';
import 'package:cosmic_trader/screens/bounty_board_screen.dart';
import 'package:cosmic_trader/screens/knowledge_base_screen.dart';
import 'package:cosmic_trader/screens/ports_knowledge_base.dart';
import 'package:cosmic_trader/screens/planets_knowledge_base.dart';
import 'package:cosmic_trader/screens/bubble_finder_screen.dart';
import 'package:cosmic_trader/screens/port_pair_finder_screen.dart';
import 'package:cosmic_trader/screens/navigation_computer_screen.dart';
import 'package:cosmic_trader/services/sector_knowledge_service.dart';
import 'package:cosmic_trader/widgets/banking_widget.dart';
import 'package:cosmic_trader/widgets/sector_knowledge/sector_knowledge_style.dart';

class ComputerScreen extends StatefulWidget {
  final Player player;
  final Function(Player) onPlayerUpdate;

  /// FedSpace boundary for the Navigation Computer's "safe zone" query.
  final int fedSpaceEnd;

  /// Starts travel to a sector, when the host shell can move the player.
  final void Function(int sectorId)? onTravelTo;

  const ComputerScreen({
    super.key,
    required this.player,
    required this.onPlayerUpdate,
    this.fedSpaceEnd = 9,
    this.onTravelTo,
  });

  @override
  State<ComputerScreen> createState() => _ComputerScreenState();
}

class _ComputerScreenState extends State<ComputerScreen> {
  String? _selectedTool;
  List<Sector> _sectors = [];
  bool _loading = true;
  String? _filterCommodity;
  String? _sortBy;
  PortClass? _filterPortClass;
  int? _portReportFocus;
  bool _filterBuys = false;
  bool _filterSells = false;
  int? _filterDefense;
  String? _filterOwner;
  int? _filterMaxHops;
  IntelFreshness? _filterFreshness;
  Key _bankingKey = UniqueKey();
  Key _rankingsKey = UniqueKey();

  @override
  void initState() {
    super.initState();
    // The Navigation Computer, Port Report bookmarks and the map all read one
    // store. Attaching here is a no-op in the app (the shell already did it)
    // and makes the screen self-sufficient when mounted on its own.
    SectorKnowledgeService.instance.attach(widget.player.id);
    _loadUniverse();
  }

  Future<void> _loadUniverse() async {
    try {
      final sectors = await UniverseStorage.instance.loadUniverse();
      if (!mounted) return;
      setState(() {
        _sectors = sectors;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_selectedTool == null) {
      return _buildMenu(theme, cs);
    }

    switch (_selectedTool) {
      case 'banking':
        return Scaffold(
          appBar: AppBar(
            leading: IconButton(
              icon: const Icon(Icons.arrow_back_rounded),
              onPressed: () => setState(() => _selectedTool = null),
            ),
            title: const Text('Banking'),
            actions: [
              IconButton(
                icon: const Icon(Icons.refresh_rounded),
                tooltip: 'Refresh',
                onPressed: () => setState(() => _bankingKey = UniqueKey()),
              ),
            ],
          ),
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: BankingWidget(
              key: _bankingKey,
              player: widget.player,
              onPlayerUpdate: widget.onPlayerUpdate,
            ),
          ),
        );
      case 'port_report':
        return _buildPortReport(theme, cs);
      case 'navigation':
        return NavigationComputerScreen(
          player: widget.player,
          sectors: _sectors,
          fedSpaceEnd: widget.fedSpaceEnd,
          onBack: () => setState(() => _selectedTool = null),
        );
      case 'port_pair_finder':
        return PortPairFinderScreen(
          player: widget.player,
          sectors: _sectors,
          onBack: () => setState(() => _selectedTool = null),
          onTravelTo: widget.onTravelTo,
          onOpenPortReport: (sectorId) => setState(() {
            _portReportFocus = sectorId;
            _selectedTool = 'port_report';
          }),
          onSaveTradeRoute: _saveTradeRoute,
        );
      case 'bubble_finder':
        return BubbleFinderScreen(
          player: widget.player,
          sectors: _sectors,
          onBack: () => setState(() => _selectedTool = null),
          onTravelTo: widget.onTravelTo,
          onOpenPortReport: (sectorId) => setState(() {
            _portReportFocus = sectorId;
            _selectedTool = 'port_report';
          }),
        );
      case 'economy_report':
        return EconomyReportScreen(
          onBack: () => setState(() => _selectedTool = null),
        );
      case 'bounty_board':
        return BountyBoardScreen(
          player: widget.player,
          onPlayerUpdate: widget.onPlayerUpdate,
          onBack: () => setState(() => _selectedTool = null),
        );
      case 'knowledge_base':
        return KnowledgeBaseScreen(
          onBack: () => setState(() => _selectedTool = null),
        );
      case 'ports_guide':
        return PortsKnowledgeBaseScreen(
          onBack: () => setState(() => _selectedTool = null),
        );
      case 'planets_guide':
        return PlanetsKnowledgeBaseScreen(
          onBack: () => setState(() => _selectedTool = null),
        );
      case 'faction_rankings':
        return Scaffold(
          appBar: AppBar(
            leading: IconButton(
              icon: const Icon(Icons.arrow_back_rounded),
              onPressed: () => setState(() => _selectedTool = null),
            ),
            title: const Text('Faction Power Rankings'),
            actions: [
              IconButton(
                icon: const Icon(Icons.refresh_rounded),
                tooltip: 'Refresh',
                onPressed: () => setState(() => _rankingsKey = UniqueKey()),
              ),
            ],
          ),
          body: FactionRankingsScreen(key: _rankingsKey),
        );
      default:
        return _buildMenu(theme, cs);
    }
  }

  Widget _buildMenu(ThemeData theme, ColorScheme cs) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'COMPUTER',
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.bold,
              color: cs.onSurface,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Trade tools and intelligence',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: cs.onSurface.withValues(alpha: 0.6),
            ),
          ),
          const SizedBox(height: 24),
          Card(
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              children: [
                ListTile(
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.blueAccent.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(Icons.explore_rounded,
                        color: Colors.blueAccent.shade200, size: 22),
                  ),
                  title: const Text('Navigation Computer',
                      style: TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text(
                    'Chart, search and plan routes across known space',
                    style: TextStyle(
                        color: cs.onSurface.withValues(alpha: 0.6),
                        fontSize: 12),
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => setState(() => _selectedTool = 'navigation'),
                ),
                const Divider(height: 1, indent: 16, endIndent: 16),
                ListTile(
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.green.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(Icons.account_balance_rounded,
                        color: Colors.green.shade400, size: 22),
                  ),
                  title: const Text('Banking',
                      style: TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text(
                    'Deposit, withdraw, earn interest',
                    style: TextStyle(
                        color: cs.onSurface.withValues(alpha: 0.6),
                        fontSize: 12),
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => setState(() => _selectedTool = 'banking'),
                ),
                const Divider(height: 1, indent: 16, endIndent: 16),
                ListTile(
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: cs.primary.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(Icons.assessment_rounded,
                        color: cs.primary, size: 22),
                  ),
                  title: const Text('Port Report',
                      style: TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text(
                    'Browse port prices with filter & sort',
                    style: TextStyle(
                        color: cs.onSurface.withValues(alpha: 0.6),
                        fontSize: 12),
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => setState(() => _selectedTool = 'port_report'),
                ),
                const Divider(height: 1, indent: 16, endIndent: 16),
                ListTile(
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.cyan.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(Icons.swap_calls_rounded,
                        color: Colors.cyan.shade400, size: 22),
                  ),
                  title: const Text('Port Pair Finder',
                      style: TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text(
                    'Find profitable 2-port trade pairs and routes',
                    style: TextStyle(
                        color: cs.onSurface.withValues(alpha: 0.6),
                        fontSize: 12),
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () =>
                      setState(() => _selectedTool = 'port_pair_finder'),
                ),
                const Divider(height: 1, indent: 16, endIndent: 16),
                ListTile(
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.deepOrange.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(Icons.hub_rounded,
                        color: Colors.deepOrange.shade300, size: 22),
                  ),
                  title: const Text('Bubble Finder',
                      style: TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text(
                    'Dead ends and pockets you have charted',
                    style: TextStyle(
                        color: cs.onSurface.withValues(alpha: 0.6),
                        fontSize: 12),
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => setState(() => _selectedTool = 'bubble_finder'),
                ),
                const Divider(height: 1, indent: 16, endIndent: 16),
                ListTile(
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.lightGreen.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(Icons.show_chart_rounded,
                        color: Colors.lightGreen.shade400, size: 22),
                  ),
                  title: const Text('Economy Report',
                      style: TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text(
                    'Trade volume, prices, and faction flows',
                    style: TextStyle(
                        color: cs.onSurface.withValues(alpha: 0.6),
                        fontSize: 12),
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => setState(() => _selectedTool = 'economy_report'),
                ),
                const Divider(height: 1, indent: 16, endIndent: 16),
                ListTile(
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.deepPurple.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(Icons.menu_book_rounded,
                        color: Colors.deepPurple.shade400, size: 22),
                  ),
                  title: const Text('Knowledge Base',
                      style: TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text(
                    'Factions, lore, and galactic intelligence',
                    style: TextStyle(
                        color: cs.onSurface.withValues(alpha: 0.6),
                        fontSize: 12),
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => setState(() => _selectedTool = 'knowledge_base'),
                ),
                const Divider(height: 1, indent: 16, endIndent: 16),
                ListTile(
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.redAccent.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(Icons.crisis_alert_rounded,
                        color: Colors.redAccent.shade400, size: 22),
                  ),
                  title: const Text('Bounty Board',
                      style: TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text(
                    'Post contracts, claim kills',
                    style: TextStyle(
                        color: cs.onSurface.withValues(alpha: 0.6),
                        fontSize: 12),
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => setState(() => _selectedTool = 'bounty_board'),
                ),
                const Divider(height: 1, indent: 16, endIndent: 16),
                ListTile(
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.teal.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(Icons.store_mall_directory_rounded,
                        color: Colors.teal.shade400, size: 22),
                  ),
                  title: const Text('Ports Guide',
                      style: TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text(
                    'Hacking, stealing, purchasing, and managing ports',
                    style: TextStyle(
                        color: cs.onSurface.withValues(alpha: 0.6),
                        fontSize: 12),
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => setState(() => _selectedTool = 'ports_guide'),
                ),
                const Divider(height: 1, indent: 16, endIndent: 16),
                ListTile(
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.greenAccent.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(Icons.public_rounded,
                        color: Colors.greenAccent.shade400, size: 22),
                  ),
                  title: const Text('Planet Guide',
                      style: TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text(
                    'Colonies, production, upkeep, and Citadel levels',
                    style: TextStyle(
                        color: cs.onSurface.withValues(alpha: 0.6),
                        fontSize: 12),
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => setState(() => _selectedTool = 'planets_guide'),
                ),
                const Divider(height: 1, indent: 16, endIndent: 16),
                ListTile(
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.amber.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(Icons.bar_chart_rounded,
                        color: Colors.amber.shade400, size: 22),
                  ),
                  title: const Text('Faction Power Rankings',
                      style: TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text(
                    'Live faction stats, charts, and intelligence',
                    style: TextStyle(
                        color: cs.onSurface.withValues(alpha: 0.6),
                        fontSize: 12),
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () =>
                      setState(() => _selectedTool = 'faction_rankings'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Merges a route from the finders into the player's saved routes.
  ///
  /// One route per port pair: saving A->B replaces an existing A<->B rather
  /// than stacking duplicates the Port planner would then have to choose
  /// between.
  void _saveTradeRoute(PortTradeRoute route) {
    final routes = widget.player.tradeRoutes.where((r) {
      final sharesFrom = r.fromSectorId == route.fromSectorId ||
          r.toSectorId == route.fromSectorId;
      final sharesTo = r.fromSectorId == route.toSectorId ||
          r.toSectorId == route.toSectorId;
      return !(sharesFrom && sharesTo);
    }).toList()
      ..add(route);
    widget.onPlayerUpdate(widget.player.copyWith(tradeRoutes: routes));
  }

  static List<String> get _commodities => CommodityRegistry.names;
  static const _commodityLabels = {
    'minerals': 'Minerals',
    'organics': 'Organics',
    'industrial': 'Industrial',
  };

  /// Hops from the player's sector to every sector, via one BFS pass.
  ///
  /// Shared by the report's distance column and the Nearest sort so the two
  /// cannot disagree. The player's own sector reads 0; unreachable sectors
  /// are absent (callers render those as "unreachable", sorted last).
  Map<int, int> _hopsFromPlayer() {
    final from = widget.player.currentSectorId;
    final parents = PathfindingService.bfsParents(_sectors, from);
    final hops = <int, int>{from: 0};
    for (final s in _sectors) {
      if (s.id == from) continue;
      final d = PathfindingService.distanceInTree(parents, s.id);
      if (d != null) hops[s.id] = d;
    }
    return hops;
  }

  /// How much to trust what this screen says about [sectorId].
  ///
  /// The current sector is always fresh because the player is looking at it;
  /// everything else is the age of the stored snapshot, and a sector never
  /// visited is honestly unknown rather than assumed current.
  IntelFreshness _freshnessOf(int sectorId) {
    if (sectorId == widget.player.currentSectorId) {
      return IntelFreshness.fresh;
    }
    final knowledge = SectorKnowledgeService.instance[sectorId];
    return knowledge?.freshnessAt(GameClock.tick) ?? IntelFreshness.unknown;
  }

  /// Badge for a port row: LIVE where the player stands, otherwise the stored
  /// intel's freshness (or unknown).
  Widget _intelBadge(ColorScheme cs, int sectorId) {
    if (sectorId == widget.player.currentSectorId) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        decoration: BoxDecoration(
          color: Colors.green.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(6),
        ),
        child: const Text('LIVE',
            style: TextStyle(
                fontSize: 9, fontWeight: FontWeight.bold, color: Colors.green)),
      );
    }
    final knowledge = SectorKnowledgeService.instance[sectorId];
    final freshness =
        knowledge?.freshnessAt(GameClock.tick) ?? IntelFreshness.unknown;
    final age = knowledge?.intelAgeAt(GameClock.tick);
    return IntelFreshnessChip(
      freshness: freshness,
      ageLabel: age == null ? null : GameClock.format(age),
      compact: true,
    );
  }

  List<Sector> _filteredPorts() {
    var ports = _sectors.where((s) => s.hasPort && s.port != null).toList();

    if (_portReportFocus != null) {
      ports = ports.where((s) => s.id == _portReportFocus).toList();
    }

    if (_filterCommodity != null) {
      ports = ports.where((s) {
        final p = s.port!;
        return p.buys(_filterCommodity!) || p.sells(_filterCommodity!);
      }).toList();
      if (_filterBuys || _filterSells) {
        ports = ports.where((s) {
          final p = s.port!;
          if (_filterBuys && !p.buys(_filterCommodity!)) return false;
          if (_filterSells && !p.sells(_filterCommodity!)) return false;
          return true;
        }).toList();
      }
    }

    if (_filterPortClass != null) {
      ports =
          ports.where((s) => s.port!.portClass == _filterPortClass).toList();
    }

    if (_filterDefense != null) {
      ports =
          ports.where((s) => s.port!.defenseLevel == _filterDefense).toList();
    }

    if (_filterOwner != null) {
      ports = ports.where((s) {
        final p = s.port!;
        if (_filterOwner == 'owned') return p.isOwned;
        if (_filterOwner == 'unowned') return !p.isOwned;
        FactionClass? faction;
        for (final f in FactionClass.values) {
          if (f.name == _filterOwner) {
            faction = f;
            break;
          }
        }
        return faction != null && p.ownerFaction == faction;
      }).toList();
    }

    if (_filterMaxHops != null) {
      final hops = _hopsFromPlayer();
      ports = ports
          .where((s) => (hops[s.id] ?? 1 << 30) <= _filterMaxHops!)
          .toList();
    }

    if (_filterFreshness != null) {
      ports =
          ports.where((s) => _freshnessOf(s.id) == _filterFreshness).toList();
    }

    if (_sortBy == 'buy' && _filterCommodity != null) {
      ports = ports.where((s) => s.port!.buys(_filterCommodity!)).toList();
      ports.sort((a, b) {
        // Effective, not base: drift, cash, region and scarcity move the
        // price the player actually pays, and sorting on the base would rank
        // a discounted port below a listed-cheaper one that costs more.
        final pa = a.port!.getEffectiveBuyPriceFor(
          _filterCommodity!,
          standing: widget.player.standingAt(a.port!),
        );
        final pb = b.port!.getEffectiveBuyPriceFor(
          _filterCommodity!,
          standing: widget.player.standingAt(b.port!),
        );
        return pb.compareTo(pa);
      });
    } else if (_sortBy == 'sell' && _filterCommodity != null) {
      ports = ports.where((s) => s.port!.sells(_filterCommodity!)).toList();
      ports.sort((a, b) {
        final pa = a.port!.getEffectiveSellPriceFor(
          _filterCommodity!,
          standing: widget.player.standingAt(a.port!),
        );
        final pb = b.port!.getEffectiveSellPriceFor(
          _filterCommodity!,
          standing: widget.player.standingAt(b.port!),
        );
        return pa.compareTo(pb);
      });
    } else if (_sortBy == 'nearest') {
      final hops = _hopsFromPlayer();
      ports.sort((a, b) {
        // Unreachable sorts last; ties break on sector id, not input order.
        final ha = hops[a.id] ?? 1 << 30;
        final hb = hops[b.id] ?? 1 << 30;
        final byHops = ha.compareTo(hb);
        return byHops != 0 ? byHops : a.id.compareTo(b.id);
      });
    }

    return ports;
  }

  Widget _buildPortReport(ThemeData theme, ColorScheme cs) {
    final portSectors = _filteredPorts();
    final hops = _hopsFromPlayer();

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => setState(() {
            _selectedTool = null;
            _filterCommodity = null;
            _sortBy = null;
            _filterPortClass = null;
            _portReportFocus = null;
            _filterBuys = false;
            _filterSells = false;
            _filterDefense = null;
            _filterOwner = null;
            _filterMaxHops = null;
            _filterFreshness = null;
          }),
        ),
        title: const Text('Port Report'),
      ),
      body: Column(
        children: [
          if (_portReportFocus != null)
            Container(
              margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: cs.primary.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  Icon(Icons.my_location_rounded, size: 14, color: cs.primary),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text('Focused on Sector #$_portReportFocus',
                        style: TextStyle(fontSize: 12, color: cs.primary)),
                  ),
                  TextButton(
                    onPressed: () => setState(() => _portReportFocus = null),
                    child: const Text('Clear', style: TextStyle(fontSize: 11)),
                  ),
                ],
              ),
            ),
          _filterBar(theme, cs),
          Expanded(
            child: portSectors.isEmpty
                ? Center(
                    child: Text(
                      _buildEmptyPortsMessage(),
                      style: theme.textTheme.bodyLarge?.copyWith(
                        color: cs.onSurface.withValues(alpha: 0.5),
                      ),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                    itemCount: portSectors.length,
                    itemBuilder: (context, index) {
                      final sector = portSectors[index];
                      final port = sector.port!;
                      return _portReportCard(
                          theme, cs, sector, port, hops[sector.id]);
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _filterBar(ThemeData theme, ColorScheme cs) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('Filters:',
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
                      _filterChip(cs, 'All', null),
                      ..._commodities.map((c) => _filterChip(cs, c)),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Text('Class:',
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
                      _classFilterChip(cs, 'All', null),
                      _classFilterChip(cs, 'Federal', PortClass.federal),
                      _classFilterChip(
                          cs, 'Hardware', PortClass.hardwareEmporium),
                      _classFilterChip(cs, 'Free', PortClass.free),
                      _classFilterChip(
                          cs, 'Independent', PortClass.independent),
                    ],
                  ),
                ),
              ),
            ],
          ),
          if (_filterCommodity != null) ...[
            const SizedBox(height: 6),
            Padding(
              padding: const EdgeInsets.only(left: 52),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _sortChip(cs, 'Default', null),
                    _sortChip(cs, 'Nearest', 'nearest'),
                    _sortChip(cs, 'Best Buy Price', 'buy'),
                    _sortChip(cs, 'Best Sell Price', 'sell'),
                  ],
                ),
              ),
            ),
          ] else ...[
            const SizedBox(height: 6),
            Padding(
              padding: const EdgeInsets.only(left: 52),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _sortChip(cs, 'Default', null),
                    _sortChip(cs, 'Nearest', 'nearest'),
                  ],
                ),
              ),
            ),
          ],
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            childrenPadding: const EdgeInsets.only(bottom: 8),
            visualDensity: VisualDensity.compact,
            title: Text('More filters',
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: cs.onSurface.withValues(alpha: 0.6))),
            children: [_advancedFilters(cs)],
          ),
          const Divider(height: 16),
        ],
      ),
    );
  }

  /// Secondary port filters, collapsed by default so the report's first row
  /// stays the one people actually use.
  Widget _advancedFilters(ColorScheme cs) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_filterCommodity != null)
          _filterChipGroup(cs, 'Direction', [
            _choiceChip(cs, 'Any', !_filterBuys && !_filterSells, () {
              setState(() {
                _filterBuys = false;
                _filterSells = false;
              });
            }),
            _choiceChip(cs, 'Port buys', _filterBuys,
                () => setState(() => _filterBuys = !_filterBuys)),
            _choiceChip(cs, 'Port sells', _filterSells,
                () => setState(() => _filterSells = !_filterSells)),
          ]),
        _filterChipGroup(cs, 'Defense', [
          _choiceChip(cs, 'All', _filterDefense == null,
              () => setState(() => _filterDefense = null)),
          for (var level = 0; level <= 4; level++)
            _choiceChip(cs, 'L$level', _filterDefense == level,
                () => setState(() => _filterDefense = level)),
        ]),
        _filterChipGroup(cs, 'Owner', [
          _choiceChip(cs, 'All', _filterOwner == null,
              () => setState(() => _filterOwner = null)),
          _choiceChip(cs, 'Owned', _filterOwner == 'owned',
              () => setState(() => _filterOwner = 'owned')),
          _choiceChip(cs, 'Unowned', _filterOwner == 'unowned',
              () => setState(() => _filterOwner = 'unowned')),
          for (final faction in FactionClass.values)
            _choiceChip(
                cs,
                _factionLabel(faction),
                _filterOwner == faction.name,
                () => setState(() => _filterOwner = faction.name)),
        ]),
        _filterChipGroup(cs, 'Distance', [
          _choiceChip(cs, 'Any', _filterMaxHops == null,
              () => setState(() => _filterMaxHops = null)),
          for (final hops in const [1, 2, 3, 5, 10])
            _choiceChip(cs, '≤$hops', _filterMaxHops == hops,
                () => setState(() => _filterMaxHops = hops)),
        ]),
        _filterChipGroup(cs, 'Intel', [
          _choiceChip(cs, 'All', _filterFreshness == null,
              () => setState(() => _filterFreshness = null)),
          for (final freshness in IntelFreshness.values)
            _choiceChip(cs, freshness.label, _filterFreshness == freshness,
                () => setState(() => _filterFreshness = freshness)),
        ]),
      ],
    );
  }

  Widget _filterChipGroup(ColorScheme cs, String label, List<Widget> chips) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        children: [
          SizedBox(
            width: 66,
            child: Text(label,
                style: TextStyle(
                    fontSize: 11, color: cs.onSurface.withValues(alpha: 0.55))),
          ),
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: chips),
            ),
          ),
        ],
      ),
    );
  }

  Widget _choiceChip(
      ColorScheme cs, String label, bool selected, VoidCallback onTap) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: ChoiceChip(
        selected: selected,
        label: Text(label, style: const TextStyle(fontSize: 11)),
        onSelected: (_) => onTap(),
        visualDensity: VisualDensity.compact,
      ),
    );
  }

  static String _factionLabel(FactionClass faction) => switch (faction) {
        FactionClass.duran => 'Duran',
        FactionClass.vinari => 'Vinari',
        FactionClass.trader => 'Traders',
        FactionClass.pirate => 'Pirates',
      };

  Widget _filterChip(ColorScheme cs, String label, [String? value]) {
    value ??= label;
    final selected = _filterCommodity == value;
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: ChoiceChip(
        selected: selected,
        label: Text(value == 'All' ? 'All' : _commodityLabels[value] ?? value,
            style: const TextStyle(fontSize: 12)),
        onSelected: (_) => setState(() {
          _filterCommodity = value == 'All' ? null : value;
          _sortBy = null;
        }),
        visualDensity: VisualDensity.compact,
      ),
    );
  }

  Widget _sortChip(ColorScheme cs, String label, String? value) {
    final selected = _sortBy == value;
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: ChoiceChip(
        selected: selected,
        label: Text(label, style: const TextStyle(fontSize: 12)),
        onSelected: (_) => setState(() => _sortBy = value),
        visualDensity: VisualDensity.compact,
      ),
    );
  }

  Widget _classFilterChip(ColorScheme cs, String label, PortClass? value) {
    final selected = _filterPortClass == value;
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: ChoiceChip(
        selected: selected,
        label: Text(label, style: const TextStyle(fontSize: 12)),
        onSelected: (_) => setState(() => _filterPortClass = value),
        visualDensity: VisualDensity.compact,
      ),
    );
  }

  String _buildEmptyPortsMessage() {
    final parts = <String>[];
    if (_filterPortClass != null) {
      final label = switch (_filterPortClass!) {
        PortClass.federal => 'Federal',
        PortClass.free => 'Free',
        PortClass.independent => 'Independent',
        PortClass.hardwareEmporium => 'Hardware',
      };
      parts.add('$label ports');
    }
    if (_filterCommodity != null) {
      parts.add('trading ${_commodityLabels[_filterCommodity]}');
    }
    if (parts.isEmpty) return 'No ports found in the universe.';
    return 'No ${parts.join(' ')} found.';
  }

  Widget _portReportCard(
      ThemeData theme, ColorScheme cs, Sector sector, Port port, int? hops) {
    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: cs.primary.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    '#${sector.id}',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: cs.primary,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                _intelBadge(cs, sector.id),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    port.name,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                Text(
                  _hopsLabel(hops),
                  style: TextStyle(
                    fontSize: 11,
                    color: cs.onSurface.withValues(alpha: 0.55),
                  ),
                ),
                const SizedBox(width: 8),
                _classBadge(cs, port.portClass),
                const SizedBox(width: 2),
                ListenableBuilder(
                  listenable: SectorKnowledgeService.instance,
                  builder: (context, _) {
                    final service = SectorKnowledgeService.instance;
                    final marked = service.isBookmarked(sector.id);
                    return IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip:
                          marked ? 'Remove bookmark' : 'Bookmark this sector',
                      icon: Icon(
                        marked ? Icons.bookmark : Icons.bookmark_border,
                        size: 18,
                        color: marked ? const Color(0xFFFFC107) : null,
                      ),
                      onPressed: () => service.toggleBookmark(sector.id),
                    );
                  },
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Commodity',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: cs.onSurface.withValues(alpha: 0.5),
                    ),
                  ),
                ),
                SizedBox(
                  width: 84,
                  child: Text(
                    'Buy',
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: Colors.green.shade400,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 84,
                  child: Text(
                    'Sell',
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: Colors.red.shade400,
                    ),
                  ),
                ),
              ],
            ),
            const Divider(height: 8),
            ..._commodities.where((c) => port.buys(c) || port.sells(c)).map(
                  (c) => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            _commodityLabels[c] ?? c,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: _filterCommodity == c
                                  ? FontWeight.bold
                                  : FontWeight.normal,
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 84,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                port.buys(c)
                                    ? '${port.getEffectiveBuyPriceFor(c, standing: widget.player.standingAt(port)).toInt()} cr'
                                    : '-',
                                textAlign: TextAlign.right,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500,
                                  color: port.buys(c)
                                      ? Colors.green.shade400
                                      : null,
                                ),
                              ),
                              if (port.buys(c))
                                Text(
                                  _qtyLabel(port.getDemand(c),
                                      port.effectiveMaxDemand(c)),
                                  textAlign: TextAlign.right,
                                  style: TextStyle(
                                    fontSize: 10,
                                    color: cs.onSurface.withValues(alpha: 0.55),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        SizedBox(
                          width: 84,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                port.sells(c)
                                    ? '${port.getEffectiveSellPriceFor(c, standing: widget.player.standingAt(port)).toInt()} cr'
                                    : '-',
                                textAlign: TextAlign.right,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500,
                                  color: port.sells(c)
                                      ? Colors.red.shade400
                                      : null,
                                ),
                              ),
                              if (port.sells(c))
                                Text(
                                  _qtyLabel(port.getSupply(c),
                                      port.effectiveMaxSupply(c)),
                                  textAlign: TextAlign.right,
                                  style: TextStyle(
                                    fontSize: 10,
                                    color: cs.onSurface.withValues(alpha: 0.55),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
          ],
        ),
      ),
    );
  }

  /// "here" at the player's sector, "1 hop" / "N hops", "unreachable" off-map.
  static String _hopsLabel(int? hops) {
    if (hops == null) return 'unreachable';
    if (hops <= 0) return 'here';
    if (hops == 1) return '1 hop';
    return '$hops hops';
  }

  /// Live quantity against its effective cap: `50.0K/80.0K`.
  ///
  /// The cap is the *effective* one (storage upgrades multiply it), because a
  /// raw quantity without the ceiling it refills toward says nothing about
  /// whether the port can absorb an order.
  static String _qtyLabel(int qty, int cap) =>
      '${compact(qty)}/${compact(cap)}';

  Widget _classBadge(ColorScheme cs, PortClass portClass) {
    final (label, color) = switch (portClass) {
      PortClass.federal => ('Federal', Colors.blue),
      PortClass.free => ('Free', Colors.green),
      PortClass.independent => ('Independent', Colors.orange),
      PortClass.hardwareEmporium => ('Hardware', Colors.deepPurpleAccent),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style:
            TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: color),
      ),
    );
  }
}
