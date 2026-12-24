import 'package:flutter_test/flutter_test.dart';
import 'package:cosmic_trader/data/models/faction.dart';
import 'package:cosmic_trader/data/models/player.dart';
import 'package:cosmic_trader/data/models/port.dart';
import 'package:cosmic_trader/data/models/sector.dart';
import 'package:cosmic_trader/data/models/sector_knowledge.dart';
import 'package:cosmic_trader/services/port_pair_finder.dart';

Port _port({
  required Map<String, double> buyPrices,
  required Map<String, double> sellPrices,
  Map<String, int> supply = const {},
  Map<String, int> demand = const {},
  FactionClass? ownerFaction,
  String name = 'Port',
}) {
  return Port(
    name: name,
    portClass: PortClass.free,
    buyPrices: buyPrices,
    sellPrices: sellPrices,
    supply: supply,
    demand: demand,
    ownerFaction: ownerFaction,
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

PortQuote _quote(
  int sectorId, {
  Map<String, double> buy = const {},
  Map<String, double> sell = const {},
  Map<String, int> supply = const {},
  Map<String, int> demand = const {},
  PortQuoteSource source = PortQuoteSource.live,
}) =>
    PortQuote(
      sectorId: sectorId,
      sectorName: 'S$sectorId',
      portName: 'Port $sectorId',
      portClass: PortClass.free,
      source: source,
      buyPrices: buy,
      sellPrices: sell,
      supply: supply,
      demand: demand,
    );

TradeLeg _leg(
  PortQuote source,
  PortQuote target, {
  String commodity = 'minerals',
  double cost = 10,
  double revenue = 20,
  int? stock,
  int? demand,
}) =>
    TradeLeg(
      commodity: commodity,
      source: source,
      target: target,
      unitCost: cost,
      unitRevenue: revenue,
      sourceStock: stock,
      targetDemand: demand,
    );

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

  group('known intel', () {
    test('knownIntelOnly drops ports the pilot has never seen', () {
      final sectors = [
        _sector(1, [2, 3],
            port: _port(buyPrices: const {}, sellPrices: const {'ore': 5})),
        _sector(2, [1],
            port: _port(buyPrices: const {'ore': 9}, sellPrices: const {})),
        _sector(3, [1],
            port: _port(buyPrices: const {'ore': 9}, sellPrices: const {})),
      ];
      final intelSector = _sector(2, [1],
          port: _port(buyPrices: const {'ore': 7}, sellPrices: const {}));
      final knowledge = <int, SectorKnowledge>{
        2: SectorKnowledge.unknown(2)
          ..visit(tick: 5)
          ..scan(intelSector, tick: 5, fedSpaceEnd: 9),
      };

      final all = PortPairFinderService.quotesFor(
        sectors: sectors,
        currentSectorId: 1,
        knowledge: knowledge,
      );
      expect(all.map((q) => q.sectorId), containsAll([1, 2, 3]));

      final known = PortPairFinderService.quotesFor(
        sectors: sectors,
        currentSectorId: 1,
        knowledge: knowledge,
        knownIntelOnly: true,
      );
      expect(known.map((q) => q.sectorId), unorderedEquals([1, 2]),
          reason: 'sector 3 has never been seen');
    });

    test('a known port quotes its intel, not today\'s prices', () {
      final live = _sector(2, [1],
          port: _port(buyPrices: const {'ore': 99}, sellPrices: const {}));
      final seen = _sector(2, [1],
          port: _port(buyPrices: const {'ore': 7}, sellPrices: const {}));
      final knowledge = <int, SectorKnowledge>{
        2: SectorKnowledge.unknown(2)
          ..visit(tick: 5)
          ..scan(seen, tick: 5, fedSpaceEnd: 9),
      };

      final quotes = PortPairFinderService.quotesFor(
        sectors: [live],
        currentSectorId: 1,
        knowledge: knowledge,
        knownIntelOnly: true,
      );
      expect(quotes.single.bidFor('ore'), 7);
      expect(quotes.single.source, PortQuoteSource.intel);
      expect(quotes.single.seenTick, 5);
    });

    test('stored intel is repriced with the pilot\'s current standing', () {
      final sector = _sector(
        2,
        [1],
        port: _port(
          buyPrices: const {'ore': 40},
          sellPrices: const {'minerals': 20},
          ownerFaction: FactionClass.duran,
        ),
      );
      final knowledge = <int, SectorKnowledge>{
        2: SectorKnowledge.unknown(2)
          ..visit(tick: 5)
          ..intel = const SectorIntel(
            capturedTick: 5,
            hasPort: true,
            buyPrices: {'ore': 40},
            sellPrices: {'minerals': 20},
          ),
      };
      final player = Player(
        name: 'Pilot',
        currentSectorId: 1,
        hull: 100,
        maxHull: 100,
        shields: 50,
        maxShields: 50,
        cargoUsed: 0,
        maxCargo: 50,
        cargoSize: 50,
        credits: 1000,
        researchPoints: 0,
        factionStandings: const {'duran': 100},
      );
      final quotes = PortPairFinderService.quotesFor(
        sectors: [sector],
        currentSectorId: 1,
        knowledge: knowledge,
        knownIntelOnly: true,
        player: player,
      );
      final quote = quotes.single;
      expect(quote.source, PortQuoteSource.intel);
      // +100 standing: +20% on what the port pays, -20% on what it charges.
      expect(quote.bidFor('ore'), closeTo(48, 1e-9));
      expect(quote.askFor('minerals'), closeTo(16, 1e-9));
    });

    test('the current sector is always live, whatever the log says', () {
      final here = _sector(1, [2],
          port: _port(buyPrices: const {'ore': 11}, sellPrices: const {}));
      final knowledge = <int, SectorKnowledge>{
        1: SectorKnowledge.unknown(1)
          ..visit(tick: 5)
          ..scan(here, tick: 5, fedSpaceEnd: 9),
      };
      final quotes = PortPairFinderService.quotesFor(
        sectors: [here],
        currentSectorId: 1,
        knowledge: knowledge,
        knownIntelOnly: true,
      );
      expect(quotes.single.source, PortQuoteSource.live);
      expect(quotes.single.bidFor('ore'), 11);
    });

    test('visited with no snapshot is labelled, not dropped', () {
      final sector = _sector(2, [1],
          port: _port(buyPrices: const {'ore': 5}, sellPrices: const {}));
      final knowledge = <int, SectorKnowledge>{
        2: SectorKnowledge.unknown(2)..visit(tick: 3),
      };
      final quotes = PortPairFinderService.quotesFor(
        sectors: [sector],
        currentSectorId: 1,
        knowledge: knowledge,
        knownIntelOnly: true,
      );
      expect(quotes.single.source, PortQuoteSource.visitedNoSnapshot);
    });

    test('visited with no snapshot quotes live stock and marks it known', () {
      final sector = _sector(
        2,
        [1],
        port: _port(
          buyPrices: const {'ore': 60},
          sellPrices: const {'minerals': 20},
          supply: const {'minerals': 5},
          demand: const {'ore': 7},
        ),
      );
      final knowledge = {
        2: SectorKnowledge.unknown(2)..visit(tick: 3),
      };
      final quotes = PortPairFinderService.quotesFor(
        sectors: [sector],
        currentSectorId: 1,
        knowledge: knowledge,
        knownIntelOnly: true,
      );
      final quote = quotes.single;
      expect(quote.source, PortQuoteSource.visitedNoSnapshot);
      expect(quote.stockKnown, isTrue);
      expect(quote.stockOf('minerals'), 5);
      expect(quote.appetiteFor('ore'), 7);
    });

    test('standing is applied per port from the pilot\'s faction standing', () {
      final a = _sector(1, [2],
          port: _port(
            name: 'A',
            buyPrices: const {},
            sellPrices: const {'minerals': 10},
            ownerFaction: FactionClass.duran,
          ));
      final b = _sector(2, [1],
          port: _port(
            name: 'B',
            buyPrices: const {'minerals': 40},
            sellPrices: const {},
            ownerFaction: FactionClass.vinari,
          ));
      final player = Player(
        name: 'Pilot',
        currentSectorId: 1,
        hull: 100,
        maxHull: 100,
        shields: 50,
        maxShields: 50,
        cargoUsed: 0,
        maxCargo: 50,
        cargoSize: 50,
        credits: 1000,
        researchPoints: 0,
        factionStandings: const {'duran': 100, 'vinari': -100},
      );
      final quotes = PortPairFinderService.quotesFor(
        sectors: [a, b],
        currentSectorId: 1,
        player: player,
      );
      final quoteA = quotes.firstWhere((q) => q.sectorId == 1);
      final quoteB = quotes.firstWhere((q) => q.sectorId == 2);
      // Duran +100: ask 10 * 0.8 = 8.
      // Vinari -100: bid 40 * 0.8 = 32.
      expect(quoteA.askFor('minerals'), closeTo(8, 1e-9));
      expect(quoteB.bidFor('minerals'), closeTo(32, 1e-9));
    });
  });

  group('stock-aware legs', () {
    test('zero stock means unknown, not empty', () {
      final leg = _leg(_quote(1), _quote(2));
      expect(leg.unitsFor(100), 100);
    });

    test('units are capped by source stock and target demand', () {
      final leg = _leg(_quote(1), _quote(2), stock: 40, demand: 30);
      expect(leg.unitsFor(100), 30);
      expect(leg.profitFor(100), 300);
      final supplyCapped = _leg(_quote(1), _quote(2), stock: 20);
      expect(supplyCapped.unitsFor(100), 20);
    });

    test('a pair reports its stock-capped round trip', () {
      final a = _quote(1);
      final b = _quote(2);
      final pair = PortPair(
        portA: a,
        portB: b,
        hopsBetween: 1,
        hopsFromCurrent: 0,
        legs: [
          _leg(a, b, stock: 10),
          _leg(b, a, stock: 4),
        ],
      );
      expect(pair.roundTripProfitFor(100), 10 * 10.0 + 4 * 10.0);
      expect(pair.stockLimitedFor(100), isTrue);
      expect(pair.stockLimitedFor(4), isFalse);
    });
  });

  group('bestTradeFromHere', () {
    List<Sector> galaxy() => [
          _sector(1, [2],
              port: _port(
                  buyPrices: const {},
                  sellPrices: const {'minerals': 10},
                  supply: const {'minerals': 1000})),
          _sector(2, [1, 3],
              port: _port(
                  buyPrices: const {'minerals': 30},
                  sellPrices: const {},
                  demand: const {'minerals': 1000})),
          _sector(3, [2, 4],
              port: _port(
                  buyPrices: const {},
                  sellPrices: const {'minerals': 12},
                  supply: const {'minerals': 1000})),
          _sector(4, [3],
              port: _port(
                  buyPrices: const {'minerals': 60},
                  sellPrices: const {},
                  demand: const {'minerals': 1000})),
        ];

    test('picks the trade and sizes it to the hold', () {
      final best = PortPairFinderService.bestTradeFromHere(
        sectors: galaxy(),
        currentSectorId: 1,
        availableHolds: 5,
        credits: 100000,
      )!;
      expect(best.leg.commodity, 'minerals');
      expect(best.units, 5);
      expect(best.hopsToSource, 0);
      expect(best.profit, greaterThan(0));
    });

    test('credits cap the units', () {
      final best = PortPairFinderService.bestTradeFromHere(
        sectors: galaxy(),
        currentSectorId: 1,
        availableHolds: 100,
        credits: 55, // five units at 10 cr
      )!;
      expect(best.units, 5);
    });

    test('stock caps the units', () {
      // One route only, so the cap under test is the one that gets chosen.
      final sectors = [
        _sector(1, [2],
            port: _port(
                buyPrices: const {},
                sellPrices: const {'minerals': 10},
                supply: const {'minerals': 3})),
        _sector(2, [1],
            port: _port(
                buyPrices: const {'minerals': 30},
                sellPrices: const {},
                demand: const {'minerals': 1000})),
      ];
      final best = PortPairFinderService.bestTradeFromHere(
        sectors: sectors,
        currentSectorId: 1,
        availableHolds: 100,
        credits: 100000,
      )!;
      expect(best.units, 3);
      expect(best.profit, 60);
    });

    test('prefers profit per hop over raw profit', () {
      // Near: #1 -> #2, 15 cr/unit over one hop = 150 cr/hop for 10 holds.
      // Far:  #10 -> #11, 100 cr/unit over ten hops = 100 cr/hop, but 1,000 cr
      // total. A raw-profit ranking picks the far one; this must not.
      final sectors = <Sector>[
        _sector(1, [2],
            port: _port(
                buyPrices: const {},
                sellPrices: const {'ore': 10},
                supply: const {'ore': 1000})),
        _sector(2, [1, 3],
            port: _port(
                buyPrices: const {'ore': 25},
                sellPrices: const {},
                demand: const {'ore': 1000})),
        for (var id = 3; id <= 9; id++) _sector(id, [id - 1, id + 1]),
        _sector(10, [9, 11],
            port: _port(
                buyPrices: const {},
                sellPrices: const {'ore': 10},
                supply: const {'ore': 1000})),
        _sector(11, [10],
            port: _port(
                buyPrices: const {'ore': 110},
                sellPrices: const {},
                demand: const {'ore': 1000})),
      ];
      final best = PortPairFinderService.bestTradeFromHere(
        sectors: sectors,
        currentSectorId: 1,
        availableHolds: 10,
        credits: 100000,
      )!;
      expect(best.leg.source.sectorId, 1);
      expect(best.leg.target.sectorId, 2);
      expect(best.profit, 150);
      // The rejected alternative really was the bigger pile of credits.
      expect(10 * 100, greaterThan(best.profit));
    });

    test('no trade at all is null', () {
      final best = PortPairFinderService.bestTradeFromHere(
        sectors: [
          _sector(1, [2]),
          _sector(2, [1])
        ],
        currentSectorId: 1,
        availableHolds: 10,
        credits: 1000,
      );
      expect(best, isNull);
    });
  });

  group('PortPairFinderService.filterAndSort', () {
    List<PortPair> samplePairs() {
      final a = _quote(1, sell: const {}, buy: const {});
      final b = _quote(2, sell: const {}, buy: const {});
      final c = _quote(3, sell: const {}, buy: const {});

      final twoWay = PortPair(
        portA: a,
        portB: b,
        hopsBetween: 1,
        hopsFromCurrent: 0,
        legs: [
          _leg(a, b, commodity: 'minerals'),
          _leg(b, a, commodity: 'organics'),
        ],
      );
      final oneWayNear = PortPair(
        portA: a,
        portB: c,
        hopsBetween: 2,
        hopsFromCurrent: 0,
        legs: [
          _leg(a, c, commodity: 'industrial', cost: 10, revenue: 50),
        ],
      );
      final oneWayFar = PortPair(
        portA: b,
        portB: c,
        hopsBetween: 5,
        hopsFromCurrent: 3,
        legs: [
          _leg(b, c, commodity: 'minerals', cost: 10, revenue: 15),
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
