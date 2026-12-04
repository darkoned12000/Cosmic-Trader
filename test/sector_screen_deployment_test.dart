import 'package:cosmic_trader/data/models/faction.dart';
import 'package:cosmic_trader/data/models/npc_ship.dart';
import 'package:cosmic_trader/data/models/planet.dart';
import 'package:cosmic_trader/data/models/port.dart';
import 'package:cosmic_trader/data/models/sector.dart';
import 'package:cosmic_trader/data/models/ship_templates.dart';
import 'package:cosmic_trader/services/sector_screen_deployment.dart';
import 'package:flutter_test/flutter_test.dart';

/// The deploy rule, on the shapes it would meet in a real galaxy.
///
/// **The balancing decisions this file owns**, because they are decisions:
///
/// * screens appear at things the faction owns that matter, close to home;
/// * homeworlds and claimed planets fight (defensive/offensive);
/// * owned ports toll;
/// * a faction fields at most one screen per post and never more than a fixed
///   number of them;
/// * spare fighters are pooled and split, so a post reads as a real garrison
///   without strip-mining the fleet.
void main() {
  Planet world({
    String id = 'w1',
    bool homeworld = false,
    FactionClass? owner,
    FactionClass? homeworldOf,
  }) =>
      Planet(
        id: id,
        name: 'World $id',
        planetType: 'Terran',
        isHomeworld: homeworld,
        homeworldOf: homeworldOf,
        owner: owner,
      );

  Port port({FactionClass? owner}) => Port(
        name: 'Port ${owner?.name ?? 'neutral'}',
        portClass: PortClass.free,
        buyPrices: const {},
        sellPrices: const {},
        ownerFaction: owner,
      );

  /// **The whole fixture lives beyond the safe zone.**
  ///
  /// `NpcAiService.safeZoneEnd` defaults to 10, so a galaxy numbered 1-5 sits
  /// entirely inside the border and the planner returns nothing for every
  /// reason at once. A fixture parked *inside* the rule under test cannot show
  /// that rule working — the only honest reading would be the exception. The
  /// ids are written 1-5 here because that is legible; [at] is where the offset
  /// is applied, once.
  const int idOffset = 20;

  int at(int localId) => localId + idOffset;

  Sector sector({
    required int id,
    List<int> routes = const [],
    List<Planet> planets = const [],
    Port? port,
    int drones = 0,
    FactionClass? owner,
    bool realId = false,
  }) =>
      Sector(
        id: realId ? id : at(id),
        name: 'Sector ${realId ? id : at(id)}',
        x: (realId ? id : at(id)) * 100,
        y: 0,
        warpRoutes: [for (final r in routes) realId ? r : at(r)],
        planets: planets,
        port: port,
        sectorDrones: drones,
        sectorDroneOwner: owner,
      );

  NpcShip pilot(
    FactionClass faction, {
    int atSector = 21,
    int drones = 20000,
  }) =>
      NpcShip.create(
        faction: faction,
        shipDef: ShipDefinition.allShips.firstWhere(
          (s) =>
              s.faction == faction && s.shipClass == ShipClassType.battleship,
          orElse: () => ShipDefinition.allShips.first,
        ),
        currentSectorId: atSector,
        startingCredits: 10000,
        seed: faction.index * 100 + atSector,
      ).copyWith(drones: drones);

  // 1 — 2 — 3, capital on 1. Trader owns everything shown.
  List<Sector> galaxy() => [
        sector(id: 1, routes: [
          2
        ], planets: [
          world(
              id: 'home',
              homeworld: true,
              owner: FactionClass.trader,
              homeworldOf: FactionClass.trader),
        ]),
        sector(id: 2, routes: [1, 3], port: port(owner: FactionClass.trader)),
        sector(id: 3, routes: [
          2
        ], planets: [
          world(id: 'outpost', owner: FactionClass.trader),
        ]),
      ];

  group('what gets screened', () {
    test('homeworld, owned port, claimed planet — the own-and-matters set', () {
      final g = galaxy();
      final posts = SectorScreenDeployment.desirableScreens(
        faction: FactionClass.trader,
        sectors: g,
      );

      final ids = posts.map((p) => p.sectorId).toSet();
      expect(ids, contains(at(1)),
          reason: 'the capital screens its own sector');
      expect(ids, contains(at(2)), reason: 'an owned port tolls its sector');
      expect(ids, contains(at(3)),
          reason: 'a claimed world defends its sector');
      expect(posts.length, 3);
    });

    test('nothing neutral, nothing that is not theirs', () {
      final g = <Sector>[
        sector(id: 1, routes: [
          2,
          4
        ], planets: [
          world(
              id: 'home',
              homeworld: true,
              owner: FactionClass.trader,
              homeworldOf: FactionClass.trader),
        ]),
        sector(id: 2, routes: [1], port: port(owner: FactionClass.pirate)),
        sector(id: 4, routes: [
          1
        ], planets: [
          world(id: 'rival', owner: FactionClass.pirate),
        ]),
      ];
      final posts = SectorScreenDeployment.desirableScreens(
        faction: FactionClass.trader,
        sectors: g,
      );
      expect(posts.map((p) => p.sectorId), [at(1)],
          reason: 'only the homeworld screens — the rest belongs to a rival');
    });

    test('out of reach means out of the net', () {
      // Capital on 1, a claimed world four hops out. Two hops is the ring.
      final g = <Sector>[
        sector(id: 1, routes: [
          2
        ], planets: [
          world(
              id: 'home',
              homeworld: true,
              owner: FactionClass.trader,
              homeworldOf: FactionClass.trader),
        ]),
        sector(id: 2, routes: [1, 3]),
        sector(id: 3, routes: [2, 4]),
        sector(id: 4, routes: [3, 5]),
        sector(id: 5, routes: [
          4
        ], planets: [
          world(id: 'far', owner: FactionClass.trader),
        ]),
      ];
      final posts = SectorScreenDeployment.desirableScreens(
        faction: FactionClass.trader,
        sectors: g,
      );
      expect(posts.map((p) => p.sectorId), [at(1)],
          reason: 'the far world is real but four hops from home, and the '
              'border is two');
    });

    test('a lost capital keeps the border but loses the capital post', () {
      final g = galaxy();
      // The capital is captured by pirates.
      g[0].planets[0].owner = FactionClass.pirate;
      final posts = SectorScreenDeployment.desirableScreens(
        faction: FactionClass.trader,
        sectors: g,
      );
      expect(posts.map((p) => p.sectorId), unorderedEquals([at(2), at(3)]),
          reason: 'the worlds remain theirs and still need defending; only the '
              'lost capital\u2019s own post is gone. An exile does not get a '
              'zero-radius border — its claims do not turn neutral the same '
              'tick the yards run cold.');
    });

    test('homeworlds and planets fight; ports toll', () {
      final g = galaxy();
      final posts = SectorScreenDeployment.desirableScreens(
        faction: FactionClass.trader,
        sectors: g,
      );
      final byId = {for (final p in posts) p.sectorId: p};
      expect(byId[at(1)]!.stance, DroneStance.defensive);
      expect(
          byId[at(3)]!.stance == DroneStance.defensive ||
              byId[at(3)]!.stance == DroneStance.offensive,
          isTrue,
          reason: 'a claimed world fields teeth, not a toll booth');
      expect(byId[at(2)]!.stance, DroneStance.toll,
          reason: 'an owned port taxes passage rather than shooting it');
    });

    test('nothing inside the safe zone, whatever the faction owns', () {
      // **The same three post types as [galaxy] — capital, owned port, claimed
      // world — with every id dropped inside the border.** Identical inputs,
      // opposite answer, so this cannot pass because the fixture failed to
      // produce a post in the first place. `galaxy()` is the proof of that: it
      // is the same three shapes at [at] ids and yields three posts.
      final inside = <Sector>[
        sector(
            id: 1,
            routes: [2],
            realId: true,
            planets: [
              world(
                  id: 'home',
                  homeworld: true,
                  owner: FactionClass.trader,
                  homeworldOf: FactionClass.trader),
            ]),
        sector(
            id: 2,
            routes: [1, 3],
            realId: true,
            port: port(owner: FactionClass.trader)),
        sector(
            id: 3,
            routes: [2],
            realId: true,
            planets: [
              world(id: 'outpost', owner: FactionClass.trader),
            ]),
      ];

      expect(
        SectorScreenDeployment.desirableScreens(
          faction: FactionClass.trader,
          sectors: inside,
        ),
        isEmpty,
        reason: 'a capital, a toll booth and a garrison are all war crimes '
            'inside the Federation border, and a capital is not a special case',
      );
    });

    test('the safe zone is a boundary, not a wall', () {
      // Two owned ports, one on each side of the line, plus a capital out
      // beyond it so the border is not also the edge of the map. A filter that
      // keyed off list position or off "the first few sectors" would pass the
      // test above and fail this one, because here the sector *inside* the
      // border is the second one in the list.
      final straddling = <Sector>[
        sector(
            id: 8,
            realId: true,
            routes: [11],
            port: port(owner: FactionClass.trader)),
        sector(
            id: 11,
            realId: true,
            routes: [1, 8],
            port: port(owner: FactionClass.trader)),
        sector(
            id: 1,
            routes: [11],
            planets: [
              world(
                  id: 'home',
                  homeworld: true,
                  owner: FactionClass.trader,
                  homeworldOf: FactionClass.trader),
            ],
            realId: true),
      ];
      // Real ids, so the reach ring is walked by hand: 21 -> 11 -> 8.
      final posts = SectorScreenDeployment.desirableScreens(
        faction: FactionClass.trader,
        sectors: straddling,
      );
      final ids = posts.map((p) => p.sectorId).toSet();
      expect(ids, contains(11),
          reason: 'one sector past the border is out, so the border must be a '
              'comparison on the id rather than an assumption about position');
      expect(ids, isNot(contains(8)),
          reason: 'precondition for the above to mean anything: 8 is inside a '
              'border that ends at 10, and it is reachable in one hop');
    });
  });

  group('who mans it, and with how many', () {
    test('spare fighters are split across posts, never the whole hold', () {
      final g = galaxy();
      final pilots = [pilot(FactionClass.trader, drones: 40000)];
      final plan = SectorScreenDeployment.plan(
        faction: FactionClass.trader,
        sectors: g,
        npcs: pilots,
      );

      expect(plan, isNotEmpty);
      for (final d in plan) {
        expect(d.count, greaterThan(0));
        expect(d.count, lessThanOrEqualTo(20000),
            reason: 'half the hold, so the fleet still has escorts');
      }
      final total = plan.fold<int>(0, (sum, d) => sum + d.count);
      expect(total, lessThanOrEqualTo(20000),
          reason: 'the pool is halved once, then split — never both');
    });

    test('a post is not re-laid every tick', () {
      final g = galaxy();
      g[0]
        ..sectorDrones = 5000
        ..sectorDroneOwner = FactionClass.trader
        ..droneStance = DroneStance.defensive;
      final plan = SectorScreenDeployment.plan(
        faction: FactionClass.trader,
        sectors: g,
        npcs: [pilot(FactionClass.trader)],
      );

      expect(plan.where((d) => d.sector.id == at(1)), isEmpty,
          reason: 'already screened, so leave it — re-deploying would spend '
              'the pool again for the same border');
      expect(plan.where((d) => d.sector.id == at(2)).length, 1,
          reason: 'the port is not yet screened, so it gets its toll');
    });

    test('an empty roster screens nothing, loudly', () {
      final plan = SectorScreenDeployment.plan(
        faction: FactionClass.trader,
        sectors: galaxy(),
        npcs: const [],
      );
      expect(plan, isEmpty);
    });

    test('deploy moves the drones into the sector, off the ship', () {
      final g = galaxy();
      final pilots = [pilot(FactionClass.trader, drones: 40000)];
      final plan = SectorScreenDeployment.plan(
        faction: FactionClass.trader,
        sectors: g,
        npcs: pilots,
      );

      for (final d in plan) {
        SectorScreenDeployment.deploy(d, pilots);
      }

      for (final d in plan) {
        expect(d.sector.sectorDrones, d.count);
        expect(d.sector.sectorDroneOwner, FactionClass.trader);
        expect(d.sector.droneStance, d.stance);
      }
      final aboard = pilots.first.drones;
      expect(aboard, lessThan(40000),
          reason: 'the sector is holding them now, not the ship');
    });
  });
}
