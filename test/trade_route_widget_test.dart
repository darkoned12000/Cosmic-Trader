import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:cosmic_trader/data/models/player.dart';
import 'package:cosmic_trader/data/models/port.dart';
import 'package:cosmic_trader/data/models/sector.dart';
import 'package:cosmic_trader/widgets/trade_route_widget.dart';

Port _port({
  Map<String, double> buyPrices = const {},
  Map<String, double> sellPrices = const {},
  Map<String, int> supply = const {},
  Map<String, int> demand = const {},
  String name = 'Port',
}) =>
    Port(
      name: name,
      portClass: PortClass.free,
      buyPrices: buyPrices,
      sellPrices: sellPrices,
      supply: supply,
      demand: demand,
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

Player _player() => Player(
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
      maxEnergy: 500,
    );

void main() {
  testWidgets('looks up a route and previews profit, risk and guardrails',
      (tester) async {
    final sectors = [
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
            buyPrices: const {'minerals': 40},
            sellPrices: const {'organics': 10},
            supply: const {'organics': 80},
            demand: const {'minerals': 30},
          )),
    ];
    TradeRouteConfig? executed;
    tester.view.physicalSize = const Size(1000, 2200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: TradeRouteWidget(
            currentPort: sectors[0].port!,
            currentSectorId: 1,
            player: _player(),
            onPlayerUpdate: (_) {},
            allSectors: sectors,
            onExecute: (config) => executed = config,
          ),
        ),
      ),
    ));
    await tester.pump();

    await tester.enterText(
        find.widgetWithText(TextField, 'Destination sector #'), '2');
    await tester.tap(find.text('Lookup'));
    await tester.pump();

    // Metrics and risk come from the shared preview service.
    expect(find.text('Profit/cycle'), findsOneWidget);
    expect(find.text('Profit/hop'), findsOneWidget);
    expect(find.text('Profit/energy'), findsOneWidget);
    expect(find.text('MEDIUM RISK'), findsOneWidget,
        reason: 'uncharted transit is a warning, not a block');
    expect(find.textContaining('uncharted'), findsOneWidget);

    // Guardrails are carried into the execution config.
    final minProfitRow = find
        .ancestor(of: find.text('Min profit/unit'), matching: find.byType(Row))
        .first;
    await tester.tap(find.descendant(
        of: minProfitRow, matching: find.byIcon(Icons.add_rounded)));
    await tester.pump();

    await tester.tap(find.text('Execute Trade Route'));
    await tester.pump();

    expect(executed, isNotNull);
    expect(executed!.minProfitPerUnit, 5);
    expect(executed!.speed, TradeSpeed.normal);
    expect(executed!.stopOnHostile, isTrue);
  });
}
