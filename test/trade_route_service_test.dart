import 'package:flutter_test/flutter_test.dart';
import 'package:cosmic_trader/data/models/faction.dart';
import 'package:cosmic_trader/data/models/player.dart';
import 'package:cosmic_trader/data/models/port.dart';
import 'package:cosmic_trader/data/models/sector.dart';
import 'package:cosmic_trader/data/models/sector_knowledge.dart';
import 'package:cosmic_trader/services/trade_route_service.dart';

Port _port({
  Map<String, double> buyPrices = const {},
  Map<String, double> sellPrices = const {},
  Map<String, int> supply = const {},
  Map<String, int> demand = const {},
  int defenseLevel = 0,
  FactionClass? ownerFaction,
  String name = 'Port',
}) =>
    Port(
      name: name,
      portClass: PortClass.free,
      buyPrices: buyPrices,
      sellPrices: sellPrices,
      supply: supply,
      demand: demand,
      defenseLevel: defenseLevel,
      ownerFaction: ownerFaction,
    );

Sector _sector(int id, List<int> warps, {Port? port}) => Sector(
      id: id,
      name: 'S$id',
      x: id.toDouble(),
      y: 0,
      warpRoutes: warps,
      hasPort: port != null,
      port: port,
    );

Player _player({
  int energy = 500,
  int hull = 100,
  int shields = 50,
  FactionClass faction = FactionClass.trader,
  Map<String, int> factionStandings = const {},
}) =>
    Player(
      name: 'Tester',
      currentSectorId: 1,
      hull: hull,
      maxHull: 100,
      shields: shields,
      maxShields: 50,
      cargoUsed: 0,
      maxCargo: 50,
      cargoSize: 50,
      credits: 10000,
      researchPoints: 0,
      energy: energy,
      maxEnergy: 500,
      faction: faction,
      factionStandings: factionStandings,
    );

List<Sector> _galaxy({
  int defense = 0,
}) =>
    [
      _sector(1, [3],
          port: _port(
            name: 'A',
            sellPrices: const {'minerals': 10},
            buyPrices: const {'organics': 20},
            supply: const {'minerals': 100},
            demand: const {'organics': 50},
          )),
      _sector(3, [1, 2]),
      _sector(2, [3],
          port: _port(
            name: 'B',
            sellPrices: const {'organics': 10},
            buyPrices: const {'minerals': 40},
            supply: const {'organics': 80},
            demand: const {'minerals': 30},
            defenseLevel: defense,
          )),
    ];

TradeRoutePreview _preview({
  List<Sector>? sectors,
  Set<String> commodities = const {'minerals', 'organics'},
  int holds = 10,
  int energy = 500,
  Map<int, SectorKnowledge> knowledge = const {},
  int nowTick = 100,
  int from = 1,
  int to = 2,
}) =>
    TradeRouteService.preview(
      sectors: sectors ?? _galaxy(),
      fromSectorId: from,
      toSectorId: to,
      commodities: commodities,
      holds: holds,
      player: _player(energy: energy),
      knowledge: knowledge,
      nowTick: nowTick,
    );

void main() {
  group('legs', () {
    test('quotes both directions, best profit first', () {
      final sectors = _galaxy();
      final legs = TradeRouteService.legs(
          a: sectors[0],
          b: sectors[2],
          commodities: const {'minerals', 'organics'});
      expect(legs, hasLength(2));
      // minerals 1->2 is 30/unit, organics 2->1 is 10/unit.
      expect(legs.first.commodity, 'minerals');
      expect(legs.first.profitPerUnit, 30);
      expect(legs.last.profitPerUnit, 10);
    });

    test('a commodity with no profitable spread is dropped', () {
      final sectors = _galaxy();
      final legs = TradeRouteService.legs(
          a: sectors[0], b: sectors[2], commodities: const {'industrial'});
      expect(legs, isEmpty);
    });

    test('unknown stock does not cap a leg, a known zero does', () {
      const unknown = RouteLegQuote(
        commodity: 'ore',
        fromHere: true,
        buyPrice: 10,
        sellPrice: 30,
        buySectorId: 1,
        sellSectorId: 2,
        buyAmount: null,
        sellAmount: null,
      );
      expect(unknown.unitsFor(10), 10);

      const soldOut = RouteLegQuote(
        commodity: 'ore',
        fromHere: true,
        buyPrice: 10,
        sellPrice: 30,
        buySectorId: 1,
        sellSectorId: 2,
        buyAmount: 0,
        sellAmount: 100,
      );
      expect(soldOut.unitsFor(10), 0,
          reason: 'a known zero is sold out, not unknown');

      const noDemand = RouteLegQuote(
        commodity: 'ore',
        fromHere: true,
        buyPrice: 10,
        sellPrice: 30,
        buySectorId: 1,
        sellSectorId: 2,
        buyAmount: 100,
        sellAmount: 0,
      );
      expect(noDemand.unitsFor(10), 0);
    });

    test('standing is applied per port from its own owner faction', () {
      final a = _sector(1, [2],
          port: _port(
            name: 'A',
            sellPrices: const {'minerals': 10},
            supply: const {'minerals': 100},
            ownerFaction: FactionClass.duran,
          ));
      final b = _sector(2, [1],
          port: _port(
            name: 'B',
            buyPrices: const {'minerals': 40},
            demand: const {'minerals': 100},
            ownerFaction: FactionClass.vinari,
          ));
      final player = _player(factionStandings: {
        'duran': 100,
        'vinari': -100,
      });
      final legs = TradeRouteService.legs(
        a: a,
        b: b,
        commodities: const {'minerals'},
        player: player,
      );
      final leg = legs.single;
      // Duran: (1 - 100*0.002) = 0.8 -> pays 8.
      // Vinari: (1 + -100*0.002) = 0.8 -> receives 32.
      expect(leg.buyPrice, closeTo(8, 1e-9));
      expect(leg.sellPrice, closeTo(32, 1e-9));
      expect(leg.profitPerUnit, closeTo(24, 1e-9));
    });
  });

  group('preview', () {
    test('counts hops, energy and profit for a cycle', () {
      final preview = _preview();
      expect(preview.hopsOut, 2);
      expect(preview.hopsBack, 2);
      expect(preview.hopsPerCycle, 4);
      expect(preview.energyPerCycle, greaterThan(0));
      expect(preview.isTwoWay, isTrue);
      expect(preview.profitPerUnit, 40);
      expect(preview.hasProfit, isTrue);
      // minerals 30 x 10 holds + organics 10 x 10 holds.
      expect(preview.profitPerCycle, 400);
      expect(preview.profitPerHop, closeTo(100, 1e-9));
      expect(
          preview.profitPerEnergy, closeTo(400 / preview.energyPerCycle, 1e-9));
    });

    test('stock and appetite cap the cycle profit', () {
      final preview = _preview(holds: 1000);
      // minerals demand at B is 30, organics demand at A is 50.
      expect(preview.profitPerCycle, 30 * 30.0 + 50 * 10.0);
    });

    test('a sold-out best leg does not mask a live second leg', () {
      final sectors = [
        _sector(1, [2],
            port: _port(
              name: 'A',
              sellPrices: const {'minerals': 10, 'ore': 10},
              supply: const {'minerals': 0, 'ore': 100},
            )),
        _sector(2, [1],
            port: _port(
              name: 'B',
              buyPrices: const {'minerals': 40, 'ore': 15},
              demand: const {'minerals': 100, 'ore': 100},
            )),
      ];
      final preview = _preview(
        sectors: sectors,
        commodities: const {'minerals', 'ore'},
        holds: 10,
      );
      expect(preview.legs.first.commodity, 'minerals',
          reason: 'the highest unit price is still quoted for the warning');
      expect(preview.legs.first.buyAmount, 0);
      expect(preview.bestOut?.commodity, 'ore',
          reason: 'the best leg is the one that can actually move units');
      expect(preview.profitPerCycle, 50.0);
      expect(
          preview.warnings.any((w) =>
              w.severe &&
              w.sectorId == 1 &&
              w.message.contains('Out of stock')),
          isTrue);
      expect(preview.risk, TradeRisk.high);
    });

    test('a sold-out buyer yields no cycle profit and warns', () {
      final sectors = [
        _sector(1, [2],
            port: _port(
              name: 'A',
              sellPrices: const {'minerals': 10},
              supply: const {'minerals': 100},
            )),
        _sector(2, [1],
            port: _port(
              name: 'B',
              buyPrices: const {'minerals': 40},
              demand: const {'minerals': 0},
            )),
      ];
      final preview = _preview(
          sectors: sectors, commodities: const {'minerals'}, holds: 10);
      expect(preview.profitPerCycle, 0);
      expect(preview.hasProfit, isFalse,
          reason: 'a spread with no units to move is not a profitable route');
      expect(
          preview.warnings.any((w) =>
              w.severe && w.sectorId == 2 && w.message.contains('No demand')),
          isTrue);
    });

    test('preview prices legs with the pilot\'s standing per port', () {
      final sectors = [
        _sector(1, [2],
            port: _port(
              name: 'A',
              sellPrices: const {'minerals': 10},
              supply: const {'minerals': 100},
              ownerFaction: FactionClass.duran,
            )),
        _sector(2, [1],
            port: _port(
              name: 'B',
              buyPrices: const {'minerals': 40},
              demand: const {'minerals': 100},
              ownerFaction: FactionClass.vinari,
            )),
      ];
      TradeRoutePreview at(Map<String, int> standings) =>
          TradeRouteService.preview(
            sectors: sectors,
            fromSectorId: 1,
            toSectorId: 2,
            commodities: const {'minerals'},
            holds: 10,
            player: _player(factionStandings: standings),
            knowledge: const {},
            nowTick: 100,
          );
      expect(
          at(const {'duran': 0, 'vinari': 0}).profitPerUnit, closeTo(30, 1e-9));
      // +100 Duran -> pays 8; +100 Vinari -> receives 48.
      final friendly = at(const {'duran': 100, 'vinari': 100});
      expect(friendly.profitPerUnit, closeTo(40, 1e-9));
      expect(friendly.profitPerCycle, closeTo(400, 1e-9));
    });

    test('a missing route is severe', () {
      final preview = _preview(sectors: [
        _sector(1, [], port: _port()),
        _sector(2, [], port: _port())
      ]);
      expect(preview.hasRoute, isFalse);
      expect(preview.warnings.any((w) => w.severe), isTrue);
      expect(preview.risk, TradeRisk.high);
    });

    test('one cycle you cannot fuel is severe', () {
      final preview = _preview(energy: 1);
      expect(preview.warnings.any((w) => w.severe), isTrue);
    });

    test('unknown and stale port intel are warned about', () {
      final unknown = _preview();
      expect(unknown.warnings.where((w) => w.sectorId == 2), isNotEmpty);

      final stale = _preview(knowledge: {
        2: SectorKnowledge.unknown(2)
          ..visit(tick: 0)
          ..lastSeenTick = 0,
      }, nowTick: 5000);
      expect(stale.warnings.any((w) => w.sectorId == 2 && !w.severe), isTrue);
    });

    test('live intel at the destination raises no freshness warning', () {
      final live = _preview(
        knowledge: {
          2: SectorKnowledge.unknown(2)
            ..visit(tick: 99)
            ..lastSeenTick = 99,
        },
        nowTick: 100,
      );
      expect(live.warnings.where((w) => w.sectorId == 2), isEmpty);
    });

    test('a drone screen in transit is severe, a hazard is not', () {
      final sectors = _galaxy();
      final droneSector = _sector(3, [1, 2])
        ..sectorDrones = 50
        ..sectorDroneOwner = FactionClass.duran;
      final knowledge = {
        3: SectorKnowledge.unknown(3)
          ..visit(tick: 90)
          ..scan(droneSector, tick: 90, fedSpaceEnd: 9),
      };
      final preview =
          _preview(sectors: sectors, knowledge: knowledge, nowTick: 100);
      expect(
          preview.warnings.any((w) =>
              w.sectorId == 3 && w.severe && w.message.contains('Drone')),
          isTrue);
      expect(preview.risk, TradeRisk.high);
    });

    test('uncharted transit is one informational warning', () {
      final preview = _preview();
      expect(
          preview.warnings.where((w) => w.message.contains('uncharted')).length,
          1);
    });

    test('a defended destination warns, a quiet one scores low risk', () {
      final defended = _preview(sectors: _galaxy(defense: 4));
      expect(
          defended.warnings.any((w) => w.message.contains('defenses')), isTrue);

      final quiet = TradeRouteService.preview(
        sectors: _galaxy(),
        fromSectorId: 1,
        toSectorId: 2,
        commodities: const {'minerals', 'organics'},
        holds: 10,
        player: _player(),
        knowledge: {
          2: SectorKnowledge.unknown(2)
            ..visit(tick: 99)
            ..lastSeenTick = 99,
        },
        nowTick: 100,
      );
      expect(quiet.risk, TradeRisk.medium,
          reason: 'uncharted transit is still a warning');
    });
  });

  group('guardrail', () {
    String? guard({
      Player? player,
      List<Sector>? sectors,
      bool hostile = false,
      Duration elapsed = Duration.zero,
      int hullFloor = 0,
      int shieldFloor = 0,
      int maxRuntime = 0,
      int minProfit = 0,
      bool stopOnHostile = false,
    }) =>
        TradeRouteService.guardrail(
          player: player ?? _player(),
          sectors: sectors ?? _galaxy(),
          toSectorId: 2,
          commodities: const {'minerals', 'organics'},
          hostileInSector: hostile,
          elapsed: elapsed,
          hullFloorPercent: hullFloor,
          shieldFloorPercent: shieldFloor,
          maxRuntimeMinutes: maxRuntime,
          minProfitPerUnit: minProfit,
          stopOnHostile: stopOnHostile,
        );

    test('a healthy route keeps going', () {
      expect(
          guard(hullFloor: 30, shieldFloor: 10, stopOnHostile: true), isNull);
    });

    test('hull and shield floors trip at or below the threshold', () {
      expect(guard(player: _player(hull: 20), hullFloor: 30),
          'Hull at 20% (floor 30%)');
      expect(guard(player: _player(shields: 5), shieldFloor: 10),
          'Shields at 10% (floor 10%)');
      expect(guard(player: _player(hull: 31), hullFloor: 30), isNull);
    });

    test('hostile only stops when the rule is on', () {
      expect(guard(hostile: true, stopOnHostile: true),
          'Hostile pilot in the sector');
      expect(guard(hostile: true, stopOnHostile: false), isNull);
    });

    test('runtime limit trips at the configured minutes', () {
      expect(guard(elapsed: const Duration(minutes: 4), maxRuntime: 5), isNull);
      expect(guard(elapsed: const Duration(minutes: 5), maxRuntime: 5),
          'Runtime limit (5 min)');
    });

    test('min profit checks live prices from the sectors given', () {
      // _galaxy round trip: 30 (minerals) + 10 (organics) = 40/unit.
      expect(guard(minProfit: 40), isNull);
      expect(guard(minProfit: 41), 'Profit fell to 40 cr/unit (floor 41)');

      final weak = [
        _sector(1, [2],
            port: _port(
              name: 'A',
              sellPrices: const {'minerals': 10},
              supply: const {'minerals': 100},
            )),
        _sector(2, [1],
            port: _port(
              name: 'B',
              buyPrices: const {'minerals': 15},
              demand: const {'minerals': 100},
            )),
      ];
      expect(guard(sectors: weak, minProfit: 10),
          'Profit fell to 5 cr/unit (floor 10)');
    });
  });
}
