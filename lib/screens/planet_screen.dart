import 'dart:async';

import 'package:flutter/material.dart';
import 'package:cosmic_trader/data/models/planet.dart';
import 'package:cosmic_trader/data/models/planet_classes.dart';
import 'package:cosmic_trader/core/number_format.dart';
import 'package:cosmic_trader/widgets/planet/planet_colony_card.dart';
import 'package:cosmic_trader/widgets/planet/planet_construction_panel.dart';
import 'package:cosmic_trader/widgets/planet/planet_defense_card.dart';
import 'package:cosmic_trader/widgets/planet/planet_info_row.dart';
import 'package:cosmic_trader/widgets/planet/planet_invasion_dialog.dart';
import 'package:cosmic_trader/widgets/planet/planet_market_panel.dart';
import 'package:cosmic_trader/widgets/planet/planet_mini_controls.dart';
import 'package:cosmic_trader/widgets/planet/planet_resources_card.dart';
import 'package:cosmic_trader/data/models/reputation.dart';
import 'package:cosmic_trader/data/models/player.dart';
import 'package:cosmic_trader/data/models/sector.dart';
import 'package:cosmic_trader/data/storage/universe_storage.dart';
import 'package:cosmic_trader/widgets/sector_view_widgets/action_log_provider.dart';
import 'package:cosmic_trader/services/invasion_service.dart';
import 'package:cosmic_trader/services/world_defense_service.dart';
import 'package:cosmic_trader/services/energy_service.dart';
import 'package:cosmic_trader/services/scan_service.dart';
import 'package:cosmic_trader/services/colonist_supply.dart';
import 'package:cosmic_trader/services/world_forging.dart';
import 'package:cosmic_trader/services/game_clock.dart';
import 'package:cosmic_trader/services/planet_trade_service.dart';
import 'package:cosmic_trader/data/models/trade_job.dart';

class PlanetScreen extends StatefulWidget {
  final Player player;
  final Function(Player) onPlayerUpdate;

  /// Construction-speed preference, passed in rather than read from storage.
  ///
  /// `GameShell` already holds the loaded [GameSettings], so handing the value
  /// down keeps the level-up button synchronous. Reading storage inside the tap
  /// handler made levelling a world depend on an async disk load for no benefit,
  /// and in a widget test that await never completes at all.
  final double constructionTimeScale;

  /// The universe's `planetsPerSector`. A detonation has to reconcile the
  /// sector's stability clock, and that needs the cap — so it is passed in
  /// from the shell like [constructionTimeScale] rather than read from
  /// storage inside the tap handler.
  final int worldCap;

  /// Whether the Transfers panel offers bulk Buy/Sell market orders.
  ///
  /// The Settings → Modules gate, passed in like [constructionTimeScale] so
  /// the screen never reads storage in a tap handler. Off means the controls
  /// are absent, not disabled — a gate that leaks is worse than no gate.
  final bool planetTradingEnabled;

  /// Leaves the Planet tab for the Sector view.
  ///
  /// A detonation ends with the world **gone from the sector**, so there is
  /// nothing left on this tab to show: it would fall back to a neighbour world,
  /// or to an empty sector, and either way the player is left looking at a
  /// screen whose subject they just deleted. Returning them to the sector they
  /// acted on puts the change where it happened — the contents list they will
  /// look for the world in, to confirm it is gone.
  ///
  /// A callback rather than a route push: the tab bar is the shell's business,
  /// and pushing a `SectorView` from here would give the player a *second* one
  /// with its own copy of the universe and its own nav bar.
  final VoidCallback? onExitToSector;

  const PlanetScreen({
    super.key,
    required this.player,
    required this.onPlayerUpdate,
    this.constructionTimeScale = 1.0,
    this.planetTradingEnabled = false,
    this.worldCap = 3,
    this.onExitToSector,
  });

  @override
  State<PlanetScreen> createState() => _PlanetScreenState();
}

class _PlanetScreenState extends State<PlanetScreen> {
  List<Sector> _allSectors = [];
  bool _loading = true;

  /// Live refresh: repaints when the game tick changes something on screen.
  ///
  /// A poll rather than a push, because the tick service has no notifier for
  /// this. Guarded by [_fingerprint] so `setState` only fires when something
  /// actually moved — the tick is 30s, so the alternative is ~30 pointless
  /// rebuilds a minute.
  ///
  /// The poll **reads nothing at all**. It used to re-parse the whole universe
  /// out of the file, because this screen held a private object graph. Storage
  /// now hands out one shared graph, so the tick is mutating the very `Planet`s
  /// this screen already holds. All that remains is noticing the change and
  /// repainting.
  Timer? _refresh;

  /// Cheap digest of everything on the planet screen that the tick can change.
  int _fingerprint = 0;

  /// Sectors whose write did not land, retried on the next refresh.
  ///
  /// `saveSectors` has two silent refusals (the last load failed, or an id is
  /// not in the stored universe) and swallows a third as a `debugPrint`, so a
  /// caller that ignores its `bool` cannot tell the player either — which is how
  /// a purchase came to take the credits and show nothing.
  ///
  /// This is about **durability, not correctness**. The in-memory universe is the
  /// simulation and already holds the change, so a failed write costs progress on
  /// restart, not the running game. It also used to have to stop the refresh
  /// from *reverting* the change, which is the half that no longer has anything
  /// to guard.
  final Set<int> _unwritten = {};

  /// Writes one sector back and reports whether it landed.
  ///
  /// The bool is the point — see [_unwritten] for why a caller has to be able to
  /// tell "written" from "quietly dropped".
  Future<bool> _persist(Sector sector) async {
    try {
      final ok = await UniverseStorage.instance.saveSectors([sector]);
      if (ok) {
        _unwritten.remove(sector.id);
      } else {
        _unwritten.add(sector.id);
      }
      return ok;
    } catch (e) {
      debugPrint('[PlanetScreen] persist failed: $e');
      _unwritten.add(sector.id);
      return false;
    }
  }

  /// Writes several sectors back and reports whether they landed.
  ///
  /// The multi-sector counterpart to [_persist]: a market order mutates the
  /// world's sector *and* every port sector that fills it, and persisting only
  /// the first would strand the reservations — paid for, never written,
  /// resurrected on the next load.
  Future<bool> _persistAll(List<Sector> sectors) async {
    try {
      final ok = await UniverseStorage.instance.saveSectors(sectors);
      for (final s in sectors) {
        if (ok) {
          _unwritten.remove(s.id);
        } else {
          _unwritten.add(s.id);
        }
      }
      return ok;
    } catch (e) {
      debugPrint('[PlanetScreen] persistAll failed: $e');
      _unwritten.addAll(sectors.map((s) => s.id));
      return false;
    }
  }

  /// Which world in this sector the screen is showing.
  ///
  /// `null` means "the first one", which is the right default for a
  /// single-world sector and the only sane fallback before the universe loads.
  /// A sector can hold up to `planetsPerSector` worlds, and the screen can only
  /// show one at a time, so this is state the player controls.
  String? _selectedPlanetId;

  /// The world to display: the selection if it still exists, else the first
  /// living one, else the first of any.
  ///
  /// Falls back rather than going blank. A world can be destroyed or removed
  /// while its id is selected, and a screen that renders nothing at all is a
  /// far worse outcome than one that quietly shows a neighbour.
  Planet? _resolvePlanet(Sector? sector) =>
      sector == null ? null : _selectFrom(sector.planets);

  /// Picks the world to display out of [planets], honouring the selection.
  Planet? _selectFrom(List<Planet> planets) {
    if (planets.isEmpty) return null;
    final id = _selectedPlanetId;
    if (id != null) {
      for (final p in planets) {
        if (p.id == id) return p;
      }
    }
    return planets.where((p) => !p.isDestroyed).isNotEmpty
        ? planets.firstWhere((p) => !p.isDestroyed)
        : planets.first;
  }

  static int _fingerprintOf(Planet? p) {
    if (p == null) return 0;
    // Trade jobs contribute their countdowns, so a landing run repaints the
    // job rows without anything calling setState when the tick advances them.
    //
    // A run that resolves with nothing delivered still moves `unitsRemaining`
    // (the units are consumed), so the units/ticks pair repaints on a loss
    // too — but the *lost* figure is separate state, and a ledger entry is
    // what the Report reads, so both are folded in here or the notice would
    // appear a second late.
    var jobUnits = 0;
    var jobTicks = 0;
    var jobLost = 0;
    for (final j in p.tradeJobs) {
      jobUnits += j.unitsRemaining;
      jobTicks += j.ticksRemaining;
      jobLost += j.unitsLost;
    }
    // One local rather than three: `Object.hash` takes at most 20 positional
    // arguments, and the 21st is a compile error rather than a silent drop.
    final jobDigest = Object.hash(jobUnits, jobTicks, jobLost);
    final incidentDigest = Object.hash(p.tradeIncidents.length,
        p.tradeIncidents.isEmpty ? 0 : p.tradeIncidents.last.tick);
    return Object.hash(
      p.storedMinerals,
      p.storedOrganics,
      p.storedIndustrial,
      p.storedDrones,
      p.population,
      p.colonistsMinerals,
      p.colonistsOrganics,
      p.colonistsIndustrial,
      p.level,
      p.shield,
      p.hull,
      p.owner,
      // The build countdown, so a running construction shows progress without
      // anything having to call setState when the tick decrements it.
      p.constructionTicksRemaining,
      p.constructionTarget,
      // Same reason, for a shipment in the air. Without these two the transit
      // row is pinned at whatever it read when the order was placed: the
      // countdown would sit at "1m" through the whole flight and the headcount
      // would not clear on arrival, because `population` alone cannot tell a
      // repaint apart from the ordering that is already finished.
      p.colonistsInTransit,
      p.colonistTransitTicks,
      // Same reason, for market orders: revenue lands and countdowns move on
      // the tick's copy, and the rows must follow without a tap.
      p.accumulatedRevenue,
      p.tradeJobs.length,
      jobDigest,
      incidentDigest,
    );
  }

  @override
  void initState() {
    super.initState();
    _loadUniverse();
    // Repaint on tick-driven change. Guarded by `_fingerprint`, so this costs
    // nothing when the tick is idle and is what makes the construction and
    // transit countdowns move within a second of the tick that advanced them.
    _refresh = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      _pollForTickChanges();
    });
  }

  @override
  void dispose() {
    _refresh?.cancel();
    super.dispose();
  }

  /// Repaints if the tick changed anything on the shown world.
  ///
  /// This was a 284-line reconciliation and is now five lines, which is the
  /// clearest measure of what the shared graph bought. It used to re-read the
  /// universe into a fresh copy and then re-assert every unconfirmed shipment,
  /// withdrawal, order and settled-withdrawal-watch onto it, because a writer
  /// holding a stale snapshot could silently overwrite any of them.
  ///
  /// All of that guarded against a *second object graph existing*. There is one
  /// now, so there is nothing to re-assert and nothing to adopt — a stale copy is
  /// not merely unlikely, it is unrepresentable. The only question left is "did
  /// the numbers move?", which [_fingerprint] answers.
  ///
  /// It also retries an unlanded write. `saveSectors` can refuse silently, and
  /// durability is worth a retry — but the change is *already* live in memory, so
  /// this is about surviving a restart, not about protecting the running game.
  Future<void> _pollForTickChanges() async {
    if (_unwritten.isNotEmpty) {
      final retry = _unwritten.toList();
      _unwritten.clear();
      for (final id in retry) {
        final sector = _sectorById(id);
        if (sector != null) await _persist(sector);
      }
    }
    if (!mounted || _loading) return;

    // Adopt a **replaced** graph. Sharing makes the graph the same object for
    // the whole session, with one exception: `generateWithSettings` installs a
    // brand-new list, because a regenerated galaxy is genuinely different
    // sectors rather than mutated ones. A screen mounted across a regeneration
    // would otherwise hold the old list forever and show a universe that no
    // longer exists.
    //
    // Identity, not equality: the list is the same object in the overwhelmingly
    // common case, and comparing identities costs nothing where comparing
    // contents would cost a deep walk of every sector on every tick.
    final graph = UniverseStorage.instance.sharedUniverse;
    if (graph != null && !identical(graph, _allSectors)) {
      _allSectors = graph;
      _fingerprint = -1; // force the repaint below
    }

    final next = _fingerprintOf(_resolvePlanet(_currentSector));
    if (next == _fingerprint) return;
    _fingerprint = next;
    setState(() {});
  }

  /// The sector with [id], or null.
  Sector? _sectorById(int id) {
    for (final sector in _allSectors) {
      if (sector.id == id) return sector;
    }
    return null;
  }

  Future<void> _loadUniverse() async {
    try {
      final sectors = await UniverseStorage.instance.loadUniverse();
      if (mounted) {
        setState(() {
          _allSectors = sectors;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  Sector? get _currentSector {
    if (_allSectors.isEmpty) return null;
    return _allSectors.firstWhere(
      (s) => s.id == widget.player.currentSectorId,
      orElse: () => _allSectors.first,
    );
  }

  /// Sets a world's drone garrison and writes it through.
  ///
  /// The transaction lives here rather than in the card because the screen owns
  /// the player and the write — the same reason the workforce steppers report
  /// through `onAdjust`. The card asks for a size; the model clamps; this persists
  /// and repaints.
  ///
  /// **Repaints before the write.** `_recruitColonists` calls `setState` *below*
  /// its `await _persist(...)`, which made the UI's acknowledgement of a purchase
  /// depend on a disk write landing — and `saveSectors` refuses silently in two
  /// cases, so the player watched a successful press do nothing. A change made in
  /// memory must be visible in memory.
  Future<void> _setGarrison(Planet planet, int count) async {
    final sector = _currentSector;
    if (sector == null) return;
    // Clamped in the model, so a `+` on a fully-garrisoned world writes the same
    // number it already had rather than appearing to work and changing nothing.
    planet.assignGarrison(count);
    if (mounted) setState(() {});
    final wrote = await _persist(sector);
    if (!wrote && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Garrison changed, but the universe could not be saved — '
            'it may not survive a restart.',
          ),
        ),
      );
    }
  }

  /// Restores a damaged citadel's shields and armour for credits.
  ///
  /// The repair arithmetic lives on [Planet] (`repairDefenses`,
  /// `defenseRepairCost`), while the screen owns the wallet, the repaint and
  /// the write.
  Future<void> _repairDefenses(Planet planet) async {
    final sector = _currentSector;
    if (sector == null || !planet.needsDefenseRepair) return;
    final cost = planet.defenseRepairCost;
    if (widget.player.credits < cost) {
      _notify('Need ${compact(cost)} cr to repair ${planet.name}\'s citadel.');
      return;
    }
    if (!planet.repairDefenses()) return;
    final updated = widget.player.copyWith(
      credits: widget.player.credits - cost,
    );
    widget.onPlayerUpdate(updated);
    if (mounted) setState(() {});
    final wrote = await _persist(sector);
    if (!wrote && mounted) {
      _notify(
        'Citadel repaired, but the universe could not be saved — '
        'it may not survive a restart.',
      );
    }
    ActionLogProvider.global.info(
      'Repaired ${planet.name}\'s citadel for $cost cr',
    );
  }

  Future<void> _scanPlanet() async {
    final sector = _currentSector;
    final planet = _resolvePlanet(sector);
    if (sector == null || planet == null) return;

    // The rule lives in [ScanService] so this screen and the sector panel cannot
    // drift into charging different prices for the same act — which is exactly
    // what happened (4 energy here, 1 there, identical result).
    final result = await ScanService.scanPlanet(
      player: widget.player,
      planet: planet,
      onPersist: () => _persist(sector),
    );
    if (!result.performed) return;
    widget.onPlayerUpdate(result.player);
    if (mounted) {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    if (_loading) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('Planet'),
          forceMaterialTransparency: true,
        ),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    final sector = _currentSector;
    final planet = _resolvePlanet(sector);

    if (sector == null || planet == null) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('Planet'),
          forceMaterialTransparency: true,
        ),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.public_rounded,
                  size: 64,
                  color: cs.primary.withValues(alpha: 0.4),
                ),
                const SizedBox(height: 16),
                Text(
                  'No planet in this sector.',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        color: cs.onSurface.withValues(alpha: 0.6),
                      ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Travel to a sector with a planet to view it here.',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: cs.onSurface.withValues(alpha: 0.4),
                      ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (!planet.scanned) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('Planet'),
          forceMaterialTransparency: true,
        ),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.cloud_rounded,
                  size: 64,
                  color: cs.primary.withValues(alpha: 0.4),
                ),
                const SizedBox(height: 16),
                Text(
                  'Planet detected in this sector.',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        color: cs.onSurface.withValues(alpha: 0.6),
                      ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Requires scan to identify.',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: cs.onSurface.withValues(alpha: 0.4),
                      ),
                ),
                const SizedBox(height: 24),
                FilledButton.icon(
                  onPressed:
                      EnergyService.canScan(widget.player) ? _scanPlanet : null,
                  icon: const Icon(Icons.science_rounded),
                  label: Text('Scan Planet (${EnergyService.scanCost} energy)'),
                ),
                if (!EnergyService.canScan(widget.player))
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      'Not enough energy',
                      style: TextStyle(
                        color: cs.error,
                        fontSize: 12,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    }

    // Scanned planet display
    return Scaffold(
      appBar: AppBar(
        title: Text(planet.name),
        forceMaterialTransparency: true,
        // The detonator lives here rather than on the world row because it acts
        // on a *specific* world, and the AppBar is the one place on this screen
        // that is unambiguously about the world being shown. Red because it is
        // the only irreversible control in the game, and greyed rather than
        // hidden when the player has none, so the capability is discoverable
        // before they buy one.
        actions: [
          if (!planet.isDestroyed)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: _destroyPlanetButton(cs),
            ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (sector.planets.length > 1) ...[
              _buildWorldSelector(sector, planet),
              const SizedBox(height: 12),
            ],
            // Planet header card — info left, image right
            Card(
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        flex: 3,
                        child: Padding(
                          padding: const EdgeInsets.only(right: 12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      'Planet Type: ${planet.planetType}',
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleLarge
                                          ?.copyWith(
                                              fontWeight: FontWeight.bold),
                                    ),
                                  ),
                                  if (planet.isHomeworld) ...[
                                    const SizedBox(width: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 8, vertical: 2),
                                      decoration: BoxDecoration(
                                        color:
                                            Colors.amber.withValues(alpha: 0.2),
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(
                                          color: Colors.amber
                                              .withValues(alpha: 0.4),
                                        ),
                                      ),
                                      child: Text(
                                        'HOMEWORLD',
                                        style: TextStyle(
                                          fontSize: 8,
                                          fontWeight: FontWeight.bold,
                                          color: Colors.amber,
                                          fontFamily: 'monospace',
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Atmosphere: ${planet.atmosphere}',
                                style: TextStyle(
                                  color: cs.onSurface.withValues(alpha: 0.6),
                                  fontSize: 12,
                                ),
                              ),
                              const SizedBox(height: 12),
                              // Status, Colonists, Level, Creator, Owner — the
                              // world's whole situation in one block, so
                              // "whose is this and did I make it" is answerable
                              // without scrolling to the ownership card.
                              PlanetInfoRow('Status', _statusLabel(planet)),
                              PlanetInfoRow(
                                  'Colonists', compact(planet.population)),
                              PlanetInfoRow('Level',
                                  '${planet.level} ${_levelTitle(planet.level)}'),
                              // Blank for a generator-placed world, which is
                              // nearly all of them. Deliberately not a
                              // placeholder like "unknown": nobody made it, and
                              // a word there would imply somebody did.
                              PlanetInfoRow('Creator', planet.creator ?? ''),
                              PlanetInfoRow(
                                'Owner',
                                planet.owner == null
                                    ? 'Unclaimed'
                                    : '${planet.owner!.displayName} '
                                        '(${planet.owner!.name.toUpperCase()})',
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (planet.imagePath != null)
                        Expanded(
                          flex: 2,
                          child: Center(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: Image.asset(
                                planet.imagePath!,
                                height: 150,
                                fit: BoxFit.contain,
                                errorBuilder: (_, __, ___) => Container(
                                  height: 150,
                                  color: cs.surfaceContainerHighest,
                                  child: Center(
                                    child: Icon(
                                        Icons.image_not_supported_rounded,
                                        color: cs.onSurface
                                            .withValues(alpha: 0.3)),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            // Same narrow-width fallback as Transfers / Level Up below. Two
            // halves of a 430px phone leaves each card ~198px, which is enough
            // for the bar but not for the "9.0K / 25.0K" readout beside it —
            // that had to be ellipsised to stop it overflowing, which made a
            // player's own stores unreadable. Stacking gives each card the
            // full width and the readout fits properly.
            LayoutBuilder(
              builder: (context, constraints) {
                final resources = PlanetResourcesCard(
                    planet: planet,
                    cs: cs,
                    onSweep: () => _sweepShipment(planet));
                final defense = PlanetDefenseCard(
                  planet: planet,
                  cs: cs,
                  // The card asks for a **size**, not a delta, so it never has to
                  // know the bounds; the model clamps and this commits the write.
                  onGarrisonChange: (count) => _setGarrison(planet, count),
                  onRepair: planet.owner == widget.player.faction &&
                          planet.needsDefenseRepair
                      ? () => _repairDefenses(planet)
                      : null,
                );
                if (constraints.maxWidth < 560) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      resources,
                      const SizedBox(height: 12),
                      defense,
                    ],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: resources),
                    const SizedBox(width: 12),
                    Expanded(child: defense),
                  ],
                );
              },
            ),
            const SizedBox(height: 12),
            // Not gated on `population > 0`. It used to be, and that made the
            // card *disappear* rather than read as empty — so the two states a
            // player most needs told apart, "no colonists" and "the panel is
            // broken", rendered identically: nothing. It also meant the one
            // world guaranteed to be buying its first shipment was the one world
            // with no colony panel to show the shipment arriving in. Empty state,
            // plainly labelled, is the fix; the card is cheap and always has a
            // Recruit control on it.
            PlanetColonyCard(
                planet: planet,
                cs: cs,
                canAssign: planet.owner == widget.player.faction,
                onAdjust: (t, d) => _adjustWorkforce(planet, t, d)),
            const SizedBox(height: 12),
            // Actions / Management
            _buildActions(planet, cs),
          ],
        ),
      ),
    );
  }

  Widget _buildActions(Planet planet, ColorScheme cs) {
    final isOwner = planet.owner == widget.player.faction;

    if (isOwner) {
      // **Three separate panels, not one card with three sections in it.**
      //
      // This used to be a single `Card` wrapping an "Owned by" header, a
      // two-up Transfers/Level Up row, and the Market — so with Modules on, the
      // market quote sat inside the same box as the transfer rows, and the
      // boundaries between three unrelated verbs were drawn by whitespace alone.
      // A player reading "Transfers" could not tell where it ended and the market
      // began, which is the same class of problem as the citadel-build panel being
      // indistinguishable from a stat row.
      //
      // The faction header is **gone** rather than moved. It sat above Transfers
      // and read as a label for the box below it, when it was in fact a fact about
      // the world — and the world already says so twice, in the Status block and
      // on the header row itself.
      //
      // Presentation only: every callback, gate and condition below is unchanged.
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Transfers and the level-up panel sit side by side on a wide screen and
          // stack on a narrow one.
          //
          // Pre-existing overflow, found by rendering this screen at 430px rather
          // than by reading it: two `Expanded` halves leave each panel ~198px,
          // and a transfer row needs its 80px label, the stored/max readout, and
          // two buttons. That overflowed by up to 84px. Same `LayoutBuilder`
          // fallback the faction rankings screen uses for the same reason.
          LayoutBuilder(
            builder: (context, constraints) {
              final transfers = _buildTransfersSection(planet, cs);
              final levelUp = _buildLevelUpSection(planet, cs);
              if (constraints.maxWidth < 560) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    transfers,
                    const SizedBox(height: 12),
                    levelUp,
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: transfers),
                  const SizedBox(width: 12),
                  Expanded(child: levelUp),
                ],
              );
            },
          ),
          // Bulk orders against live port markets. Gated, not disabled: with the
          // Modules toggle off this whole block is absent. Its own panel now, so
          // enabling Modules visibly adds a section rather than extending one.
          if (widget.planetTradingEnabled) ...[
            const SizedBox(height: 12),
            PlanetMarketPanel(
              planet: planet,
              universe: _allSectors,
              credits: widget.player.credits,
              treasury: _buildTreasuryVault(planet, cs),
              onPlaceOrder: (type, dir, amount, insurance) =>
                  _placeMarketOrder(type, dir, amount, planet, insurance),
              onCancelOrder: (orderId) => _cancelMarketOrder(planet, orderId),
            ),
          ],
        ],
      );
    }

    return Row(
      children: [
        if (planet.owner == null)
          Expanded(
            child: OutlinedButton.icon(
              onPressed: () => _claimPlanet(planet),
              icon: const Icon(Icons.flag_rounded, size: 18),
              label: const Text('Claim'),
            ),
          ),
        if (planet.owner != null)
          Expanded(
            child: Tooltip(
              // Tap-triggered, not the default long press: hover works for free
              // on desktop, but on a touch screen the reason a control is
              // unavailable is exactly the thing nobody can discover.
              triggerMode: TooltipTriggerMode.tap,
              message: 'Send your drones against the garrison and citadel. '
                  'Surviving drones damage the world\'s shields, then its '
                  'armour; the world keeps fighting until both are broken. '
                  'Drones and hull damage are committed either way.',
              child: OutlinedButton.icon(
                // **Live.** This button was disabled for three commits with a
                // tooltip saying invasion was not implemented, and that was the
                // right call: it used to log `Attacking ${planet.name}...` and
                // then do nothing, which is a past-tense claim about an action
                // that never happens — the most expensive kind of lie in a
                // game. The expensive instance of that class was a detonation
                // line saying "your notoriety **rises**" after the scale went
                // signed: the number was right and the sentence was the loudest
                // thing on screen.
                //
                // It shipped disabled rather than removed so the feature stayed
                // visible while it was pending, which is the same instinct as
                // the present-but-disabled garrison controls on the Defense
                // card.
                onPressed: () => _invadePlanet(planet),
                icon: const Icon(Icons.local_fire_department_rounded, size: 18),
                label: const Text('Attack'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: cs.error,
                  side: BorderSide(color: cs.error.withValues(alpha: 0.5)),
                ),
              ),
            ),
          ),
      ],
    );
  }

  final Map<String, int> _transferAmounts = {
    'colonists': 10,
    'minerals': 10,
    'organics': 10,
    'industrial': 10,
    'drones': 10,
  };

  /// Delegates to [PlanetResources] rather than keeping a switch.
  ///
  /// The market panel needs the same lookup, and two private copies of a
  /// commodity switch is how they drift: the `default: 0` branch hides a missing
  /// case by rendering an empty cell instead of failing.
  int _storedFor(String type, Planet planet) => planet.storedFor(type);

  int _maxFor(String type, Planet planet) => planet.capacityFor(type);

  Widget _buildTransfersSection(Planet planet, ColorScheme cs) {
    const resourceTypes = [
      'minerals',
      'organics',
      'industrial',
      'drones',
      'colonists'
    ];
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Transfers',
              style: Theme.of(context)
                  .textTheme
                  .titleSmall
                  ?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            for (final type in resourceTypes) ...[
              _transferRow(type, planet, cs),
              const SizedBox(height: 6),
            ],
          ],
        ),
      ),
    );
  }

  /// BFS hops from the faction's colonist source to this planet, cached per
  /// sector so a rebuild does not re-walk the graph on every row.
  int? _cachedHops;
  ColonistSource? _cachedSource;

  ColonistSource _sourceFor() => _cachedSource ??=
      ColonistSupply.sourceFor(_allSectors, widget.player.faction);

  int _hopsFor(Sector sector) => _cachedHops ??=
      ColonistSupply.hopsBetween(_allSectors, _sourceFor().sectorId, sector.id);

  /// Price per colonist from the faction's capital. Colonists are the **only**
  /// transfer that has a price any more.
  ///
  /// The flat resource table that used to live here is **deleted rather than
  /// retuned**. It priced goods that no longer change hands: `Dep` and `Wdr`
  /// now move units between the hold and the store, and a per-unit credit rate
  /// for a haul that costs nothing is an invented number on screen. Worse, it
  /// gave the same minerals three different values within one screen — 5 cr on
  /// this row, 42.5 cr on the Collect shipment pool, and a live demand-driven
  /// price at any port.
  int _priceFor(String type, Sector sector) =>
      ColonistSupply.pricePerColonist(_hopsFor(sector),
          orphan: _sourceFor().isOrphan);

  /// The explanation behind the colonists row's amber info bubble.
  ///
  /// Colonists are the one transfer whose price is not a flat rate, and all
  /// three reasons for it used to be crammed into the price cell — which made
  /// the row read `5.4K / 200.0K  405cr · 9 hops from Vionis`. That is a
  /// sentence, not a number, and on a phone it ellipsised away the part that
  /// explains *why* the price is what it is.
  String _colonistTooltipText(Sector sector, int shipmentEnergy) {
    final source = _sourceFor();
    final hops = _hopsFor(sector);
    final price =
        ColonistSupply.pricePerColonist(hops, orphan: source.isOrphan);
    final buffer = <String>[
      'Colonists ship from ${source.label}.',
      '$price cr each, $hops ${hops == 1 ? 'hop' : 'hops'} away.',
      'Each shipment costs $shipmentEnergy energy, whatever the size — so send '
          'them in one lot rather than many.',
      'You can also haul them yourself: Load takes reserve colonists from a '
          'world into your cargo hold, and Unload lands them on a world. Your '
          'cargo hold is the limit.',
    ];
    if (source.isOrphan) {
      buffer.add(
        'With no capital under your control you are buying from Terra Prime at '
        'an exile rate. Recapture your homeworld to end it.',
      );
    }
    return buffer.join('\n\n');
  }

  Widget _transferRow(String type, Planet planet, ColorScheme cs) {
    final sector = _currentSector;
    final stored = _storedFor(type, planet);
    final max = _maxFor(type, planet);
    final amount = _transferAmounts[type] ?? 10;
    final isColonists = type == 'colonists';

    // Colonists can be bought (the abstract homeworld shipment in Recruit) or
    // hauled physically: reserve colonists can be Loaded into the cargo hold
    // and Unloaded onto another world. Everything else is a plain haul between
    // the hold and the store.
    final pricePerUnit =
        isColonists && sector != null ? _priceFor(type, sector) : 0;
    final depositCost = amount * pricePerUnit;
    final shipmentEnergy = sector == null
        ? 0
        : ColonistSupply.energyPerShipment(widget.player, _hopsFor(sector));
    final inHold = widget.player.cargo[type] ?? 0;
    final holdSpace =
        (widget.player.maxCargo - widget.player.cargoUsed).clamp(0, 1 << 30);

    // The most that can move in one action: enough goods in the right place,
    // and enough room on the receiving side. Shared by the `+` ceiling and the
    // Max button so the number on screen is the number that will be
    // transferred. For colonists, loading is limited to the unassigned reserve
    // and unloading to the population ceiling (counting in-transit arrivals).
    final storeRoom = isColonists
        ? (planet.colonistMax - planet.population - planet.colonistsInTransit)
            .clamp(0, max)
        : (max - stored).clamp(0, 1 << 30);
    final loadable = isColonists ? planet.reserveColonists : stored;
    final unloadCap = inHold < storeRoom ? inHold : storeRoom;
    final loadCap = loadable < holdSpace ? loadable : holdSpace;
    final maxMovable = isColonists
        ? (unloadCap > loadCap ? unloadCap : loadCap)
        : (inHold < storeRoom ? inHold : storeRoom).clamp(0, holdSpace);

    // A deposit needs units in the hold and any room on the world; a withdrawal
    // needs units on the world and any free hold space. Both are gated on
    // "is this possible **at all**", not on the current stepper amount.
    //
    // Gating on the amount made the buttons lie. With 5 free slots and a stepper
    // reading 10, `10 <= 5` is false, so a player with 1,000 minerals on a
    // nearby world and a nearly-empty hold saw a dead button and no way to make
    // the one load that would have fitted. The handlers clamp to
    // `min(stored, space)`, so the button only has to say "yes, some of this
    // can move".
    final canUnload = inHold > 0 && storeRoom > 0;
    final canLoad = loadable > 0 && holdSpace > 0;
    final canRecruit = isColonists &&
        amount > 0 &&
        widget.player.credits >= depositCost &&
        stored + planet.colonistsInTransit < max &&
        widget.player.energy >= shipmentEnergy;
    final canDeposit = canUnload;
    final canWithdraw = canLoad;
    final label = type[0].toUpperCase() + type.substring(1);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            SizedBox(
              width: 80,
              child: Row(
                children: [
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: cs.onSurface.withValues(alpha: 0.7),
                      ),
                    ),
                  ),
                  // Colonists are the only row whose price is not a flat rate,
                  // and the reasons are worth explaining rather than cramming
                  // into the row. The source, the distance and the per-shipment
                  // fuel cost all live here instead.
                  if (type == 'colonists' && sector != null)
                    Tooltip(
                      message: _colonistTooltipText(sector, shipmentEnergy),
                      waitDuration: const Duration(milliseconds: 400),
                      child: Padding(
                        padding: const EdgeInsets.only(left: 4),
                        child: Icon(
                          Icons.info_outline_rounded,
                          size: 12,
                          color: Colors.amber.shade600,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const Spacer(),
            // Both trailing readouts flex and ellipsise. The colonist row grew a
            // hop count and overflowed by 8.6px at 430px, which is the same
            // two-natural-width-Texts-in-a-Row trap that has bitten this screen
            // three times now.
            Flexible(
              child: Text(
                '${compact(stored)} / ${compact(max)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 10,
                  fontFamily: 'monospace',
                  color: cs.onSurface.withValues(alpha: 0.5),
                ),
              ),
            ),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                // For resources this used to read a price, which was a lie: no
                // credits change hands on an unload or a load. What the player
                // actually needs to see is how much of the goods is already in
                // the hold, because that is what bounds a deposit.
                isColonists
                    ? (inHold > 0
                        ? 'hold ${compact(inHold)}'
                        : '${pricePerUnit}cr')
                    : 'hold ${compact(inHold)}',
                textAlign: TextAlign.right,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 9,
                  color: cs.onSurface.withValues(alpha: 0.4),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            PlanetMiniStepper(Icons.remove_rounded, () {
              setState(() {
                _transferAmounts[type] = (amount - 10).clamp(1, max);
              });
            }),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Text(
                '$amount',
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  fontFamily: 'monospace',
                ),
              ),
            ),
            PlanetMiniStepper(Icons.add_rounded, () {
              // Bounded by whatever can actually move, so the figure is always
              // actionable on at least one button rather than reachable on
              // neither. Colonists also have a recruit ceiling: they cost
              // credits, so a player with no reserve can still set an amount
              // to recruit.
              final int ceiling;
              if (isColonists) {
                final byCredits = widget.player.credits ~/
                    (pricePerUnit > 0 ? pricePerUnit : 1);
                final recruitCeiling =
                    (storeRoom < byCredits ? storeRoom : byCredits)
                        .clamp(0, max);
                ceiling =
                    maxMovable > recruitCeiling ? maxMovable : recruitCeiling;
              } else {
                ceiling = maxMovable;
              }
              final next = amount + 10 > ceiling ? ceiling : amount + 10;
              if (next > amount) {
                setState(() => _transferAmounts[type] = next.clamp(1, max));
              }
            }),
            // One action instead of a held button's worth of taps. Sets the
            // amount rather than transferring directly, so the player can see
            // what is about to move and then press Unload or Load.
            if (maxMovable > 0)
              Padding(
                padding: const EdgeInsets.only(left: 4, right: 2),
                child: InkWell(
                  onTap: () => _setTransferMax(type, maxMovable),
                  borderRadius: BorderRadius.circular(4),
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                    child: Text(
                      'Max',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                        color: cs.onSurface.withValues(alpha: 0.6),
                      ),
                    ),
                  ),
                ),
              ),
            const SizedBox(width: 4),
            Expanded(
              child: Wrap(
                alignment: WrapAlignment.end,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 4,
                runSpacing: 4,
                children: isColonists
                    ? [
                        // Physical route: Unload lands colonists from the
                        // hold, Load takes reserve colonists off the world.
                        // Recruit remains the abstract homeworld shipment.
                        PlanetMiniButton('Unload', Colors.blue, canDeposit, () {
                          _depositToPlanet(type, amount, planet);
                        }),
                        PlanetMiniButton('Load', Colors.orange, canWithdraw,
                            () {
                          _withdrawToShip(type, amount, planet);
                        }),
                        PlanetMiniButton('Recruit', Colors.green,
                            canRecruit && depositCost > 0, () {
                          _recruitColonists(type, amount, depositCost, planet);
                        }),
                      ]
                    : [
                        // Labels say which way the goods move, because
                        // "Dep"/"Wdr" is ambiguous about whether it is the
                        // planet or the ship that is being unloaded.
                        PlanetMiniButton('Unload', Colors.blue, canDeposit, () {
                          _depositToPlanet(type, amount, planet);
                        }),
                        PlanetMiniButton('Load', Colors.orange, canWithdraw,
                            () {
                          _withdrawToShip(type, amount, planet);
                        }),
                      ],
              ),
            ),
          ],
        ),
      ],
    );
  }

  /// A compact `-`/`+` control that repeats while held.
  ///
  /// Press-and-hold is not a convenience here, it is the difference between
  /// setting a transfer amount and giving up on it. Absorbing a colony's
  /// production into a hold takes hundreds of taps of `+10`, and a player who
  /// cannot do it will simply not use the feature — which is the same failure as
  /// the feature not existing.
  ///
  /// The repeat rate is the same 400ms delay / 80ms interval as
  /// `lib/widgets/hold_button.dart`, but this is a bare icon rather than a
  /// labelled button, and `HoldButton` is a `SizedBox(height: 36)` with a
  /// `FittedBox` label — wrong shape for a 24px square inside a dense row.
  /// Sets a transfer row's amount to everything that can actually move.
  ///
  /// Bounded by the *same* constraint the button will apply, so the number on
  /// screen is the number that will be transferred: the smaller of what is in
  /// the hold and what has room on the world, and never more than the free
  /// cargo space. Pressing it twice is harmless, which is the point.
  void _setTransferMax(String type, int max) {
    setState(() => _transferAmounts[type] = max < 1 ? 1 : max);
  }

  // ── Market orders (T5-T9) ─────────────────────────────────────────────
  //
  // The **quote and the order rows** live in `PlanetMarketPanel`, and the
  // panel is deliberately the last thing in this file's history to move: three
  // of the four features added to this card in one cycle would otherwise have
  // meant moving it twice, and mechanical file surgery is safest on code that
  // is not also changing behaviour. What stays here is what owns the player's
  // wallet — placing, cancelling, and the treasury below — because the screen
  // owns the credits and the write, and a panel that could spend them would be a
  // second owner of the same money.

  /// The world's unsettled sales, always rendered — even at zero.
  ///
  /// Two reasons it is a bordered vault rather than a conditional row. It is
  /// the same idiom as the Resources card's shipment-pool box (tinted fill,
  /// header, full-width actions), so a withdrawal reads as moving money that
  /// is already earned. And it never appears or disappears: the row used to
  /// pop in the moment the first sale landed, shifting every control below
  /// it mid-tap — which is the shape most of the "I had to tap twice"
  /// reports take.
  Widget _buildTreasuryVault(Planet planet, ColorScheme cs) {
    final revenue = planet.accumulatedRevenue;
    final canTake = revenue > 0;
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: cs.primary.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: cs.primary.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.account_balance_rounded, size: 14, color: cs.primary),
              const SizedBox(width: 6),
              const Text('Treasury',
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            revenue > 0
                ? '${compact(revenue)} cr earned, awaiting collection'
                : 'No sales collected yet — sell runs land here.',
            style: TextStyle(
              fontSize: 11,
              color: cs.onSurface.withValues(alpha: 0.6),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: PlanetMiniButton('Withdraw', Colors.green, canTake,
                    () => _withdrawRevenue(planet),
                    key: const Key('market-withdraw'),
                    disabledReason: 'No revenue to withdraw yet'),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: PlanetMiniButton('Send to Bank', Colors.teal, canTake,
                    () => _bankRevenue(planet),
                    key: const Key('market-bank'),
                    disabledReason: 'No revenue to bank yet'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Places a bulk order: one tap is one request, possibly split across
  /// ports, shown as one row with one Cancel.
  ///
  /// Credits move before the write, and the screen repaints before either —
  /// the same ordering the colonist purchase uses, for the same reason: a
  /// change made in memory must be visible in memory, and a failed write is
  /// reported rather than silently reverting the purchase a second later.
  Future<void> _placeMarketOrder(String type, TradeDirection dir, int amount,
      Planet planet, TradeInsurance insurance) async {
    final home = _currentSector;
    if (home == null || amount <= 0) return;
    if (dir == TradeDirection.sell && _storedFor(type, planet) <= 0) return;

    final result = PlanetTradeService.createOrder(
      planet: planet,
      universe: _allSectors,
      playerId: widget.player.id,
      commodity: type,
      direction: dir,
      volume: amount,
      actorFaction: widget.player.faction.name,
      insurance: insurance,
    );
    if (result.jobs.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(dir == TradeDirection.buy
              ? 'No port is selling $type right now.'
              : 'No port is buying $type right now.'),
        ),
      );
      return;
    }
    // The premium is a credit cost in **both** directions. One path, one visible
    // line, and it is the same currency as everything else on this screen. The
    // alternative — quietly netting it off a sell's proceeds — would hide the
    // price of cover on exactly the order where the player is watching credits
    // go *up*.
    final due = result.spent + result.premium;
    if (widget.player.credits < due) {
      // Affordability is checked before placing, so this is a race with a
      // concurrent spend rather than a normal path: unwind the whole order
      // rather than leaving paid-for jobs behind.
      PlanetTradeService.cancelOrder(planet, _allSectors, result.orderId);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Need ${compact(due)} cr for that order.')),
      );
      return;
    }
    widget.onPlayerUpdate(
        widget.player.copyWith(credits: widget.player.credits - due));
    if (mounted) setState(() {});

    final touched = <Sector>[home];
    for (final id in result.portSectorIds) {
      for (final s in _allSectors) {
        if (s.id == id && s.id != home.id) touched.add(s);
      }
    }
    final wrote = await _persistAll(touched);
    if (!wrote && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Order placed, but the universe could not be saved — '
            'it may not survive a restart.',
          ),
        ),
      );
    }
    ActionLogProvider.global.trade(
      '${dir == TradeDirection.buy ? 'Bought' : 'Sold'} '
      '${compact(result.placedUnits)} $type for ${planet.name} '
      '(${compact(result.spent)} cr, ${result.jobs.length} run(s))'
      '${result.shortfall > 0 ? ' · short ${compact(result.shortfall)}' : ''}',
    );
  }

  /// Cancels a whole order — every port-run placed by one request.
  ///
  /// The port reservations are released, sell goods return to the store, and
  /// undelivered buy credits come back to the pilot. Delivered runs stay
  /// delivered on both sides.
  Future<void> _cancelMarketOrder(Planet planet, String orderId) async {
    final home = _currentSector;
    if (home == null) return;
    final result = PlanetTradeService.cancelOrder(planet, _allSectors, orderId);
    if (result.refund > 0) {
      widget.onPlayerUpdate(widget.player
          .copyWith(credits: widget.player.credits + result.refund));
    }
    if (mounted) setState(() {});
    final touched = <Sector>[home];
    for (final id in result.portSectorIds) {
      for (final s in _allSectors) {
        if (s.id == id && s.id != home.id) touched.add(s);
      }
    }
    await _persistAll(touched);
  }

  /// Moves earned sale revenue from the world to the pilot's wallet.
  ///
  /// A withdrawal, not a price: the credits were already earned at live port
  /// prices when the runs landed, so this moves money rather than valuing
  /// goods — which is why retiring `Collect` (T6) does not contradict it.
  ///
  /// Registers an unconfirmed-withdrawal intent first (see
  /// [_unconfirmedWithdrawals]): without it a tick write-back landing inside
  /// the persist window restores the treasury and the same credits withdraw
  /// twice. The pilot is credited exactly once, here, never in the poll.
  Future<void> _withdrawRevenue(Planet planet) async {
    await _moveRevenue(planet, toBank: false);
  }

  /// Moves earned sale revenue from the world into the pilot's Guild account,
  /// where it earns the usual daily interest.
  ///
  /// Same money movement as [_withdrawRevenue] with a different destination:
  /// the banking deposit convention (`lastInterestTick` stamped only when
  /// unset, so a first deposit starts the clock without discarding a partial
  /// day) is mirrored rather than reinvented.
  Future<void> _bankRevenue(Planet planet) async {
    await _moveRevenue(planet, toBank: true);
  }

  Future<void> _moveRevenue(Planet planet, {required bool toBank}) async {
    final home = _currentSector;
    if (home == null) return;
    final amount = planet.accumulatedRevenue;
    if (amount <= 0) return;
    planet.accumulatedRevenue = 0;
    if (toBank) {
      widget.onPlayerUpdate(widget.player.copyWith(
        bankBalance: widget.player.bankBalance + amount,
        lastInterestTick: widget.player.lastInterestTick ?? GameClock.tick,
      ));
    } else {
      widget.onPlayerUpdate(
          widget.player.copyWith(credits: widget.player.credits + amount));
    }
    if (mounted) setState(() {});
    final wrote = await _persist(home);
    if (!wrote && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Revenue moved, but the universe could not be saved — '
            'it may not survive a restart.',
          ),
        ),
      );
    }
    ActionLogProvider.global.trade(
      '${toBank ? 'Banked' : 'Withdrew'} ${compact(amount)} cr trade revenue '
      'from ${planet.name}',
    );
  }

  /// Buys colonists from the faction's capital and settles them on the world.
  ///
  /// The one transfer that is **not** a haul. Colonists are priced by distance
  /// from the faction's own homeworld (`15 x hops^1.5`) and every shipment burns
  /// the energy of flying there, whatever its size, so batching pays. They are
  /// still an abstract count rather than cargo — the physical hold half is
  /// outstanding work, recorded in the design doc.
  Future<void> _recruitColonists(
      String type, int amount, int cost, Planet planet) async {
    final sector = _currentSector;
    if (sector == null || widget.player.credits < cost) return;

    // Every shipment burns the energy of flying there, whatever its size. Charged
    // per shipment rather than per unit, so batching pays and a distant empire is
    // a fuel problem rather than a credit problem alone.
    final energy =
        ColonistSupply.energyPerShipment(widget.player, _hopsFor(sector));
    if (widget.player.energy < energy) return;

    // A purchase is a **shipment**, not an edit to the population figure: the
    // credits leave now and the colonists land a tick or two later, with the
    // colony card showing the headcount in transit so the player can watch it
    // arrive. It also means the room check has to count what is already on its
    // way — two orders placed against the same free space would otherwise both
    // pass and overrun the cap on arrival.
    final sending = planet.dispatchColonists(amount);
    if (sending <= 0) return;
    // `sending > 0` above already implies `amount > 0` (`sending` is `amount` or
    // something smaller than it), so the divide cannot throw — but the ordering
    // could still be wrong. `cost ~/ amount * sending` divides *first*, so a
    // 10-credit colonist moved 3 at a time costs 9 for the full step instead of
    // 10: the player quietly underpays by the remainder, once per step.
    final actualCost = (cost * sending) ~/ amount;

    var updated = widget.player.copyWith(
      credits: widget.player.credits - actualCost,
    );
    if (energy > 0) {
      updated = updated.copyWith(energy: widget.player.energy - energy);
    }
    widget.onPlayerUpdate(updated);

    // **The screen repaints before the write, not after.** `setState` used to sit
    // below `await _persist(...)`, which made the UI's acknowledgement of a
    // purchase depend on a disk write succeeding. `UniverseStorage.saveSectors`
    // can *refuse* — it declines to merge when the last load failed, and it
    // silently drops a sector whose id it cannot find in the freshly-loaded file
    // — and it swallows its own errors. Any of those left the player with credits
    // deducted and no panel, because the one line that would have shown the
    // shipment never ran. A purchase that happened in memory must be visible in
    // memory; durability is a separate question, and a failure to persist is
    // reported rather than swallowed.
    if (mounted) setState(() {});

    final wrote = await _persist(sector);
    if (!wrote && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Colonists dispatched, but the universe could not be saved — '
            'they may not survive a restart.',
          ),
        ),
      );
    }
  }

  /// Moves units from the ship's hold into the planet's store. Free.
  ///
  /// This used to debit credits and energy and then credit the goods into the
  /// store **without ever touching `player.cargo`**, which made it a
  /// credits-to-goods printer rather than a transfer: it ignored
  /// `maxCargo` entirely, so a million minerals went into a hold that fits fifty,
  /// and there was nothing in the galaxy to haul.
  ///
  /// Unloading is free because the ship is already in orbit — the cost of
  /// getting the goods here was paid at the port, or earned on a colony.
  Future<void> _depositToPlanet(String type, int amount, Planet planet) async {
    final sector = _currentSector;
    if (sector == null) return;

    final held = widget.player.cargo[type] ?? 0;
    final room = type == 'colonists'
        ? (planet.colonistMax - planet.population - planet.colonistsInTransit)
            .clamp(0, planet.colonistMax)
        : (_maxFor(type, planet) - _storedFor(type, planet)).clamp(0, 1 << 30);
    final moved = amount < held ? amount : held;
    final movedFits = moved < room ? moved : room;
    if (movedFits <= 0) return;

    if (type == 'colonists') {
      planet.population += movedFits;
    } else {
      _applyToStore(type, planet, movedFits);
    }
    final cargo = Map<String, int>.from(widget.player.cargo);
    final left = held - movedFits;
    if (left > 0) {
      cargo[type] = left;
    } else {
      cargo.remove(type);
    }
    widget.onPlayerUpdate(widget.player.copyWith(
      cargo: cargo,
      cargoUsed: widget.player.cargoUsed - movedFits,
    ));

    await _persist(sector);
    ActionLogProvider.global.info(type == 'colonists'
        ? 'Unloaded ${compact(movedFits)} colonists to ${planet.name}'
            '${movedFits < amount ? ' (population cap reached)' : ''}'
        : 'Unloaded ${compact(movedFits)} $type to ${planet.name}'
            '${movedFits < amount ? ' (store was full)' : ''}');
    if (mounted) setState(() {});
  }

  /// Moves units from the planet's store into the ship's hold. Free.
  ///
  /// The counterpart to [_depositToPlanet], and it used to be worse: it paid the
  /// player credits, never touched the hold, and — unlike deposit — charged no
  /// energy at all. So the same goods had two invented prices (5 cr here, 42.5 cr
  /// on the Collect button, and a live price at a port) and neither moved a
  /// single unit into a ship.
  ///
  /// Bounded by free cargo space, which is what makes a hauler worth flying.
  Future<void> _withdrawToShip(String type, int amount, Planet planet) async {
    final sector = _currentSector;
    if (sector == null) return;

    // For colonists, only the unassigned reserve may board a ship; assigned
    // workers stay on their tracks unless the player reassigns them first.
    final stored = type == 'colonists'
        ? planet.reserveColonists
        : _storedFor(type, planet);
    final space =
        (widget.player.maxCargo - widget.player.cargoUsed).clamp(0, 1 << 30);
    final moved = amount < stored ? amount : stored;
    final movedFits = moved < space ? moved : space;
    if (movedFits <= 0) return;

    if (type == 'colonists') {
      planet.population -= movedFits;
    } else {
      _applyToStore(type, planet, -movedFits);
    }
    final cargo = Map<String, int>.from(widget.player.cargo);
    cargo[type] = (cargo[type] ?? 0) + movedFits;
    widget.onPlayerUpdate(widget.player.copyWith(
      cargo: cargo,
      cargoUsed: widget.player.cargoUsed + movedFits,
    ));

    await _persist(sector);
    ActionLogProvider.global.info(type == 'colonists'
        ? 'Loaded ${compact(movedFits)} colonists from ${planet.name}'
            '${movedFits < amount ? ' (limit reached)' : ''}'
        : 'Loaded ${compact(movedFits)} $type from ${planet.name}'
            '${movedFits < amount ? ' (hold is full)' : ''}');
    if (mounted) setState(() {});
  }

  /// Adds (or, for a negative [delta], removes) units on a named store.
  ///
  /// Clamped at zero so a withdraw can never drive a store negative if two
  /// actions land in the same frame.
  void _applyToStore(String type, Planet planet, int delta) {
    int apply(int current) {
      final next = current + delta;
      return next < 0 ? 0 : next;
    }

    switch (type) {
      case 'minerals':
        planet.storedMinerals = apply(planet.storedMinerals);
      case 'organics':
        planet.storedOrganics = apply(planet.storedOrganics);
      case 'industrial':
        planet.storedIndustrial = apply(planet.storedIndustrial);
      case 'drones':
        planet.storedDrones = apply(planet.storedDrones);
    }
  }

  /// Invades a defended world.
  ///
  /// **The transaction lives here, not in a service.** [InvasionService] is pure
  /// and plans; committing drone losses on both sides, hull damage, and an
  /// ownership change is the screen's job for the same reason placing a freight
  /// order is: the screen owns the player and the write.
  ///
  /// Ordering is deliberate and matches `_recruitColonists`: **everything is
  /// applied in memory and announced to the player before the write is awaited.**
  /// `saveSectors` has two silent exits, so a UI whose acknowledgement depends on
  /// a disk write landing shows the player a button that appears not to work. The
  /// write is durability; the mutation is the game.
  Future<void> _invadePlanet(Planet planet) async {
    final sector = _currentSector;
    if (sector == null) return;

    final previousOwner = planet.owner;
    final world = WorldDefenseStats.forWorld(planet);
    final garrison = planet.activeGarrison;

    final selectedDrones = await showPlanetInvasionPreview(
      context,
      planet: planet,
      player: widget.player,
      world: world,
      garrison: garrison,
    );
    if (selectedDrones == null || !mounted) return;

    final plan = InvasionService.plan(
      world: world,
      garrison: garrison,
      garrisonPerAttack: InvasionService.defaultGarrisonWave,
      attackerDrones: selectedDrones,
      attackerOdds: widget.player.offensiveOdds,
      attackerMaxDronesPerAttack: widget.player.maxDronesPerAttack,
      attackerHull: widget.player.hull,
      attackerMaxHull: widget.player.maxHull,
      attackerShields: widget.player.shields,
      attackerMaxShields: widget.player.maxShields,
    );

    // The attacker pays, always. Charged even on a repelled raid, because drones
    // spent finding out are still spent -- this is what makes the grind a
    // commitment rather than free information.
    var updatedPlayer = widget.player;
    updatedPlayer = updatedPlayer.copyWith(
      drones: (updatedPlayer.drones - plan.attackerDronesLost)
          .clamp(0, updatedPlayer.maxDrones),
      shields: (updatedPlayer.shields - plan.attackerShieldsDamage)
          .clamp(0, 1000000),
      hull: (updatedPlayer.hull - plan.attackerHullDamage).clamp(0, 1000000),
    );

    // The garrison is permanent loss, and the allocation is clamped afterwards:
    // a garrison larger than the stock it was carved from would leave
    // `availableDrones` negative, which is a nonsense figure on the HUD and then
    // the space budget for every later transfer.
    if (plan.garrisonFought && plan.worldDronesLost > 0) {
      planet.storedDrones =
          (planet.storedDrones - plan.worldDronesLost).clamp(0, 1 << 30);
      planet.assignGarrison(planet.garrisonDrones);
    }

    // The citadel's shields and armour take whatever the survivors hit them
    // with. A raid that strips the garrison but not the citadel leaves a real
    // scar, which is what makes a high tier cost more than one raid.
    planet.shield = plan.worldShieldsRemaining.toDouble();
    planet.hull = plan.worldHullRemaining.toDouble();

    if (plan.breached) {
      // **No `assignGarrison(0)` here, deliberately.** A breach means the garrison
      // was wiped, so its stock is already zero and the clamp above has taken the
      // allocation with it. An explicit zero was dead code whose comment implied
      // it was doing something -- and the guard that should have caught that
      // ("a taken world holds no garrison") passed with the line deleted, because
      // the clamp satisfies the same assertion.
      planet.owner = widget.player.faction;
      if (previousOwner != null && previousOwner != widget.player.faction) {
        // Reuses the charge `_claimPlanet` already applies for taking something
        // from another faction, rather than inventing a second figure for the
        // same act by a different route.
        updatedPlayer =
            updatedPlayer.withFactionStandingChange(previousOwner, -3);
      }
    }

    widget.onPlayerUpdate(updatedPlayer);
    if (mounted) setState(() {});
    await _persist(sector);

    final took = plan.breached
        ? 'taken'
        : plan.structureHeld
            ? 'held by its citadel'
            : 'repelled';
    ActionLogProvider.global.combat(
      'Invasion of ${planet.name} $took \u2014 '
      '${plan.attackerDronesLost} drones lost, '
      '${plan.worldDronesLost} garrison drones destroyed, '
      '${plan.worldShieldsDamage + plan.worldHullDamage} citadel damage.',
    );
    if (mounted) {
      await showPlanetInvasionResult(
        context,
        planet: planet,
        plan: plan,
        worldBefore: world,
        garrisonBefore: garrison,
      );
    }
  }

  Future<void> _claimPlanet(Planet planet) async {
    final sector = _currentSector;
    if (sector == null) return;

    final previousOwner = planet.owner;
    planet.owner = widget.player.faction;
    var updatedPlayer = widget.player;
    if (previousOwner != null && previousOwner != widget.player.faction) {
      updatedPlayer =
          updatedPlayer.withFactionStandingChange(previousOwner, -3);
    }
    // Settling a world you found: half of what *creating* one is worth, so
    // making something outweighs taking it.
    updatedPlayer =
        updatedPlayer.withAlignmentDelta(ReputationActions.buildWorld);
    widget.onPlayerUpdate(updatedPlayer);
    await _persist(sector);
    ActionLogProvider.global.info(
      '${widget.player.faction.displayName} has claimed ${planet.name} '
      '(reputation +${ReputationActions.buildWorld.toInt()})',
    );
    if (mounted) {
      setState(() {});
    }
  }

  String _levelTitle(int level) {
    return Planet.titleFor(level);
  }

  /// A level-gate row: `have / need`, with the **requirement** coloured.
  ///
  /// Two iterations on this. It started as a trailing `✓` glyph, which only
  /// appeared on success — a missed requirement showed nothing, so the two states
  /// were told apart by the absence of a character. That became a green tick or
  /// a red cross, which was unambiguous but noisy: a fourth icon column on every
  /// row, for a binary the numbers already carry.
  ///
  /// It is now just the colour of the **required** figure. Red means not yet,
  /// green means met, and the first number — what the world actually has — stays
  /// in the normal text colour, because colouring the total too would colour
  /// every cell in the card and tell you nothing the numbers do not.
  ///
  /// Colour alone is not an accessible signal, so the row also carries a
  /// semantic label; see the comment on the test that checks it.
  Widget _requirementRow(String label, int have, int need, ColorScheme cs) {
    final met = have >= need;
    return Semantics(
      // `container: true` is what makes this its **own** node. Without it
      // `Semantics` only annotates, and the label merges into an ancestor's
      // node — where it is indistinguishable from every other row and cannot be
      // addressed on its own. `excludeSemantics` then drops the inner Text so
      // the raw "250 / 250" is not announced as well.
      container: true,
      label: '$label requirement ${met ? 'met' : 'not met'}',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label,
                style: TextStyle(
                    color: cs.onSurface.withValues(alpha: 0.6),
                    fontSize: 12,
                    fontWeight: FontWeight.w500)),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                '${compact(have)} / ${compact(need)}',
                textAlign: TextAlign.right,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  fontFamily: 'monospace',
                  // Only the *need* is coloured, so the eye lands on the
                  // target rather than on the number that is merely your
                  // current position.
                  color: met
                      ? Colors.green.shade400
                      : cs.error.withValues(alpha: 0.85),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// What is going on with this world, derived rather than assumed.
  ///
  /// It used to be `isHomeworld ? 'Homeworld' : 'Colony'`, which called an
  /// unclaimed rock with no colonists on it a *colony* — the one word a player
  /// scanning this block most needs to be correct about. Derived from the actual
  /// state instead, in the order that answers "can I use it".
  String _statusLabel(Planet world) {
    if (world.isDestroyed) return 'Destroyed';
    if (world.isHomeworld) {
      final of = world.homeworldOf;
      return of == null ? 'Homeworld' : 'Homeworld of ${of.displayName}';
    }
    if (world.owner == null) return 'Unclaimed';
    // Claimed but nobody living on it: not yet a colony, and saying so is the
    // difference between "I own this" and "this is producing for me".
    if (world.population <= 0) return 'Claimed, unsettled';
    if (world.isBackupHomeworld) return 'Reserve capital';
    return 'Colony';
  }

  Future<void> _adjustWorkforce(Planet planet, String track, int delta) async {
    final sector = _currentSector;
    if (sector == null) return;
    if (planet.owner != widget.player.faction) return;

    final reserve = planet.reserveColonists;
    // Three tracks, because three tracks exist. `trackRow` is only ever called
    // with these names, so a fourth arm here was reachable-looking dead code —
    // and it read the legacy `colonistsDrones`, which is exactly the kind of
    // vestigial arm that later gets "fixed" into a live one.
    final current = switch (track) {
      'minerals' => planet.colonistsMinerals,
      'organics' => planet.colonistsOrganics,
      'industrial' => planet.colonistsIndustrial,
      _ => 0,
    };

    // Moving into a track: only as many as are idling in the reserve.
    final into = delta > 0 ? delta.clamp(0, reserve) : delta;
    if (into == 0) return;
    final applied = current + into;
    if (applied < 0) return;

    switch (track) {
      case 'minerals':
        planet.colonistsMinerals = applied;
      case 'organics':
        planet.colonistsOrganics = applied;
      case 'industrial':
        planet.colonistsIndustrial = applied;
      // No drone case: `trackRow` is only ever called with the three real
      // track names, because drones are derived rather than staffed. This
      // branch was unreachable and reachable-looking, which is worse than
      // absent — it invited someone to add a fourth row.
    }

    await _persist(sector);
    if (mounted) setState(() {});
  }

  Widget _buildLevelUpSection(Planet planet, ColorScheme cs) {
    final cost = planet.levelUpCost;
    if (cost == null) {
      return _titledPanel(
        'Citadel Advancement',
        Text(
          'MAX LEVEL — ${Planet.levelTitles.last}',
          style: TextStyle(
            fontWeight: FontWeight.bold,
            color: Colors.amber.shade400,
            fontSize: 13,
            fontFamily: 'monospace',
          ),
        ),
      );
    }

    // A build already under way takes the whole card over. The gate rows below
    // describe work that has already been paid for, so showing them again next
    // to a progress bar would invite the player to think they still had a choice.
    if (planet.isUnderConstruction) {
      return _titledPanel('Citadel Advancement',
          PlanetConstructionPanel(planet: planet, cs: cs));
    }

    final canLevel = planet.canStartConstruction;

    return _titledPanel(
        'Citadel Advancement',
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                // **Both sides flex.** This is the fourth instance of the same bug
                // on this screen: two natural-width `Text`s in a `Row` overflow as
                // soon as either gets long, and `"Level 3 → 4  "` beside
                // `"Fortified Colony"` is over by 23px at 430px. It never showed up
                // before because the level-up header only renders for a world that
                // is *not* already building — which is most of the time, so this was
                // live, not latent. Found by asserting no overflow at phone width
                // with the resource figures, not by looking at the header.
                Flexible(
                  child: Text(
                    'Level ${planet.level} → ${planet.level + 1}  ',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                      color: Colors.amber.shade400,
                    ),
                  ),
                ),
                Flexible(
                  child: Text(
                    Planet.levelTitles[planet.level],
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: cs.onSurface.withValues(alpha: 0.6),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            _requirementRow(
                'Colonists', planet.population, cost.requiredColonists, cs),
            _requirementRow(
                'Minerals', planet.storedMinerals, cost.requiredMinerals, cs),
            _requirementRow(
                'Organics', planet.storedOrganics, cost.requiredOrganics, cs),
            _requirementRow('Industrial', planet.storedIndustrial,
                cost.requiredIndustrial, cs),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: canLevel ? () => _levelUpPlanet(planet) : null,
                icon: const Icon(Icons.arrow_upward_rounded, size: 18),
                label: const Text('Level Up'),
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.amber.shade700,
                  foregroundColor: Colors.black,
                ),
              ),
            ),
            const SizedBox(height: 4),
            Center(
              child: TextButton.icon(
                onPressed: () => _showLevelPreview(context, planet),
                icon: const Icon(Icons.help_outline_rounded, size: 15),
                label: const Text('What does this give me?',
                    style: TextStyle(fontSize: 12)),
                style: TextButton.styleFrom(
                  foregroundColor: cs.onSurface.withValues(alpha: 0.7),
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
              ),
            ),
          ],
        ));
  }

  /// The shared panel chrome for a Planet-screen section.
  ///
  /// Matches what [_buildTransfersSection] and `PlanetMarketPanel` build by hand,
  /// so the three read as the same kind of box rather than two that happen to
  /// match.
  ///
  /// Added because the section split left this one behind: `_buildLevelUpSection`
  /// returned a bare `Column` because it had been relying on the outer `Card` that
  /// wrapped all three sections. Removing that card to give each section its own
  /// left the levelling gate and the build progress bar rendering as loose widgets
  /// on the page background — and **the full suite passed**, because nothing
  /// asserted the structure. `test/planet_panel_layout_test.dart` now does.
  /// A panel with a heading, for the section that needs to name itself.
  ///
  /// The levelling section had **no heading at all** — it opened straight into
  /// `"Level 3 -> 4   Fortified Colony"` and a `LEVEL UP` button. Beside a
  /// `TRANSFERS` panel and a `MARKET` panel that read as a third anonymous box,
  /// and "Level Up" is a *button*, so the panel and its action had the same name.
  ///
  /// On [_panel] rather than inside one of the branches, because a title that
  /// disappears when a build starts or a world maxes out is worse than no title:
  /// the layout would jump and the player would lose their place on the screen.
  Widget _titledPanel(String title, Widget child) => _panel(
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: Theme.of(context)
                  .textTheme
                  .titleSmall
                  ?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            child,
          ],
        ),
      );

  static Widget _panel(Widget child) => Card(
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: child,
        ),
      );

  /// Quick "what do I get" preview, shown under the level-up button.
  ///
  /// **Only the next tier, not all six.** The argument for that is the framing,
  /// not the space: a player standing at a level gate has one question, and the
  /// useful answer is a *delta* — "defence: none -> light". A six-row table
  /// cannot show a delta, and a delta is strictly more informative than the
  /// column it came from. Reference material belongs in the Planet Guide, which
  /// already generates the full table from the same model.
  ///
  /// The population row deliberately shows the new cap against the gate beside
  /// it. That pairing is the whole point of the derived cap, and it is the one
  /// place a player would otherwise have to check it by hand.
  void _showLevelPreview(BuildContext context, Planet planet) {
    final from = planet.level;
    final to = from + 1;
    // The bound is "can this world still upgrade", not "is `to` inside the
    // title list". `levelTitles` is 0-indexed, so its length is 6 while the
    // highest *level* is also 6 — and `to >= length` therefore rejected the
    // 5→6 preview, which is a real upgrade with a real cost, silently and with
    // no error. `levelUpCost` is the model's own answer and is null exactly when
    // there is no next tier.
    if (planet.levelUpCost == null) return;

    // levelTitles is 0-indexed from level 1, so a level L is titles[L - 1].
    // Getting this wrong labels the whole dialog one tier ahead, and it is
    // invisible unless a test names the expected string.
    final fromTitle = Planet.levelTitles[from - 1];
    final toTitle = Planet.levelTitles[to - 1];
    final currentAbility = citadelTierAbilities[from];
    final nextAbility = citadelTierAbilities[to];

    Future<void> show() => showDialog<void>(
          context: context,
          builder: (ctx) {
            final dialogCs = Theme.of(ctx).colorScheme;
            return AlertDialog(
              title: Text('$fromTitle -> $toTitle'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _benefitRow(
                        ctx,
                        'Development',
                        '${(Planet.levelDevelopment[from] ?? 1.0).toStringAsFixed(2)}x',
                        '${(Planet.levelDevelopment[to] ?? 1.0).toStringAsFixed(2)}x'),
                    _benefitRow(
                        ctx,
                        'Defence',
                        _defenceWord(planet.defenseLevel),
                        _defenceWord(Planet.levelDefense[to] ?? 0)),
                    _benefitRow(ctx, 'Armour', compact(planet.maxHull.round()),
                        compact(Planet.levelArmour[to] ?? 0)),
                    _benefitRow(
                        ctx,
                        'Shields',
                        planet.maxShield.round() <= 0
                            ? 'none'
                            : compact(planet.maxShield.round()),
                        (Planet.levelShield[to] ?? 0) <= 0
                            ? 'none'
                            : compact(Planet.levelShield[to] ?? 0)),
                    _benefitRow(
                        ctx,
                        'Storage',
                        'x${_scale(Planet.levelStorageScale[from])}',
                        'x${_scale(Planet.levelStorageScale[to])}'),
                    if (nextAbility != null)
                      _benefitRow(
                        ctx,
                        'Tier system',
                        currentAbility?.name ?? 'none',
                        '${nextAbility.name} ${nextAbility.status.label}',
                      ),
                    const SizedBox(height: 12),
                    _previewStat(
                      ctx,
                      'New population cap',
                      compact((planet.baseColonistMax *
                              (Planet.levelColonistScale[to] ?? 1.0))
                          .round()),
                    ),
                    _previewStat(
                      ctx,
                      'Needed for this level',
                      compact(planet.levelUpCost!.requiredColonists),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'The full tier table is in the Planet Guide '
                      '(Computer -> Planet Guide).',
                      style: TextStyle(
                        fontSize: 12,
                        fontStyle: FontStyle.italic,
                        color: dialogCs.onSurface.withValues(alpha: 0.7),
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Close'),
                ),
              ],
            );
          },
        );

    // Fire and forget: the dialog owns its own lifetime, and nothing on the
    // planet screen needs to wait for it or react to its dismissal.
    show();
  }

  /// A "current -> next" line. The arrow is what makes this a delta rather
  /// than a lookup, so it is never elided and the row is allowed to wrap.
  Widget _benefitRow(
    BuildContext context,
    String label,
    String from,
    String to,
  ) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 96,
            child: Text(label,
                style: TextStyle(
                    fontSize: 13, color: cs.onSurface.withValues(alpha: 0.7))),
          ),
          Expanded(
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 6,
              children: [
                Text(from,
                    style: TextStyle(
                        fontSize: 13,
                        color: cs.onSurface.withValues(alpha: 0.6))),
                Icon(Icons.arrow_right_alt_rounded,
                    size: 16, color: cs.onSurface.withValues(alpha: 0.5)),
                Text(to,
                    style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: Colors.amber.shade400)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// A plain "label: value" line for figures with no "before" to show.
  Widget _previewStat(BuildContext context, String label, String value) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          Expanded(
            child: Text(label,
                style: TextStyle(
                    fontSize: 13, color: cs.onSurface.withValues(alpha: 0.7))),
          ),
          Text(value,
              style:
                  const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }

  /// Defence levels are a 0-4 scale. Numbers mean nothing to a player.
  static String _defenceWord(int level) {
    const words = ['none', 'light', 'moderate', 'heavy', 'fortified'];
    return level < words.length ? words[level] : '$level';
  }

  static String _scale(double? v) => v == null
      ? '1'
      : (v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2));

  /// Chip row for choosing which world in this sector to work with.
  ///
  /// Only rendered when the sector holds more than one. Its absence in a
  /// single-world sector is deliberate: a one-chip selector that can only be
  /// tapped to select what is already selected is pure noise.
  ///
  /// A destroyed world stays in the list rather than disappearing. Removing it
  /// would shift every chip under the player's finger mid-session, and the
  /// collision roll can destroy a world while they are looking at it — so it is
  /// shown struck through and unselectable instead.
  Widget _buildWorldSelector(Sector sector, Planet current) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text('Worlds in this sector',
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: cs.onSurface.withValues(alpha: 0.7))),
            const Spacer(),
            Text('${sector.livingPlanets.length} / ${sector.planets.length}',
                style: TextStyle(
                    fontSize: 12, color: cs.onSurface.withValues(alpha: 0.5))),
          ],
        ),
        const SizedBox(height: 6),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final p in sector.planets) ...[
                ChoiceChip(
                  label: Text(p.name,
                      style: TextStyle(
                        fontSize: 12,
                        decoration:
                            p.isDestroyed ? TextDecoration.lineThrough : null,
                      )),
                  selected: p.id == current.id,
                  onSelected: p.isDestroyed
                      ? null
                      : (_) => setState(() => _selectedPlanetId = p.id),
                ),
                const SizedBox(width: 6),
              ],
            ],
          ),
        ),
      ],
    );
  }

  /// Progress panel shown in place of the level gate while a build runs.
  ///
  /// The wording is deliberate on one point: the countdown is **game ticks, not
  /// wall-clock time**. "40 ticks" is honest about what the player can actually
  /// affect; an "ETA" in hours would quietly lie every time they closed the game.
  Future<void> _levelUpPlanet(Planet planet) async {
    final sector = _currentSector;
    if (sector == null) return;

    // Instant when the player has asked for instant construction, otherwise a
    // real build. Both paths share one cost table, so a build at 0 seconds and
    // a build at 4 hours are the same transaction with a different wait.
    final scale = widget.constructionTimeScale;
    if (scale <= 0) {
      if (!planet.levelUp()) return;
      await _persist(sector);
      ActionLogProvider.global.info(
        '${planet.name} reached level ${planet.level}',
      );
    } else {
      if (!planet.startConstruction(timeScale: scale)) return;
      // **Persist before returning.** Omitting this was a live bug: the
      // countdown and the spent resources existed only in this screen's
      // in-memory copy of the sector, so leaving the tab threw the build away
      // and the level gate came back armed, at the same level, with the
      // resources back in the store. The countdown is the *authoritative*
      // state of a running build, so it has to reach disk before the player
      // can navigate away.
      await _persist(sector);
      final mins = GameClock.estimate(planet.constructionTicksRemaining);
      ActionLogProvider.global.info(
        '${planet.name} began building level ${planet.level + 1}'
        '${mins.isEmpty ? '' : ' ($mins of play time)'}',
      );
    }

    if (mounted) {
      setState(() {});
    }
  }

  /// Sweeps the shipment pool into the working stores, bounded by room.
  ///
  /// Free and priceless: the pool is overflow, so moving it pays nothing and
  /// the credits line is gone with the `Collect` button (T6). Set state
  /// before the write, like every other purchase-shaped action on this
  /// screen, so the acknowledgement never depends on the disk landing.
  Future<void> _sweepShipment(Planet planet) async {
    final sector = _currentSector;
    if (sector == null || planet.pendingTotal <= 0) return;

    final moved = planet.sweepShipmentPool();
    if (moved.isEmpty) return;
    final units = moved.values.fold<int>(0, (a, b) => a + b);
    if (mounted) setState(() {});
    await _persist(sector);
    ActionLogProvider.global.info(
      'Swept ${compact(units)} units of pooled output into the stores on '
      '${planet.name}'
      '${planet.pendingTotal > 0 ? ' (${compact(planet.pendingTotal)} still pooled)' : ''}',
    );
  }

  // ── Atomic Detonator ─────────────────────────────────────────────

  /// The red control in the title bar.
  ///
  /// Enabled on possession alone: a player holding a detonator may use it on
  /// any world they can reach, because ordnance is ordnance and the harsh-type
  /// design explicitly wants a bad roll to be undoable. The warning dialog is
  /// where the cost is stated.
  Widget _destroyPlanetButton(ColorScheme cs) {
    final armed = widget.player.atomicDetonators > 0;
    // `TextButton.icon` has no tooltip parameter, so the explanation is a
    // wrapper rather than an argument — and on a disabled button a Tooltip is
    // the only thing that can still say *why* it is disabled.
    return Tooltip(
      message: armed
          ? 'Vaporise this world with an Atomic Detonator'
          : 'No Atomic Detonators aboard — emporiums stock them',
      child: TextButton.icon(
        icon: const Icon(Icons.dangerous_rounded, size: 18),
        label: const Text('Destroy Planet'),
        style: TextButton.styleFrom(
          // Red when live, and visibly inert when not. Never hidden — a control
          // the player has not unlocked yet should be discoverable, or the
          // detonator in the emporium is a purchase with no visible purpose.
          foregroundColor:
              armed ? cs.error : cs.onSurface.withValues(alpha: 0.3),
          disabledForegroundColor: cs.onSurface.withValues(alpha: 0.3),
          padding: const EdgeInsets.symmetric(horizontal: 10),
        ),
        onPressed: armed ? _confirmDestroyPlanet : null,
      ),
    );
  }

  /// The warning. It states what is about to be lost, because "are you sure?"
  /// on an irreversible action is not consent — and the thing being destroyed is
  /// frequently a colony the player spent hours populating.
  Future<void> _confirmDestroyPlanet() async {
    final sector = _currentSector;
    final planet = _resolvePlanet(sector);
    if (sector == null || planet == null) return;

    final before = widget.player;
    final proceed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        icon: Icon(Icons.warning_amber_rounded,
            color: Theme.of(ctx).colorScheme.error, size: 32),
        title: Text('Destroy ${planet.name}?'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'An Atomic Detonator vaporises this world and everything on it. '
                'This cannot be undone.',
                style: TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 12),
              _destroyStat(ctx, 'Type', planet.planetType),
              _destroyStat(ctx, 'Owner', _ownerLabel(planet)),
              _destroyStat(ctx, 'Citadel level', '${planet.level}'),
              _destroyStat(ctx, 'Population', compact(planet.population)),
              _destroyStat(ctx, 'Minerals', compact(planet.storedMinerals)),
              _destroyStat(ctx, 'Organics', compact(planet.storedOrganics)),
              _destroyStat(ctx, 'Industrial', compact(planet.storedIndustrial)),
              _destroyStat(ctx, 'Drones', compact(planet.storedDrones)),
              const SizedBox(height: 12),
              Text(
                'Blast risk: a detonator sometimes catches the firing ship — '
                'around '
                '${(WorldForging.blastChanceMin * 100).round()}–'
                '${(WorldForging.blastChanceMax * 100).round()}%. Shields '
                'usually absorb it.',
                style: TextStyle(
                  fontSize: 11,
                  color: Theme.of(ctx)
                      .colorScheme
                      .onSurface
                      .withValues(alpha: 0.6),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Abort'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
              foregroundColor: Theme.of(ctx).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Launch Detonator'),
          ),
        ],
      ),
    );
    if (proceed != true || !mounted) return;

    final (result, after, reputation) = WorldForging.detonate(
      player: before,
      sector: sector,
      world: planet,
      cap: widget.worldCap,
      tick: GameClock.tick,
    );
    if (!mounted) return;
    if (result != DetonateResult.destroyed) {
      _notify(result == DetonateResult.alreadyDead
          ? '${planet.name} is already destroyed.'
          : 'The detonator did not fire.');
      return;
    }

    // The transaction is committed **before** the animation, not after.
    //
    // It used to be the other way round, with a comment claiming the animation
    // was "theatre after the fact" — which was true of the *model* and false of
    // everything that mattered. `_DetonationSequence` had no pop path at all, so
    // this `await` never returned: no `onPlayerUpdate`, no `_persist`, no log.
    // The player got a permanent full-screen overlay, the detonator was never
    // spent, and the world was never written — so it came straight back on the
    // next login. One missing `Navigator.pop` silently discarded an
    // irreversible action, and it was invisible in testing because every
    // detonator test drives the rule, not this screen.
    //
    // Ordering it this way makes the destruction durable no matter what the
    // animation does, whether it is interrupted, crashes, or is later given a
    // skip button. Theatre must not gate a transaction.
    widget.onPlayerUpdate(after);
    // Write through, or the destruction is resurrected: the tick re-reads the
    // universe from disk every cycle, so a change living only in this screen's
    // copy is undone on the next load and the player finds the colony they were
    // just told they lost. `_persist` guards the poll with `_writeInFlight`.
    await _persist(sector);

    final hurt = _blastDamage(before, after);
    // No sector number. The log is the player's own feed today, so this is not
    // leaking anything *yet* — but the reason stands on its own: a destroyed
    // world is something people hunt for, and a message naming where one stood
    // is a map to it. `WorldForging` scrubs the same detail from its
    // world-news line, which is the one a future shared log would expose.
    ActionLogProvider.global.error(
      'Atomic Detonator vaporised ${planet.name}'
      '${hurt > 0 ? ' — the blast caught your ship for $hurt' : ''}'
      '${_reputationNote(reputation)}',
    );
    setState(() {});

    // Now the theatre, with the outcome already committed and logged. The
    // snackbar is deliberately shown *before* the overlay rather than after it:
    // it is the confirmation that will still be on screen when the overlay
    // closes, and it does not depend on the animation finishing.
    _notify(hurt > 0
        ? '${planet.name} destroyed. The blast caught you for $hurt.'
        : '${planet.name} destroyed. The blast missed you.');
    if (!mounted) return;

    // **Nothing about getting out of here may depend on the animation finishing.**
    //
    // The overlay used to be dismissed by an `AnimationStatusListener`, so if the
    // ticker was ever suspended — `TickerMode` does exactly that for an offstage
    // `IndexedStack` child, and this screen *is* one, since a detonation leaves
    // for the Sector tab — the controller never completed, the listener never
    // fired, and the dialog sat there. The exit now runs on a plain `Timer`,
    // which ticks regardless of TickerMode, and a watchdog force-pops the route
    // if the overlay is somehow still up long after it should have gone. A report
    // the player cannot dismiss is a trap, and the only escape being "kill the
    // process" is a soft-lock.
    // One owner for the exit, and it is guarded. It used to be reached twice —
    // from `onFinished` and from a bare `onExitToSector?.call()` after the
    // `await` — so the callback fired twice and the flag between them meant
    // nothing. The overlay fires `onFinished` from `CLOSE`, from the automatic
    // end, and from its own ticker-independent timer, so every real exit is
    // covered; this local is just the single place the flag lives.
    var left = false;
    void leave() {
      if (left) return;
      left = true;
      widget.onExitToSector?.call();
    }

    // **Every** way out of this dialog goes through `_DetonationSequence
    // ._finish`, which is the only caller of `onFinished`. The barrier is not
    // dismissible on purpose: a tap outside pops a route *silently*, so it would
    // be a third exit that navigates nowhere — and the one the player is most
    // likely to try. With `CLOSE`, the automatic end, and the watchdog all going
    // through one method, there is nothing to keep in agreement.
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      barrierColor: Colors.black87,
      builder: (ctx) => _DetonationSequence(
        worldName: planet.name,
        onFinished: leave,
      ),
    );
    // Belt and braces: if the route somehow popped without `onFinished`, the
    // player still leaves rather than sitting on a tab with nothing on it.
    leave();
  }

  /// Damage the blast actually landed, shields first. Zero when it missed or
  /// was fully absorbed — which is the common case, and the dialog says so
  /// rather than leaving the player bracing for damage that never came.
  int _blastDamage(Player before, Player after) =>
      (before.shields - after.shields) + (before.hull - after.hull);

  /// Trailing clause for the destruction log line, when the act cost something.
  ///
  /// Named rather than left to the player to notice on the reputation card three
  /// screens later: the whole point of charging for this is that destroying a
  /// world is *not* a neutral action, and a silent deduction teaches nothing.
  ///
  /// "Falls", not "rises" — reputation is signed and this is a bad deed. The
  /// wording was written against the old one-direction scale and would have been
  /// the loudest possible lie on the screen.
  String _reputationNote(ReputationHit? hit) {
    if (hit == null) return '';
    final faction = hit.faction;
    final standing =
        faction == null ? '' : ' The ${faction.name} will remember this.';
    // Unconditional now, so this always has something to say — including for a
    // world the player made themselves. Demolishing a populated world is a
    // violent act whoever signed for it, and the number is shown every time so
    // the cost is never a surprise discovered on the reputation card later.
    return ' Your reputation falls by ${hit.alignment.abs().toInt()}.$standing';
  }

  String _ownerLabel(Planet world) {
    final owner = world.owner;
    if (owner == null) return 'Unclaimed';
    return '${owner.name}${world.isHomeworld ? ' (homeworld)' : ''}';
  }

  Widget _destroyStat(BuildContext ctx, String label, String value) => Padding(
        padding: const EdgeInsets.only(bottom: 3),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label,
                style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(ctx)
                        .colorScheme
                        .onSurface
                        .withValues(alpha: 0.6))),
            Text(value,
                style: const TextStyle(
                    fontSize: 12,
                    fontFamily: 'monospace',
                    fontWeight: FontWeight.w600)),
          ],
        ),
      );

  void _notify(String message) {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(message)));
  }
}

/// The detonation, as a two-beat sequence: the ordnance travels, then the
/// world goes up.
///
/// Kept as one small widget with its own controller rather than a pile of
/// `setState` calls on the screen, so the timing lives in one readable place
/// and disposing it is a single `dispose`. A `Ticker`-driven `AnimationController`
/// is used with a `CurvedAnimation` per beat so the travel eases in and the
/// flash snaps — the difference between something that looks mechanical and
/// something that looks like it was aimed.
///
/// Total ~1.5s, and it cannot be skipped: `barrierDismissible: false`, because
/// letting a player tap past the end of a world disappearing invites a
/// "did that actually happen?" moment.
class _DetonationSequence extends StatefulWidget {
  final String worldName;

  /// Called once, when the overlay has finished — whether that is the automatic
  /// end, the `CLOSE` button, or a tap outside. The caller uses it to leave for
  /// the Sector tab, so **both** ways out of this widget lead somewhere. It used
  /// to be dismissed by a status listener alone and navigation happened after
  /// the caller's `await`, so a suspended ticker meant no exit at all.
  final VoidCallback onFinished;

  const _DetonationSequence({
    required this.worldName,
    required this.onFinished,
  });

  /// Animation plus the hold — published so the caller's watchdog can be set
  /// from the same number rather than a second guess at it.
  static const Duration totalDuration = Duration(milliseconds: 3900);

  @override
  State<_DetonationSequence> createState() => _DetonationSequenceState();
}

class _DetonationSequenceState extends State<_DetonationSequence>
    with SingleTickerProviderStateMixin {
  /// Travel is the first half of the timeline, the blast the rest.
  ///
  /// Half rather than the original 45% because the two beats want comparable
  /// screen time: the detonator closing and the flash decaying are the two
  /// things worth watching, and the flash needs longer than the approach to
  /// read as an explosion rather than a flicker.
  static const double _impactAt = 0.5;

  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2800),
  );

  /// Dismisses the overlay on a **plain timer**, scheduled at init.
  ///
  /// This is the second exit path and it does not consult the ticker at all,
  /// which is the whole point: a `TickerMode` offstage subtree suspends
  /// [AnimationController] indefinitely, and a dismissal that waits for
  /// `completed` then never arrives. `Timer` fires regardless. The status
  /// listener below is kept as the tidy path so the frame is not held for a
  /// tenth of a second longer than it needs to be.
  Timer? _watchdog;

  bool _finished = false;

  void _finish() {
    if (_finished) return;
    _finished = true;
    _watchdog?.cancel();
    if (!mounted) return;
    Navigator.of(context).pop();
    widget.onFinished();
  }

  late final Animation<double> _travel = CurvedAnimation(
    parent: _c,
    curve: const Interval(0, _impactAt, curve: Curves.easeInCubic),
  );

  late final Animation<double> _blast = CurvedAnimation(
    parent: _c,
    curve: const Interval(_impactAt, 1, curve: Curves.easeOut),
  );

  @override
  void initState() {
    super.initState();
    _c.addStatusListener(_onStatus);
    _watchdog = Timer(_DetonationSequence.totalDuration, () {
      // Only reached if the status listener did not get there first, which is
      // the case that used to strand the player.
      _finish();
    });
    _c.forward();
  }

  /// Closes itself when the sequence ends.
  ///
  /// This widget used to have **no** pop path at all — it ran an animation and
  /// stopped. Because the caller awaited this dialog before persisting, that one
  /// omission silently discarded the entire detonation: no write, no spent
  /// detonator, and a full-screen overlay with no exit, so the game had to be
  /// killed from the task manager. The `Close` button below is the second
  /// guarantee; this is the one that means the common case needs no click.
  void _onStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed) return;
    if (_closing) return;
    _closing = true;
    // Held for a beat past the last frame so the outcome line can actually be
    // read. Popping the instant the animation hits 1.0 means the flash's tail
    // and the message are on screen for roughly one frame, which is a flicker
    // rather than a report.
    _hold = Timer(_holdAfterSequence, _finish);
  }

  /// How long the finished frame stays up. Long enough to read, short enough
  /// that the overlay never feels like something is being taken from you.
  static const Duration _holdAfterSequence = Duration(milliseconds: 1100);

  bool _closing = false;
  Timer? _hold;

  @override
  void dispose() {
    _hold?.cancel();
    _watchdog?.cancel();
    _c.removeStatusListener(_onStatus);
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return AlertDialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      // Present from the first frame, not once the animation finishes. An
      // escape that appears only after the thing you might want to skip has
      // already played is not an escape.
      actions: [
        TextButton(
          onPressed: _finish,
          child: const Text('CLOSE'),
        ),
      ],
      actionsPadding: const EdgeInsets.only(bottom: 4),
      content: SizedBox(
        width: 320,
        height: 220,
        child: AnimatedBuilder(
          animation: _c,
          builder: (context, _) {
            final t = _travel.value;
            final b = _blast.value;
            // The world shrinks away as the detonator closes, then the flash
            // takes the frame. 1.0 -> 0 over the travel, so at impact there is
            // nothing left to be hit by the flash — it reads as the blast
            // destroying the thing, not covering it.
            final worldScale = 1 - t;
            final flash = (b * (1 - b) * 4).clamp(0.0, 1.0);
            return Stack(
              alignment: Alignment.center,
              children: [
                // The world.
                if (worldScale > 0.01)
                  Transform.scale(
                    scale: worldScale,
                    child: Opacity(
                      opacity: worldScale.clamp(0.0, 1.0),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.public_rounded,
                              size: 120, color: cs.primary),
                          const SizedBox(height: 8),
                          Text(widget.worldName,
                              style: const TextStyle(
                                  fontSize: 13,
                                  fontFamily: 'monospace',
                                  color: Colors.white70)),
                        ],
                      ),
                    ),
                  ),
                // The detonator, rising from the bottom edge toward the world.
                if (t < 1)
                  Positioned(
                    bottom: 8 + t * 130,
                    child: Opacity(
                      opacity:
                          (1 - (t - 0.75).clamp(0.0, 1.0) * 4).clamp(0.0, 1.0),
                      child: const Icon(Icons.rocket_launch_rounded,
                          size: 30, color: Colors.amberAccent),
                    ),
                  ),
                // The flash.
                if (flash > 0.01)
                  Container(
                    width: 40 + b * 300,
                    height: 40 + b * 300,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(
                        colors: [
                          Colors.white.withValues(alpha: flash),
                          Colors.amber.withValues(alpha: flash * 0.7),
                          Colors.orange
                              .withValues(alpha: flash * 0.25 * (1 - b)),
                        ],
                        stops: const [0, 0.45, 1],
                      ),
                    ),
                  ),
                // The outcome line, once the light is gone.
                if (b > 0.55)
                  Opacity(
                    opacity: ((b - 0.55) / 0.45).clamp(0.0, 1.0),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const SizedBox(height: 60),
                        Text('${widget.worldName} destroyed',
                            style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: Colors.white)),
                      ],
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}
