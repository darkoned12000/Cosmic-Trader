import 'package:flutter_test/flutter_test.dart';
import 'package:cosmic_trader/data/models/player.dart';
import 'package:cosmic_trader/data/models/planet.dart';
import 'package:cosmic_trader/data/models/port.dart';
import 'package:cosmic_trader/data/models/sector.dart';
import 'package:cosmic_trader/data/models/sector_knowledge.dart';
import 'package:cosmic_trader/data/models/faction.dart';
import 'package:cosmic_trader/services/explore_service.dart';

Sector _sector(int id, List<int> warps, {Port? port, bool navHaz = false}) =>
    Sector(
      id: id,
      name: 'S$id',
      x: id.toDouble(),
      y: 0,
      warpRoutes: warps,
      hasPort: port != null,
      port: port,
      navHaz: navHaz,
    );

Port _port() => const Port(
      name: 'Port',
      portClass: PortClass.free,
      buyPrices: {'ore': 20},
      sellPrices: {'minerals': 10},
    );

SectorKnowledge _visited(int id) => SectorKnowledge.unknown(id)..visit(tick: 1);

Player _player({
  int sector = 1,
  int energy = 500,
  int hull = 100,
  int shields = 50,
  int credits = 1000,
  int cargoUsed = 0,
  int maxCargo = 50,
}) =>
    Player(
      name: 'Tester',
      currentSectorId: sector,
      hull: hull,
      maxHull: 100,
      shields: shields,
      maxShields: 50,
      cargoUsed: cargoUsed,
      maxCargo: maxCargo,
      cargoSize: 5,
      credits: credits,
      researchPoints: 0,
      energy: energy,
      maxEnergy: 500,
    );

void main() {
  group('frontier', () {
    test('is one ring beyond the chart', () {
      final sectors = [
        _sector(1, [2]),
        _sector(2, [1, 3]),
        _sector(3, [2, 4]),
        _sector(4, [3]),
      ];
      expect(ExploreService.frontier(sectors: sectors, visited: {1, 2}), {3});
    });

    test('is empty when everything is visited', () {
      final sectors = [
        _sector(1, [2]),
        _sector(2, [1])
      ];
      expect(
          ExploreService.frontier(sectors: sectors, visited: {1, 2}), isEmpty);
    });
  });

  group('nextTarget', () {
    final sectors = [
      _sector(1, [2, 5]),
      _sector(2, [1, 3]),
      _sector(3, [2, 4]),
      _sector(4, [3]),
      _sector(5, [1, 6]),
      _sector(6, [5]),
    ];
    final knowledge = <int, SectorKnowledge>{1: _visited(1)};

    test('coverage takes the nearest unexplored', () {
      final target = ExploreService.nextTarget(
        sectors: sectors,
        knowledge: knowledge,
        currentSectorId: 1,
        policy: ExplorePolicy.coverage,
      )!;
      expect(target.sectorId, 2);
      expect(target.hops, 1);
    });

    test('returns null when nothing is left', () {
      final all = {for (final s in sectors) s.id: _visited(s.id)};
      expect(
        ExploreService.nextTarget(
          sectors: sectors,
          knowledge: all,
          currentSectorId: 1,
          policy: ExplorePolicy.coverage,
        ),
        isNull,
      );
    });

    test('safest prefers the candidate with fewer unknowns around it', () {
      // 2 fans out into three more unknowns; 5 opens only 6.
      final fan = [
        _sector(1, [2, 5]),
        _sector(2, [1, 3, 7, 8, 9]),
        _sector(3, [2, 4]),
        _sector(4, [3]),
        _sector(5, [1, 6]),
        _sector(6, [5]),
        _sector(7, [2]),
        _sector(8, [2]),
        _sector(9, [2]),
      ];
      final target = ExploreService.nextTarget(
        sectors: fan,
        knowledge: knowledge,
        currentSectorId: 1,
        policy: ExplorePolicy.safest,
      )!;
      expect(target.sectorId, 5,
          reason: '2 opens four new sectors, 5 only one');
    });

    test('profit prefers the candidate next to a known port', () {
      // 6 is adjacent to 7, a port the pilot has charted; 2 is not.
      final withPort = [
        _sector(1, [2, 5]),
        _sector(2, [1, 3]),
        _sector(3, [2]),
        _sector(5, [1, 6]),
        _sector(6, [5, 7]),
        _sector(7, [5, 6], port: _port()),
      ];
      final known = {
        1: _visited(1),
        5: _visited(5),
        7: SectorKnowledge.unknown(7)
          ..visit(tick: 1)
          ..scan(withPort[5], tick: 1, fedSpaceEnd: 9),
      };
      final target = ExploreService.nextTarget(
        sectors: withPort,
        knowledge: known,
        currentSectorId: 1,
        policy: ExplorePolicy.profit,
      )!;
      expect(target.sectorId, 6);
    });

    test('avoid hazards skips a candidate next to a known hazard', () {
      final hazardous = [
        _sector(1, [2, 5]),
        _sector(2, [1, 9]),
        _sector(5, [1]),
        _sector(9, [2], navHaz: true),
      ];
      final known = {
        1: _visited(1),
        9: SectorKnowledge.unknown(9)
          ..visit(tick: 1)
          ..scan(hazardous[3], tick: 1, fedSpaceEnd: 9),
      };
      final target = ExploreService.nextTarget(
        sectors: hazardous,
        knowledge: known,
        currentSectorId: 1,
        policy: ExplorePolicy.avoidHazards,
      )!;
      expect(target.sectorId, 5);
    });

    test('never plans a course into a disconnected region', () {
      // The pilot has visited both islands but stands on the first.
      final islands = [
        _sector(1, [2]),
        _sector(2, [1]),
        _sector(10, [11]),
        _sector(11, [10]),
      ];
      final target = ExploreService.nextTarget(
        sectors: islands,
        knowledge: {1: _visited(1), 10: _visited(10)},
        currentSectorId: 1,
        policy: ExplorePolicy.coverage,
      )!;
      expect(target.sectorId, 2,
          reason: '11 is frontier, but there is no route from 1');
    });

    test('an avoided sector is never chosen', () {
      final target = ExploreService.nextTarget(
        sectors: sectors,
        knowledge: knowledge,
        currentSectorId: 1,
        policy: ExplorePolicy.coverage,
        avoidSectors: {2},
      )!;
      expect(target.sectorId, 5);
    });

    test('a target only reachable through avoided space is skipped', () {
      // 1 - 2 - 3, and 2 is to be avoided: 3 is frontier but unreachable
      // without crossing it.
      final line = [
        _sector(1, [2]),
        _sector(2, [1, 3]),
        _sector(3, [2])
      ];
      final target = ExploreService.nextTarget(
        sectors: line,
        knowledge: {1: _visited(1)},
        currentSectorId: 1,
        policy: ExplorePolicy.coverage,
        avoidSectors: {2},
      );
      expect(target, isNull);
    });

    test('the preview honours the avoid list too', () {
      final plan = ExploreService.preview(
        sectors: sectors,
        knowledge: knowledge,
        currentSectorId: 1,
        policy: ExplorePolicy.coverage,
        avoidSectors: {2},
      );
      expect(plan.map((t) => t.sectorId), isNot(contains(2)));
    });

    test('is deterministic on ties', () {
      final star = [
        _sector(1, [2, 3]),
        _sector(2, [1]),
        _sector(3, [1])
      ];
      final first = ExploreService.nextTarget(
        sectors: star,
        knowledge: {1: _visited(1)},
        currentSectorId: 1,
        policy: ExplorePolicy.coverage,
      )!;
      for (var i = 0; i < 5; i++) {
        expect(
            ExploreService.nextTarget(
              sectors: star,
              knowledge: {1: _visited(1)},
              currentSectorId: 1,
              policy: ExplorePolicy.coverage,
            )!
                .sectorId,
            first.sectorId);
      }
    });
  });

  group('knownHomeworlds', () {
    test('only homeworlds, only visited, never a port or a drone screen', () {
      final sectors = [
        _sector(1, [2, 3, 4], port: _port()),
        _sector(2, [1, 3]),
        _sector(3, [1, 4]),
        _sector(4, [1, 3]),
      ];
      // A faction-owned port in 1 (not a homeworld), a homeworld in 3
      // (visited), a homeworld in 4 (never visited), and a drone screen in 2.
      sectors[0].port = Port(
        name: 'Guild',
        portClass: PortClass.independent,
        buyPrices: const {},
        sellPrices: const {},
        ownerFaction: FactionClass.duran,
      );
      sectors[1].sectorDrones = 100;
      sectors[1].sectorDroneOwner = FactionClass.vinari;
      sectors[2].planets = [
        Planet(name: 'Capital', planetType: 'Terran', isHomeworld: true),
      ];
      sectors[3].planets = [
        Planet(name: 'Hidden', planetType: 'Terran', isHomeworld: true),
      ];

      final homeworlds = ExploreService.knownHomeworlds(
        sectors: sectors,
        knowledge: {1: _visited(1), 3: _visited(3)},
      );
      expect(homeworlds, {3},
          reason: 'a port and a drone screen are not homeworlds, and 4 was '
              'never visited');
    });
  });

  group('preview', () {
    test('simulates the chart growing instead of repeating one sector', () {
      final sectors = [
        _sector(1, [2]),
        _sector(2, [1, 3]),
        _sector(3, [2, 4]),
        _sector(4, [3]),
      ];
      final plan = ExploreService.preview(
        sectors: sectors,
        knowledge: {1: _visited(1)},
        currentSectorId: 1,
        policy: ExplorePolicy.coverage,
      );
      expect(plan.map((t) => t.sectorId), [2, 3, 4]);
    });

    test('stops at the limit', () {
      final sectors = [
        for (var id = 1; id <= 10; id++)
          _sector(id, [id - 1, id + 1].where((x) => x >= 1 && x <= 10).toList())
      ];
      final plan = ExploreService.preview(
        sectors: sectors,
        knowledge: {1: _visited(1)},
        currentSectorId: 1,
        policy: ExplorePolicy.coverage,
        limit: 3,
      );
      expect(plan, hasLength(3));
    });
  });

  group('stopReason', () {
    const rules = ExploreRules();

    test('hostile outranks everything', () {
      final reason = ExploreService.stopReason(
        player: _player(energy: 0, hull: 1),
        rules: rules,
        steps: 99,
        hostileInSector: true,
      )!;
      expect(reason.kind, ExploreStop.hostile);
    });

    test('hull, shields and energy each stop', () {
      expect(
          ExploreService.stopReason(
                  player: _player(hull: 20), rules: rules, steps: 0)!
              .kind,
          ExploreStop.hull);
      expect(
          ExploreService.stopReason(
                  player: _player(shields: 1), rules: rules, steps: 0)!
              .kind,
          ExploreStop.shields);
      expect(
          ExploreService.stopReason(
                  player: _player(energy: 10), rules: rules, steps: 0)!
              .kind,
          ExploreStop.energy);
    });

    test('cargo full only stops a non-trading run', () {
      final full = _player(cargoUsed: 50, maxCargo: 50);
      expect(
          ExploreService.stopReason(
                  player: full,
                  rules: const ExploreRules(stopWhenCargoFull: true),
                  steps: 0)
              ?.kind,
          ExploreStop.cargoFull);
      expect(
          ExploreService.stopReason(
              player: full,
              rules:
                  const ExploreRules(stopWhenCargoFull: true, autoTrade: true),
              steps: 0),
          isNull);
    });

    test('credits target and step quota', () {
      expect(
          ExploreService.stopReason(
                  player: _player(credits: 5000),
                  rules: const ExploreRules(creditsTarget: 5000),
                  steps: 0)!
              .kind,
          ExploreStop.creditsTarget);
      expect(
          ExploreService.stopReason(
                  player: _player(),
                  rules: const ExploreRules(maxSteps: 5),
                  steps: 5)!
              .kind,
          ExploreStop.maxSteps);
    });

    test('a healthy pilot keeps going', () {
      expect(
          ExploreService.stopReason(player: _player(), rules: rules, steps: 0),
          isNull);
    });
  });

  group('refuel', () {
    const rules = ExploreRules(
      autoRefuel: true,
      refuelEmporiumId: 4,
      refuelBelowPercent: 30,
    );

    test('triggers below the threshold with an emporium and credits', () {
      expect(
          ExploreService.shouldRefuel(
              player: _player(energy: 100), rules: rules),
          isTrue);
      expect(
          ExploreService.shouldRefuel(
              player: _player(energy: 200), rules: rules),
          isFalse,
          reason: '40% is above the 30% threshold');
    });

    test('does not trigger without an emporium, credits, or headroom', () {
      expect(
          ExploreService.shouldRefuel(
              player: _player(energy: 100),
              rules: rules.copyWith(clearRefuelEmporium: true)),
          isFalse);
      expect(
          ExploreService.shouldRefuel(
              player: _player(energy: 100, credits: 0), rules: rules),
          isFalse);
      expect(
          ExploreService.shouldRefuel(
              player: _player(energy: 500), rules: rules),
          isFalse);
      expect(
          ExploreService.shouldRefuel(
              player: _player(energy: 100),
              rules: rules.copyWith(autoRefuel: false)),
          isFalse);
    });
  });

  group('engagement', () {
    test('stop ends the run where it is', () {
      final plan = ExploreService.planEngagement(
        rules: const ExploreRules(engageResponse: EngageResponse.stop),
        currentSectorId: 2,
        previousSectorId: 1,
      );
      expect(plan.reason.kind, ExploreStop.hostile);
      expect(plan.reason.message, 'Hostile pilot in the sector');
      expect(plan.destinationSectorId, isNull);
    });

    test('retreat goes back to the previous sector', () {
      final plan = ExploreService.planEngagement(
        rules: const ExploreRules(engageResponse: EngageResponse.retreat),
        currentSectorId: 5,
        previousSectorId: 4,
      );
      expect(plan.destinationSectorId, 4);
      expect(plan.reason.message, 'Retreated from Sector #5 to Sector #4');
    });

    test('retreat with no previous sector stops where it is', () {
      final plan = ExploreService.planEngagement(
        rules: const ExploreRules(engageResponse: EngageResponse.retreat),
        currentSectorId: 5,
        previousSectorId: null,
      );
      expect(plan.destinationSectorId, isNull);
      expect(plan.reason.message,
          'Hostile engaged, and there is no sector to retreat to');
    });

    test('retreat does not go back to the same sector', () {
      final plan = ExploreService.planEngagement(
        rules: const ExploreRules(engageResponse: EngageResponse.retreat),
        currentSectorId: 5,
        previousSectorId: 5,
      );
      expect(plan.destinationSectorId, isNull);
      expect(plan.reason.message,
          'Hostile engaged, and there is no sector to retreat to');
    });

    test('relocate moves to the configured fallback', () {
      final plan = ExploreService.planEngagement(
        rules: const ExploreRules(
            engageResponse: EngageResponse.relocate, relocationSectorId: 9),
        currentSectorId: 5,
        previousSectorId: 4,
      );
      expect(plan.destinationSectorId, 9);
      expect(plan.reason.message, 'Hostile engaged - moved to Sector #9');
    });

    test('relocate without a fallback stops where it is', () {
      final plan = ExploreService.planEngagement(
        rules: const ExploreRules(engageResponse: EngageResponse.relocate),
        currentSectorId: 5,
        previousSectorId: 4,
      );
      expect(plan.destinationSectorId, isNull);
      expect(plan.reason.message,
          'Hostile engaged, and no fallback sector is set');
    });

    test('relocate to the sector already occupied stops', () {
      final plan = ExploreService.planEngagement(
        rules: const ExploreRules(
            engageResponse: EngageResponse.relocate, relocationSectorId: 5),
        currentSectorId: 5,
        previousSectorId: 4,
      );
      expect(plan.destinationSectorId, isNull);
      expect(plan.reason.message,
          'Hostile engaged - already at fallback Sector #5');
    });
  });

  group('refresh fallback', () {
    final sectors = [
      _sector(1, [2]),
      _sector(2, [1])
    ];

    test('a fully charted galaxy revisits stale intel', () {
      final stale = SectorKnowledge.unknown(2)
        ..visit(tick: 0)
        ..lastSeenTick = 0;
      final target = ExploreService.nextTarget(
        sectors: sectors,
        knowledge: {1: _visited(1), 2: stale},
        currentSectorId: 1,
        policy: ExplorePolicy.coverage,
        nowTick: 5000,
      );
      expect(target?.sectorId, 2);
    });

    test('fresh intel means there is genuinely nothing to do', () {
      final fresh = SectorKnowledge.unknown(2)
        ..visit(tick: 4990)
        ..lastSeenTick = 4990;
      final target = ExploreService.nextTarget(
        sectors: sectors,
        knowledge: {1: _visited(1), 2: fresh},
        currentSectorId: 1,
        policy: ExplorePolicy.coverage,
        nowTick: 5000,
      );
      expect(target, isNull);
    });
  });

  group('summarise', () {
    test('counts only what the run charted, once', () {
      final sectors = [
        _sector(1, [2]),
        _sector(2, [1, 3], port: _port()),
        _sector(3, [2], navHaz: true),
      ];
      final start = _player(sector: 1, credits: 1000, hull: 100, energy: 500);
      final now = _player(sector: 3, credits: 1200, hull: 80, energy: 420);
      final summary = ExploreService.summarise(
        start: start,
        now: now,
        startSectorId: 1,
        visitedAtStart: {1},
        visitedNow: {1, 2, 3},
        sectors: sectors,
      );
      expect(summary.steps, 2);
      expect(summary.portsFound, {2});
      expect(summary.hazardsFound, {3});
      expect(summary.creditsDelta, 200);
      expect(summary.damageTaken, 20);
      expect(summary.energySpent, 80);
      expect(summary.isRunning, isTrue);
    });

    test('a run that goes nowhere is still a valid summary', () {
      final summary = ExploreService.summarise(
        start: _player(),
        now: _player(),
        startSectorId: 1,
        visitedAtStart: {1},
        visitedNow: {1},
        sectors: [
          _sector(1, [2])
        ],
      );
      expect(summary.steps, 0);
      expect(summary.charted, isEmpty);
      expect(summary.creditsDelta, 0);
    });

    test('withStop records why it ended', () {
      final summary = ExploreService.summarise(
        start: _player(),
        now: _player(),
        startSectorId: 1,
        visitedAtStart: {1},
        visitedNow: {1},
        sectors: [
          _sector(1, [2])
        ],
      ).withStop(const ExploreStopReason(ExploreStop.energy, 'out'));
      expect(summary.isRunning, isFalse);
      expect(summary.stop!.kind, ExploreStop.energy);
      expect(summary.stop!.kind, ExploreStop.energy);
    });
  });
}
