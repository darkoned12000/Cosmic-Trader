import 'package:flutter_test/flutter_test.dart';
import 'package:cosmic_trader/data/models/faction.dart';
import 'package:cosmic_trader/data/models/player.dart';
import 'package:cosmic_trader/data/models/port.dart';
import 'package:cosmic_trader/data/models/sector.dart';
import 'package:cosmic_trader/data/models/sector_knowledge.dart';
import 'package:cosmic_trader/services/navigation_intel.dart';

Port _port({
  required String name,
  PortClass portClass = PortClass.federal,
  String? owner,
  bool emporium = false,
}) =>
    Port(
      name: name,
      portClass: emporium ? PortClass.hardwareEmporium : portClass,
      buyPrices: const {'minerals': 40.0},
      sellPrices: const {'industrial': 220.0},
      defenseLevel: 2,
      owner: owner,
      ownerFaction: owner == null ? null : FactionClass.duran,
    );

Sector _sector(
  int id,
  List<int> warps, {
  String? name,
  bool navHaz = false,
  int pirates = 0,
  Port? port,
}) =>
    Sector(
      id: id,
      name: name ?? 'Sector $id',
      x: id * 10.0,
      y: 0,
      warpRoutes: warps,
      navHaz: navHaz,
      pirateCount: pirates,
      hasPort: port != null,
      port: port,
    );

Player _player() => Player(
      name: 'Tester',
      currentSectorId: 3,
      hull: 100,
      maxHull: 100,
      shields: 50,
      maxShields: 50,
      cargoUsed: 0,
      maxCargo: 100,
      cargoSize: 5,
      credits: 1000,
      researchPoints: 0,
    );

SectorKnowledge _visited(Sector sector, {int tick = 10}) =>
    SectorKnowledge.unknown(sector.id)
      ..visit(tick: tick)
      ..captureIntel(sector, tick: tick, fedSpaceEnd: 2);

void main() {
  late List<Sector> sectors;
  late Map<int, SectorKnowledge> knowledge;

  setUp(() {
    final port2 = _port(name: 'Orion Depot');
    final port4 = _port(
        name: 'Guild Hub',
        portClass: PortClass.independent,
        owner: 'Guild Master');
    final port5 = _port(name: 'Forge Works', emporium: true);

    sectors = [
      _sector(1, [2, 5], name: 'Terra Prime'),
      _sector(2, [1, 3], name: 'Beta', port: port2),
      _sector(3, [2, 4], name: 'Gamma'),
      _sector(4, [3, 6], name: 'Delta', navHaz: true, pirates: 2, port: port4),
      _sector(5, [1], name: 'Epsilon', port: port5),
      _sector(6, [4], name: 'Zeta'),
    ];

    knowledge = {
      1: _visited(sectors[0]),
      2: _visited(sectors[1]),
      3: _visited(sectors[2]),
      4: _visited(sectors[3]),
      5: _visited(sectors[4]),
    };
  });

  NavigationIntel nav({int fedSpaceEnd = 2}) => NavigationIntel(
        sectors: sectors,
        knowledge: knowledge,
        currentSectorId: 3,
        fedSpaceEnd: fedSpaceEnd,
      );

  group('distances and routes', () {
    test('hop counts come from the warp graph', () {
      final n = nav();
      expect(n.hopsTo(3), 0);
      expect(n.hopsTo(2), 1);
      expect(n.hopsTo(1), 2);
      expect(n.hopsTo(5), 3);
      expect(n.hopsTo(6), 2);
    });

    test('a route is ordered, priced and warned about', () {
      final n = nav();
      final route = n.routeTo(6, _player());
      expect(route.isReachable, isTrue);
      expect(route.path, [3, 4, 6]);
      expect(route.hops, 2);
      expect(route.energyCost, greaterThan(0));
      expect(route.warnings.map((w) => w.message),
          containsAll(['Nav hazard', 'Pirates reported', 'Uncharted']));
      expect(route.crossesUncharted, isTrue);
    });

    test('a clean route says so', () {
      final n = nav();
      final route = n.routeTo(2, _player());
      expect(route.path, [3, 2]);
      expect(route.warnings, isEmpty);
      expect(route.crossesUncharted, isFalse);
    });

    test('the current sector has no route to itself', () {
      final n = nav();
      final route = n.routeTo(3, _player());
      expect(route.isReachable, isFalse);
      expect(route.hops, 0);
    });
  });

  group('nearest known', () {
    test('port: the closest visited one', () {
      expect(nav().nearest(NearestKind.port), 2);
    });

    test('hardware emporium', () {
      expect(nav().nearest(NearestKind.hardwareEmporium), 5);
    });

    test('unvisited sector', () {
      // 6 is two hops, 3 is zero but is where we are.
      expect(nav().nearest(NearestKind.unvisited), 6);
    });

    test('owned port', () {
      expect(nav().nearest(NearestKind.ownedPort), 4);
    });

    test('safe zone is FedSpace and can be inside it', () {
      expect(nav().nearest(NearestKind.safeZone), 2);
    });

    test('an empty galaxy answers none', () {
      final n = NavigationIntel(
        sectors: const [],
        knowledge: const {},
        currentSectorId: 1,
        fedSpaceEnd: 9,
      );
      expect(n.nearest(NearestKind.port), isNull);
      expect(n.nearest(NearestKind.unvisited), isNull);
    });
  });

  group('search obeys fog of war', () {
    test('an unvisited name is not findable', () {
      final n = nav();
      expect(n.search('Zeta'), isEmpty);
    });

    test('discovered is not visited: the id is known, the name is not', () {
      knowledge[6] = SectorKnowledge.unknown(6)..discover();
      final n = nav();
      expect(n.search('Zeta'), isEmpty);
      final byId = n.search('6');
      expect(byId.map((h) => h.sector.id), contains(6));
      expect(byId.firstWhere((h) => h.sector.id == 6).reason, 'Sector ID');
    });

    test('a visited name is', () {
      final n = nav();
      final hits = n.search('Beta');
      expect(hits, isNotEmpty);
      expect(hits.first.sector.id, 2);
      expect(hits.first.reason, 'Name');
    });

    test('a sector id is always findable', () {
      final hits = nav().search('6');
      expect(hits.map((h) => h.sector.id), contains(6));
    });

    test('port name, owner and hazard come from what was seen', () {
      final n = nav();
      expect(n.search('Orion').first.sector.id, 2);
      expect(n.search('Guild Master').first.sector.id, 4);
      expect(n.search('hazard').first.sector.id, 4);
    });

    test('notes and tags are searchable', () {
      knowledge[4]!.notes = 'danger, pirates';
      knowledge[4]!.tags.add(SectorTag.danger);
      final n = nav();
      expect(n.search('pirates').first.sector.id, 4);
      expect(n.search('danger').first.sector.id, 4);
    });

    test('the tag filter is an AND', () {
      knowledge[4]!.tags.addAll({SectorTag.danger, SectorTag.mission});
      knowledge[2]!.tags.add(SectorTag.danger);
      final n = nav();
      expect(n.search('', tags: {SectorTag.danger}).map((h) => h.sector.id),
          containsAll([2, 4]));
      expect(
          n.search('', tags: {SectorTag.danger, SectorTag.mission}).map(
              (h) => h.sector.id),
          [4]);
    });

    test('empty query and tags returns nothing', () {
      expect(nav().search(''), isEmpty);
    });
  });

  group('overview', () {
    test('counts only what is known', () {
      final n = nav();
      expect(n.totalSectors, 6);
      expect(n.knownSectors, 5);
      expect(n.visitedSectors, 5);
      expect(n.exploredFraction, closeTo(5 / 6, 1e-9));
    });

    test('recent jumps are most recent first', () {
      knowledge[3]!.lastVisited = DateTime.utc(2025, 11, 1);
      knowledge[1]!.lastVisited = DateTime.utc(2025, 12, 1);
      knowledge[5]!.lastVisited = DateTime.utc(2025, 12, 2);
      knowledge[2]!.lastVisited = DateTime.utc(2026, 1, 2);
      knowledge[4]!.lastVisited = DateTime.utc(2026, 1, 3);
      final rows = nav().recentJumps();
      expect(rows.first.sectorId, 4);
      expect(rows[1].sectorId, 2);
    });
  });
}
