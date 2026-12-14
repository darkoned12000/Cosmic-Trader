import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cosmic_trader/core/app_exit.dart';
import 'package:cosmic_trader/core/tw_layout.dart';
import 'package:cosmic_trader/data/models/faction.dart';
import 'package:cosmic_trader/data/models/game_settings.dart';
import 'package:cosmic_trader/data/models/npc_ship.dart';
import 'package:cosmic_trader/data/models/player.dart';
import 'package:cosmic_trader/data/models/port.dart';
import 'package:cosmic_trader/data/models/sector.dart';
import 'package:cosmic_trader/data/storage/npc_storage.dart';
import 'package:cosmic_trader/data/storage/player_storage.dart';
import 'package:cosmic_trader/data/storage/settings_storage.dart';
import 'package:cosmic_trader/data/storage/universe_storage.dart';
import 'package:cosmic_trader/screens/computer_screen.dart';
import 'package:cosmic_trader/screens/galaxy_map.dart';
import 'package:cosmic_trader/screens/planet_screen.dart';
import 'package:cosmic_trader/screens/login_screen.dart';
import 'package:cosmic_trader/screens/port_screen.dart';
import 'package:cosmic_trader/screens/sector_view.dart';
import 'package:cosmic_trader/screens/settings_screen.dart';
import 'package:cosmic_trader/widgets/sector_view_widgets/action_log_provider.dart';
import 'package:cosmic_trader/screens/ship_status.dart';
import 'package:cosmic_trader/services/audio_service.dart';
import 'package:cosmic_trader/services/bounty_board.dart';
import 'package:cosmic_trader/services/economy_metrics.dart';
import 'package:cosmic_trader/services/game_event_log.dart';
import 'package:cosmic_trader/services/game_clock.dart';
import 'package:cosmic_trader/services/game_tick_service.dart';
import 'package:cosmic_trader/services/npc_ai/npc_goal.dart';
import 'package:cosmic_trader/services/npc_ai/npc_ai_service.dart';
import 'package:cosmic_trader/services/npc_ai/pathfinding_service.dart';
import 'package:cosmic_trader/core/number_format.dart';
import 'package:cosmic_trader/services/energy_service.dart';
import 'package:cosmic_trader/services/planet_trade_service.dart';
import 'package:cosmic_trader/services/sector_knowledge_service.dart';
import 'package:cosmic_trader/services/travel_service.dart';
import 'package:cosmic_trader/widgets/combat_screen.dart';
import 'package:cosmic_trader/widgets/equalizer_widget.dart';
import 'package:cosmic_trader/widgets/hud_strip.dart';
import 'package:cosmic_trader/widgets/trade_route_widget.dart';

class GameShell extends StatefulWidget {
  final Player initialPlayer;

  const GameShell({super.key, required this.initialPlayer});

  /// While a game session is mounted, the app-level close guard (main.dart)
  /// calls this to flush the session before the process exits.
  static Future<void> Function()? exitSaveHook;

  @override
  State<GameShell> createState() => _GameShellState();
}

class _GameShellState extends State<GameShell> {
  late Player _player;
  int _currentIndex = 0;

  /// **One key per universe-reading screen, not one shared by all of them.**
  ///
  /// These were a single `_universeKey` handed to `SectorView`, `GalaxyMap` and
  /// `PortScreen`. Duplicate keys among siblings are a documented Flutter
  /// invariant — `Column` asserts "Duplicate keys found" — but `IndexedStack` does
  /// not enforce it, so this ran only by accident of `updateChildren`'s
  /// index-advancing and would break silently on a reorder, with no error to
  /// point at. It survived because nothing tested it: the only container that
  /// checks this is one this screen does not use.
  ///
  /// The *intent* was always "these three reload together when the universe is
  /// regenerated", so they stay coupled — through [_bustUniverseKeys], which is
  /// where the coupling belongs.
  Key _sectorViewKey = UniqueKey();

  /// Found by `test/game_shell_keys_test.dart`: this was the one navigation
  /// screen with **no** key at all, so a regeneration left it mounted on the old
  /// universe while every sibling was re-keyed. The duplicate-key fix is what
  /// surfaced it — a check for "no two share a key" cannot notice a screen that
  /// shares with nobody, and an unkeyed screen is the same defect wearing the
  /// opposite sign.
  Key _shipStatusKey = UniqueKey();
  Key _galaxyMapKey = UniqueKey();
  Key _portKey = UniqueKey();
  Key _computerKey = UniqueKey();
  bool _tradeRouteRunning = false;
  Key _planetKey = UniqueKey();

  /// Re-keys every screen that reads the universe, together.
  ///
  /// Called after a regeneration: the galaxy is a different set of sectors, so a
  /// mounted screen holding the old graph is showing something that no longer
  /// exists. Separate keys, one bump — the two requirements are not the same
  /// thing and conflating them is what produced the duplicate.
  void _bustUniverseKeys() {
    _sectorViewKey = UniqueKey();
    _galaxyMapKey = UniqueKey();
    _portKey = UniqueKey();
    _shipStatusKey = UniqueKey();
  }

  GameSettings _settings = GameSettings.defaults();
  int _playerUpdateVersion = 0;
  List<NpcShip> _npcs = [];

  /// Universe sectors loaded once by the shell for the persistent HUD strip
  /// (sector name + faction ambiance). Tab screens still load their own copy.
  List<Sector> _hudSectors = [];

  /// The sector whose arrival has already been written to the pilot's log,
  /// and whether that write could include a live intel snapshot.
  ///
  /// This is the one place a visit is recorded, so every movement path (warp
  /// console, galaxy map, combat flee) counts exactly once. The service also
  /// dedupes within a tick, but the shell knows when it has a `Sector` object
  /// to hand over, and a first call without one must be followed by a second
  /// that captures the intel.
  int? _knowledgeSectorId;
  bool _knowledgeCapturedIntel = false;

  /// True while a plotted course is being flown hop by hop. A second Move
  /// must not start a competing journey over the same player.
  bool _travelling = false;

  final GameTickService _tickService = GameTickService(
    tickInterval: const Duration(seconds: 30),
  );

  @override
  void initState() {
    super.initState();
    _player = widget.initialPlayer;
    _loadSettings();
    _loadNpcs();
    _loadHudSectors();
    BountyBoard.global.ensureLoaded();
    EconomyMetrics.global.restore();
    _tickService.onTickComplete = (_) {
      _reloadNpcs();
      _applySolarRecharge();
      _applyColonyReputation();
      _applyFreightIndemnity();
    };
    _tickService.onTickError = (error) {
      debugPrint('[GameShell] Tick error: $error');
    };
    _tickService.reputationFaction = _player.faction;
    _tickService.onNpcAttacksPlayer = _handleNpcAttack;
    _tickService.start();
    // Hand the app-level close guard a way to flush this session if the OS
    // sends a close request (WM keybind / session end).
    GameShell.exitSaveHook = () async {
      _tickService.stop();
      await _persistSessionState();
    };
    // Mark the tick service with the FedSpace boundary after settings load
    _loadSettings().then((_) {
      _tickService.fedSpaceEnd = _settings.fedSpaceEnd;
      // The gravity check needs the same cap the sector panel launches against.
      // Set here, on every settings load, so a universe regenerated with a
      // different `planetsPerSector` updates the tick rather than leaving it on
      // the value the previous galaxy was built with.
      _tickService.worldCap = _settings.planetsPerSector;
      NpcAiService.safeZoneEnd = _settings.fedSpaceEnd;
      Port.safeZoneEnd = _settings.fedSpaceEnd;
    });
  }

  @override
  void dispose() {
    GameShell.exitSaveHook = null;
    _tickService.stop();
    // A clean exit should not cost the player cooldown progress. Not awaited
    // because `dispose` cannot be, and it does not need to be: the clock is
    // already flushed on a throttle, so the worst case is one window.
    GameClock.flush();
    super.dispose();
  }

  Future<void> _loadHudSectors() async {
    try {
      await UniverseStorage.instance.ensureUniverse();
      final sectors = await UniverseStorage.instance.loadUniverse();
      if (mounted) setState(() => _hudSectors = sectors);
      await _trackSectorKnowledge();
    } catch (_) {
      // HUD strip degrades gracefully to "…" until the universe is available.
    }
  }

  /// Records the pilot's arrival in their current sector, once.
  ///
  /// Attaches the knowledge store to this player first, and waits for the game
  /// clock: a visit stamped at tick 0 before the clock loads would read as
  /// stale the moment it became tick 5,000, and freshness would be a lie for
  /// the rest of the session.
  Future<void> _trackSectorKnowledge() async {
    final id = _player.currentSectorId;
    if (id == _knowledgeSectorId && _knowledgeCapturedIntel) return;
    await SectorKnowledgeService.instance.attach(_player.id);
    await GameClock.load();
    if (!mounted) return;
    Sector? sector;
    for (final s in _hudSectors) {
      if (s.id == id) {
        sector = s;
        break;
      }
    }
    _knowledgeSectorId = id;
    _knowledgeCapturedIntel = sector != null;
    SectorKnowledgeService.instance.recordVisit(
      id,
      sector: sector,
      fedSpaceEnd: _settings.fedSpaceEnd,
    );
  }

  Future<void> _loadNpcs() async {
    try {
      final loaded = await NpcStorage().loadAll();
      if (mounted) setState(() => _npcs = loaded);
    } catch (_) {}
  }

  /// Sends the player back to the Sector view, from wherever they are.
  ///
  /// Used after an action that empties the screen they are on — a detonation
  /// removes the world, so the Planet tab has no subject left. Goes through the
  /// same tab switch as the nav bar so the selected destination, the docked
  /// flag and the planet key are all updated consistently; setting
  /// `_currentIndex` on its own would leave the tick service believing the
  /// player is still docked.
  void _goToSectorTab() {
    if (!mounted || _currentIndex == 0) return;
    setState(() => _currentIndex = 0);
    _tickService.playerDocked = false;
  }

  Future<void> _reloadNpcs() async {
    try {
      final loaded = await NpcStorage().loadAll();
      if (mounted) setState(() => _npcs = loaded);
    } catch (_) {}
  }

  /// Pays out reputation for Citadel tiers that finished this tick.
  ///
  /// The tick only knows *how many* builds completed; the player lives here. The
  /// tally is drained rather than read, so the same upgrade cannot be paid for
  /// twice — see `_unpaidConstructionReputation`.
  void _applyColonyReputation() {
    final owed = _tickService.drainConstructionReputation();
    if (owed == 0) return;
    _updatePlayer(_player.withAlignmentDelta(owed.toDouble()));
    if (mounted) {
      ActionLogProvider.global
          .info('Colony work completed — reputation +$owed');
    }
  }

  /// Credits owed back for insured runs that were destroyed.
  ///
  /// Drained here, on **every** tick, rather than in the planet screen's refresh
  /// loop. The obvious place — next to the order it concerns — is the wrong one:
  /// a player who places a big insured order and then flies to the galaxy map
  /// would never open the Planet tab again, and the tally would sit unpaid
  /// forever with nothing on screen saying why. The shell is always mounted and
  /// always has the player, so it is the only place a credit can be settled
  /// without the player having to look at the right screen.
  ///
  /// Keyed by player id in the service, so a second player cannot collect it.
  void _applyFreightIndemnity() {
    final owed = PlanetTradeService.takeIndemnityFor(_player.id);
    if (owed == 0) return;
    _updatePlayer(_player.copyWith(credits: _player.credits + owed));
    if (mounted) {
      ActionLogProvider.global
          .info('Freight cover paid out — ${compact(owed)} cr returned');
    }
  }

  /// Solar Array modules trickle-charge the active player each tick.
  ///
  /// This intentionally does nothing unless the module is installed and the
  /// tank has room, so it stays a slow backup rather than free infinite fuel.
  void _applySolarRecharge() {
    final result = EnergyService.solarRecharge(_player);
    if (result.unitsAdded <= 0) return;
    _updatePlayer(result.player);
  }

  void _handleNpcAttack(NpcAttackEvent event) {
    if (!mounted) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => CombatScreen(
          player: event.player,
          npc: event.npc,
          sectorWarps: event.sectorWarps,
          settings: _settings,
          onCombatEnd: (updatedPlayer, updatedNpc) {
            _updatePlayer(updatedPlayer);
            if (updatedNpc.isDestroyed) {
              NpcAiService.noteWitnessedKill(
                allNpcs: _npcs,
                victimId: updatedNpc.id,
                victimFaction: updatedNpc.faction,
                sectorId: updatedNpc.currentSectorId,
                killerId: updatedPlayer.id,
                killerName: updatedPlayer.name,
              );
            }
            final idx = _npcs.indexWhere((n) => n.id == updatedNpc.id);
            if (idx >= 0) {
              setState(() => _npcs[idx] = updatedNpc);
            }
            NpcStorage().saveAll(_npcs);
            GameTickService.unlockNpc(updatedNpc.id);
          },
        ),
      ),
    );
  }

  Future<void> _loadSettings() async {
    // The clock is loaded *awaited and first*, before the tick service can run.
    // A cooldown read against an unloaded clock sees tick 0 and decides nothing
    // has expired yet, so ordering this after `start()` would let the first
    // tick or two act on a clock that is about to jump.
    await GameClock.load();

    final saved = await SettingsStorage.instance.load();
    if (saved != null && mounted) {
      setState(() => _settings = saved);
    }
  }

  Future<void> _handleRegenerateUniverse(GameSettings settings) async {
    try {
      await UniverseStorage.instance.deleteUniverse();
      final actualSettings =
          await UniverseStorage.instance.generateWithSettings(settings);
      await SettingsStorage.instance.save(actualSettings);
      if (settings.deleteAllPlayersOnRegen) {
        await PlayerStorage.instance.savePlayers([]);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: const Text('All player accounts deleted'),
              backgroundColor: Colors.orange.shade800,
              behavior: SnackBarBehavior.floating,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          );
          Navigator.of(context).pushAndRemoveUntil(
            MaterialPageRoute(builder: (_) => const LoginScreen()),
            (route) => false,
          );
        }
        return;
      }
      setState(() {
        _settings = actualSettings;
        if (settings.resetPlayersOnRegen) {
          // **A reset, not a warp.** Regenerating the universe is a new galaxy, so
          // the old sector-1 origin must not survive it -- otherwise Retreat would
          // offer to send a pilot back to a sector id from a universe that no
          // longer exists. Hence the explicit clear rather than `warpTo`, which
          // would record whatever they were sitting in.
          _player = _player.copyWith(
            currentSectorId: 1,
            clearPreviousSector: true,
            energy: settings.initEnergy,
            maxEnergy: settings.initEnergy,
            credits: settings.initCredits,
            maxCargo: settings.initHolds,
            cargoSize: settings.initHolds,
            drones: settings.initDrones,
            maxDrones: settings.initDrones,
            hull: 100,
            shields: 100,
            cargo: const {},
            cargoUsed: 0,
            // Bounty review M2: kill records from a dead universe must
            // not validate claims in the new one.
            recentKills: const [],
          );
        }
        _bustUniverseKeys();
      });
      _knowledgeSectorId = null;
      _knowledgeCapturedIntel = false;
      SectorKnowledgeService.instance.forgetArrival();
      _loadHudSectors();
      _updatePlayer(_player);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Universe regenerated successfully'),
            backgroundColor: Colors.green,
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        _showError('Failed to regenerate universe: $e');
      }
    }
  }

  Future<void> _updatePlayer(Player updated) async {
    final prevSector = _player.currentSectorId;
    final version = ++_playerUpdateVersion;
    try {
      await PlayerStorage.instance.savePlayer(updated);
      if (mounted && version == _playerUpdateVersion) {
        setState(() => _player = updated);
        // Any sector change (warp console, combat flee, …) runs the jump
        // flash. Galaxy-map moves trigger via _onSectorSelected instead
        // (they mutate _player before calling back in here).
        if (updated.currentSectorId != prevSector) {
          _triggerWarp(updated.currentSectorId);
        }
        // Fire-and-forget: a failed log write must not fail the player save.
        _trackSectorKnowledge();
      }
    } catch (e) {
      if (mounted) {
        _showError('Failed to save player: $e');
      }
    }
  }

  /// Plays the warp SFX cue on any sector change (warp console, galaxy map,
  /// combat flee). The visual transition overlay was removed per playtest
  /// feedback — jumps are instant now.
  void _triggerWarp(int targetSectorId) {
    if (!mounted) return;
    AudioService.instance.playSfx('assets/sfx/warp.ogg');
  }

  /// Current sector for the HUD strip (name/ID), or null before the
  /// universe finishes loading in the shell.
  Sector? get _currentHudSector {
    for (final s in _hudSectors) {
      if (s.id == _player.currentSectorId) return s;
    }
    return null;
  }

  /// Dominant non-destroyed NPC faction in the current sector — tints the
  /// HUD accent bar and the warp rush (per-sector faction ambiance).
  FactionClass? _dominantFaction() {
    final counts = <FactionClass, int>{};
    for (final n in _npcs) {
      if (n.isDestroyed || n.currentSectorId != _player.currentSectorId) {
        continue;
      }
      counts[n.faction] = (counts[n.faction] ?? 0) + 1;
    }
    FactionClass? best;
    var bestCount = 0;
    counts.forEach((f, c) {
      if (c > bestCount) {
        best = f;
        bestCount = c;
      }
    });
    return best;
  }

  Future<void> _handleSettingsChanged(GameSettings updated) async {
    await SettingsStorage.instance.save(updated);
    if (mounted) {
      setState(() => _settings = updated);
    }
  }

  // ── Automation dev controls (F2) ──────────────────────────────

  bool _tickPaused = false;

  void _setAutomationTickInterval(int seconds) {
    if (_tickPaused) {
      _tickPaused = false;
      _tickService.start();
    }
    _tickService.updateInterval(Duration(seconds: seconds));
    GameEventLog.global.system('DEV tick interval → ${seconds}s');
    if (mounted) setState(() {});
  }

  void _setAutomationTickPaused(bool paused) {
    _tickPaused = paused;
    if (paused) {
      _tickService.stop();
    } else {
      _tickService.start();
    }
    GameEventLog.global
        .system(paused ? 'DEV ticks paused' : 'DEV ticks resumed');
    if (mounted) setState(() {});
  }

  void _grantAutomationCredits() {
    _updatePlayer(_player.copyWith(credits: _player.credits + 100000));
    GameEventLog.global.system('DEV granted player +100000 cr');
  }

  void _grantAutomationScrapMetal() {
    _updatePlayer(_player.copyWith(scrapMetal: _player.scrapMetal + 500));
    GameEventLog.global.system('DEV granted player +500 scrap metal');
  }

  void _grantAutomationScrapTech() {
    _updatePlayer(_player.copyWith(scrapTech: _player.scrapTech + 50));
    GameEventLog.global.system('DEV granted player +50 scrap tech');
  }

  void _drainAutomationPlayerEnergy() {
    _updatePlayer(_player.copyWith(energy: 0));
    GameEventLog.global.system('DEV drained player energy → 0');
  }

  Future<void> _drainAutomationNpcEnergy() async {
    final drained = _npcs
        .map((n) => n.copyWith(energy: (n.maxEnergy * 0.10).ceil()))
        .toList();
    if (mounted) setState(() => _npcs = drained);
    await NpcStorage().saveAll(drained);
    GameEventLog.global
        .system('DEV drained ${drained.length} NPCs → 10% energy');
  }

  /// One-click trading diagnostic: snapshots every NPC's goal/energy/
  /// credits/memory and every port's books into the event log and the
  /// clipboard. Built to answer "why did trading stop after a restart?"
  /// with ground truth instead of guesses.
  Future<void> _dumpTradeDiagnostics() async {
    try {
      final sectors = await UniverseStorage.instance.loadUniverse();
      final lines = <String>['=== Trade diagnostics ==='];

      var tradeGoals = 0;
      for (final n in _npcs) {
        if (n.isDestroyed) continue;
        final g = n.currentGoal;
        if (g?.type == NpcGoalType.tradeRoute) tradeGoals++;
        lines.add(
          'NPC ${n.pilotName} sector=${n.currentSectorId} '
          'goal=${g?.type} status=${g?.status} '
          'phase=${g?.params['phase']} target=${g?.targetSectorId} '
          'energy=${n.energy}/${n.maxEnergy} credits=${n.credits} '
          'bank=${n.bankBalance} ports=${n.memory.discoveredPorts.length} '
          'cargo=${n.cargoUsed}/${n.cargoHoldCapacity} '
          'personality=${n.personality.name}',
        );
      }
      lines.add('NPCs with active tradeRoute goals: $tradeGoals');

      var emptySupply = 0;
      var emptyDemand = 0;
      var brokePorts = 0;
      for (final s in sectors) {
        final port = s.port;
        if (port == null) continue;
        final supplyTotal = port.supply.values.fold(0, (a, b) => a + b);
        final demandTotal = port.demand.values.fold(0, (a, b) => a + b);
        if (supplyTotal <= 0) emptySupply++;
        if (demandTotal <= 0) emptyDemand++;
        if (port.portCredits < 1000) brokePorts++;
        lines.add(
          'PORT sector=${s.id} ${port.name} supply=$supplyTotal '
          'demand=$demandTotal credits=${port.portCredits.toStringAsFixed(0)}',
        );
      }
      lines.add(
        'Ports: empty-supply=$emptySupply empty-demand=$emptyDemand '
        'broke(<1000cr)=$brokePorts',
      );

      final text = lines.join('\n');
      GameEventLog.global.system(text);
      await Clipboard.setData(ClipboardData(text: text));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Trade diagnostics copied')),
        );
      }
    } catch (e) {
      GameEventLog.global.system('DEV diagnostics failed: $e');
    }
  }

  Future<void> _executeTradeRoute(TradeRouteConfig config) async {
    if (_tradeRouteRunning) return;
    if (!mounted) return;

    if (!EnergyService.canMove(_player)) {
      _showError('Retract the Solar Array before running a trade route.');
      return;
    }

    final startSectorId = _player.currentSectorId;
    final sectors = await UniverseStorage.instance.loadUniverse();
    if (!mounted) return;

    Sector? sectorById(int id) {
      for (final s in sectors) {
        if (s.id == id) return s;
      }
      return null;
    }

    final startSector = sectorById(startSectorId);
    final targetSector = sectorById(config.toSectorId);
    if (startSector?.port == null || targetSector?.port == null) {
      _showError('Trade route requires ports at both sectors.');
      return;
    }

    final pathToTarget =
        PathfindingService.findPath(sectors, startSectorId, config.toSectorId);
    final pathToStart =
        PathfindingService.findPath(sectors, config.toSectorId, startSectorId);
    if (pathToTarget == null || pathToStart == null) {
      _showError('No warp path found between selected ports.');
      return;
    }

    final maxHolds = _player.maxCargo.clamp(0, 999999);
    final holdsToUse = config.holdsToUse.clamp(1, maxHolds);

    // Handle existing cargo before starting
    if (_player.cargoUsed > 0) {
      final shouldProceed = await _confirmTradeRouteCargo(startSector!.port!);
      if (shouldProceed != true || !mounted) return;
      await _clearCargoForRoute(startSectorId);
      if (!mounted) return;
    }

    _tradeRouteRunning = true;
    final status = ValueNotifier<String>('Starting trade route...');
    final cancel = ValueNotifier<bool>(false);

    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => ValueListenableBuilder<String>(
        valueListenable: status,
        builder: (ctx, msg, _) => AlertDialog(
          title: const Text('Trade Route Running'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(msg),
              const SizedBox(height: 12),
              const LinearProgressIndicator(),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => cancel.value = true,
              child: const Text('Cancel after cycle'),
            ),
          ],
        ),
      ),
    );

    int completed = 0;
    String? stopReason;
    try {
      for (int i = 0; config.untilCantTrade || i < config.iterations; i++) {
        if (!mounted || cancel.value) {
          stopReason = cancel.value ? 'Cancelled by user' : 'Stopped';
          break;
        }
        status.value = 'Cycle ${i + 1}: trading at starting port...';
        await _dockAtSector(startSectorId);
        await Future<void>.delayed(const Duration(milliseconds: 120));

        final okStart = await _tradeAtPort(
          sectorId: startSectorId,
          otherSectorId: config.toSectorId,
          commodities: config.commodities,
          holdsToUse: holdsToUse,
        );
        if (!okStart) {
          stopReason = 'Not enough stock/demand/credits at starting port';
          break;
        }

        status.value =
            'Cycle ${i + 1}: undocking and warping to destination...';
        await _undockToSectorTab();
        await Future<void>.delayed(const Duration(milliseconds: 80));
        final warpErr =
            await _warpAlongPath(pathToTarget, status, cancel, i + 1);
        if (warpErr != null) {
          stopReason = warpErr == 'Cancelled by user'
              ? 'Cancelled by user'
              : 'Warp to destination failed: $warpErr';
          break;
        }

        status.value = 'Cycle ${i + 1}: docking at destination...';
        await _dockAtSector(config.toSectorId);
        await Future<void>.delayed(const Duration(milliseconds: 120));

        final okTarget = await _tradeAtPort(
          sectorId: config.toSectorId,
          otherSectorId: startSectorId,
          commodities: config.commodities,
          holdsToUse: holdsToUse,
        );
        if (!okTarget) {
          stopReason = 'Not enough stock/demand/credits at destination port';
          // still return home
          status.value = 'Returning to starting port...';
          await _undockToSectorTab();
          final returnErr =
              await _warpAlongPath(pathToStart, status, cancel, i + 1);
          if (returnErr != null) {
            stopReason =
                'Not enough stock/demand/credits at destination port; return failed: $returnErr';
            break;
          }
          await _dockAtSector(startSectorId);
          break;
        }

        status.value = 'Cycle ${i + 1}: returning to starting port...';
        await _undockToSectorTab();
        await Future<void>.delayed(const Duration(milliseconds: 80));
        final homeErr =
            await _warpAlongPath(pathToStart, status, cancel, i + 1);
        if (homeErr != null) {
          stopReason = homeErr == 'Cancelled by user'
              ? 'Cancelled by user'
              : 'Warp home failed: $homeErr';
          break;
        }
        await _dockAtSector(startSectorId);
        await Future<void>.delayed(const Duration(milliseconds: 80));
        completed = i + 1;
      }
    } finally {
      _tradeRouteRunning = false;
      if (mounted) {
        Navigator.of(context, rootNavigator: true).maybePop();
        setState(() {
          _portKey = UniqueKey();
        });
        final msg = stopReason == null
            ? 'Trade route complete: $completed cycle(s).'
            : 'Trade route stopped: $stopReason ($completed cycle(s) completed).';
        ActionLogProvider.global.add(msg, LogType.trade);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(msg)));
      }
      status.dispose();
      cancel.dispose();
    }
  }

  Future<bool?> _confirmTradeRouteCargo(Port port) async {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cargo Not Empty'),
        content: const Text(
          'Your holds have cargo. Sellable cargo will be sold at this port before starting.\n\n'
          'WARNING: Any cargo that cannot be sold here will be forfeited and given freely to the port. '
          'You will not be paid for forfeited cargo.',
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Acknowledge & Continue')),
        ],
      ),
    );
  }

  Future<void> _clearCargoForRoute(int sectorId) async {
    final sectors = await UniverseStorage.instance.loadUniverse();
    final sector = sectors
        .where((s) => s.id == sectorId)
        .cast<Sector?>()
        .firstWhere((_) => true, orElse: () => null);
    if (sector?.port == null) return;
    var player = _player;
    var p = sector!.port!;
    final commodities = player.cargo.keys.toList();
    for (final commodity in commodities) {
      var qty = player.cargo[commodity] ?? 0;
      // Sell what we can
      while (qty > 0 && p.buys(commodity) && p.getDemand(commodity) > 0) {
        final price = p.getEffectiveBuyPrice(commodity).toInt();
        if (price <= 0) break;
        final newCargo = Map<String, int>.from(player.cargo);
        newCargo[commodity] = (newCargo[commodity] ?? 0) - 1;
        if ((newCargo[commodity] ?? 0) <= 0) newCargo.remove(commodity);
        final demand = Map<String, int>.from(p.demand);
        demand[commodity] = (demand[commodity] ?? 0) - 1;
        p = p.copyWith(
          demand: demand,
          portCredits: ((p.portCredits - price).clamp(0, 1 << 30)).toDouble(),
        );
        player = player.copyWith(
          cargo: newCargo,
          cargoUsed: (player.cargoUsed - 1).clamp(0, 999999),
          credits: player.credits + price,
        );
        qty = player.cargo[commodity] ?? 0;
      }
      // Donate remaining
      qty = player.cargo[commodity] ?? 0;
      if (qty > 0) {
        final newCargo = Map<String, int>.from(player.cargo);
        newCargo.remove(commodity);
        final supply = Map<String, int>.from(p.supply);
        supply[commodity] = (supply[commodity] ?? 0) + qty;
        p = p.copyWith(supply: supply);
        player = player.copyWith(
          cargo: newCargo,
          cargoUsed: (player.cargoUsed - qty).clamp(0, 999999),
        );
      }
    }
    await _savePortInSectors(sectorId, p);
    await _updatePlayer(player);
  }

  Future<void> _savePortInSectors(int sectorId, Port port) async {
    final sectors = await UniverseStorage.instance.loadUniverse();
    final s = sectors
        .where((x) => x.id == sectorId)
        .cast<Sector?>()
        .firstWhere((_) => true, orElse: () => null);
    if (s?.port == null) return;
    s!.port = port;
    await UniverseStorage.instance.saveSectors([s]);
  }

  Future<void> _dockAtSector(int sectorId) async {
    if (!mounted) return;
    setState(() {
      _currentIndex = 4;
      _tickService.playerDocked = true;
    });
  }

  Future<void> _undockToSectorTab() async {
    if (!mounted) return;
    setState(() {
      _currentIndex = 0;
      _tickService.playerDocked = false;
    });
  }

  Future<String?> _warpAlongPath(
    List<int> path,
    ValueNotifier<String> status,
    ValueNotifier<bool> cancel,
    int cycle,
  ) async {
    // path includes start
    for (int i = 1; i < path.length; i++) {
      if (!mounted || cancel.value) {
        return cancel.value ? 'Cancelled by user' : 'Stopped';
      }
      final nextId = path[i];
      if (!EnergyService.canMove(_player)) {
        return 'Cannot warp: Solar Array is deployed';
      }
      final cost = EnergyService.warpCost(_player);
      if (!_player.hasEnergy(cost)) {
        return 'Insufficient energy to warp (need $cost, have ${_player.energy})';
      }
      status.value = 'Cycle $cycle: warping to sector $nextId...';
      final updated = _player.spendEnergy(cost).warpTo(nextId);
      await _updatePlayer(updated);
      ActionLogProvider.global
          .add('Auto-trade warp to sector $nextId', LogType.movement);
      await Future<void>.delayed(const Duration(milliseconds: 120));
    }
    return null;
  }

  Future<bool> _tradeAtPort({
    required int sectorId,
    required int otherSectorId,
    required List<String> commodities,
    required int holdsToUse,
  }) async {
    final sectors = await UniverseStorage.instance.loadUniverse();
    final sector = sectors
        .where((s) => s.id == sectorId)
        .cast<Sector?>()
        .firstWhere((_) => true, orElse: () => null);
    if (sector?.port == null) return false;
    var port = sector!.port!;
    var player = _player;
    final otherSector = sectors
        .where((s) => s.id == otherSectorId)
        .cast<Sector?>()
        .firstWhere((_) => true, orElse: () => null);
    final otherPort = otherSector?.port;
    if (otherPort == null) return false;

    // Sell first to free holds
    final sellCandidates = <String>[];
    for (final c in commodities) {
      if (port.buys(c) && (player.cargo[c] ?? 0) > 0) sellCandidates.add(c);
    }
    for (final c in sellCandidates) {
      int sold = 0;
      int creditsEarned = 0;
      while ((player.cargo[c] ?? 0) > 0 && port.getDemand(c) > 0) {
        final price = port.getEffectiveBuyPrice(c).toInt();
        if (price <= 0) break;
        final newCargo = Map<String, int>.from(player.cargo);
        newCargo[c] = (newCargo[c] ?? 0) - 1;
        if ((newCargo[c] ?? 0) <= 0) newCargo.remove(c);
        final demand = Map<String, int>.from(port.demand);
        demand[c] = (demand[c] ?? 0) - 1;
        port = port.copyWith(
          demand: demand,
          portCredits:
              ((port.portCredits - price).clamp(0, 1 << 30)).toDouble(),
        );
        player = player.copyWith(
          cargo: newCargo,
          cargoUsed: (player.cargoUsed - 1).clamp(0, 999999),
          credits: player.credits + price,
        );
        sold++;
        creditsEarned += price;
        if (sold % 10 == 0) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
      }
      if (sold > 0) {
        ActionLogProvider.global.add(
            'Auto-trade: sold $sold $c at sector $sectorId for $creditsEarned cr',
            LogType.trade);
      }
    }

    // Buy commodities that this port sells and other port buys (profitable pair leg)
    final buyCandidates = <String>[];
    for (final c in commodities) {
      if (port.sells(c) && otherPort.buys(c)) buyCandidates.add(c);
    }
    for (final c in buyCandidates) {
      int bought = 0;
      int creditsSpent = 0;
      while (player.cargoUsed < holdsToUse && port.getSupply(c) > 0) {
        final price = port.getEffectiveSellPrice(c).toInt();
        if (price <= 0) break;
        final totalCost =
            (price * (1 + (port.isOwned ? port.ownerTaxRate : 0))).round();
        if (player.credits < totalCost) break;
        final newCargo = Map<String, int>.from(player.cargo);
        newCargo[c] = (newCargo[c] ?? 0) + 1;
        final supply = Map<String, int>.from(port.supply);
        supply[c] = (supply[c] ?? 0) - 1;
        final ownerFee = port.isOwned ? (price * port.ownerTaxRate).round() : 0;
        port = port.copyWith(
          supply: supply,
          portCredits: port.portCredits + price,
          accumulatedRevenue: port.accumulatedRevenue + ownerFee,
        );
        player = player.copyWith(
          cargo: newCargo,
          cargoUsed: player.cargoUsed + 1,
          credits: player.credits - price - ownerFee,
        );
        bought++;
        creditsSpent += price + ownerFee;
        if (bought % 10 == 0) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
      }
      if (bought > 0) {
        ActionLogProvider.global.add(
            'Auto-trade: bought $bought $c at sector $sectorId for $creditsSpent cr',
            LogType.trade);
      }
    }

    sector.port = port;
    await UniverseStorage.instance.saveSectors([sector]);
    await _updatePlayer(player);

    final hasCargoForOther =
        commodities.any((c) => (player.cargo[c] ?? 0) > 0 && otherPort.buys(c));
    final canSellHere =
        commodities.any((c) => (player.cargo[c] ?? 0) > 0 && port.buys(c));
    if (!hasCargoForOther && !canSellHere) return false;
    return true;
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: Colors.red.shade800,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }

  /// Moves the pilot to [sectorId], one warp at a time for normal engines.
  ///
  /// Standard travel walks the shortest path, charging every hop and recording
  /// every sector entered, so the chart fills in along the way instead of
  /// jumping from origin to destination. The rule lives in [TravelService] so
  /// the map, the cost and a future transwarp drive share one implementation.
  ///
  /// The Sector screen is shown **first** and the hops are committed one at a
  /// time with a short pause between them: a journey that lands before the
  /// screen switches is indistinguishable from a teleport, which is exactly
  /// what the route line was supposed to stop being.
  Future<void> _onSectorSelected(int sectorId) async {
    if (_travelling) {
      _showError('A course is already underway.');
      return;
    }
    if (!EnergyService.canMove(_player)) {
      _showError('Retract the Solar Array before moving.');
      return;
    }
    if (_player.currentSectorId == sectorId) {
      setState(() => _currentIndex = 0);
      return;
    }

    final sectors = _hudSectors.isNotEmpty
        ? _hudSectors
        : await UniverseStorage.instance.loadUniverse();
    final plan = TravelService.plan(
      sectors: sectors,
      from: _player.currentSectorId,
      to: sectorId,
      player: _player,
    );
    if (!plan.reachable) {
      _showError('No route to Sector #$sectorId.');
      setState(() => _currentIndex = 0);
      return;
    }

    final run = plan.runWith(_player.energy);
    if (!run.moved) {
      _showError('Not enough energy to leave this sector.');
      setState(() => _currentIndex = 0);
      return;
    }

    final origin = _player.currentSectorId;
    // Show the destination screen before moving, so the pilot watches the
    // journey rather than arriving to find it already over.
    setState(() => _currentIndex = 0);
    _travelling = true;
    try {
      var expected = origin;
      var landed = 0;
      // One beat on the origin sector before the first hop, so the screen is
      // not still settling when the ship leaves.
      await Future.delayed(travelHopPause);
      for (final hop in run.hops) {
        if (!mounted) return;
        // Rebased on the live player every hop, not chained from a snapshot:
        // a trade or a payout during the pause must not be overwritten by the
        // next hop. A change of position means somebody else moved us, and the
        // rest of this course is no longer the pilot's.
        if (_player.currentSectorId != expected) {
          _showError(
              'Course interrupted - you are no longer at Sector #$expected.');
          break;
        }
        if (!_player.hasEnergy(hop.energyCost)) {
          _showError('Not enough energy to continue from Sector #$expected.');
          break;
        }
        await _updatePlayer(
            _player.spendEnergy(hop.energyCost).warpTo(hop.sectorId));
        expected = hop.sectorId;
        landed++;
        if (landed < run.hops.length) {
          await Future.delayed(travelHopPause);
        }
      }
      if (landed > 0) {
        ActionLogProvider.global.movement(
          'Travelled $landed hop${landed == 1 ? '' : 's'} from '
          'Sector #$origin to Sector #$expected',
        );
      }
      if (landed < plan.hopCount && mounted) {
        _showError(
          'Stopped at Sector #$expected after $landed '
          'hop${landed == 1 ? '' : 's'} - not enough energy to continue.',
        );
      }
    } finally {
      _travelling = false;
    }
  }

  /// Pause in each sector during a plotted-course move, so each arrival is
  /// visible. Short enough that a ten-hop trip is not a chore.
  static const Duration travelHopPause = Duration(milliseconds: 800);

  /// Switches to the Planet tab with a fresh PlanetScreen and plays the
  /// docking thump.
  void _openPlanet() {
    AudioService.instance.playSfx('assets/sfx/land.ogg');
    setState(() {
      _currentIndex = 5;
      _planetKey = UniqueKey();
    });
  }

  Future<void> _handleLogout() async {
    await PlayerStorage.instance.savePlayer(_player);
    if (SectorKnowledgeService.instance.isAttached) {
      await SectorKnowledgeService.instance.persistNow();
    }
    if (mounted) {
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const LoginScreen()),
        (route) => false,
      );
    }
  }

  /// Saves everything and exits to the desktop cleanly.
  Future<void> _handleExitGame() async {
    // Stop background processing first so nothing mutates state mid-save.
    _tickService.stop();
    await _persistSessionState();
    quitApplication();
  }

  /// Flushes all in-memory game state to disk. Stores use crash-safe atomic
  /// writes (FileSafe), so an interrupted write can never leave a truncated
  /// file behind.
  Future<void> _persistSessionState() async {
    try {
      await Future.wait([
        PlayerStorage.instance.savePlayer(_player),
        NpcStorage().saveAll(_npcs),
        SettingsStorage.instance.save(_settings),
        EconomyMetrics.global.persist(),
        // The knowledge store debounces writes; a bookmark made a moment
        // before exit must not be the one lost to a pending timer.
        if (SectorKnowledgeService.instance.isAttached)
          SectorKnowledgeService.instance.persistNow(),
      ]).timeout(const Duration(seconds: 10));
    } catch (e) {
      debugPrint('[GameShell] Final save on exit failed: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth > TWLayout.largeScreenMinWidth) {
          return _buildLargeScreenLayout(constraints.maxWidth);
        }
        return _buildSmallScreenLayout();
      },
    );
  }

  Widget _buildSmallScreenLayout() {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Cosmic Trader'),
        actions: [
          ListenableBuilder(
            listenable: Listenable.merge([
              AudioService.isMusicEnabled,
              AudioService.isPlaying,
            ]),
            builder: (context, _) {
              return Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  EqualizerWidget(
                    bandCount: 14,
                    barWidth: 2.5,
                    barSpacing: 1.5,
                    height: 18,
                  ),
                  const SizedBox(width: 4),
                  GestureDetector(
                    onTap: () => AudioService.instance.toggleMusicEnabled(),
                    child: Icon(
                      AudioService.isMusicEnabled.value
                          ? Icons.music_note_rounded
                          : Icons.music_off_rounded,
                      size: 20,
                      color: AudioService.isMusicEnabled.value
                          ? null
                          : Theme.of(context)
                              .colorScheme
                              .onSurface
                              .withValues(alpha: 0.4),
                    ),
                  ),
                ],
              );
            },
          ),
          const SizedBox(width: 8),
          IconButton(
            icon: Icon(
              _currentIndex == 6
                  ? Icons.settings_rounded
                  : Icons.settings_outlined,
            ),
            onPressed: () => setState(() => _currentIndex = 6),
            tooltip: 'Settings',
          ),
          IconButton(
            icon: const Icon(Icons.logout_rounded),
            onPressed: _handleLogout,
            tooltip: 'Logout',
          ),
          IconButton(
            icon: const Icon(Icons.power_settings_new_rounded),
            onPressed: _handleExitGame,
            tooltip: 'Exit Game',
          ),
        ],
      ),
      body: Stack(
        children: [
          Column(
            children: [
              HudStrip(
                player: _player,
                sector: _currentHudSector,
                dominantFaction: _dominantFaction(),
              ),
              Expanded(
                child: IndexedStack(
                  index: _currentIndex,
                  children: [
                    SectorView(
                      key: _sectorViewKey,
                      npcs: _npcs,
                      player: _player,
                      onPlayerUpdate: _updatePlayer,
                      onRefreshNpcs: _reloadNpcs,
                      onOpenPort: () => setState(() => _currentIndex = 4),
                      onOpenPlanet: _openPlanet,
                      fedSpaceEnd: _settings.fedSpaceEnd,
                      settings: _settings,
                    ),
                    GalaxyMap(
                      key: _galaxyMapKey,
                      npcs: _npcs,
                      currentSectorId: _player.currentSectorId,
                      onSectorSelected: _onSectorSelected,
                      playerId: _player.id,
                    ),
                    ShipStatusView(
                        key: _shipStatusKey,
                        player: _player,
                        onPlayerUpdate: _updatePlayer,
                        worldCap: _settings.planetsPerSector),
                    ComputerScreen(
                      key: _computerKey,
                      player: _player,
                      onPlayerUpdate: _updatePlayer,
                      fedSpaceEnd: _settings.fedSpaceEnd,
                      onTravelTo: _onSectorSelected,
                    ),
                    PortScreen(
                      key: _portKey,
                      player: _player,
                      onPlayerUpdate: _updatePlayer,
                      onExecuteTradeRoute: _executeTradeRoute,
                    ),
                    PlanetScreen(
                      key: _planetKey,
                      player: _player,
                      onPlayerUpdate: _updatePlayer,
                      constructionTimeScale: _settings.constructionTimeScale,
                      planetTradingEnabled: _settings.planetTradingEnabled,
                      worldCap: _settings.planetsPerSector,
                      onExitToSector: _goToSectorTab,
                    ),
                    SettingsScreen(
                      key: ValueKey('settings_${_settings.seed}'),
                      currentSettings: _settings,
                      onRegenerate: _handleRegenerateUniverse,
                      onSettingsChanged: _handleSettingsChanged,
                      automationTickIntervalSeconds:
                          _tickService.tickInterval.inSeconds,
                      automationTickPaused: _tickPaused,
                      onAutomationTickIntervalChanged:
                          _setAutomationTickInterval,
                      onAutomationTickPausedChanged: _setAutomationTickPaused,
                      automationPlayerCredits: _player.credits,
                      automationPlayerScrapMetal: _player.scrapMetal,
                      automationPlayerScrapTech: _player.scrapTech,
                      automationPlayerEnergy: _player.energy,
                      automationPlayerMaxEnergy: _player.maxEnergy,
                      onAutomationGrantCredits: _grantAutomationCredits,
                      onAutomationGrantScrapMetal: _grantAutomationScrapMetal,
                      onAutomationGrantScrapTech: _grantAutomationScrapTech,
                      onAutomationDrainPlayerEnergy:
                          _drainAutomationPlayerEnergy,
                      onAutomationDrainNpcEnergy: _drainAutomationNpcEnergy,
                      onAutomationDumpDiagnostics: _dumpTradeDiagnostics,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _currentIndex < 6 ? _currentIndex : 0,
        onDestinationSelected: (index) => setState(() {
          _currentIndex = index;
          if (index == 3) _computerKey = UniqueKey();
          if (index == 5) _planetKey = UniqueKey();
          _tickService.playerDocked = (index == 4 || index == 5);
        }),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.location_on_outlined),
            selectedIcon: Icon(Icons.location_on_rounded),
            label: 'Sector',
          ),
          NavigationDestination(
            icon: Icon(Icons.map_outlined),
            selectedIcon: Icon(Icons.map_rounded),
            label: 'Galaxy Map',
          ),
          NavigationDestination(
            icon: Icon(Icons.rocket_launch_outlined),
            selectedIcon: Icon(Icons.rocket_launch_rounded),
            label: 'Ship',
          ),
          NavigationDestination(
            icon: Icon(Icons.computer_outlined),
            selectedIcon: Icon(Icons.computer_rounded),
            label: 'Computer',
          ),
          NavigationDestination(
            icon: Icon(Icons.store_outlined),
            selectedIcon: Icon(Icons.store_rounded),
            label: 'Port',
          ),
          NavigationDestination(
            icon: Icon(Icons.public_outlined),
            selectedIcon: Icon(Icons.public_rounded),
            label: 'Planet',
          ),
        ],
      ),
    );
  }

  Widget _buildLargeScreenLayout(double maxWidth) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Cosmic Trader'),
        actions: [
          ListenableBuilder(
            listenable: Listenable.merge([
              AudioService.isMusicEnabled,
              AudioService.isPlaying,
            ]),
            builder: (context, _) {
              return Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  EqualizerWidget(
                    bandCount: 14,
                    barWidth: 2.5,
                    barSpacing: 1.5,
                    height: 18,
                  ),
                  const SizedBox(width: 4),
                  GestureDetector(
                    onTap: () => AudioService.instance.toggleMusicEnabled(),
                    child: Icon(
                      AudioService.isMusicEnabled.value
                          ? Icons.music_note_rounded
                          : Icons.music_off_rounded,
                      size: 20,
                      color: AudioService.isMusicEnabled.value
                          ? null
                          : Theme.of(context)
                              .colorScheme
                              .onSurface
                              .withValues(alpha: 0.4),
                    ),
                  ),
                ],
              );
            },
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Row(
        children: [
          // Left Navigation Rail
          IntrinsicWidth(
            child: Container(
              color: Theme.of(context).scaffoldBackgroundColor,
              child: Column(
                children: [
                  Expanded(
                    child: NavigationRail(
                      // NavigationRail's built-in scrolling keeps all
                      // destinations available when a short desktop panel
                      // cannot fit the full labelled rail.
                      scrollable: true,
                      minWidth: 88,
                      selectedIndex: _currentIndex < 6 ? _currentIndex : 0,
                      onDestinationSelected: (index) => setState(() {
                        _currentIndex = index;
                        if (index == 3) _computerKey = UniqueKey();
                        if (index == 5) _planetKey = UniqueKey();
                        _tickService.playerDocked = (index == 4 || index == 5);
                      }),
                      labelType: NavigationRailLabelType.all,
                      destinations: const [
                        NavigationRailDestination(
                          icon: Icon(Icons.location_on_outlined),
                          selectedIcon: Icon(Icons.location_on_rounded),
                          label: Text('Sector'),
                        ),
                        NavigationRailDestination(
                          icon: Icon(Icons.map_outlined),
                          selectedIcon: Icon(Icons.map_rounded),
                          label: Text('Galaxy Map'),
                        ),
                        NavigationRailDestination(
                          icon: Icon(Icons.rocket_launch_outlined),
                          selectedIcon: Icon(Icons.rocket_launch_rounded),
                          label: Text('Ship'),
                        ),
                        NavigationRailDestination(
                          icon: Icon(Icons.computer_outlined),
                          selectedIcon: Icon(Icons.computer_rounded),
                          label: Text('Computer'),
                        ),
                        NavigationRailDestination(
                          icon: Icon(Icons.store_outlined),
                          selectedIcon: Icon(Icons.store_rounded),
                          label: Text('Port'),
                        ),
                        NavigationRailDestination(
                          icon: Icon(Icons.public_outlined),
                          selectedIcon: Icon(Icons.public_rounded),
                          label: Text('Planet'),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                  // Bottom buttons (Settings + Logout)
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: TextButton.icon(
                      onPressed: () => setState(() => _currentIndex = 6),
                      icon: Icon(
                        _currentIndex == 6
                            ? Icons.settings_rounded
                            : Icons.settings_outlined,
                        size: 18,
                      ),
                      label: const Text('Settings'),
                    ),
                  ),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: TextButton.icon(
                      onPressed: _handleLogout,
                      icon: const Icon(Icons.logout_rounded, size: 18),
                      label: const Text('Logout'),
                    ),
                  ),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: TextButton.icon(
                      onPressed: _handleExitGame,
                      icon: const Icon(Icons.power_settings_new_rounded,
                          size: 18),
                      label: const Text('Exit Game'),
                    ),
                  ),
                ],
              ),
            ),
          ),

          const VerticalDivider(thickness: 1, width: 1),

          // Main Content Area
          Expanded(
            child: Stack(
              children: [
                Column(
                  children: [
                    HudStrip(
                      player: _player,
                      sector: _currentHudSector,
                      dominantFaction: _dominantFaction(),
                    ),
                    Expanded(
                      child: IndexedStack(
                        index: _currentIndex,
                        children: [
                          SectorView(
                            key: _sectorViewKey,
                            npcs: _npcs,
                            player: _player,
                            onPlayerUpdate: _updatePlayer,
                            onRefreshNpcs: _reloadNpcs,
                            onOpenPort: () => setState(() => _currentIndex = 4),
                            onOpenPlanet: _openPlanet,
                            fedSpaceEnd: _settings.fedSpaceEnd,
                            settings: _settings,
                          ),
                          GalaxyMap(
                            key: _galaxyMapKey,
                            npcs: _npcs,
                            currentSectorId: _player.currentSectorId,
                            onSectorSelected: _onSectorSelected,
                            playerId: _player.id,
                          ),
                          ShipStatusView(
                              key: _shipStatusKey,
                              player: _player,
                              onPlayerUpdate: _updatePlayer,
                              worldCap: _settings.planetsPerSector),
                          ComputerScreen(
                            key: _computerKey,
                            player: _player,
                            onPlayerUpdate: _updatePlayer,
                            fedSpaceEnd: _settings.fedSpaceEnd,
                            onTravelTo: _onSectorSelected,
                          ),
                          PortScreen(
                            key: _portKey,
                            player: _player,
                            onPlayerUpdate: _updatePlayer,
                            onExecuteTradeRoute: _executeTradeRoute,
                          ),
                          PlanetScreen(
                            key: _planetKey,
                            player: _player,
                            onPlayerUpdate: _updatePlayer,
                            constructionTimeScale:
                                _settings.constructionTimeScale,
                            planetTradingEnabled:
                                _settings.planetTradingEnabled,
                            worldCap: _settings.planetsPerSector,
                            onExitToSector: _goToSectorTab,
                          ),
                          SettingsScreen(
                            key: ValueKey('settings_${_settings.seed}'),
                            currentSettings: _settings,
                            onRegenerate: _handleRegenerateUniverse,
                            onSettingsChanged: _handleSettingsChanged,
                            automationTickIntervalSeconds:
                                _tickService.tickInterval.inSeconds,
                            automationTickPaused: _tickPaused,
                            onAutomationTickIntervalChanged:
                                _setAutomationTickInterval,
                            onAutomationTickPausedChanged:
                                _setAutomationTickPaused,
                            automationPlayerCredits: _player.credits,
                            automationPlayerScrapMetal: _player.scrapMetal,
                            automationPlayerScrapTech: _player.scrapTech,
                            automationPlayerEnergy: _player.energy,
                            automationPlayerMaxEnergy: _player.maxEnergy,
                            onAutomationGrantCredits: _grantAutomationCredits,
                            onAutomationGrantScrapMetal:
                                _grantAutomationScrapMetal,
                            onAutomationGrantScrapTech:
                                _grantAutomationScrapTech,
                            onAutomationDrainPlayerEnergy:
                                _drainAutomationPlayerEnergy,
                            onAutomationDrainNpcEnergy:
                                _drainAutomationNpcEnergy,
                            onAutomationDumpDiagnostics: _dumpTradeDiagnostics,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
