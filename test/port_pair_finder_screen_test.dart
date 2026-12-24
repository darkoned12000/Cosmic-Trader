import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:cosmic_trader/data/models/player.dart';
import 'package:cosmic_trader/data/models/port.dart';
import 'package:cosmic_trader/data/models/sector.dart';
import 'package:cosmic_trader/data/storage/player_exploration_storage.dart';
import 'package:cosmic_trader/screens/port_pair_finder_screen.dart';
import 'package:cosmic_trader/services/sector_knowledge_service.dart';

Port _port({
  required Map<String, double> buyPrices,
  required Map<String, double> sellPrices,
  Map<String, int> supply = const {},
  Map<String, int> demand = const {},
  String name = 'Port',
}) {
  return Port(
    name: name,
    portClass: PortClass.free,
    buyPrices: buyPrices,
    sellPrices: sellPrices,
    supply: supply,
    demand: demand,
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

List<Sector> _twoPorts() => [
      _sector(
        1,
        [2],
        name: 'Alpha',
        port: _port(
          name: 'Alpha Port',
          sellPrices: const {'minerals': 10},
          buyPrices: const {'organics': 30},
          supply: const {'minerals': 100},
          demand: const {'organics': 100},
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
          supply: const {'organics': 100},
          demand: const {'minerals': 100},
        ),
      ),
    ];

Future<void> _pump(WidgetTester tester, List<Sector> sectors,
    {void Function(int)? onOpenPortReport}) async {
  // Tall on purpose: the card list is lazy, and a tap on an off-screen menu
  // button silently does nothing.
  tester.view.physicalSize = const Size(1000, 1600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      home: PortPairFinderScreen(
        player: _player(),
        sectors: sectors,
        onBack: () {},
        onOpenPortReport: onOpenPortReport,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    PlayerExplorationStorage.resetForTest();
    PlayerExplorationStorage.instance.setActivePlayer('p1');
    SectorKnowledgeService.instance.resetForTest();
  });

  tearDown(() {
    PlayerExplorationStorage.resetForTest();
    SectorKnowledgeService.instance.resetForTest();
  });

  testWidgets('shows pair labels', (tester) async {
    await _pump(tester, _twoPorts());

    expect(find.text('Trade Finder'), findsOneWidget);
    expect(find.textContaining('2-WAY'), findsWidgets);
    expect(find.textContaining('Sector 1: Alpha Port'), findsOneWidget);
    expect(find.textContaining('Sector 2: Beta Port'), findsOneWidget);
    expect(find.textContaining('Minerals'), findsWidgets);
  });

  testWidgets('the best-trade card appears for a profitable pair',
      (tester) async {
    await _pump(tester, _twoPorts());
    expect(find.text('BEST TRADE FROM HERE'), findsOneWidget);
  });

  testWidgets('known-intel-only hides a port never visited', (tester) async {
    final sectors = [
      _sector(1, [2],
          name: 'Alpha',
          port: _port(
            name: 'Alpha Port',
            sellPrices: const {'minerals': 10},
            buyPrices: const {'organics': 30},
          )),
      _sector(2, [1, 3],
          name: 'Beta',
          port: _port(
            name: 'Beta Port',
            sellPrices: const {'organics': 10},
            buyPrices: const {'minerals': 30},
          )),
      _sector(3, [2],
          name: 'Gamma',
          port: _port(
            name: 'Gamma Port',
            sellPrices: const {'organics': 5},
            buyPrices: const {'minerals': 50},
          )),
    ];
    // Sectors 1 and 2 are in the pilot's log; 3 never was.
    for (final id in [1, 2]) {
      PlayerExplorationStorage.instance.ensureKnowledge(id)
        ..visit(tick: 1)
        ..scan(sectors[id - 1], tick: 1, fedSpaceEnd: 9);
    }

    await _pump(tester, sectors);
    expect(find.textContaining('Gamma Port'), findsWidgets);

    await tester.tap(find.text('Known intel only'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Gamma Port'), findsNothing,
        reason: 'never visited, so its prices are not ours to know');
    expect(find.textContaining('Alpha Port'), findsWidgets);
    expect(find.textContaining('Beta Port'), findsWidgets);
    expect(find.textContaining('live universe'), findsNothing);
  });

  testWidgets('the port menu bookmarks a sector', (tester) async {
    await _pump(tester, _twoPorts());

    await tester.tap(find.byTooltip('Port actions').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bookmark').last);
    await tester.pumpAndSettle();

    expect(SectorKnowledgeService.instance.isBookmarked(1), isTrue);
    expect(find.textContaining('Sector #1 bookmarked'), findsOneWidget);
  });

  testWidgets('the port menu opens the port report', (tester) async {
    var opened = -1;
    await _pump(tester, _twoPorts(), onOpenPortReport: (id) => opened = id);

    await tester.tap(find.byTooltip('Port actions').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open port report').last);
    await tester.pumpAndSettle();

    expect(opened, 1);
  });
}
