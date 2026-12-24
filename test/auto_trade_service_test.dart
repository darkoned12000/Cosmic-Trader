import 'package:flutter_test/flutter_test.dart';
import 'package:cosmic_trader/data/models/faction.dart';
import 'package:cosmic_trader/data/models/player.dart';
import 'package:cosmic_trader/data/models/port.dart';
import 'package:cosmic_trader/services/auto_trade_service.dart';

Port _port({
  Map<String, double> buyPrices = const {},
  Map<String, double> sellPrices = const {},
  Map<String, int> supply = const {},
  Map<String, int> demand = const {},
  int portCredits = 100000,
  String? owner,
  FactionClass? ownerFaction,
  double ownerTaxRate = 0.05,
}) =>
    Port(
      name: 'P',
      portClass: PortClass.free,
      buyPrices: buyPrices,
      sellPrices: sellPrices,
      supply: supply,
      demand: demand,
      portCredits: portCredits.toDouble(),
      owner: owner,
      ownerFaction: ownerFaction,
      ownerTaxRate: ownerTaxRate,
    );

Player _player({
  Map<String, int> cargo = const {},
  int cargoUsed = 0,
  int maxCargo = 50,
  int credits = 10000,
  Map<String, int> factionStandings = const {},
  List<String> ownedPorts = const [],
}) =>
    Player(
      name: 'Tester',
      currentSectorId: 1,
      hull: 100,
      maxHull: 100,
      shields: 50,
      maxShields: 50,
      cargoUsed: cargoUsed,
      maxCargo: maxCargo,
      cargoSize: maxCargo,
      cargo: cargo,
      credits: credits,
      researchPoints: 0,
      factionStandings: factionStandings,
      ownedPorts: ownedPorts,
    );

void main() {
  group('plan', () {
    test('sells what the port buys, capped by demand', () {
      final port = _port(buyPrices: {'ore': 20}, demand: {'ore': 3});
      final plan = AutoTradeService.plan(
        port: port,
        player: _player(cargo: {'ore': 10}, cargoUsed: 10),
        bestBids: const {},
      );
      expect(plan.sales.single.units, 3);
      expect(plan.grossCreditsDelta, 60);
    });

    test('buys only goods with a known, profitable bid elsewhere', () {
      final port = _port(
        sellPrices: {'minerals': 10, 'organics': 50},
        supply: {'minerals': 100, 'organics': 100},
      );
      final plan = AutoTradeService.plan(
        port: port,
        player: _player(),
        // organics: bid 55 -> 5 margin; minerals: no known bid at all.
        bestBids: {'organics': 55},
      );
      expect(plan.purchases.map((l) => l.commodity), ['organics']);
    });

    test('a bid below the ask plus margin is not bought', () {
      final port =
          _port(sellPrices: {'minerals': 10}, supply: {'minerals': 100});
      final plan = AutoTradeService.plan(
        port: port,
        player: _player(),
        bestBids: {'minerals': 12},
        minMargin: 5,
      );
      expect(plan.isEmpty, isTrue);
    });

    test('buys are capped by supply, free holds and credits', () {
      final port = _port(
        sellPrices: {'ore': 100},
        supply: {'ore': 7},
      );
      final plan = AutoTradeService.plan(
        port: port,
        player: _player(cargoUsed: 48, maxCargo: 50, credits: 250),
        bestBids: {'ore': 200},
      );
      // 2 free holds, 7 supply, 250 credits -> 2 units.
      expect(plan.purchases.single.units, 2);
    });

    test('sales free holds before purchases are sized', () {
      final port = _port(
        buyPrices: {'ore': 20},
        demand: {'ore': 10},
        sellPrices: {'minerals': 10},
        supply: {'minerals': 100},
      );
      final plan = AutoTradeService.plan(
        port: port,
        player: _player(cargo: {'ore': 10}, cargoUsed: 50, maxCargo: 50),
        bestBids: {'minerals': 30},
      );
      expect(plan.unitsSold, 10);
      expect(plan.unitsBought, 10,
          reason: 'the sells made room, so the buys are not capped at zero');
    });

    test('commodities restricts both sides to the selected goods', () {
      final port = _port(
        buyPrices: {'ore': 20, 'minerals': 15},
        demand: {'ore': 10, 'minerals': 10},
        sellPrices: {'ore': 10, 'minerals': 8},
        supply: {'ore': 100, 'minerals': 100},
      );
      final plan = AutoTradeService.plan(
        port: port,
        player: _player(cargo: {'ore': 5}, cargoUsed: 5),
        bestBids: const {'ore': 30, 'minerals': 20},
        commodities: const {'ore'},
      );
      expect(plan.lines.map((l) => l.commodity), everyElement('ore'));
      expect(plan.sales.single.units, 5);
      expect(plan.purchases.single.units, 50);
    });

    test('holdsCap caps purchases below maxCargo', () {
      final port = _port(sellPrices: {'ore': 10}, supply: {'ore': 100});
      final plan = AutoTradeService.plan(
        port: port,
        player: _player(maxCargo: 50),
        bestBids: const {'ore': 30},
        holdsCap: 5,
      );
      expect(plan.purchases.single.units, 5);
    });

    test('prices use the pilot\'s standing toward the port\'s owner faction',
        () {
      final port = _port(
        buyPrices: {'ore': 20},
        demand: {'ore': 10},
        sellPrices: {'minerals': 10},
        supply: {'minerals': 100},
        ownerFaction: FactionClass.duran,
      );
      AutoTradePlan at(int standing) => AutoTradeService.plan(
            port: port,
            player: _player(
              cargo: {'ore': 10},
              cargoUsed: 10,
              factionStandings: {'duran': standing},
            ),
            bestBids: {'minerals': 30},
          );

      final neutral = at(0);
      expect(neutral.sales.single.total, 200);
      expect(neutral.purchases.single.total, 500);

      final friendly = at(100);
      // +100: sell-side payout 20 -> 24/unit; buy-side ask 10 -> 8/unit.
      expect(friendly.sales.single.total, 240);
      expect(friendly.purchases.single.total, 400);
      expect(friendly.grossCreditsDelta, 240 - 400);
    });

    test('the pilot who owns the port is not charged the owner fee', () {
      final port = _port(
        sellPrices: {'ore': 10},
        supply: {'ore': 10},
        owner: 'Guild',
        ownerTaxRate: 0.5,
      );
      // 10 ask + 50% fee = 15/unit, above a 13 bid, so a stranger does not buy.
      final stranger = AutoTradeService.plan(
        port: port,
        player: _player(),
        bestBids: const {'ore': 13},
      );
      expect(stranger.isEmpty, isTrue);

      final owner = AutoTradeService.plan(
        port: port,
        player: _player(ownedPorts: const ['P']),
        bestBids: const {'ore': 13},
      );
      expect(owner.purchases.single.units, 10);
    });

    test('a port that denies service is not traded with', () {
      final port = _port(
        sellPrices: {'ore': 10},
        supply: {'ore': 10},
        ownerFaction: FactionClass.duran,
      );
      final refused = _player(factionStandings: const {'duran': -50});
      expect(
        AutoTradeService.plan(
          port: port,
          player: refused,
          bestBids: const {'ore': 30},
        ).isEmpty,
        isTrue,
        reason: 'standing at the refusal threshold blocks planning',
      );

      final outcome = AutoTradeService.apply(
        port,
        refused,
        const AutoTradePlan([
          AutoTradeLine(
              commodity: 'ore', buying: true, units: 5, unitPrice: 10),
        ]),
      );
      expect(outcome.lines, isEmpty);
      expect(outcome.player.credits, refused.credits);
      expect(outcome.port.supply['ore'], 10);
      expect(outcome.creditsDelta, 0);

      final allowed = _player(factionStandings: const {'duran': -49});
      expect(
        AutoTradeService.plan(
          port: port,
          player: allowed,
          bestBids: const {'ore': 30},
        ).isEmpty,
        isFalse,
        reason: 'one point above the threshold is still served',
      );
    });

    test('plan credits the owner fee on sales before sizing buys', () {
      final port = _port(
        buyPrices: {'ore': 20},
        demand: {'ore': 10},
        sellPrices: {'minerals': 10},
        supply: {'minerals': 100},
        owner: 'Guild',
        ownerTaxRate: 0.1,
      );
      final plan = AutoTradeService.plan(
        port: port,
        player: _player(cargo: {'ore': 10}, cargoUsed: 10, credits: 100),
        bestBids: const {'minerals': 30},
      );
      // Sale: 10 x 20 = 200 less 20 owner fee = 180. 100 + 180 = 280.
      // Buy: 10 ask + 10% owner fee = 11/unit -> floor(280 / 11) = 25.
      expect(plan.purchases.single.units, 25);
    });
  });

  group('apply', () {
    test('moves credits, cargo, supply and demand together', () {
      final port = _port(
        buyPrices: {'ore': 20},
        demand: {'ore': 5},
        sellPrices: {'minerals': 10},
        supply: {'minerals': 5},
      );
      final player = _player(cargo: {'ore': 5}, cargoUsed: 5);
      final plan = AutoTradeService.plan(
        port: port,
        player: player,
        bestBids: {'minerals': 30},
      );
      final outcome = AutoTradeService.apply(port, player, plan);

      expect(outcome.port.demand['ore'], 0);
      expect(outcome.port.supply['minerals'], 0);
      expect(outcome.player.cargo['ore'], isNull);
      expect(outcome.player.cargo['minerals'], 5);
      expect(outcome.player.cargoUsed, 5);
      expect(outcome.creditsDelta, outcome.player.credits - player.credits);
      expect(outcome.creditsDelta, 5 * 20 - 5 * 10);
    });

    test('a stale plan can only do less, never overdraw', () {
      final port = _port(sellPrices: {'ore': 10}, supply: {'ore': 1});
      final player = _player(credits: 15);
      // Plan promised 5 units against an old snapshot with stock.
      final stalePlan = AutoTradePlan(const [
        AutoTradeLine(commodity: 'ore', buying: true, units: 5, unitPrice: 10),
      ]);
      final outcome = AutoTradeService.apply(port, player, stalePlan);
      expect(outcome.player.cargo['ore'], 1);
      expect(outcome.player.credits, 5);
      expect(outcome.creditsDelta, -10);
    });

    test('a player with no credits buys nothing', () {
      final port = _port(sellPrices: {'ore': 10}, supply: {'ore': 10});
      final outcome = AutoTradeService.apply(
        port,
        _player(credits: 0),
        const AutoTradePlan([
          AutoTradeLine(
              commodity: 'ore', buying: true, units: 5, unitPrice: 10),
        ]),
      );
      expect(outcome.lines, isEmpty);
      expect(outcome.player.cargo, isEmpty);
      expect(outcome.port.supply['ore'], 10);
    });

    test('owner fees go to the port, not into thin air', () {
      final port = _port(
        sellPrices: {'ore': 10},
        supply: {'ore': 10},
        owner: 'Guild',
        ownerTaxRate: 0.1,
      );
      final plan = AutoTradePlan(const [
        AutoTradeLine(commodity: 'ore', buying: true, units: 2, unitPrice: 10),
      ]);
      final outcome = AutoTradeService.apply(port, _player(), plan);
      expect(outcome.player.credits, 10000 - 22);
      expect(outcome.port.accumulatedRevenue, 2);
      expect(outcome.creditsDelta, -22);
    });

    test('the port\'s owner pays no fee when buying', () {
      final port = _port(
        sellPrices: {'ore': 10},
        supply: {'ore': 10},
        owner: 'Guild',
        ownerTaxRate: 0.1,
      );
      const plan = AutoTradePlan([
        AutoTradeLine(commodity: 'ore', buying: true, units: 2, unitPrice: 10),
      ]);
      final outcome = AutoTradeService.apply(
        port,
        _player(ownedPorts: const ['P']),
        plan,
      );
      expect(outcome.player.credits, 10000 - 20);
      expect(outcome.port.accumulatedRevenue, 0);
      expect(outcome.creditsDelta, -20);
    });

    test('a fractional ask rounds the same way plan and apply charge', () {
      final port = _port(
        sellPrices: {'ore': 10.4},
        supply: {'ore': 10},
        owner: 'Guild',
        ownerTaxRate: 0.1,
      );
      final player = _player(credits: 11);
      final plan = AutoTradeService.plan(
        port: port,
        player: player,
        bestBids: const {'ore': 30},
      );
      expect(plan.purchases.single.units, 1,
          reason: 'one unit costs 10 (rounded 10.4) + 1 fee = 11');
      final outcome = AutoTradeService.apply(port, player, plan);
      expect(outcome.player.credits, 0);
      expect(outcome.player.cargo['ore'], 1);
      expect(outcome.port.accumulatedRevenue, 1);
      expect(outcome.creditsDelta, -11);
    });

    test('selling at another owner\'s port pays the owner fee too', () {
      final port = _port(
        buyPrices: {'ore': 20},
        demand: {'ore': 10},
        portCredits: 1000,
        owner: 'Guild',
        ownerTaxRate: 0.1,
      );
      final player = _player(cargo: {'ore': 10}, cargoUsed: 10);
      final plan =
          AutoTradeService.plan(port: port, player: player, bestBids: const {});
      final outcome = AutoTradeService.apply(port, player, plan);
      // 10 x 20 = 200 gross, 10% owner fee = 20 -> the pilot nets 180.
      expect(outcome.player.credits, 10180);
      expect(outcome.port.accumulatedRevenue, 20);
      expect(outcome.port.portCredits, 800.0);
      expect(outcome.creditsDelta, 180);
    });

    test('selling at the pilot\'s own port charges no fee', () {
      final port = _port(
        buyPrices: {'ore': 20},
        demand: {'ore': 10},
        owner: 'Guild',
        ownerTaxRate: 0.1,
      );
      final player = _player(
        cargo: {'ore': 10},
        cargoUsed: 10,
        ownedPorts: const ['P'],
      );
      final plan =
          AutoTradeService.plan(port: port, player: player, bestBids: const {});
      final outcome = AutoTradeService.apply(port, player, plan);
      expect(outcome.player.credits, 10200);
      expect(outcome.port.accumulatedRevenue, 0);
      expect(outcome.creditsDelta, 200);
    });

    test('selling clamps the port\'s purse at zero', () {
      final port = _port(
        buyPrices: {'ore': 20},
        demand: {'ore': 10},
        portCredits: 50,
        owner: 'Guild',
        ownerTaxRate: 0.1,
      );
      final player = _player(cargo: {'ore': 10}, cargoUsed: 10);
      final plan =
          AutoTradeService.plan(port: port, player: player, bestBids: const {});
      final outcome = AutoTradeService.apply(port, player, plan);
      // The sale is 10 x 20 = 200 against a purse holding 50; the 10% owner
      // fee is 20, so the pilot nets 180.
      expect(outcome.port.portCredits, 0.0,
          reason: 'a port cannot go into debt paying for a sale');
      expect(outcome.player.credits, 10180,
          reason: 'the pilot is paid the sale price less the owner fee');
      expect(outcome.port.accumulatedRevenue, 20);
      expect(outcome.creditsDelta, 180);
    });

    test('apply honours commodities and holdsCap from the route', () {
      final port = _port(
        sellPrices: {'ore': 10, 'minerals': 10},
        supply: {'ore': 100, 'minerals': 100},
      );
      const plan = AutoTradePlan([
        AutoTradeLine(commodity: 'ore', buying: true, units: 20, unitPrice: 10),
        AutoTradeLine(
            commodity: 'minerals', buying: true, units: 20, unitPrice: 10),
      ]);
      final outcome = AutoTradeService.apply(
        port,
        _player(maxCargo: 50),
        plan,
        commodities: const {'ore'},
        holdsCap: 5,
      );
      expect(outcome.player.cargo['ore'], 5);
      expect(outcome.player.cargo['minerals'], isNull);
      expect(outcome.creditsDelta, -50);
    });

    test('apply uses standing on both the sell and buy side', () {
      final port = _port(
        buyPrices: {'ore': 20},
        demand: {'ore': 10},
        sellPrices: {'minerals': 10},
        supply: {'minerals': 100},
        ownerFaction: FactionClass.duran,
      );
      final player = _player(
        cargo: {'ore': 10},
        cargoUsed: 10,
        factionStandings: const {'duran': 100},
      );
      final plan = AutoTradeService.plan(
          port: port, player: player, bestBids: const {'minerals': 30});
      final outcome = AutoTradeService.apply(port, player, plan);
      // Sells 10 ore at 24 = +240, buys 50 minerals at 8 = -400.
      expect(outcome.player.credits, 10000 + 240 - 400);
      expect(outcome.player.cargo['minerals'], 50);
      expect(outcome.player.cargo['ore'], isNull);
      expect(outcome.creditsDelta, 240 - 400);
    });
  });
}
