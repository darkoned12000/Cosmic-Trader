import 'package:flutter_test/flutter_test.dart';
import 'package:cosmic_trader/data/models/port.dart';
import 'package:cosmic_trader/data/models/sector.dart';
import 'package:cosmic_trader/data/models/sector_knowledge.dart';
import 'package:cosmic_trader/services/bubble_finder.dart';

Sector _sector(int id, List<int> warps, {Port? port}) => Sector(
      id: id,
      name: 'S$id',
      x: id.toDouble(),
      y: 0,
      warpRoutes: warps,
      hasPort: port != null,
      port: port,
    );

Port _port({
  Map<String, double> buyPrices = const {},
  Map<String, double> sellPrices = const {},
}) =>
    Port(
      name: 'Port',
      portClass: PortClass.free,
      buyPrices: buyPrices,
      sellPrices: sellPrices,
    );

SectorKnowledge _visited(int id) => SectorKnowledge.unknown(id)..visit(tick: 1);

/// 40 is a gate with three warps; 49 opens into a 49-50-51 triangle with no
/// other way out. 35 leads to a single dead end 60.
List<Sector> _galaxy() => [
      _sector(30, [40]),
      _sector(35, [40, 60]),
      _sector(40, [30, 35, 49]),
      _sector(49, [40, 50, 51]),
      _sector(50, [49, 51]),
      _sector(51, [49, 50]),
      _sector(60, [35]),
    ];

void main() {
  group('BubbleFinderService', () {
    test('nothing is charted before anything is visited', () {
      final bubbles = BubbleFinderService.findBubbles(
        sectors: _galaxy(),
        currentSectorId: 40,
      );
      expect(bubbles, isEmpty,
          reason: 'a bubble finder must not hand over the galaxy\'s dead ends');
    });

    test('visiting the gate charts the bubble behind it, unentered', () {
      final bubbles = BubbleFinderService.findBubbles(
        sectors: _galaxy(),
        currentSectorId: 40,
        knowledge: {40: _visited(40)},
      );

      final chamber = bubbles.firstWhere((b) => b.contains(49));
      expect(chamber.sectorIds, {49, 50, 51});
      expect(chamber.gateSectorId, 40,
          reason: 'the gate is the sector you stood in');
      expect(chamber.entrySectorId, 49);
      expect(chamber.chain.first, 49);
      expect(chamber.chain.toSet(), {49, 50, 51});
      expect(chamber.exitCount, 1);
      expect(chamber.isChamber, isTrue);
      expect(chamber.hopsFromCurrent, 0);

      // The other dead end behind 35 is not charted: 35 was never visited.
      expect(bubbles.any((b) => b.contains(60)), isFalse);
    });

    test('visiting inside charts it too, and the gate is still named', () {
      final bubbles = BubbleFinderService.findBubbles(
        sectors: _galaxy(),
        currentSectorId: 50,
        knowledge: {50: _visited(50)},
      );
      final chamber = bubbles.firstWhere((b) => b.contains(50));
      expect(chamber.gateSectorId, 40,
          reason: 'the graph names the door even if you came in another way');
      expect(chamber.visitedSectorIds, {50});
      expect(chamber.chain.first, 49);
    });

    test('a discovered-but-unvisited gate is not enough', () {
      final bubbles = BubbleFinderService.findBubbles(
        sectors: _galaxy(),
        currentSectorId: 30,
        knowledge: {30: _visited(30)},
      );
      // 30 is adjacent to 40, but its warps were never seen from 40.
      expect(bubbles.any((b) => b.contains(49)), isFalse);
    });

    test('a single dead end is one sector with one door', () {
      final bubbles = BubbleFinderService.findBubbles(
        sectors: _galaxy(),
        currentSectorId: 35,
        knowledge: {35: _visited(35)},
      );
      final deadEnd = bubbles.firstWhere((b) => b.contains(60));
      expect(deadEnd.size, 1);
      expect(deadEnd.isDeadEnd, isTrue);
      expect(deadEnd.gateSectorId, 35);
      expect(deadEnd.chain, [60]);
    });

    test('several doors means no single gate', () {
      // A square with a tail off two corners: one component, two exits.
      final bubbles = BubbleFinderService.findBubbles(
        sectors: [
          _sector(1, [2, 4, 5]),
          _sector(2, [1, 3, 6]),
          _sector(3, [2, 4]),
          _sector(4, [3, 1]),
          _sector(5, [1]),
          _sector(6, [2]),
        ],
        currentSectorId: 1,
        knowledge: {1: _visited(1)},
      );
      final pocket = bubbles.firstWhere((b) => b.contains(1));
      expect(pocket.sectorIds, {1, 2, 3, 4});
      expect(pocket.exitCount, 2);
      expect(pocket.gateSectorId, isNull);
      expect(pocket.exitSectorIds, [5, 6]);
      expect(pocket.chain.first, 1,
          reason: 'the chain starts at the inside end of the nearest door');
    });

    test('a lone hub with no port and several doors is not a bubble', () {
      final bubbles = BubbleFinderService.findBubbles(
        sectors: _galaxy(),
        currentSectorId: 40,
        knowledge: {40: _visited(40)},
      );
      expect(bubbles.any((b) => b.contains(40)), isFalse,
          reason: 'a corridor hub is not a pocket');
    });

    test('the best internal pair is found and does not cross a bridge', () {
      final sectors = _galaxy();
      sectors[3] =
          _sector(49, [40, 50, 51], port: _port(sellPrices: const {'ore': 1}));
      sectors[4] =
          _sector(50, [49, 51], port: _port(buyPrices: const {'ore': 1000}));
      final bubbles = BubbleFinderService.findBubbles(
        sectors: sectors,
        currentSectorId: 40,
        knowledge: {40: _visited(40)},
      );
      final chamber = bubbles.firstWhere((b) => b.contains(49));
      expect(chamber.portSectorIds, [49, 50]);
      expect(chamber.bestPair, isNotNull);
      expect(chamber.bestRoundTripPerUnit, 999);
    });

    test('ports follow the known-intel rule, structure does not', () {
      final sectors = _galaxy();
      sectors[4] = _sector(50, [49, 51], port: _port());
      final knowledge = {40: _visited(40)};

      final live = BubbleFinderService.findBubbles(
          sectors: sectors, currentSectorId: 40, knowledge: knowledge);
      expect(live.firstWhere((b) => b.contains(49)).portSectorIds, [50]);

      final known = BubbleFinderService.findBubbles(
        sectors: sectors,
        currentSectorId: 40,
        knowledge: knowledge,
        knownIntelOnly: true,
      );
      final chamber = known.firstWhere((b) => b.contains(49));
      expect(chamber.portSectorIds, isEmpty,
          reason: 'sector 50 has never been seen');
      expect(chamber.sectorIds, {49, 50, 51},
          reason: 'the graph shape is not a secret once the gate is charted');
    });
  });
}
