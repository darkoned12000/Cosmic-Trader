import 'package:flutter_test/flutter_test.dart';
import 'package:cosmic_trader/data/models/faction.dart';
import 'package:cosmic_trader/data/models/port.dart';
import 'package:cosmic_trader/data/models/sector.dart';
import 'package:cosmic_trader/data/models/sector_knowledge.dart';
import 'package:cosmic_trader/widgets/galaxy_map/galaxy_map_extras.dart';

Sector _sector({int id = 4, Port? port, bool navHaz = false}) => Sector(
      id: id,
      name: 'Sector $id',
      x: 0,
      y: 0,
      warpRoutes: const [1],
      hasPort: port != null,
      port: port,
      navHaz: navHaz,
    );

Port _port({String? owner}) => Port(
      name: 'Stardock',
      portClass: PortClass.federal,
      buyPrices: const {'minerals': 40.0},
      sellPrices: const {'industrial': 220.0},
      owner: owner,
      ownerFaction: owner == null ? null : FactionClass.duran,
    );

SectorKnowledge _visited(Sector sector) => SectorKnowledge.unknown(sector.id)
  ..visit(tick: 1)
  ..captureIntel(sector, tick: 1, fedSpaceEnd: 9);

void main() {
  group('Galaxy filters obey fog of war', () {
    test('a port filter cannot reveal an unvisited port', () {
      final sector = _sector(port: _port());
      expect(galaxyFilterMatches(GalaxyFilter.port, sector, null), isFalse);
    });

    test('a visited port matches', () {
      final sector = _sector(port: _port());
      expect(galaxyFilterMatches(GalaxyFilter.port, sector, _visited(sector)),
          isTrue);
    });

    test('intel wins when the live sector no longer has a port', () {
      final seen = _sector(port: _port());
      final now = _sector(id: 4); // port gone
      expect(
          galaxyFilterMatches(GalaxyFilter.port, now, _visited(seen)), isTrue);
    });

    test('hazards require a visit too', () {
      final sector = _sector(navHaz: true);
      expect(galaxyFilterMatches(GalaxyFilter.hazard, sector, null), isFalse);
      expect(galaxyFilterMatches(GalaxyFilter.hazard, sector, _visited(sector)),
          isTrue);
    });

    test('owned port requires a visit', () {
      final sector = _sector(port: _port(owner: 'Guild'));
      expect(
          galaxyFilterMatches(GalaxyFilter.ownedPort, sector, null), isFalse);
      expect(
          galaxyFilterMatches(GalaxyFilter.ownedPort, sector, _visited(sector)),
          isTrue);
    });

    test('unexplored is the absence of a visit', () {
      final sector = _sector();
      expect(
          galaxyFilterMatches(GalaxyFilter.unexplored, sector, null), isTrue);
      expect(
          galaxyFilterMatches(
              GalaxyFilter.unexplored, sector, _visited(sector)),
          isFalse);
    });

    test('bookmark and mission read the log', () {
      final sector = _sector();
      final k = _visited(sector)
        ..bookmarked = true
        ..tags.add(SectorTag.mission);
      expect(galaxyFilterMatches(GalaxyFilter.bookmarked, sector, k), isTrue);
      expect(galaxyFilterMatches(GalaxyFilter.mission, sector, k), isTrue);
      expect(galaxyFilterMatches(GalaxyFilter.mission, sector, null), isFalse);
    });
  });
}
