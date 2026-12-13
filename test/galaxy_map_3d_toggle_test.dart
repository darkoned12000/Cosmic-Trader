import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:cosmic_trader/data/models/sector.dart';
import 'package:cosmic_trader/data/storage/player_exploration_storage.dart';
import 'package:cosmic_trader/data/storage/universe_storage.dart';
import 'package:cosmic_trader/screens/galaxy_map.dart';
import 'package:cosmic_trader/services/game_clock.dart';
import 'package:cosmic_trader/services/sector_knowledge_service.dart';
import 'support/storage_fakes.dart';

Sector _sector(int id, List<int> warps) => Sector(
      id: id,
      name: 'Sector $id',
      x: id * 100,
      y: id * 50,
      warpRoutes: warps,
    );

void main() {
  setUp(() {
    // File I/O never completes inside the widget-test fake-async zone; the
    // store's real serialisation is covered by the plain tests.
    PlayerExplorationStorage.skipDiskIOForTest = true;
    UniverseStorage.instanceForTest = ReadOnlyUniverse([
      _sector(1, [2, 3]),
      _sector(2, [1, 3]),
      _sector(3, [1, 2]),
    ]);
    SectorKnowledgeService.instance.resetForTest();
    PlayerExplorationStorage.resetForTest();
    GameClock.resetForTest(100);
  });

  tearDown(() {
    PlayerExplorationStorage.skipDiskIOForTest = false;
    UniverseStorage.instanceForTest = null;
    SectorKnowledgeService.instance.resetForTest();
    PlayerExplorationStorage.resetForTest();
  });

  /// Mounts the map and lets the chunked force layout finish.
  Future<void> pumpMap(WidgetTester tester, {double width = 1000}) async {
    tester.view.physicalSize = Size(width, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: GalaxyMap(currentSectorId: 1, playerId: 'pilot'),
      ),
    ));
    await tester.pump();
    // The layout yields between chunks; one pump per chunk plus slack.
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  testWidgets('the 3D toggle switches modes and the map keeps working',
      (tester) async {
    await pumpMap(tester);
    expect(tester.takeException(), isNull);

    // Starts flat.
    expect(find.byTooltip('Switch to 3D view'), findsOneWidget);

    await tester.tap(find.byTooltip('Switch to 3D view'));
    await tester.pump();
    expect(find.byTooltip('Switch to 2D map'), findsOneWidget);
    // The projected content must be clipped to the map column, or lanes paint
    // over the navigation rail and the side panel.
    expect(find.byKey(const ValueKey('galaxy-3d-clip')), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Orbit by dragging the 3D surface.
    final surface = find.byWidgetPredicate(
        (w) => w is GestureDetector && w.onScaleUpdate != null);
    expect(surface, findsOneWidget,
        reason: 'the 3D layer must offer an orbit gesture');
    await tester.drag(surface, const Offset(60, 30));
    await tester.pump();
    expect(tester.takeException(), isNull);

    // Search still selects a sector while in 3D.
    await tester.enterText(find.byType(TextField), '2');
    await tester.pump();
    expect(find.text('Sector #2'), findsWidgets);

    // And back to the flat view.
    await tester.tap(find.byTooltip('Switch to 2D map'));
    await tester.pump();
    expect(find.byTooltip('Switch to 3D view'), findsOneWidget);
    expect(find.byKey(const ValueKey('galaxy-3d-clip')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('3D survives a phone-width layout with an active search',
      (tester) async {
    await pumpMap(tester, width: 430);
    await tester.tap(find.byTooltip('Switch to 3D view'));
    await tester.pump();

    // A non-empty query adds the up/down/clear suffix, which is the widest the
    // search row ever gets next to five icon buttons.
    await tester.enterText(find.byType(TextField), '2');
    await tester.pump();

    expect(find.byTooltip('Switch to 2D map'), findsOneWidget);
    expect(find.textContaining('Sector #2'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
