import 'dart:math' as math;

import 'package:cosmic_trader/data/models/player.dart';
import 'package:cosmic_trader/data/models/sector.dart';
import 'package:cosmic_trader/data/models/sector_knowledge.dart';
import 'package:cosmic_trader/services/energy_service.dart';
import 'package:cosmic_trader/services/game_clock.dart';
import 'package:cosmic_trader/services/npc_ai/pathfinding_service.dart';

/// How the autopilot chooses its next sector.
enum ExplorePolicy {
  /// Nearest unexplored sector first: the fastest way to grow the chart.
  coverage('Coverage'),

  /// Prefer sectors that open the fewest new unknowns and sit away from
  /// known hazards.
  safest('Safest'),

  /// Chart around known ports first, where trade pairs are more likely.
  profit('Profit'),

  /// Nearest first, but never toward a known hazard.
  avoidHazards('Avoid hazards');

  const ExplorePolicy(this.label);
  final String label;
}

/// The guardrails a run obeys. Defaults are deliberately cautious.
class ExploreRules {
  const ExploreRules({
    this.energyFloor = 100,
    this.hullFloorPercent = 30,
    this.shieldFloorPercent = 10,
    this.stopOnHostile = true,
    this.stopWhenCargoFull = false,
    this.creditsTarget,
    this.maxSteps = 50,
    this.autoTrade = false,
    this.minTradeMargin = 5,
    this.avoidSectors = const {},
    this.engageResponse = EngageResponse.stop,
    this.relocationSectorId,
    this.autoRefuel = false,
    this.refuelBelowPercent = 30,
    this.refuelEmporiumId,
  });

  /// Stop when energy is at or below this many units (a reserve for the way home).
  final int energyFloor;
  final int hullFloorPercent;
  final int shieldFloorPercent;

  /// Stop when a hostile pilot is in the sector.
  final bool stopOnHostile;

  /// Stop when the hold is full. Implied off while [autoTrade] is on: a trading
  /// autopilot is expected to have a full hold between ports.
  final bool stopWhenCargoFull;

  /// Stop once credits reach this figure; null means never.
  final int? creditsTarget;

  /// Stop after this many new sectors; 0 means no limit.
  final int maxSteps;

  /// Opportunistically buy and sell at ports the run passes through.
  final bool autoTrade;

  /// A trade must clear at least this many credits per unit to be taken.
  final int minTradeMargin;

  /// Sectors the autopilot must neither target nor pass through.
  ///
  /// Filled from the pilot: typed in, taken from sectors tagged Danger, or
  /// derived from known faction bases. The planner filters targets and the
  /// travel course routes around them, so an entry is honoured both in the
  /// preview and in the flying.
  final Set<int> avoidSectors;

  /// What to do when a hostile is engaged (only consulted while
  /// [stopOnHostile] is on).
  final EngageResponse engageResponse;

  /// Where [EngageResponse.relocate] goes. Null means the option is
  /// unavailable and the run simply stops.
  final int? relocationSectorId;

  /// Fly to [refuelEmporiumId] and buy fuel when the tank drops below
  /// [refuelBelowPercent] of maximum.
  ///
  /// Only hardware emporiums are offered, because that is the only place the
  /// game refuels today (whether ordinary ports should is still undecided).
  final bool autoRefuel;
  final int refuelBelowPercent;
  final int? refuelEmporiumId;

  ExploreRules copyWith({
    int? energyFloor,
    int? hullFloorPercent,
    int? shieldFloorPercent,
    bool? stopOnHostile,
    bool? stopWhenCargoFull,
    int? creditsTarget,
    bool clearCreditsTarget = false,
    int? maxSteps,
    bool? autoTrade,
    int? minTradeMargin,
    Set<int>? avoidSectors,
    EngageResponse? engageResponse,
    int? relocationSectorId,
    bool clearRelocationSector = false,
    bool? autoRefuel,
    int? refuelBelowPercent,
    int? refuelEmporiumId,
    bool clearRefuelEmporium = false,
  }) =>
      ExploreRules(
        energyFloor: energyFloor ?? this.energyFloor,
        hullFloorPercent: hullFloorPercent ?? this.hullFloorPercent,
        shieldFloorPercent: shieldFloorPercent ?? this.shieldFloorPercent,
        stopOnHostile: stopOnHostile ?? this.stopOnHostile,
        stopWhenCargoFull: stopWhenCargoFull ?? this.stopWhenCargoFull,
        creditsTarget:
            clearCreditsTarget ? null : (creditsTarget ?? this.creditsTarget),
        maxSteps: maxSteps ?? this.maxSteps,
        autoTrade: autoTrade ?? this.autoTrade,
        minTradeMargin: minTradeMargin ?? this.minTradeMargin,
        avoidSectors: avoidSectors ?? this.avoidSectors,
        engageResponse: engageResponse ?? this.engageResponse,
        relocationSectorId: clearRelocationSector
            ? null
            : (relocationSectorId ?? this.relocationSectorId),
        autoRefuel: autoRefuel ?? this.autoRefuel,
        refuelBelowPercent: refuelBelowPercent ?? this.refuelBelowPercent,
        refuelEmporiumId: clearRefuelEmporium
            ? null
            : (refuelEmporiumId ?? this.refuelEmporiumId),
      );
}

/// What the autopilot does when a hostile is engaged.
///
/// [stop] is the safe default. [retreat] and [relocate] move the ship out
/// first and then end the run: an autopilot that kept exploring after a fight
/// would be choosing to stay in one.
enum EngageResponse {
  stop('Stop here'),
  retreat('Retreat'),
  relocate('Move to #');

  const EngageResponse(this.label);
  final String label;
}

/// Why a run ended.
enum ExploreStop {
  manual,
  energy,
  hull,
  shields,
  hostile,
  cargoFull,
  creditsTarget,
  maxSteps,
  noTargets,
  blocked,
}

class ExploreStopReason {
  const ExploreStopReason(this.kind, this.message);
  final ExploreStop kind;
  final String message;

  bool get isFailure =>
      kind == ExploreStop.hostile || kind == ExploreStop.blocked;
}

/// One planned arrival.
class ExploreTarget {
  const ExploreTarget({
    required this.sectorId,
    required this.hops,
    required this.reason,
  });
  final int sectorId;
  final int hops;
  final String reason;
}

/// What "If engaged" asks for: a reason the run ends and, optionally, a sector
/// to move to before it does.
class EngagementPlan {
  const EngagementPlan({required this.reason, this.destinationSectorId});

  final ExploreStopReason reason;

  /// Where to move before ending the run, or null to stop where we are.
  final int? destinationSectorId;
}

/// What a run has charted so far, against where it started.
///
/// Counts are *sets*, not counters: the pilot log only ever grows, so
/// `visitedNow - visitedAtStart` cannot double-count a sector the run passed
/// through twice, and a manual detour is credited exactly once.
class ExploreSummary {
  const ExploreSummary({
    required this.startSectorId,
    required this.currentSectorId,
    required this.startCredits,
    required this.startHull,
    required this.startEnergy,
    required this.creditsNow,
    required this.hullNow,
    required this.energyNow,
    required this.charted,
    required this.portsFound,
    required this.hazardsFound,
    this.homeworldsFound = const {},
    this.emporiumsFound = const {},
    this.droneScreensFound = const {},
    this.worldsFound = 0,
    this.stop,
  });

  final int startSectorId;
  final int currentSectorId;
  final int startCredits;
  final int startHull;
  final int startEnergy;
  final int creditsNow;
  final int hullNow;
  final int energyNow;
  final Set<int> charted;
  final Set<int> portsFound;
  final Set<int> hazardsFound;

  /// What else the run turned up, for the report: capital worlds, hardware
  /// emporiums, deployed drone screens, and how many worlds it passed.
  final Set<int> homeworldsFound;
  final Set<int> emporiumsFound;
  final Set<int> droneScreensFound;
  final int worldsFound;

  final ExploreStopReason? stop;

  int get steps => charted.length;
  int get creditsDelta => creditsNow - startCredits;
  int get damageTaken => math.max(0, startHull - hullNow);
  int get energySpent => math.max(0, startEnergy - energyNow);
  bool get isRunning => stop == null;

  ExploreSummary withStop(ExploreStopReason reason) => ExploreSummary(
        startSectorId: startSectorId,
        currentSectorId: currentSectorId,
        startCredits: startCredits,
        startHull: startHull,
        startEnergy: startEnergy,
        creditsNow: creditsNow,
        hullNow: hullNow,
        energyNow: energyNow,
        charted: charted,
        portsFound: portsFound,
        hazardsFound: hazardsFound,
        homeworldsFound: homeworldsFound,
        emporiumsFound: emporiumsFound,
        droneScreensFound: droneScreensFound,
        worldsFound: worldsFound,
        stop: reason,
      );
}

class ExploreService {
  ExploreService._();

  /// The frontier: sectors not yet visited that touch somewhere visited.
  ///
  /// A sector two warps beyond the known edge is not a target -- you have no
  /// reason to believe it exists -- so exploration grows one ring at a time.
  static Set<int> frontier({
    required List<Sector> sectors,
    required Set<int> visited,
  }) {
    final byId = {for (final s in sectors) s.id: s};
    final out = <int>{};
    for (final sector in sectors) {
      if (visited.contains(sector.id)) continue;
      for (final warp in sector.warpRoutes) {
        if (byId.containsKey(warp) && visited.contains(warp)) {
          out.add(sector.id);
          break;
        }
      }
    }
    return out;
  }

  /// Picks the next sector to chart, or null when the frontier is empty.
  ///
  /// [extraVisited] lets a preview simulate the chart growing without copying
  /// a knowledge map per step.
  static ExploreTarget? nextTarget({
    required List<Sector> sectors,
    required Map<int, SectorKnowledge> knowledge,
    required int currentSectorId,
    required ExplorePolicy policy,
    Set<int> extraVisited = const {},
    Set<int> avoidSectors = const {},
    int? nowTick,
  }) {
    if (sectors.isEmpty) return null;
    final byId = {for (final s in sectors) s.id: s};
    final visited = <int>{
      for (final k in knowledge.values)
        if (k.visited) k.sectorId,
      currentSectorId,
      ...extraVisited,
    };
    var candidates = frontier(sectors: sectors, visited: visited);
    if (candidates.isEmpty) {
      // Nothing new to chart: refresh what the log has let go stale instead
      // of refusing to run. A fully explored galaxy still has old intel.
      candidates = refreshTargets(
        knowledge: knowledge,
        currentSectorId: currentSectorId,
        nowTick: nowTick ?? GameClock.tick,
        // One refresh visit per sector per run: the log write is async, and
        // a run that trusted it to have landed would bounce between the same
        // two sectors when it lags.
      ).difference(extraVisited);
    }
    if (candidates.isEmpty) return null;

    final parents = PathfindingService.bfsParents(sectors, currentSectorId);
    int hopsOf(int id) => id == currentSectorId
        ? 0
        : (PathfindingService.distanceInTree(parents, id) ?? 1 << 20);

    // What is known around a candidate: its neighbours' intel and how much of
    // its surroundings is already charted. The candidate itself is unknown by
    // definition, so these are the only facts a policy can act on.
    int unvisitedNeighbours(Sector s) => s.warpRoutes
        .where((id) => byId.containsKey(id) && !visited.contains(id))
        .length;

    int knownHazardsNear(Sector s) => s.warpRoutes.where((id) {
          final intel = knowledge[id]?.intel;
          return intel != null && intel.hasHazard;
        }).length;

    int knownPortsNear(Sector s) => s.warpRoutes.where((id) {
          final intel = knowledge[id]?.intel;
          return intel != null && intel.hasPort;
        }).length;

    int compare(ExploreTarget a, ExploreTarget b) => switch (policy) {
          ExplorePolicy.coverage => _then(a.hops.compareTo(b.hops), a, b),
          ExplorePolicy.safest => _then(
              unvisitedNeighbours(byId[a.sectorId]!)
                  .compareTo(unvisitedNeighbours(byId[b.sectorId]!)),
              a,
              b,
              then: (x, y) => _then(
                  knownHazardsNear(byId[x.sectorId]!)
                      .compareTo(knownHazardsNear(byId[y.sectorId]!)),
                  x,
                  y),
            ),
          ExplorePolicy.profit => _then(
              knownPortsNear(byId[b.sectorId]!)
                  .compareTo(knownPortsNear(byId[a.sectorId]!)),
              a,
              b,
            ),
          ExplorePolicy.avoidHazards => _then(
              knownHazardsNear(byId[a.sectorId]!)
                  .compareTo(knownHazardsNear(byId[b.sectorId]!)),
              a,
              b,
            ),
        };

    final ranked = <ExploreTarget>[];
    for (final id in candidates) {
      final sector = byId[id]!;
      // An avoided sector is never a target, whatever the policy weights.
      if (avoidSectors.contains(id)) continue;
      if (policy == ExplorePolicy.avoidHazards &&
          knownHazardsNear(sector) > 0) {
        continue;
      }
      // Nor is one that can only be reached by crossing avoided space.
      // `findPathAvoiding` bends around them but falls back to the plain
      // path when there is no other way, so the returned path is checked
      // rather than trusted.
      if (avoidSectors.isNotEmpty) {
        final path = PathfindingService.findPathAvoiding(
            sectors, currentSectorId, id, avoidSectors);
        if (path == null || path.skip(1).any(avoidSectors.contains)) {
          continue;
        }
      }
      ranked.add(ExploreTarget(
        sectorId: id,
        hops: hopsOf(id),
        reason: switch (policy) {
          ExplorePolicy.coverage => 'Nearest unexplored',
          ExplorePolicy.safest => 'Fewest unknowns around it',
          ExplorePolicy.profit => 'Near a known port',
          ExplorePolicy.avoidHazards => 'No known hazard nearby',
        },
      ));
    }
    if (ranked.isEmpty) return null;
    ranked.sort(compare);
    return ranked.first;
  }

  static int _then(int primary, ExploreTarget a, ExploreTarget b,
      {int Function(ExploreTarget, ExploreTarget)? then}) {
    if (primary != 0) return primary;
    final fallback = then?.call(a, b) ?? 0;
    if (fallback != 0) return fallback;
    // Final tie-break on id: a preview that reshuffles between rebuilds is a
    // preview nobody can plan from.
    return a.sectorId.compareTo(b.sectorId);
  }

  /// The next [limit] arrivals the autopilot would make, for the preview.
  ///
  /// Simulates the chart growing, because a plan computed against the current
  /// knowledge would list the same nearest sector every time.
  static List<ExploreTarget> preview({
    required List<Sector> sectors,
    required Map<int, SectorKnowledge> knowledge,
    required int currentSectorId,
    required ExplorePolicy policy,
    int limit = 20,
    Set<int> avoidSectors = const {},
    int? nowTick,
  }) {
    final out = <ExploreTarget>[];
    final extra = <int>{};
    var from = currentSectorId;
    for (var i = 0; i < limit; i++) {
      final next = nextTarget(
        sectors: sectors,
        knowledge: knowledge,
        currentSectorId: from,
        policy: policy,
        extraVisited: extra,
        avoidSectors: avoidSectors,
        nowTick: nowTick,
      );
      if (next == null) break;
      out.add(next);
      extra.add(next.sectorId);
      from = next.sectorId;
    }
    return out;
  }

  /// Homeworlds the pilot has actually found.
  ///
  /// Gated on `visited` from the pilot log, and homeworlds only: a faction
  /// port is not a reason to avoid a sector (it is a place to trade), and a
  /// deployed drone screen has to be *discovered* before it can be avoided.
  /// The computer knowing where everything is must not become the player
  /// knowing it.
  static Set<int> knownHomeworlds({
    required List<Sector> sectors,
    required Map<int, SectorKnowledge> knowledge,
  }) {
    final out = <int>{};
    for (final sector in sectors) {
      final known = knowledge[sector.id];
      if (known == null || !known.visited) continue;
      if (sector.planets.any((planet) => planet.isHomeworld)) {
        out.add(sector.id);
      }
    }
    return out;
  }

  /// True when the autopilot should break off to refuel.
  ///
  /// Requires a tank below the threshold, an emporium chosen, headroom to
  /// buy, and credits to pay for it: a refuel trip that can buy nothing is a
  /// detour that ends in the same stop.
  static bool shouldRefuel({
    required Player player,
    required ExploreRules rules,
  }) {
    if (!rules.autoRefuel || rules.refuelEmporiumId == null) return false;
    if (player.maxEnergy <= 0 || player.energy >= player.maxEnergy) {
      return false;
    }
    if (player.credits < EnergyService.refuelCreditsPerUnit) return false;
    return player.energy * 100 <= player.maxEnergy * rules.refuelBelowPercent;
  }

  /// Decides what to do when a hostile is engaged, without moving the ship.
  ///
  /// Pure so the shell only has to execute the move and end the run.
  /// [previousSectorId] is where Retreat goes back to;
  /// [ExploreRules.relocationSectorId] is where Relocate goes.
  static EngagementPlan planEngagement({
    required ExploreRules rules,
    required int currentSectorId,
    required int? previousSectorId,
  }) {
    switch (rules.engageResponse) {
      case EngageResponse.stop:
        return const EngagementPlan(
          reason: ExploreStopReason(
              ExploreStop.hostile, 'Hostile pilot in the sector'),
        );
      case EngageResponse.retreat:
        if (previousSectorId == null || previousSectorId == currentSectorId) {
          return const EngagementPlan(
            reason: ExploreStopReason(ExploreStop.hostile,
                'Hostile engaged, and there is no sector to retreat to'),
          );
        }
        return EngagementPlan(
          reason: ExploreStopReason(ExploreStop.hostile,
              'Retreated from Sector #$currentSectorId to Sector #$previousSectorId'),
          destinationSectorId: previousSectorId,
        );
      case EngageResponse.relocate:
        final destination = rules.relocationSectorId;
        if (destination == null) {
          return const EngagementPlan(
            reason: ExploreStopReason(ExploreStop.hostile,
                'Hostile engaged, and no fallback sector is set'),
          );
        }
        if (destination == currentSectorId) {
          return EngagementPlan(
            reason: ExploreStopReason(ExploreStop.hostile,
                'Hostile engaged - already at fallback Sector #$destination'),
          );
        }
        return EngagementPlan(
          reason: ExploreStopReason(ExploreStop.hostile,
              'Hostile engaged - moved to Sector #$destination'),
          destinationSectorId: destination,
        );
    }
  }

  /// Visited sectors whose intel is stale or was never snapshotted.
  ///
  /// The fallback when the frontier is empty: revisiting refreshes the
  /// snapshot, so a run still has a purpose in a fully charted galaxy. Each
  /// visit removes its own target, so this terminates.
  static Set<int> refreshTargets({
    required Map<int, SectorKnowledge> knowledge,
    required int currentSectorId,
    required int nowTick,
  }) {
    return {
      for (final k in knowledge.values)
        if (k.visited &&
            k.sectorId != currentSectorId &&
            (k.lastSeenTick == null ||
                k.freshnessAt(nowTick) == IntelFreshness.stale))
          k.sectorId,
    };
  }

  /// The first stop rule a run has tripped, or null to continue.
  ///
  /// Ordered by how much it matters: a hostile on you outranks a hull floor,
  /// which outranks running out of energy, which outranks a quota.
  static ExploreStopReason? stopReason({
    required Player player,
    required ExploreRules rules,
    required int steps,
    bool hostileInSector = false,
  }) {
    if (rules.stopOnHostile && hostileInSector) {
      return const ExploreStopReason(
          ExploreStop.hostile, 'Hostile pilot in the sector');
    }
    final hullPercent =
        player.maxHull <= 0 ? 0 : (player.hull * 100 / player.maxHull).round();
    if (hullPercent <= rules.hullFloorPercent) {
      return ExploreStopReason(
          ExploreStop.hull, 'Hull at $hullPercent% - repair before exploring');
    }
    final shieldPercent = player.maxShields <= 0
        ? 0
        : (player.shields * 100 / player.maxShields).round();
    if (shieldPercent <= rules.shieldFloorPercent) {
      return ExploreStopReason(ExploreStop.shields,
          'Shields at $shieldPercent% - let them regenerate');
    }
    if (player.energy <= rules.energyFloor) {
      return ExploreStopReason(ExploreStop.energy,
          'Energy at ${player.energy} - refuel before exploring');
    }
    if (rules.stopWhenCargoFull &&
        !rules.autoTrade &&
        player.cargoUsed >= player.maxCargo) {
      return const ExploreStopReason(
          ExploreStop.cargoFull, 'Cargo hold is full');
    }
    final target = rules.creditsTarget;
    if (target != null && player.credits >= target) {
      return ExploreStopReason(ExploreStop.creditsTarget,
          'Reached ${player.credits} credits (target $target)');
    }
    if (rules.maxSteps > 0 && steps >= rules.maxSteps) {
      return ExploreStopReason(
          ExploreStop.maxSteps, 'Completed $steps sectors');
    }
    return null;
  }

  /// Builds the summary for a run from the two endpoints and the chart.
  ///
  /// Everything is a delta or a set difference: a stop rule that only reads
  /// the current value cannot report what the run cost, and a counter that
  /// increments per step cannot survive a revisit.
  static ExploreSummary summarise({
    required Player start,
    required Player now,
    required int startSectorId,
    required Set<int> visitedAtStart,
    required Set<int> visitedNow,
    required List<Sector> sectors,
    ExploreStopReason? stop,
  }) {
    final byId = {for (final s in sectors) s.id: s};
    final charted = visitedNow.difference(visitedAtStart);
    final ports = <int>{};
    final hazards = <int>{};
    final homeworlds = <int>{};
    final emporiums = <int>{};
    final droneScreens = <int>{};
    var worlds = 0;
    for (final id in charted) {
      final sector = byId[id];
      if (sector == null) continue;
      if (sector.hasPort) ports.add(id);
      if (sector.navHaz || sector.anomaly != null || sector.hasDroneScreen) {
        hazards.add(id);
      }
      if (sector.planets.any((planet) => planet.isHomeworld)) {
        homeworlds.add(id);
      }
      if (sector.port?.isHardwareEmporium == true) emporiums.add(id);
      if (sector.hasDroneScreen) droneScreens.add(id);
      worlds += sector.livingPlanets.length;
    }
    return ExploreSummary(
      startSectorId: startSectorId,
      currentSectorId: now.currentSectorId,
      startCredits: start.credits,
      startHull: start.hull,
      startEnergy: start.energy,
      creditsNow: now.credits,
      hullNow: now.hull,
      energyNow: now.energy,
      charted: charted,
      portsFound: ports,
      hazardsFound: hazards,
      homeworldsFound: homeworlds,
      emporiumsFound: emporiums,
      droneScreensFound: droneScreens,
      worldsFound: worlds,
      stop: stop,
    );
  }
}
