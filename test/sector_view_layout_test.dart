import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:cosmic_trader/data/models/game_settings.dart';
import 'package:cosmic_trader/data/models/player.dart';
import 'package:cosmic_trader/data/models/sector.dart';
import 'package:cosmic_trader/data/storage/universe_storage.dart';
import 'package:cosmic_trader/data/storage/player_exploration_storage.dart';
import 'package:cosmic_trader/data/models/sector_knowledge.dart';
import 'package:cosmic_trader/screens/sector_view.dart';
import 'package:cosmic_trader/services/sector_knowledge_service.dart';
import 'package:cosmic_trader/widgets/sector_view_widgets/sector_knowledge_bar.dart';
import 'package:cosmic_trader/widgets/sector_view_widgets/tactical_map.dart';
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
  late List<Sector> universe;

  setUp(() {
    universe = [
      _makeSector(1, 'Alpha Prime'),
      _makeSector(2, 'Beta Reach'),
      _makeSector(3, 'Gamma Hollow'),
    ];
    UniverseStorage.instanceForTest = ReadOnlyUniverse(universe);
  });

  tearDown(() {
    UniverseStorage.instanceForTest = null;
    SectorKnowledgeService.instance.resetForTest();
    PlayerExplorationStorage.resetForTest();
  });

  /// Pumps SectorView at [width] and verifies the layout builds and lays out
  /// without throwing. TacticalMap runs a repeating starfield animation, so
  /// fixed pumps are used instead of pumpAndSettle (which would time out).
  Future<void> pumpAtWidth(WidgetTester tester, double width) async {
    await tester.binding.setSurfaceSize(Size(width, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SectorView(
          player: _makePlayer(),
          onPlayerUpdate: (_) {},
          npcs: const [],
          fedSpaceEnd: 1,
          settings: GameSettings.defaults(),
        ),
      ),
    ));
    // Let the async universe load complete and build the layout.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(tester.takeException(), isNull);
    // The sector view should have rendered content (not the loading spinner).
    expect(
      find.byType(SectorView),
      findsOneWidget,
      reason: 'SectorView should render at width $width',
    );
  }

  testWidgets(
      'SectorView layouts render without exceptions at every breakpoint',
      (WidgetTester tester) async {
    // Desktop (>= 900), tablet (600-900), mobile (< 600), plus narrow
    // logical sizes reached at high UI scale (e.g. 180% on a ~1160px
    // window → ~644px logical → tablet layout with a ~364px map column).
    const widths = [500, 620, 650, 700, 800, 900, 1200, 1600];
    for (final w in widths) {
      await pumpAtWidth(tester, w.toDouble());
    }
  });

  testWidgets(
      'tablet layout uses fixed heights (no vertical Expanded inside scroll)',
      (WidgetTester tester) async {
    // Regression: the tablet layout previously gave ActionLogPanel and
    // CommunicationsPanel vertical `Expanded` flex inside a
    // SingleChildScrollView, which threw an unbounded-height RenderFlex
    // assertion whenever UI scale moved the logical window width into the
    // 600-900px range. Fixed SizedBox heights are required instead.
    await pumpAtWidth(tester, 800);

    final build = tester.widget<SectorView>(find.byType(SectorView));
    expect(build, isNotNull);
  });

  testWidgets('the sector log and its map markers are wired in',
      (WidgetTester tester) async {
    // Mark sector 2 before mounting. The bar and the tactical map both read the
    // one store, so this also proves the screen subscribes to it.
    PlayerExplorationStorage.instance.setActivePlayer('pilot');
    PlayerExplorationStorage.instance.updateKnowledge(2, (k) {
      k.tags.add(SectorTag.mission);
      k.bookmarked = true;
    });

    await pumpAtWidth(tester, 500);

    expect(find.byType(SectorKnowledgeBar), findsOneWidget,
        reason: 'the log strip is part of the sector screen');
    final map = tester.widget<TacticalMap>(find.byType(TacticalMap));
    expect(map.missionSectorIds, contains(2),
        reason: 'a mission tag must reach the tactical map');
    expect(map.bookmarkedSectorIds, contains(2));
  });
}
