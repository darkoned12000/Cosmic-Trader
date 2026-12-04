import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:cosmic_trader/data/models/player.dart';
import 'package:cosmic_trader/data/models/port.dart';
import 'package:cosmic_trader/data/models/sector.dart';
import 'package:cosmic_trader/screens/port_pair_finder_screen.dart';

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
    name: name ?? 'Sector $id',
    x: id.toDouble(),
    y: 0,
    warpRoutes: warps,
    hasPort: port != null,
    port: port,
  );
}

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
      cargoSize: 5,
      credits: 1000,
      researchPoints: 0,
    );

void main() {
  testWidgets('PortPairFinderScreen shows discovered pair labels',
      (tester) async {
    final sectors = [
      _sector(
        1,
        [2],
        name: 'Alpha',
        port: _port(
          name: 'Alpha Port',
          sellPrices: const {'minerals': 10},
          buyPrices: const {'organics': 30},
        ),
      ),
      _sector(
        2,
        [1],
        name: 'Beta',
        port: _port(
          name: 'Beta Port',
          sellPrices: const {'organics': 10},
          buyPrices: const {'minerals': 30},
        ),
      ),
    ];

    await tester.pumpWidget(
      MaterialApp(
        home: PortPairFinderScreen(
          player: _player(),
          sectors: sectors,
          onBack: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Port Pair Finder'), findsOneWidget);
    expect(find.textContaining('2-WAY'), findsWidgets);
    expect(find.textContaining('Sector 1: Alpha Port'), findsOneWidget);
    expect(find.textContaining('Sector 2: Beta Port'), findsOneWidget);
    expect(find.textContaining('Minerals'), findsWidgets);
  });
}
