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

  Future<void> pumpMap(WidgetTester tester, {required bool fogOfWar}) async {
    tester.view.physicalSize = const Size(1000, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: GalaxyMap(
          currentSectorId: 1,
          playerId: 'pilot',
          fogOfWar: fogOfWar,
        ),
      ),
    ));
    await tester.pump();
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  /// Searches for a sector id, which selects and centres it -- a far more
  /// stable way into the detail panel than tapping a node at a layout position.
  Future<void> selectSector(WidgetTester tester, String id) async {
    await tester.enterText(find.byType(TextField), id);
    await tester.pump();
  }

  testWidgets('fog on withholds an unvisited sector', (tester) async {
    await pumpMap(tester, fogOfWar: true);
    await selectSector(tester, '2');

    expect(find.text('Unknown Sector'), findsOneWidget);
    expect(find.text('Warp Connections'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('fog off shows it like a visited one', (tester) async {
    await pumpMap(tester, fogOfWar: false);
    await selectSector(tester, '2');

    expect(find.text('Unknown Sector'), findsNothing);
    expect(find.text('Warp Connections'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('fog off does not rewrite the pilot log', (tester) async {
    await pumpMap(tester, fogOfWar: false);
    // The map shows everything, but nothing was recorded as visited.
    expect(PlayerExplorationStorage.instance.visited, isEmpty);
  });
}
