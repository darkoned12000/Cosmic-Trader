import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:cosmic_trader/data/models/player.dart';
import 'package:cosmic_trader/data/models/port.dart';
import 'package:cosmic_trader/data/models/port_trade_route.dart';
import 'package:cosmic_trader/data/models/sector.dart';
import 'package:cosmic_trader/widgets/trade_route_widget.dart';

Port _port(String name) => Port(
      name: name,
      portClass: PortClass.free,
      buyPrices: const {'minerals': 30},
      sellPrices: const {'organics': 10},
      supply: const {'organics': 100},
      demand: const {'minerals': 100},
    );

Sector _sector(int id, List<int> warps, Port port) => Sector(
      id: id,
      name: 'S$id',
      x: id.toDouble(),
      y: 0,
      warpRoutes: warps,
      hasPort: true,
      port: port,
    );

Player _player({int maxCargo = 100, int energy = 10, int maxEnergy = 10}) =>
    Player(
      id: 'p1',
      name: 'Tester',
      currentSectorId: 1,
      hull: 100,
      maxHull: 100,
      shields: 50,
      maxShields: 50,
      cargoUsed: 0,
      maxCargo: maxCargo,
      cargoSize: maxCargo,
      energy: energy,
      maxEnergy: maxEnergy,
      credits: 1000,
      researchPoints: 0,
      tradeRoutes: const [
        PortTradeRoute(
            fromSectorId: 1, toSectorId: 2, commodities: ['minerals']),
      ],
    );

Widget _wrap(Widget child) => MaterialApp(
      home: Scaffold(body: SingleChildScrollView(child: child)),
    );

void main() {
  testWidgets('defaults holds to max cargo and shows energy warning',
      (tester) async {
    final sectors = [
      _sector(1, [2], _port('A')),
      _sector(2, [1], _port('B')),
    ];
    final player = _player(maxCargo: 120, energy: 10, maxEnergy: 10);

    await tester.pumpWidget(_wrap(TradeRouteWidget(
      currentPort: sectors.first.port!,
      currentSectorId: 1,
      player: player,
      onPlayerUpdate: (_) {},
      allSectors: sectors,
      onExecute: (_) {},
    )));
    await tester.pumpAndSettle();

    // Holds to use defaults to max cargo.
    final holdsField = tester.widget<TextField>(
      find.byWidgetPredicate(
          (w) => w is TextField && w.decoration?.labelText == 'Holds to use'),
    );
    expect(holdsField.controller?.text, '120');

    // Checkbox text updated.
    expect(
      find.text("Run until you can't trade anymore (then return)"),
      findsOneWidget,
    );

    // Set iterations high enough to exceed energy for a 2-hop round trip.
    await tester.enterText(
      find.byWidgetPredicate(
          (w) => w is TextField && w.decoration?.labelText == 'Iterations'),
      '20',
    );
    await tester.pumpAndSettle();

    expect(
      find.textContaining(
          'Warning: You will run out of fuel before completing'),
      findsOneWidget,
    );
    expect(find.textContaining('20 iterations'), findsOneWidget);
  });
}
