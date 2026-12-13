import 'package:flutter_test/flutter_test.dart';
import 'package:cosmic_trader/data/models/player.dart';
import 'package:cosmic_trader/data/models/sector.dart';
import 'package:cosmic_trader/services/energy_service.dart';
import 'package:cosmic_trader/services/travel_service.dart';

Sector _sector(int id, List<int> warps) => Sector(
      id: id,
      name: 'Sector $id',
      x: id * 10,
      y: 0,
      warpRoutes: warps,
    );

Player _player() => Player(
      name: 'Tester',
      currentSectorId: 1,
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

void main() {
  // 1 - 2 - 3 - 4 - 5, plus a disconnected 9.
  late List<Sector> sectors;
  setUp(() {
    sectors = [
      _sector(1, [2]),
      _sector(2, [1, 3]),
      _sector(3, [2, 4]),
      _sector(4, [3, 5]),
      _sector(5, [4]),
      _sector(9, []),
    ];
  });

  group('plan', () {
    test('standard travel is one hop per sector on the shortest path', () {
      final plan = TravelService.plan(
        sectors: sectors,
        from: 1,
        to: 4,
        player: _player(),
      );
      expect(plan.reachable, isTrue);
      expect(plan.mode, TravelMode.standard);
      expect(plan.path, [1, 2, 3, 4]);
      expect(plan.hopCount, 3);
      final perHop = EnergyService.warpCost(_player(), hops: 1);
      expect(plan.hops.map((h) => h.energyCost), everyElement(perHop));
      expect(plan.totalEnergy, perHop * 3);
    });

    test('each hop charges exactly one warp, not the whole route', () {
      // The bug this guards: the galaxy map used to move directly and charge
      // nothing at all. A plan whose hops are priced as one warp each cannot
      // be spent as a single free jump.
      final plan = TravelService.plan(
        sectors: sectors,
        from: 1,
        to: 5,
        player: _player(),
      );
      expect(plan.totalEnergy,
          EnergyService.warpCost(_player(), hops: 1) * plan.hopCount);
    });

    test('transwarp is one jump, priced at what the route would cost', () {
      final player = _player();
      final standard =
          TravelService.plan(sectors: sectors, from: 1, to: 4, player: player);
      final transwarp = TravelService.plan(
        sectors: sectors,
        from: 1,
        to: 4,
        player: player,
        mode: TravelMode.transwarp,
      );
      expect(transwarp.hopCount, 1);
      expect(transwarp.hops.single.sectorId, 4);
      expect(transwarp.totalEnergy, standard.totalEnergy,
          reason: 'the drive buys time, not a discount');
    });

    test('an unreachable sector has no plan', () {
      final plan = TravelService.plan(
        sectors: sectors,
        from: 1,
        to: 9,
        player: _player(),
      );
      expect(plan.reachable, isFalse);
      expect(plan.hops, isEmpty);
    });

    test('staying put is a reachable empty plan', () {
      final plan = TravelService.plan(
        sectors: sectors,
        from: 3,
        to: 3,
        player: _player(),
      );
      expect(plan.reachable, isTrue);
      expect(plan.hopCount, 0);
      expect(plan.totalEnergy, 0);
    });
  });

  group('runWith', () {
    TravelPlan plan() => TravelService.plan(
          sectors: sectors,
          from: 1,
          to: 4,
          player: _player(),
        );

    test('a full tank completes the route', () {
      final p = plan();
      final run = p.runWith(p.totalEnergy);
      expect(run.complete, isTrue);
      expect(run.hops.length, 3);
      expect(run.lastSectorId, 4);
      expect(run.energySpent, p.totalEnergy);
    });

    test('a short tank travels as far as it can, in order', () {
      final p = plan();
      final perHop = p.hops.first.energyCost;
      final run = p.runWith(perHop * 2);
      expect(run.complete, isFalse);
      expect(run.hops.map((h) => h.sectorId), [2, 3]);
      expect(run.lastSectorId, 3);
      expect(run.energySpent, perHop * 2);
    });

    test('no energy means no movement, not a free hop', () {
      final run = plan().runWith(0);
      expect(run.moved, isFalse);
      expect(run.lastSectorId, 1);
      expect(run.complete, isFalse);
    });
  });
}
