import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:cosmic_trader/core/tw_layout.dart';
import 'package:cosmic_trader/data/models/npc_ship.dart';
import 'package:cosmic_trader/data/models/game_settings.dart';
import 'package:cosmic_trader/data/models/player.dart';
import 'package:cosmic_trader/data/models/sector.dart';
import 'package:cosmic_trader/data/storage/universe_storage.dart';
import 'package:cosmic_trader/widgets/sector_view_widgets/action_log_panel.dart';
import 'package:cosmic_trader/widgets/sector_view_widgets/action_log_provider.dart';
import 'package:cosmic_trader/widgets/sector_view_widgets/sector_interaction_panel.dart';
import 'package:cosmic_trader/core/number_format.dart';
import 'package:cosmic_trader/widgets/sector_view_widgets/sector_actions_button.dart';
import 'package:cosmic_trader/widgets/sector_view_widgets/sector_knowledge_bar.dart';
import 'package:cosmic_trader/widgets/sector_view_widgets/ship_status_summary.dart';
import 'package:cosmic_trader/widgets/sector_view_widgets/communications_panel.dart';
import 'package:cosmic_trader/widgets/sector_view_widgets/tactical_map.dart';
import 'package:cosmic_trader/widgets/sector_view_widgets/warp_console.dart';
import 'package:cosmic_trader/services/energy_service.dart';
import 'package:cosmic_trader/services/sector_knowledge_service.dart';

class SectorView extends StatefulWidget {
  final Player player;
  final Function(Player) onPlayerUpdate;
  final VoidCallback? onOpenPort;
  final VoidCallback? onOpenPlanet;
  final List<NpcShip> npcs;
  final VoidCallback? onRefreshNpcs;
  final int fedSpaceEnd;

  /// Universe settings for post-death clone reissue in player combat.
  final GameSettings settings;

  /// True while the exploring autopilot is running, so the sector screen can
  /// offer a stop control. The run happens on other tabs, which is exactly why
  /// the stop has to be somewhere the pilot already is.
  final bool exploring;

  /// Stops the autopilot. Null when the host has no autopilot.
  final VoidCallback? onStopExplore;

  const SectorView({
    super.key,
    required this.player,
    required this.onPlayerUpdate,
    this.onOpenPort,
    this.onOpenPlanet,
    this.npcs = const [],
    this.onRefreshNpcs,
    this.fedSpaceEnd = 0,
    required this.settings,
    this.exploring = false,
    this.onStopExplore,
  });

  @override
  State<SectorView> createState() => _SectorViewState();
}

class _SectorViewState extends State<SectorView> {
  List<Sector> _allSectors = [];
  Sector? _currentSector;
  bool _loading = true;
  String? _statusMessage;

  // NEW: This is the state variable that connects the TacticalMap to the WarpConsole
  int? _selectedWarpTargetId;

  /// The player's current state, as far as this screen is concerned.
  ///
  /// **`Player` is immutable and `widget.player` is a snapshot**, so this is a
  /// real cache and not a convenience. It is the fix for a read-modify-write
  /// that *created drones*: `_applyScreen` computed the new drone count from
  /// `widget.player`, published it upward, and the parent rebuilt -- but a second
  /// tap arriving before that rebuild read the same stale base, subtracted the
  /// drones a recall had already returned, and handed the pilot 500 drones that
  /// had never left the ship. Repeated taps made it unbounded.
  ///
  /// The sector has the mirror-image property and needed no such guard: storage
  /// shares one object graph, so `sector.sectorDrones` is mutated in place and
  /// every writer sees the last value. This asymmetry is the whole reason one of
  /// these needed a cache and the other did not.
  late Player _player;

  /// Marked sectors, cached so a note keystroke does not rebuild the whole
  /// sector screen. Only the sets the tactical map draws are tracked.
  Set<int> _bookmarkedSectors = const {};
  Set<int> _missionSectors = const {};

  @override
  void initState() {
    super.initState();
    _player = widget.player;
    _bookmarkedSectors = SectorKnowledgeService.instance.bookmarkedSectors;
    _missionSectors = SectorKnowledgeService.instance.missionTargets;
    SectorKnowledgeService.instance.addListener(_onKnowledgeChanged);
    ActionLogProvider.global.system('Sector View V2 initialized');
    _loadUniverse();
    // Repaint whenever *anything* writes the universe, wherever it was written
    // from. Without this the tab showed a snapshot taken at mount: firing a
    // Genesis Torpedo from the Ship screen wrote the world, the snackbar
    // confirmed it, and the Sector Contents panel sitting right beside it went on
    // showing the sector as it had been — a world you had just paid for,
    // invisible until you left the tab and came back.
    //
    // The signal comes from storage because the writer knows nothing about this
    // tab; patching the launching screen cannot work. What the listener now does
    // with it is *only* repaint — the data is already in this widget's hands
    // because it holds the shared graph. The re-read below is a cache hit, kept
    // for the one case identity does not survive (see [_refreshFromDisk]).
    UniverseStorage.instance.revision.addListener(_onUniverseChanged);
  }

  void _onUniverseChanged() => _refreshFromDisk();

  /// Repaints the tactical map when (and only when) a marker set changes.
  void _onKnowledgeChanged() {
    final bookmarked = SectorKnowledgeService.instance.bookmarkedSectors;
    final mission = SectorKnowledgeService.instance.missionTargets;
    if (!setEquals(bookmarked, _bookmarkedSectors) ||
        !setEquals(mission, _missionSectors)) {
      setState(() {
        _bookmarkedSectors = bookmarked;
        _missionSectors = mission;
      });
    }
  }

  /// Re-reads the universe **without** the `ensureUniverse` side effect.
  ///
  /// [ensureUniverse] can *generate and write* a universe when the file is
  /// missing, so calling it from a write listener would close a loop: write →
  /// bump → refresh → ensure → write → bump. [initState] still calls it once,
  /// which is the only place that is allowed to author a universe.
  ///
  /// There used to be in-flight/queued coalescing here, to stop two reads racing
  /// and resolving out of order. That guarded a real hazard and it is now
  /// structurally impossible: the reads were two *different parses* of the file,
  /// so the older one could land last and win. Storage shares one graph, so every
  /// read returns the same list and the order two of them resolve in cannot
  /// change the result. The coalescing flags are gone rather than left in place
  /// describing a race that no longer has anywhere to occur.
  ///
  /// What the read *is* still for: `generateWithSettings` installs a brand-new
  /// list, and this tab has to notice. That is the single case where the shared
  /// graph's identity changes, and it is a one-line comparison away.
  Future<void> _refreshFromDisk() async {
    try {
      final sectors = await UniverseStorage.instance.loadUniverse();
      if (!mounted) return;
      if (sectors.isNotEmpty) {
        setState(() => _allSectors = sectors);
        _updateCurrentSector();
      }
    } catch (e) {
      // A failed read must not blank the tab; the snapshot already on screen
      // is older but true, and the next write will try again.
      debugPrint('SectorView universe refresh failed: $e');
    }
  }

  @override
  void didUpdateWidget(SectorView oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Adopt the incoming player as this screen's current copy.
    //
    // **`Player` is immutable, so this is the only current version there is** --
    // `widget.player` is a snapshot from the parent's last build, and a write
    // this screen publishes does not change it until the parent rebuilds. Every
    // mutating handler therefore reads [_player] and publishes a new one here,
    // so two transactions in quick succession *chain* instead of both computing
    // from the same stale base.
    _player = widget.player;

    if (oldWidget.player.currentSectorId != widget.player.currentSectorId) {
      // A warp moves the player, and the destination may have been written by
      // anything, so go to disk rather than trusting the mount-time list.
      _refreshFromDisk();
      // NEW: Clear the selection when the player moves to a new sector
      setState(() {
        _selectedWarpTargetId = null;
      });
    }
  }

  Future<void> _loadUniverse() async {
    try {
      await UniverseStorage.instance.ensureUniverse();
      final sectors = await UniverseStorage.instance.loadUniverse();
      UniverseStorage.instance.logSectorStats(sectors);
      if (!mounted) return;
      setState(() {
        _allSectors = sectors;
        _loading = false;
      });
      _updateCurrentSector();
      ActionLogProvider.global
          .system('Universe loaded: ${sectors.length} sectors');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _statusMessage = 'Failed to load universe: $e';
      });
      ActionLogProvider.global.error('Failed to load universe: $e');
    }
  }

  List<NpcShip> get _npcsInSector => widget.npcs
      .where((n) => n.currentSectorId == _player.currentSectorId)
      .toList();

  void _updateCurrentSector() {
    if (_allSectors.isEmpty) return;
    final match = _allSectors.where((s) => s.id == _player.currentSectorId);
    if (match.isEmpty) {
      _refreshUniverse();
      return;
    }
    setState(() => _currentSector = match.first);
  }

  Future<void> _refreshUniverse() async {
    final sectors = await UniverseStorage.instance.loadUniverse();
    if (!mounted) return;
    _allSectors = sectors;
    _updateCurrentSector();
  }

  Future<void> _warpTo(int targetSectorId) async {
    final target = _allSectors.firstWhere((s) => s.id == targetSectorId);

    if (!EnergyService.canMove(_player)) {
      ActionLogProvider.global
          .error('Solar Array deployed — retract it before warping');
      return;
    }

    final warpCost = EnergyService.warpCost(_player);
    if (!_player.hasEnergy(warpCost)) {
      ActionLogProvider.global
          .error('Insufficient energy to warp ($warpCost required)');
      return;
    }

    final updatedPlayer = _player.spendEnergy(warpCost).warpTo(targetSectorId);

    final sectorName = _currentSector?.name ?? 'Unknown';
    ActionLogProvider.global
        .movement('Warped from $sectorName to ${target.name}');

    // NEW: Clear the tactical map selection once the warp is executed
    setState(() {
      _selectedWarpTargetId = null;
    });

    // A warp spends energy, so the published player is the current one. See
    // [_player]: the next transaction must not compute from the pre-warp copy.
    _player = updatedPlayer;
    widget.onPlayerUpdate(updatedPlayer);
  }

  /// Writes the sector's deployed drones and persists it.
  ///
  /// **One method for deploy, recall and stance**, because they are one
  /// transaction: moving drones changes what is aboard, and a stance change on an
  /// empty screen is a lie about a threat that is not there. Three handlers would
  /// be three places to forget the write.
  ///
  /// **Applied in memory and announced before the write is awaited.** `saveSectors`
  /// has two silent exits, so a UI whose acknowledgement waits on a disk write
  /// shows the pilot a button that appears not to work.
  Future<void> _applyScreen({
    required int deployed,
    required DroneStance stance,
    required String logLine,
  }) async {
    final sector = _currentSector;
    if (sector == null) return;

    // **Sectors 1-10 are safe zones — no contract to murder there.** A
    // toll booth, a warlord's smile, or a hail-me-I'm-an-offensive-garrison
    // all belong beyond the border. Anything that walks in is taken as-is.
    // Without the outer guard, a player who re-lands in FED space keeps their
    // deployed drones from a previous non-FED session silently in place. The
    // guard is on the *deploy action*, not on the sector's label, because a
    // commander has to be able to explain why a particular number is always
    // the wrong number.
    if (widget.fedSpaceEnd > 0 && sector.id <= widget.fedSpaceEnd) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Deployed drones are not allowed in the safe zone (sectors '
              '1–10).',
            ),
          ),
        );
      }
      return;
    }

    final before = sector.sectorDrones;
    final moved = deployed - before;
    // **Computed from [_player], not `widget.player`** -- see its doc comment.
    // The clamp is the floor, not decoration: a negative drone count would be a
    // nonsense figure on the HUD and then the space budget for every later
    // purchase.
    final updatedPlayer = _player.copyWith(
      drones: (_player.drones - moved).clamp(0, _player.maxDrones),
    );

    // **The stance is stored whatever the count.** There is no "stand down"
    // stance to fall back to any more -- `hasDroneScreen` answers whether a screen
    // exists, and a world that stands a screen up again should find its last
    // choice intact rather than silently reset to a toll.
    sector.sectorDrones = deployed.clamp(0, 1 << 30);
    sector.droneStance = stance;

    // **The owner stays whoever deployed last, even at zero drones.** An
    // earlier version cleared the owner on stand-down, which orphaned
    // uncollected toll revenue: money earned, with nobody allowed to collect
    // it. `hasDroneScreen` still answers whether a screen *exists* -- owner
    // with zero drones renders as nothing everywhere -- so keeping the owner
    // changes no display, it only keeps the revenue collectible. Same reason
    // the stance is remembered rather than reset.
    sector.sectorDroneOwner = updatedPlayer.faction;

    // **Adopt before publishing**, so a second tap in the same frame chains from
    // this result rather than from the parent's older copy.
    _player = updatedPlayer;
    widget.onPlayerUpdate(updatedPlayer);
    if (mounted) setState(() {});
    await _persistSector(sector);
    ActionLogProvider.global.combat(logLine);
  }

  Future<void> _deployDrones(int count) {
    final sector = _currentSector;
    if (sector == null) return Future<void>.value();
    final target = count.clamp(0, sector.sectorDrones + _player.drones);
    return _applyScreen(
      deployed: target,
      stance: sector.droneStance,
      logLine: 'Drone screen in ${sector.name} set to '
          '${compact(target)} (${sector.droneStance.name})',
    );
  }

  Future<void> _recallDrones(int count) {
    final sector = _currentSector;
    if (sector == null) return Future<void>.value();
    final target = count.clamp(0, sector.sectorDrones);
    return _applyScreen(
      deployed: target,
      stance: sector.droneStance,
      logLine: target > 0
          ? 'Recalled ${sector.sectorDrones - target} drones from '
              '${sector.name}'
          : 'Drone screen in ${sector.name} stood down',
    );
  }

  Future<void> _setStance(DroneStance stance) {
    final sector = _currentSector;
    if (sector == null) return Future<void>.value();
    if (sector.sectorDrones <= 0) return Future<void>.value();
    return _applyScreen(
      deployed: sector.sectorDrones,
      stance: stance,
      logLine: 'Drone screen in ${sector.name} set to ${stance.name}',
    );
  }

  Future<void> _persistSector(Sector sector) async {
    final wrote = await UniverseStorage.instance.saveSectors([sector]);
    if (!wrote && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Screen changed, but the universe could not be saved — it may '
            'not survive a restart.',
          ),
        ),
      );
    }
  }

  @override
  void dispose() {
    // A listener left attached outlives the State, so a disposed Sector tab
    // would keep asking for reads and `setState` after dispose. The tab is
    // rebuilt on every universe key change, so this is not hypothetical.
    UniverseStorage.instance.revision.removeListener(_onUniverseChanged);
    SectorKnowledgeService.instance.removeListener(_onKnowledgeChanged);
    super.dispose();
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
            Text('Loading sector data...'),
          ],
        ),
      );
    }

    if (_currentSector == null) {
      return const Center(child: Text('No sector data available.'));
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth > TWLayout.extraLargeScreenMinWidth) {
          return _buildDesktopLayout();
        } else if (constraints.maxWidth > TWLayout.largeScreenMinWidth) {
          return _buildTabletLayout();
        }
        return _buildMobileLayout();
      },
    );
  }

  Widget _buildMobileLayout() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_statusMessage != null) _statusBanner(),
          SizedBox(
            height: 220,
            child: TacticalMap(
              currentSector: _currentSector!,
              allSectors: _allSectors,
              player: _player,
              npcs: widget.npcs,
              bookmarkedSectorIds: _bookmarkedSectors,
              missionSectorIds: _missionSectors,
              // NEW: Listen for taps on the tactical map
              onWarpTargetSelected: (targetId) {
                setState(() {
                  _selectedWarpTargetId = targetId;
                });
              },
            ),
          ),
          const SizedBox(height: 12),
          SectorInteractionPanel(
            currentSector: _currentSector!,
            npcs: _npcsInSector,
            player: _player,
            onPlayerUpdate: widget.onPlayerUpdate,
            onRefreshNpcs: widget.onRefreshNpcs,
            fedSpaceEnd: widget.fedSpaceEnd,
            settings: widget.settings,
            onLandOnPlanet: widget.onOpenPlanet,
            onOpenSectorActions: _openSectorActions,
          ),
          const SizedBox(height: 12),
          _knowledgeBar(),
          const SizedBox(height: 12),
          _sectorActionsButton(),
          const SizedBox(height: 12),
          ShipStatusSummary(player: _player),
          const SizedBox(height: 12),
          WarpConsole(
            currentSector: _currentSector!,
            allSectors: _allSectors,
            player: _player,
            onWarp: _warpTo,
            // NEW: Pass the selected ID down to the WarpConsole
            highlightedSectorId: _selectedWarpTargetId,
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 300,
            child: ActionLogPanel(),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 250,
            child: CommunicationsPanel(),
          ),
          const SizedBox(height: 12),
          if (_currentSector!.hasPort) _openPortButton(),
        ],
      ),
    );
  }

  Widget _buildTabletLayout() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_statusMessage != null) _statusBanner(),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 3,
                child: Column(
                  children: [
                    SizedBox(
                      height: 280,
                      child: TacticalMap(
                        currentSector: _currentSector!,
                        allSectors: _allSectors,
                        player: _player,
                        npcs: widget.npcs,
                        bookmarkedSectorIds: _bookmarkedSectors,
                        missionSectorIds: _missionSectors,
                        // NEW: Listen for taps on the tactical map
                        onWarpTargetSelected: (targetId) {
                          setState(() {
                            _selectedWarpTargetId = targetId;
                          });
                        },
                      ),
                    ),
                    const SizedBox(height: 12),
                    WarpConsole(
                      currentSector: _currentSector!,
                      allSectors: _allSectors,
                      player: _player,
                      onWarp: _warpTo,
                      // NEW: Pass the selected ID down to the WarpConsole
                      highlightedSectorId: _selectedWarpTargetId,
                    ),
                    const SizedBox(height: 12),
                    SectorInteractionPanel(
                      currentSector: _currentSector!,
                      npcs: _npcsInSector,
                      player: _player,
                      onPlayerUpdate: widget.onPlayerUpdate,
                      onRefreshNpcs: widget.onRefreshNpcs,
                      fedSpaceEnd: widget.fedSpaceEnd,
                      onLandOnPlanet: widget.onOpenPlanet,
                      onOpenSectorActions: _openSectorActions,
                      settings: widget.settings,
                    ),
                    const SizedBox(height: 12),
                    _knowledgeBar(),
                    const SizedBox(height: 12),
                    _sectorActionsButton(),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 2,
                child: Column(
                  children: [
                    ShipStatusSummary(player: _player),
                    const SizedBox(height: 12),
                    if (_currentSector!.hasPort) _openPortButton(),
                    const SizedBox(height: 12),
                    // Fixed heights inside a scroll view — vertical
                    // Expanded children are invalid under unbounded
                    // height constraints (UI scale can shrink the
                    // logical view size into this layout).
                    SizedBox(
                      height: 300,
                      child: ActionLogPanel(),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      height: 250,
                      child: CommunicationsPanel(),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildDesktopLayout() {
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_statusMessage != null) _statusBanner(),
          // On very wide displays (4K), cap the row width so panels don't
          // stretch into unreadable columns; the extra space is centered.
          Expanded(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1760),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      flex: 2,
                      child: Column(
                        children: [
                          Expanded(
                            flex: 3,
                            child: ActionLogPanel(),
                          ),
                          const SizedBox(height: 12),
                          Expanded(
                            flex: 2,
                            child: CommunicationsPanel(),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 4,
                      child: Column(
                        children: [
                          Expanded(
                            flex: 3,
                            child: TacticalMap(
                              currentSector: _currentSector!,
                              allSectors: _allSectors,
                              player: _player,
                              npcs: widget.npcs,
                              bookmarkedSectorIds: _bookmarkedSectors,
                              missionSectorIds: _missionSectors,
                              // NEW: Listen for taps on the tactical map
                              onWarpTargetSelected: (targetId) {
                                setState(() {
                                  _selectedWarpTargetId = targetId;
                                });
                              },
                            ),
                          ),
                          const SizedBox(height: 12),
                          if (_currentSector!.hasPort)
                            SizedBox(
                              width: double.infinity,
                              child: _openPortButton(),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 3,
                      child: SingleChildScrollView(
                        child: Column(
                          children: [
                            WarpConsole(
                              currentSector: _currentSector!,
                              allSectors: _allSectors,
                              player: _player,
                              onWarp: _warpTo,
                              // NEW: Pass the selected ID down to the WarpConsole
                              highlightedSectorId: _selectedWarpTargetId,
                            ),
                            const SizedBox(height: 12),
                            SectorInteractionPanel(
                              currentSector: _currentSector!,
                              npcs: _npcsInSector,
                              player: _player,
                              onPlayerUpdate: widget.onPlayerUpdate,
                              onRefreshNpcs: widget.onRefreshNpcs,
                              fedSpaceEnd: widget.fedSpaceEnd,
                              onLandOnPlanet: widget.onOpenPlanet,
                              onOpenSectorActions: _openSectorActions,
                              settings: widget.settings,
                            ),
                            const SizedBox(height: 12),
                            _knowledgeBar(),
                            const SizedBox(height: 12),
                            _sectorActionsButton(),
                            const SizedBox(height: 12),
                            ShipStatusSummary(player: _player),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _statusBanner() {
    final cs = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: cs.primaryContainer,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Icon(Icons.navigation_rounded, size: 18, color: cs.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _statusMessage!,
              style: TextStyle(color: cs.onPrimaryContainer, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }

  /// Opens the Sector Actions dialog.
  ///
  /// **One method, because the DEPLOY button on the Sector Contents drone-screen
  /// row and the Sector Actions button in the layout are the same door.** Two
  /// `showDialog` calls with two sets of callbacks would be two places to forget
  /// the pop-before-navigate or the write -- and the row's whole reason to exist
  /// is that a pilot can see the screen *without* knowing about the button.
  void _openSectorActions() {
    if (_currentSector == null) return;
    showSectorActions(
      context,
      sector: _currentSector!,
      readPlayer: () => _player,
      npcs: _npcsInSector,
      onDeploy: _deployDrones,
      onRecall: _recallDrones,
      onStanceChange: _setStance,
      onDock: widget.onOpenPort,
      onCollectToll: _collectToll,
    );
  }

  /// The one control that opens [SectorActionsDialog], mounted in all three
  /// layouts.
  ///
  /// **One method, three call sites, for the same reason the Dock button has one.**
  /// A control's callbacks are the part that has to agree with itself, and three
  /// inline copies of them is three places to forget the pop-before-navigate or
  /// the write.
  ///
  /// The dialog is given the *handlers*, not the writes: it reports a requested
  /// screen size and this screen applies and persists it, exactly as the panel did
  /// when it was mounted inline. A widget that both draws the offer and commits it
  /// would be a second implementation of the deploy rule.
  Widget _sectorActionsButton({double? width}) {
    final actions = SectorActionsButton(
      sector: _currentSector!,
      readPlayer: () => _player,
      npcs: _npcsInSector,
      onDeploy: _deployDrones,
      onRecall: _recallDrones,
      onStanceChange: _setStance,
      onDock: widget.onOpenPort,
      onCollectToll: _collectToll,
      width: width,
      fedSpaceEnd: widget.fedSpaceEnd,
    );
    if (!widget.exploring) return actions;
    final stop = OutlinedButton.icon(
      onPressed: widget.onStopExplore,
      icon: const Icon(Icons.stop_circle_outlined, size: 18),
      label: const Text('Stop Auto-Explore'),
      style: OutlinedButton.styleFrom(
        foregroundColor: Colors.redAccent,
        side: BorderSide(color: Colors.redAccent.withValues(alpha: 0.6)),
        padding: const EdgeInsets.symmetric(vertical: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
    final column = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [actions, const SizedBox(height: 8), stop],
    );
    return width == null ? column : SizedBox(width: width, child: column);
  }

  /// The pilot's log for the current sector, mounted in all three layouts.
  Widget _knowledgeBar() {
    return SectorKnowledgeBar(
      sector: _currentSector!,
      fedSpaceEnd: widget.fedSpaceEnd,
    );
  }

  /// Collects this sector's uncollected toll revenue into the player's credits.
  ///
  /// **Same transaction shape as `_applyScreen`.** In-memory mutation plus
  /// repaint before the awaited write, because `saveSectors` has silent exits
  /// and a UI that waits on disk shows a button that appears not to work. And
  /// the player is adopted before publishing for the same reason as a drone
  /// move: two taps in one frame must chain, not race.
  Future<void> _collectToll() async {
    final sector = _currentSector;
    if (sector == null) return;
    if (sector.tollRevenue <= 0) return;
    // Only the owning faction collects. The dialog disables the button for
    // anyone else, but a handler that trusted the button would pay out to
    // whoever called it — the check lives here, where the money moves.
    if (sector.sectorDroneOwner != _player.faction) return;

    final revenue = sector.tollRevenue;
    sector.tollRevenue = 0;
    _player = _player.copyWith(credits: _player.credits + revenue);
    widget.onPlayerUpdate(_player);
    if (mounted) setState(() {});
    await _persistSector(sector);
    ActionLogProvider.global.trade(
        'Collected ${compact(revenue)} cr toll revenue in ${sector.name}');
  }

  Widget _openPortButton() {
    final cs = Theme.of(context).colorScheme;
    final isEmporium = _currentSector?.port?.isHardwareEmporium == true;
    final portName = _currentSector?.port?.name ?? 'Port';
    final label = isEmporium ? 'Dock with $portName' : 'Dock with Port';
    return ElevatedButton.icon(
      onPressed: widget.onOpenPort,
      icon: Icon(
        isEmporium ? Icons.build_rounded : Icons.store_rounded,
        size: 18,
      ),
      label: Text(label),
      style: ElevatedButton.styleFrom(
        backgroundColor: cs.tertiary,
        foregroundColor: cs.onTertiary,
        padding: const EdgeInsets.symmetric(vertical: 12),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
      ),
    );
  }
}
