import 'package:flutter_test/flutter_test.dart';
import 'package:cosmic_trader/data/models/port.dart';
import 'package:cosmic_trader/data/models/sector.dart';
import 'package:cosmic_trader/services/port_pair_finder.dart';

Port _port({
  required Map<String, double> buyPrices,
  required Map<String, double> sellPrices,
  String name = 'Port',
}) {
  return Port(
    name: name,
    portClass: PortClass.free,
    buyPrices: buyPrices,
    sellPrices: sellPrices,
  );
}

Sector _sector(int id, List<int> warps, {Port? port, String? name}) {
  return Sector(
    id: id,
    name: name ?? 'S$id',
    x: id.toDouble(),
    y: 0,
    warpRoutes: warps,
    hasPort: port != null,
    port: port,
  );
}

void main() {
  group('PortPairFinderService.findPairs', () {
    test('finds a 2-way pair with profitable legs in both directions', () {
      final a = _sector(
        1,
        [2],
        port: _port(
          name: 'A',
          sellPrices: const {'minerals': 10},
          buyPrices: const {'organics': 30},
        ),
      );
      final b = _sector(
        2,
        [1],
        port: _port(
          name: 'B',
          sellPrices: const {'organics': 10},
          buyPrices: const {'minerals': 30},
        ),
      );

      final pairs = PortPairFinderService.findPairs(
        sectors: [a, b],
        currentSectorId: 1,
      );

      expect(pairs, hasLength(1));
      final pair = pairs.single;
      expect(pair.isTwoWay, isTrue);
      expect(pair.hopsBetween, 1);
      expect(pair.hopsFromCurrent, 0);
      expect(pair.aToBLegs, hasLength(1));
      expect(pair.bToALegs, hasLength(1));
      expect(pair.aToBLegs.single.commodity, 'minerals');
      expect(pair.aToBLegs.single.profitPerUnit, 20);
      expect(pair.roundTripProfitPerUnit, 40);
    });

    test('finds a 1-way pair when only one direction is profitable', () {
      final a = _sector(
        1,
        [2],
        port: _port(
          name: 'A',
          sellPrices: const {'minerals': 10},
          buyPrices: const {},
        ),
      );
      final b = _sector(
        2,
        [1],
        port: _port(
          name: 'B',
          sellPrices: const {},
          buyPrices: const {'minerals': 30},
        ),
      );

      final pairs = PortPairFinderService.findPairs(
        sectors: [a, b],
        currentSectorId: 1,
      );

      expect(pairs, hasLength(1));
      expect(pairs.single.isTwoWay, isFalse);
      expect(pairs.single.aToBLegs, hasLength(1));
      expect(pairs.single.bToALegs, isEmpty);
    });

    test('ignores pairs with no profitable legs or no path', () {
      final a = _sector(
        1,
        [2],
        port: _port(
          name: 'A',
          sellPrices: const {'minerals': 30},
          buyPrices: const {},
        ),
      );
      final b = _sector(
        2,
        [1],
        port: _port(
          name: 'B',
          sellPrices: const {},
          buyPrices: const {'minerals': 10}, // not profitable
        ),
      );
      final c = _sector(
        3,
        [],
        port: _port(
          name: 'C',
          sellPrices: const {},
          buyPrices: const {'minerals': 100},
        ),
      );

      final pairs = PortPairFinderService.findPairs(
        sectors: [a, b, c],
        currentSectorId: 1,
      );

      expect(pairs, isEmpty);
    });
  });

  group('PortPairFinderService.filterAndSort', () {
    List<PortPair> samplePairs() {
      final a = _sector(1, [2],
          port: _port(buyPrices: const {}, sellPrices: const {}));
      final b = _sector(2, [1, 3],
          port: _port(buyPrices: const {}, sellPrices: const {}));
      final c = _sector(3, [2],
          port: _port(buyPrices: const {}, sellPrices: const {}));

      final twoWay = PortPair(
        portA: a,
        portB: b,
        hopsBetween: 1,
        hopsFromCurrent: 0,
        legs: [
          TradeLeg(
              commodity: 'minerals',
              buySector: a,
              sellSector: b,
              buyPrice: 10,
              sellPrice: 20),
          TradeLeg(
              commodity: 'organics',
              buySector: b,
              sellSector: a,
              buyPrice: 10,
              sellPrice: 20),
        ],
      );
      final oneWayNear = PortPair(
        portA: a,
        portB: c,
        hopsBetween: 2,
        hopsFromCurrent: 0,
        legs: [
          TradeLeg(
              commodity: 'industrial',
              buySector: a,
              sellSector: c,
              buyPrice: 10,
              sellPrice: 50),
        ],
      );
      final oneWayFar = PortPair(
        portA: b,
        portB: c,
        hopsBetween: 5,
        hopsFromCurrent: 3,
        legs: [
          TradeLeg(
              commodity: 'minerals',
              buySector: b,
              sellSector: c,
              buyPrice: 10,
              sellPrice: 15),
        ],
      );
      return [oneWayFar, oneWayNear, twoWay];
    }

    test('twoWayOnly and commodity filter work', () {
      final pairs = samplePairs();
      final twoWayOnly = PortPairFinderService.filterAndSort(
        pairs: pairs,
        twoWayOnly: true,
      );
      expect(twoWayOnly.map((p) => p.isTwoWay), everyElement(isTrue));

      final mineralsOnly = PortPairFinderService.filterAndSort(
        pairs: pairs,
        commodityFilter: 'minerals',
      );
      expect(
        mineralsOnly.every((p) => p.legs.any((l) => l.commodity == 'minerals')),
        isTrue,
      );
      expect(mineralsOnly, hasLength(2));
    });

    test('maxHopsBetween and sort modes work', () {
      final pairs = samplePairs();

      final close = PortPairFinderService.filterAndSort(
        pairs: pairs,
        maxHopsBetween: 2,
      );
      expect(close.every((p) => p.hopsBetween <= 2), isTrue);

      final byHops = PortPairFinderService.filterAndSort(
        pairs: pairs,
        sortBy: PortPairSort.hopsBetween,
      );
      expect(byHops.first.hopsBetween, 1);
      expect(byHops.last.hopsBetween, 5);

      final byTwoWay = PortPairFinderService.filterAndSort(
        pairs: pairs,
        sortBy: PortPairSort.twoWay,
      );
      expect(byTwoWay.first.isTwoWay, isTrue);
    });
  });
}
