import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:cosmic_trader/data/models/player.dart';
import 'package:cosmic_trader/data/models/port.dart';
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

Player _player() => Player(
      id: 'p1',
      name: 'Tester',
      currentSectorId: 1,
      hull: 100,
      maxHull: 100,
      shields: 50,
      maxShields: 50,
      cargoUsed: 0,
      maxCargo: 100,
      cargoSize: 100,
      credits: 1000,
      researchPoints: 0,
    );

void main() {
  testWidgets('lookup enables execute and save route persists to player',
      (tester) async {
    final sectors = [
      _sector(1, [2], _port('A')),
      _sector(2, [1], _port('B')),
    ];
    Player? updated;

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: TradeRouteWidget(
            currentPort: sectors.first.port!,
            currentSectorId: 1,
            player: _player(),
            onPlayerUpdate: (p) => updated = p,
            allSectors: sectors,
            onExecute: (_) {},
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    // Before lookup, execute is gated.
    expect(
        find.text("NOTE: You must perform a 'Lookup' to enable this feature"),
        findsOneWidget);
    final executeBefore = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Execute Trade Route'),
    );
    expect(executeBefore.onPressed, isNull);

    // Lookup destination sector.
    await tester.enterText(
      find.byWidgetPredicate(
          (w) => w is TextField && w.decoration?.labelText == 'Destination sector #'),
      '2',
    );
    await tester.tap(find.text('Lookup'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Sector 2: B'), findsOneWidget);
    final executeAfter = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Execute Trade Route'),
    );
    expect(executeAfter.onPressed, isNotNull);

    // Save route.
    await tester.tap(find.text('Save Route'));
    await tester.pumpAndSettle();

    expect(updated, isNotNull);
    expect(updated!.tradeRoutes, hasLength(1));
    expect(updated!.tradeRoutes.single.fromSectorId, 1);
    expect(updated!.tradeRoutes.single.toSectorId, 2);
  });
}
