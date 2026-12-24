import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:cosmic_trader/data/models/faction.dart';
import 'package:cosmic_trader/data/models/player.dart';
import 'package:cosmic_trader/data/models/port.dart';
import 'package:cosmic_trader/widgets/hold_button.dart';
import 'package:cosmic_trader/widgets/port_trade_view.dart';

Player _player(int standing) => Player(
      name: 'Tester',
      currentSectorId: 1,
      hull: 100,
      maxHull: 100,
      shields: 50,
      maxShields: 50,
      cargoUsed: 0,
      maxCargo: 50,
      cargoSize: 50,
      credits: 10000,
      researchPoints: 0,
      energy: 500,
      maxEnergy: 1000,
      faction: FactionClass.trader,
      factionStandings: {'duran': standing},
    );

Port _port() => const Port(
      name: 'Duran Outpost',
      portClass: PortClass.free,
      owner: 'Duran Hegemony',
      ownerFaction: FactionClass.duran,
      buyPrices: {'minerals': 30.0},
      sellPrices: {'organics': 10.0},
      supply: {'organics': 100},
      demand: {'minerals': 100},
    );

Future<void> _pumpTradeView(
  WidgetTester tester, {
  required int standing,
  void Function(Player)? onPlayerUpdate,
}) async {
  tester.view.physicalSize = const Size(1400, 2600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: PortTradeView(
        port: _port(),
        player: _player(standing),
        onPlayerUpdate: onPlayerUpdate ?? (_) {},
        onPortUpdated: (_) {},
        onHackPort: () {},
        onStealResources: () {},
        onBuyPort: () {},
        onAttackPort: () {},
        onOpenHackCodex: () {},
        hackFailCount: 0,
        maxHackAttempts: 3,
        onTradeAmountChanged: (_) {},
        currentSectorId: 1,
        allSectors: const [],
        onExecuteTradeRoute: (_) {},
      ),
    ),
  ));
  await tester.pump();
}

void main() {
  testWidgets('the trade table quotes standing-adjusted prices',
      (tester) async {
    await _pumpTradeView(tester, standing: 100);

    // +100 Duran: port buys minerals at 30 * 1.2 = 36, sells organics at
    // 10 * 0.8 = 8. The table must quote what the trade actually charges.
    expect(find.text('36'), findsOneWidget);
    expect(find.text('8'), findsOneWidget);
  });

  testWidgets('at -49 standing the port still trades', (tester) async {
    await _pumpTradeView(tester, standing: -49);

    expect(find.text('Service refused'), findsNothing);
    final buttons =
        tester.widgetList<HoldButton>(find.byType(HoldButton)).toList();
    expect(buttons.any((b) => b.enabled), isTrue,
        reason: 'the pilot can still buy organics at -49 standing');
    expect(find.text('EXECUTE ROUTE'), findsOneWidget);
  });

  testWidgets('at -50 standing the port refuses service and disables trade',
      (tester) async {
    var updates = 0;
    await _pumpTradeView(tester,
        standing: -50, onPlayerUpdate: (_) => updates++);

    expect(find.text('Service refused'), findsOneWidget);
    expect(
        find.text('This port will not serve you while your standing '
            'is -50 (needs above -50). Trade, hail, or stop shooting at '
            'their faction first.'),
        findsOneWidget);

    final buttons =
        tester.widgetList<HoldButton>(find.byType(HoldButton)).toList();
    expect(buttons, isNotEmpty);
    expect(buttons.every((b) => !b.enabled), isTrue,
        reason: 'every buy/sell control is disabled while refused');
    expect(find.text('EXECUTE ROUTE'), findsNothing,
        reason: 'the trade-route executor is withheld too');

    await tester.tap(find.text('buy').first, warnIfMissed: false);
    await tester.pump();
    expect(updates, 0, reason: 'tapping a disabled buy control must not trade');
  });
}
