import 'package:flutter_test/flutter_test.dart';
import 'package:cosmic_trader/data/models/faction.dart';
import 'package:cosmic_trader/data/models/port.dart';
import 'package:cosmic_trader/data/models/sector.dart';
import 'package:cosmic_trader/data/models/sector_knowledge.dart';

Sector _sector({
  int id = 12,
  bool navHaz = false,
  String? anomaly,
  int pirates = 0,
  Port? port,
}) {
  final sector = Sector(
    id: id,
    name: 'Sector $id',
    x: 0,
    y: 0,
    warpRoutes: const [1, 2],
    navHaz: navHaz,
    anomaly: anomaly,
    pirateCount: pirates,
    traderCount: 2,
    hasPort: port != null,
    port: port,
  );
  return sector;
}

Port _port({String? owner, bool emporium = false}) => Port(
      name: 'Stardock',
      portClass: emporium ? PortClass.hardwareEmporium : PortClass.federal,
      buyPrices: const {'minerals': 40.0, 'food': 30.0},
      sellPrices: const {'industrial': 220.0},
      defenseLevel: 2,
      owner: owner,
      ownerFaction: owner == null ? null : FactionClass.duran,
    );

void main() {
  group('SectorKnowledge model', () {
    test('unknown sector has nothing and reads as unknown freshness', () {
      final k = SectorKnowledge.unknown(5);
      expect(k.sectorId, 5);
      expect(k.known, isFalse);
      expect(k.hasIntel, isFalse);
      expect(k.freshnessAt(1000), IntelFreshness.unknown);
      expect(k.intelAgeAt(1000), isNull);
    });

    test('visit discovers, counts and stamps both clocks', () {
      final k = SectorKnowledge.unknown(3)
        ..visit(tick: 120)
        ..visit(tick: 130);
      expect(k.discovered, isTrue);
      expect(k.visited, isTrue);
      expect(k.visitCount, 2);
      expect(k.lastVisited, isNotNull);
      expect(k.lastSeenTick, 130);
      expect(k.firstDiscovered, isNotNull);
    });

    test('freshness bands are derived from the tick stamp', () {
      final k = SectorKnowledge.unknown(3)..lastSeenTick = 100;
      expect(k.freshnessAt(100), IntelFreshness.fresh);
      expect(k.freshnessAt(100 + SectorKnowledge.freshWithinTicks),
          IntelFreshness.fresh);
      expect(k.freshnessAt(101 + SectorKnowledge.freshWithinTicks),
          IntelFreshness.recent);
      expect(k.freshnessAt(100 + SectorKnowledge.recentWithinTicks),
          IntelFreshness.recent);
      expect(k.freshnessAt(101 + SectorKnowledge.recentWithinTicks),
          IntelFreshness.stale);
      // A clock that went backwards reads as brand new, never as negative age.
      expect(k.freshnessAt(50), IntelFreshness.fresh);
    });

    test('intel snapshot copies the sector rather than referencing it', () {
      final port = _port(owner: 'Guild Master');
      final sector =
          _sector(navHaz: true, anomaly: 'Storm', pirates: 3, port: port);
      final k = SectorKnowledge.unknown(12)
        ..captureIntel(sector, tick: 10, fedSpaceEnd: 9);

      final intel = k.intel!;
      expect(intel.hasPort, isTrue);
      expect(intel.portName, 'Stardock');
      expect(intel.portDefenseLevel, 2);
      expect(intel.ownedPort, isTrue);
      expect(intel.portOwner, 'Guild Master');
      expect(intel.buyPrices['minerals'], greaterThan(0));
      expect(intel.sellPrices['industrial'], greaterThan(0));
      expect(intel.npcCount, 5);
      expect(intel.pirateCount, 3);
      expect(intel.navHaz, isTrue);
      expect(intel.anomaly, 'Storm');
      expect(intel.hasHazard, isTrue);

      // Later changes to the live sector do not rewrite history.
      sector.navHaz = false;
      expect(k.intel!.navHaz, isTrue);
    });

    test('fed space and emporium are recorded', () {
      final k = SectorKnowledge.unknown(4)
        ..captureIntel(
          _sector(id: 4, port: _port(emporium: true)),
          tick: 1,
          fedSpaceEnd: 9,
        );
      expect(k.intel!.fedSpace, isTrue);
      expect(k.intel!.hardwareEmporium, isTrue);
      expect(k.intel!.ownedPort, isFalse);
    });

    test('scan records the scan tick separately from the visit', () {
      final k = SectorKnowledge.unknown(8)..visit(tick: 20);
      k.scan(_sector(id: 8), tick: 40, fedSpaceEnd: 9);
      expect(k.lastSeenTick, 40);
      expect(k.scannedTick, 40);
      expect(k.visitCount, 1);
    });

    test('JSON round trip preserves records and intel', () {
      final k = SectorKnowledge.unknown(6)
        ..visit(tick: 10)
        ..toggleTagForTest(SectorTag.danger)
        ..toggleTagForTest(SectorTag.mission)
        ..bookmarked = true
        ..notes = 'good pair'
        ..scan(_sector(id: 6, port: _port()), tick: 12, fedSpaceEnd: 9);

      final back = SectorKnowledge.decode(k.encode());
      expect(back.sectorId, 6);
      expect(back.visited, isTrue);
      expect(back.visitCount, 1);
      expect(back.bookmarked, isTrue);
      expect(back.notes, 'good pair');
      expect(back.tags, {SectorTag.danger, SectorTag.mission});
      expect(back.lastSeenTick, 12);
      expect(back.scannedTick, 12);
      expect(back.intel!.portName, 'Stardock');
      expect(back.intel!.buyPrices, k.intel!.buyPrices);
    });

    test('legacy singular tag and missing new fields load', () {
      final back = SectorKnowledge.fromJson({
        'sectorId': 7,
        'discovered': true,
        'bookmarked': true,
        'notes': 'old',
        'tag': 'trade',
        'lastVisited': '2024-01-02T03:04:05.000Z',
      });
      expect(back.tags, {SectorTag.trade});
      expect(back.lastSeenTick, isNull);
      expect(back.freshnessAt(999), IntelFreshness.unknown);
      expect(back.lastVisited, DateTime.utc(2024, 1, 2, 3, 4, 5));
    });

    test('a record without its own id uses the map key', () {
      final back = SectorKnowledge.fromJson({'visited': true}, fallbackId: 42);
      expect(back.sectorId, 42);
    });

    test('unknown tag names are dropped, not fatal', () {
      final back = SectorKnowledge.fromJson({
        'sectorId': 1,
        'tags': ['trade', 'not-a-tag', null],
      });
      expect(back.tags, {SectorTag.trade});
    });
  });
}

/// Small convenience for the test above; production code toggles through the
/// service so it can notify and persist.
extension on SectorKnowledge {
  void toggleTagForTest(SectorTag tag) {
    if (!tags.remove(tag)) tags.add(tag);
  }
}
