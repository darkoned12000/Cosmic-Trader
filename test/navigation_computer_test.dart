import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:cosmic_trader/data/models/faction.dart';
import 'package:cosmic_trader/data/models/player.dart';
import 'package:cosmic_trader/data/models/port.dart';
import 'package:cosmic_trader/data/models/sector.dart';
import 'package:cosmic_trader/data/models/sector_knowledge.dart';
import 'package:cosmic_trader/data/storage/player_exploration_storage.dart';
import 'package:cosmic_trader/screens/navigation_computer_screen.dart';
import 'package:cosmic_trader/services/sector_knowledge_service.dart';

Player _player({Map<String, int> factionStandings = const {}}) => Player(
      name: 'Tester',
      currentSectorId: 2,
      hull: 100,
      maxHull: 100,
      shields: 50,
      maxShields: 50,
      cargoUsed: 0,
      maxCargo: 100,
      cargoSize: 5,
      credits: 1000,
      researchPoints: 0,
      factionStandings: factionStandings,
    );

List<Sector> _sectors() => [
      Sector(id: 1, name: 'Alpha', x: 0, y: 0, warpRoutes: [2]),
      Sector(id: 2, name: 'Beta', x: 10, y: 0, warpRoutes: [1, 3]),
      Sector(id: 3, name: 'Gamma', x: 20, y: 0, warpRoutes: [2]),
    ];

void main() {
  setUp(() {
    SectorKnowledgeService.instance.resetForTest();
  });

  tearDown(() {
    SectorKnowledgeService.instance.resetForTest();
  });

  Future<void> pump(WidgetTester tester, {VoidCallback? onBack}) async {
    // Tall viewport on purpose: the screen is a ListView, so anything below
    // the fold is not built at all and a content assertion would report it as
    // missing. Wide enough to keep the cards from wrapping oddly, tall enough
    // for every section to exist.
    tester.view.physicalSize = const Size(1000, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      home: NavigationComputerScreen(
        player: _player(),
        sectors: _sectors(),
        onBack: onBack ?? () {},
      ),
    ));
    await tester.pump();
  }

  testWidgets('renders the chart overview, search and recent jumps',
      (tester) async {
    await pump(tester);
    expect(find.text('Navigation Computer'), findsOneWidget);
    expect(find.text('CHART OVERVIEW'), findsOneWidget);
    expect(find.text('SEARCH THE CHART'), findsOneWidget);
    expect(find.text('RECENT JUMPS'), findsOneWidget);
    expect(find.text('No jumps recorded yet.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a nearest query selects the sector and previews the route',
      (tester) async {
    await pump(tester);
    await tester.tap(find.textContaining('Unvisited:'));
    await tester.pump();
    expect(find.text('You are here.'), findsOneWidget);
  });

  testWidgets('search hides an unvisited sector name but finds its id',
      (tester) async {
    await pump(tester);
    await tester.enterText(find.byType(TextField), 'Gamma');
    await tester.pump();
    expect(find.text('Nothing in the chart matches.'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '3');
    await tester.pump();
    expect(find.text('Unexplored sector'), findsOneWidget);
    expect(find.textContaining('Sector ID'), findsOneWidget);
  });

  testWidgets('back button reports to the caller', (tester) async {
    var back = 0;
    await pump(tester, onBack: () => back++);
    await tester.tap(find.byIcon(Icons.arrow_back_rounded));
    expect(back, 1);
  });

  testWidgets('selected sector intel is priced with the pilot\'s standing',
      (tester) async {
    PlayerExplorationStorage.skipDiskIOForTest = true;
    PlayerExplorationStorage.resetForTest();
    addTearDown(() {
      PlayerExplorationStorage.skipDiskIOForTest = false;
      PlayerExplorationStorage.resetForTest();
    });

    final sectors = [
      Sector(id: 1, name: 'Alpha', x: 0, y: 0, warpRoutes: const [2]),
      Sector(id: 2, name: 'Beta', x: 10, y: 0, warpRoutes: const [1, 3]),
      Sector(
        id: 3,
        name: 'Gamma',
        x: 20,
        y: 0,
        warpRoutes: const [2],
        hasPort: true,
        port: const Port(
          name: 'Exchange',
          portClass: PortClass.free,
          ownerFaction: FactionClass.duran,
          buyPrices: {'ore': 40.0},
          sellPrices: {'minerals': 20.0},
          supply: {'minerals': 50},
          demand: {'ore': 50},
        ),
      ),
    ];
    final snapshot =
        SectorIntel.fromSector(sectors[2], tick: 1, fedSpaceEnd: 9);
    PlayerExplorationStorage.instance.ensureKnowledge(2).visit(tick: 1);
    PlayerExplorationStorage.instance.ensureKnowledge(3)
      ..visit(tick: 1)
      ..intel = snapshot
      ..lastSeenTick = 1;

    tester.view.physicalSize = const Size(1000, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      home: NavigationComputerScreen(
        player: _player(factionStandings: const {'duran': 100}),
        sectors: sectors,
        onBack: () {},
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    await tester.enterText(find.byType(TextField), '3');
    await tester.pump();
    await tester.tap(find.text('Gamma'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('48 cr'), findsOneWidget);
    expect(find.text('16 cr'), findsOneWidget);
  });
}
