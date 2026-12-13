import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:cosmic_trader/data/models/player.dart';
import 'package:cosmic_trader/data/models/port.dart';
import 'package:cosmic_trader/data/models/sector.dart';
import 'package:cosmic_trader/data/storage/player_exploration_storage.dart';
import 'package:cosmic_trader/data/storage/universe_storage.dart';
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
  });

  Future<void> pumpComputer(WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(
      home: ComputerScreen(
        player: _makePlayer(),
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
}
