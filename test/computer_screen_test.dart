import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:cosmic_trader/data/models/faction.dart';
import 'package:cosmic_trader/data/models/player.dart';
import 'package:cosmic_trader/data/models/port.dart';
import 'package:cosmic_trader/data/models/sector.dart';
import 'package:cosmic_trader/data/storage/player_exploration_storage.dart';
import 'package:cosmic_trader/data/storage/universe_storage.dart';
import 'package:cosmic_trader/screens/bubble_finder_screen.dart';
import 'package:cosmic_trader/screens/computer_screen.dart';
import 'package:cosmic_trader/screens/ports_knowledge_base.dart';
import 'package:cosmic_trader/services/sector_knowledge_service.dart';
import 'support/storage_fakes.dart';

/// Fake universe storage that returns a synthetic universe without touching
/// the filesystem (path_provider is unavailable in widget tests).

Player _makePlayer() => Player(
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

Sector _makeSector(int id, String name) => Sector(
      id: id,
      name: name,
      x: id * 100.0,
      y: id * 50.0,
      warpRoutes: [1, 2, 3].where((w) => w != id).toList(),
    );

void main() {
  setUp(() {
    UniverseStorage.instanceForTest = ReadOnlyUniverse([
      _makeSector(1, 'Alpha Prime'),
      _makeSector(2, 'Beta Reach'),
    ]);
  });

  tearDown(() {
    UniverseStorage.instanceForTest = null;
    SectorKnowledgeService.instance.resetForTest();
    PlayerExplorationStorage.resetForTest();
    PlayerExplorationStorage.skipDiskIOForTest = false;
  });

  Future<void> pumpComputer(WidgetTester tester, {Player? player}) async {
    await tester.pumpWidget(MaterialApp(
      home: ComputerScreen(
        player: player ?? _makePlayer(),
        onPlayerUpdate: (_) {},
      ),
    ));
    // Let the async universe load complete.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.takeException(), isNull);
  }

  testWidgets('Ports Guide back arrow returns to the Computer menu',
      (WidgetTester tester) async {
    // Regression: PortsKnowledgeBaseScreen previously called
    // Navigator.of(context).pop() on its back button, but it is swapped
    // inline inside ComputerScreen (a GameShell tab — not a pushed route).
    // The pop removed the app's root route, disposing GameShell and killing
    // the tick service (gray screen, "[TickService] Stopped").
    await pumpComputer(tester);

    // The Computer menu is a scrolling list, and adding the Navigation
    // Computer pushed Ports Guide below an 800x600 test viewport. A tap on an
    // off-screen widget silently does nothing, so scroll it into view first.
    await tester.ensureVisible(find.text('Ports Guide'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ports Guide'));
    await tester.pumpAndSettle();
    expect(find.byType(PortsKnowledgeBaseScreen), findsOneWidget,
        reason: 'Ports Guide should open');

    await tester.tap(find.byIcon(Icons.arrow_back_rounded));
    await tester.pumpAndSettle();

    // The Computer menu must be back — not an empty/pop up root route.
    expect(find.byType(PortsKnowledgeBaseScreen), findsNothing);
    expect(find.text('Banking'), findsOneWidget,
        reason: 'back should return to the Computer menu, not pop the app');
    expect(tester.takeException(), isNull);
  });

  testWidgets('Port Report prices use the pilot\'s standing', (tester) async {
    UniverseStorage.instanceForTest = ReadOnlyUniverse([
      Sector(
        id: 9,
        name: 'Duran Port',
        x: 0,
        y: 0,
        warpRoutes: const [],
        hasPort: true,
        port: const Port(
          name: 'Exchange',
          portClass: PortClass.free,
          owner: 'Duran Hegemony',
          ownerFaction: FactionClass.duran,
          buyPrices: {'ore': 40.0},
          sellPrices: {'minerals': 20.0},
          supply: {'minerals': 50},
          demand: {'ore': 50},
        ),
      ),
    ]);
    final player = _makePlayer().copyWith(factionStandings: {'duran': 100});
    await pumpComputer(tester, player: player);
    await tester.tap(find.text('Port Report'));
    await tester.pumpAndSettle();

    // Port Report shows the same standing-adjusted bid/ask as the Trade Finder:
    // port buys ore at 40 * 1.2 = 48, port sells minerals at 20 * 0.8 = 16.
    expect(find.text('48 cr'), findsOneWidget);
    expect(find.text('16 cr'), findsOneWidget);
  });

  testWidgets('Port Report can bookmark a sector into the pilot log',
      (WidgetTester tester) async {
    UniverseStorage.instanceForTest = ReadOnlyUniverse([
      Sector(
        id: 1,
        name: 'Alpha Prime',
        x: 0,
        y: 0,
        warpRoutes: const [2],
        hasPort: true,
        port: const Port(
          name: 'Stardock',
          portClass: PortClass.federal,
          buyPrices: {'minerals': 40.0},
          sellPrices: {'industrial': 220.0},
        ),
      ),
      _makeSector(2, 'Beta Reach'),
    ]);

    await pumpComputer(tester);
    await tester.tap(find.text('Port Report'));
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.bookmark_border), findsOneWidget);
    await tester.tap(find.byIcon(Icons.bookmark_border));
    await tester.pump();

    expect(SectorKnowledgeService.instance.isBookmarked(1), isTrue);
    expect(find.byIcon(Icons.bookmark), findsOneWidget,
        reason: 'the control must show the state it just wrote');

    // Let the debounced write fire so no timer outlives the test.
    await tester.pump(const Duration(milliseconds: 500));
  });

  testWidgets('the Bubble Finder is its own Computer tool', (tester) async {
    // The screen reads the pilot log in initState; in a widget test the real
    // file I/O inside the fake-async zone never completes.
    PlayerExplorationStorage.skipDiskIOForTest = true;
    await pumpComputer(tester);

    await tester.ensureVisible(find.text('Bubble Finder'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bubble Finder'));
    await tester.pumpAndSettle();

    expect(find.byType(BubbleFinderScreen), findsOneWidget);
    expect(find.text('No bubbles charted yet.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Port Report badges live and unknown intel', (tester) async {
    UniverseStorage.instanceForTest = ReadOnlyUniverse([
      Sector(
        id: 1,
        name: 'Alpha',
        x: 0,
        y: 0,
        warpRoutes: const [2],
        hasPort: true,
        port: const Port(
          name: 'Here Port',
          portClass: PortClass.federal,
          buyPrices: {'minerals': 40.0},
          sellPrices: {'industrial': 200.0},
        ),
      ),
      Sector(
        id: 2,
        name: 'Beta',
        x: 10,
        y: 0,
        warpRoutes: const [1],
        hasPort: true,
        port: const Port(
          name: 'Far Port',
          portClass: PortClass.free,
          buyPrices: {'minerals': 30.0},
          sellPrices: {'industrial': 210.0},
        ),
      ),
    ]);
    await pumpComputer(tester);
    await tester.tap(find.text('Port Report'));
    await tester.pumpAndSettle();

    // The player is in sector 1, so that port is live. Sector 2 has never
    // been seen, and the badge has to say so rather than imply it is current.
    expect(find.text('LIVE'), findsOneWidget);
    expect(find.text('Unknown'), findsOneWidget);
  });

  testWidgets('Port Report advanced filters narrow the list', (tester) async {
    UniverseStorage.instanceForTest = ReadOnlyUniverse(_portUniverse());
    await pumpComputer(tester);
    await tester.tap(find.text('Port Report'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('More filters'));
    await tester.pumpAndSettle();

    // Defense 2 belongs only to the near port.
    await tester.ensureVisible(find.widgetWithText(ChoiceChip, 'L2'));
    await tester.tap(find.widgetWithText(ChoiceChip, 'L2'));
    await tester.pump();
    expect(find.text('Here Port'), findsOneWidget);
    expect(find.text('Far Port'), findsNothing);
  });

  testWidgets('Port Report filters by owner', (tester) async {
    UniverseStorage.instanceForTest = ReadOnlyUniverse(_portUniverse());
    await pumpComputer(tester);
    await tester.tap(find.text('Port Report'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('More filters'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.widgetWithText(ChoiceChip, 'Duran'));
    await tester.tap(find.widgetWithText(ChoiceChip, 'Duran'));
    await tester.pump();
    expect(find.text('Here Port'), findsOneWidget);
    expect(find.text('Far Port'), findsNothing);
  });

  testWidgets('Port Report filters by distance', (tester) async {
    UniverseStorage.instanceForTest = ReadOnlyUniverse(_portUniverse());
    await pumpComputer(tester);
    await tester.tap(find.text('Port Report'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('More filters'));
    await tester.pumpAndSettle();

    // The far port is two hops away through #3.
    await tester.ensureVisible(find.widgetWithText(ChoiceChip, '≤1'));
    await tester.tap(find.widgetWithText(ChoiceChip, '≤1'));
    await tester.pump();
    expect(find.text('Here Port'), findsOneWidget);
    expect(find.text('Far Port'), findsNothing);
  });

  testWidgets('Port Report filters by intel freshness', (tester) async {
    UniverseStorage.instanceForTest = ReadOnlyUniverse(_portUniverse());
    await pumpComputer(tester);
    await tester.tap(find.text('Port Report'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('More filters'));
    await tester.pumpAndSettle();

    // Sector 1 is live (fresh); only the unseen port is unknown.
    await tester.ensureVisible(find.widgetWithText(ChoiceChip, 'Unknown'));
    await tester.tap(find.widgetWithText(ChoiceChip, 'Unknown'));
    await tester.pump();
    expect(find.text('Far Port'), findsOneWidget);
    expect(find.text('Here Port'), findsNothing);
  });
}

/// Two ports, two hops apart, with distinct defense/owner/freshness.
List<Sector> _portUniverse() => [
      Sector(
        id: 1,
        name: 'Alpha',
        x: 0,
        y: 0,
        warpRoutes: const [3],
        hasPort: true,
        port: const Port(
          name: 'Here Port',
          portClass: PortClass.federal,
          buyPrices: {'minerals': 40.0},
          sellPrices: {'industrial': 200.0},
          defenseLevel: 2,
          owner: 'Guild Master',
          ownerFaction: FactionClass.duran,
        ),
      ),
      Sector(id: 3, name: 'Mid', x: 5, y: 0, warpRoutes: const [1, 2]),
      Sector(
        id: 2,
        name: 'Beta',
        x: 10,
        y: 0,
        warpRoutes: const [3],
        hasPort: true,
        port: const Port(
          name: 'Far Port',
          portClass: PortClass.free,
          buyPrices: {'minerals': 30.0},
          sellPrices: {'industrial': 210.0},
        ),
      ),
    ];
