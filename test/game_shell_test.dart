import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:cosmic_trader/data/models/faction.dart';
import 'package:cosmic_trader/data/models/game_settings.dart';
import 'package:cosmic_trader/data/models/npc_ship.dart';
import 'package:cosmic_trader/data/models/planet.dart';
import 'package:cosmic_trader/data/models/player.dart';
import 'package:cosmic_trader/data/models/port.dart';
import 'package:cosmic_trader/data/models/sector.dart';
import 'package:cosmic_trader/data/models/sector_knowledge.dart';
import 'package:cosmic_trader/data/models/ship_templates.dart';
import 'package:cosmic_trader/data/storage/npc_storage.dart';
import 'package:cosmic_trader/data/storage/player_exploration_storage.dart';
import 'package:cosmic_trader/data/storage/player_storage.dart';
import 'package:cosmic_trader/data/storage/settings_storage.dart';
import 'package:cosmic_trader/data/storage/universe_storage.dart';
import 'package:cosmic_trader/screens/galaxy_map.dart';
import 'package:cosmic_trader/screens/game_shell.dart';
import 'package:cosmic_trader/services/energy_service.dart';
import 'package:cosmic_trader/services/sector_knowledge_service.dart';
import 'support/storage_fakes.dart';

/// Fake universe storage that returns a synthetic universe without touching
/// the filesystem (path_provider is unavailable in widget tests).

Player _makePlayer({
  int currentSectorId = 1,
  int hull = 100,
  int shields = 50,
  int energy = 1000,
  int maxEnergy = 1000,
  int credits = 1000,
  int maxCargo = 100,
  Map<String, int> cargo = const {},
  int cargoUsed = 0,
  Map<String, int> factionStandings = const {},
}) =>
    Player(
      name: 'Tester',
      currentSectorId: currentSectorId,
      hull: hull,
      maxHull: 100,
      shields: shields,
      maxShields: 50,
      cargo: cargo,
      cargoUsed: cargoUsed,
      maxCargo: maxCargo,
      cargoSize: 5,
      credits: credits,
      researchPoints: 0,
      energy: energy,
      maxEnergy: maxEnergy,
      factionStandings: factionStandings,
    );

NpcShip _pirateIn(int sectorId) => NpcShip.create(
      faction: FactionClass.pirate,
      shipDef: ShipDefinition.allShips.first,
      currentSectorId: sectorId,
      startingCredits: 10000,
      seed: 1,
    );

Sector _makeSector(int id, String name) => Sector(
      id: id,
      name: name,
      x: id * 100.0,
      y: id * 50.0,
      warpRoutes: [1, 2, 3].where((w) => w != id).toList(),
    );

const _pathProviderChannel = MethodChannel('plugins.flutter.io/path_provider');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory documentsDir;

  setUp(() {
    // Point path_provider at a real temp folder so the storages complete
    // their writes (otherwise the save futures never resolve in the
    // fake-async test zone and the exit-timeout timer stays pending).
    documentsDir = Directory.systemTemp.createTempSync('ct_documents');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      _pathProviderChannel,
      (call) async => documentsDir.path,
    );
    // Let SystemNavigator.pop() (the non-desktop exit path) resolve — the
    // framework already treats 'flutter/platform' as an optional channel, so
    // no mock is required here.

    UniverseStorage.instanceForTest = ReadOnlyUniverse([
      _makeSector(1, 'Alpha Prime'),
      _makeSector(2, 'Beta Reach'),
      _makeSector(3, 'Gamma Hollow'),
    ]);
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_pathProviderChannel, null);
    UniverseStorage.instanceForTest = null;
    if (documentsDir.existsSync()) {
      documentsDir.deleteSync(recursive: true);
    }
  });

  /// Pumps GameShell, then unmounts it so the tick timer and any animations
  /// are disposed before the test ends (no pending-timer failures).
  Future<void> pumpShell(WidgetTester tester, Size size,
      {Player? player}) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
        MaterialApp(home: GameShell(initialPlayer: player ?? _makePlayer())));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.takeException(), isNull);
  }

  Future<void> unmountShell(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  }

  /// Pumps GameShell with an isolated in-memory universe, player store and
  /// pilot log for an autopilot/executor test, and resets them afterwards.
  ///
  /// [visited] sectors are marked visited at tick 0 and [intel] entries get a
  /// captured snapshot (also at tick 0, so nothing reads as stale). Tapping
  /// the Explore tab is included unless [openExplore] is false (the Port tests
  /// open the Port tab themselves).
  Future<_ShellHarness> pumpExploreShell(
    WidgetTester tester, {
    Player? player,
    List<Sector>? sectors,
    List<NpcShip> npcs = const [],
    Set<int> visited = const {1},
    Map<int, SectorIntel> intel = const {},
    Size size = const Size(1600, 2200),
    bool openExplore = true,
  }) async {
    final storage = _InstantPlayerStorage();
    PlayerStorage.instanceForTest = storage;
    NpcStorage.instanceForTest = FakeNpcStorage(npcs);

    PlayerExplorationStorage.skipDiskIOForTest = true;
    SectorKnowledgeService.instance.resetForTest();
    PlayerExplorationStorage.resetForTest();
    for (final id in visited) {
      PlayerExplorationStorage.instance.ensureKnowledge(id).visit(tick: 0);
    }
    for (final entry in intel.entries) {
      final knowledge = PlayerExplorationStorage.instance
          .ensureKnowledge(entry.key)
        ..visit(tick: 0);
      knowledge.intel = entry.value;
      knowledge.lastSeenTick = entry.value.capturedTick;
    }
    addTearDown(() {
      PlayerStorage.instanceForTest = null;
      NpcStorage.instanceForTest = null;
      SectorKnowledgeService.instance.resetForTest();
      PlayerExplorationStorage.skipDiskIOForTest = false;
      PlayerExplorationStorage.resetForTest();
    });

    UniverseStorage.instanceForTest = FaithfulUniverse(sectors ??
        [
          Sector(id: 1, name: 'Alpha', x: 0, y: 0, warpRoutes: const [2]),
          Sector(id: 2, name: 'Beta', x: 10, y: 0, warpRoutes: const [1]),
        ]);

    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
        MaterialApp(home: GameShell(initialPlayer: player ?? _makePlayer())));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.takeException(), isNull);

    if (openExplore) {
      await tester.tap(find.text('Explore'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
    }
    return _ShellHarness(storage);
  }

  /// Opens the Port tab's trade-route panel and executes a route to
  /// [destination].
  Future<void> executeTradeRoute(WidgetTester tester, int destination) async {
    await tester.tap(find.text('Port'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.enterText(
        find.widgetWithText(TextField, 'Destination sector #'), '$destination');
    await tester.tap(find.text('Lookup'));
    await tester.pump();
    await tester.ensureVisible(find.text('Execute Trade Route'));
    await tester.tap(find.text('Execute Trade Route'));
    await tester.pump();
  }

  testWidgets('Exit Game is available in the small layout and does not throw',
      (WidgetTester tester) async {
    await pumpShell(tester, const Size(580, 900));

    // AppBar action with "Exit Game" tooltip.
    final exitButton = find.byTooltip('Exit Game');
    expect(exitButton, findsOneWidget,
        reason: 'small layout AppBar should expose Exit Game');

    await tester.tap(exitButton);
    await tester.pump();
    // Pump past the exit-save timeout: real file I/O can't resolve inside
    // the fake-async zone, so firing the 10s timeout completes the exit
    // flow deterministically (the save handlers never throw either way).
    await tester.pump(const Duration(seconds: 11));
    expect(tester.takeException(), isNull,
        reason: 'tapping Exit Game must not throw');

    await unmountShell(tester);
  });

  testWidgets('Exit Game is available in the rail layout and does not throw',
      (WidgetTester tester) async {
    await pumpShell(tester, const Size(1600, 900));

    // Rail bottom button labelled "Exit Game" below "Logout".
    expect(find.widgetWithText(TextButton, 'Exit Game'), findsOneWidget,
        reason: 'large layout rail should expose an Exit Game button');
    expect(find.widgetWithText(TextButton, 'Logout'), findsOneWidget);

    await tester.tap(find.text('Exit Game'));
    await tester.pump();
    // Pump past the exit-save timeout: real file I/O can't resolve inside
    // the fake-async zone, so firing the 10s timeout completes the exit
    // flow deterministically (the save handlers never throw either way).
    await tester.pump(const Duration(seconds: 11));
    expect(tester.takeException(), isNull,
        reason: 'tapping Exit Game must not throw');

    await unmountShell(tester);
  });

  testWidgets('rail remains usable in a short desktop panel',
      (WidgetTester tester) async {
    await pumpShell(tester, const Size(700, 500));

    expect(find.byType(NavigationRail), findsOneWidget);
    expect(tester.takeException(), isNull,
        reason: 'a short desktop panel must not overflow the navigation rail');

    await unmountShell(tester);
  });

  testWidgets('Explore Start runs the autopilot to the frontier',
      (WidgetTester tester) async {
    await pumpExploreShell(tester, sectors: [
      Sector(id: 1, name: 'Alpha', x: 0, y: 0, warpRoutes: const [2]),
      Sector(id: 2, name: 'Beta', x: 10, y: 0, warpRoutes: const [1, 3]),
      Sector(id: 3, name: 'Gamma Hollow', x: 20, y: 0, warpRoutes: const [2]),
    ]);

    await tester.tap(find.text('Start'));
    await tester.pump();
    // Initial beat, two hops and their pauses, and the gap between steps.
    for (var i = 0; i < 14; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }

    // The run walked 1 -> 2 -> 3 and stopped when the frontier was gone.
    expect(find.textContaining('GAMMA HOLLOW'), findsWidgets,
        reason: 'the autopilot should have moved the player');
    expect(find.text('LAST RUN REPORT'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await unmountShell(tester);
  });

  testWidgets('the trade-route executor trades through AutoTradeService',
      (WidgetTester tester) async {
    final harness = await pumpExploreShell(
      tester,
      size: const Size(1600, 900),
      openExplore: false,
      sectors: [
        Sector(
          id: 1,
          name: 'Alpha',
          x: 0,
          y: 0,
          warpRoutes: const [2],
          hasPort: true,
          port: const Port(
            name: 'Home Port',
            portClass: PortClass.free,
            buyPrices: {'organics': 20.0},
            sellPrices: {'minerals': 10.0},
            supply: {'minerals': 100},
            demand: {'organics': 100},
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
            buyPrices: {'minerals': 40.0},
            sellPrices: {'organics': 10.0},
            supply: {'organics': 100},
            demand: {'minerals': 100},
          ),
        ),
      ],
    );
    final storage = harness.storage;

    await executeTradeRoute(tester, 2);

    // Starting trade, warp out, target trade, warp home, report.
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }

    expect(find.text('Trade Run Report'), findsOneWidget);
    expect(
        find.descendant(
            of: find.byType(AlertDialog),
            matching: find.textContaining('Trade route complete')),
        findsOneWidget);
    expect(
        find.descendant(
            of: find.byType(AlertDialog),
            matching: find.textContaining('P&L +2000 cr')),
        findsOneWidget,
        reason: 'the report carries the cycle P&L');
    expect(
        find.descendant(
            of: find.byType(AlertDialog),
            matching: find.textContaining('Cycle 1:')),
        findsOneWidget,
        reason: 'the report carries per-cycle results');

    final universe = await UniverseStorage.instance.loadUniverse();
    final startPort = universe.firstWhere((s) => s.id == 1).port!;
    final targetPort = universe.firstWhere((s) => s.id == 2).port!;
    expect(startPort.getSupply('minerals'), 0,
        reason: 'the executor bought out the start port');
    expect(targetPort.getDemand('minerals'), 0,
        reason: 'the executor sold the load at the destination');
    expect(storage.lastSaved!.credits, greaterThan(1000));

    expect(tester.takeException(), isNull);

    await unmountShell(tester);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('Stop Auto-Explore is reachable from the Sector page',
      (WidgetTester tester) async {
    await pumpExploreShell(tester, sectors: [
      Sector(id: 1, name: 'Alpha', x: 0, y: 0, warpRoutes: const [2]),
      Sector(id: 2, name: 'Beta', x: 10, y: 0, warpRoutes: const [1, 3]),
      Sector(id: 3, name: 'Gamma', x: 20, y: 0, warpRoutes: const [2]),
    ]);

    await tester.tap(find.text('Start'));
    await tester.pump();
    // Long enough for the first hop, short enough that the run is still going.
    await tester.pump(const Duration(milliseconds: 1000));

    await tester.tap(find.byIcon(Icons.location_on_outlined));
    await tester.pump();
    expect(find.text('Stop Auto-Explore'), findsOneWidget,
        reason: 'the run happens on other tabs, so the stop must be reachable');

    await tester.tap(find.text('Stop Auto-Explore'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));

    expect(find.text('Stop Auto-Explore'), findsNothing);
    expect(tester.takeException(), isNull);

    await unmountShell(tester);
  });

  testWidgets('a trading autopilot keeps working when nothing is left to chart',
      (WidgetTester tester) async {
    // Two ports, both charted: nothing to explore, but ore is 10 here and 30
    // one hop away.
    final harness = await pumpExploreShell(
      tester,
      visited: const {1, 2},
      sectors: [
        Sector(
          id: 1,
          name: 'Alpha',
          x: 0,
          y: 0,
          warpRoutes: const [2],
          hasPort: true,
          port: const Port(
            name: 'Cheap Ore',
            portClass: PortClass.free,
            buyPrices: {},
            sellPrices: {'ore': 10.0},
            supply: {'ore': 5},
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
            name: 'Rich Buyer',
            portClass: PortClass.free,
            buyPrices: {'ore': 30.0},
            sellPrices: {},
            demand: {'ore': 100},
          ),
        ),
      ],
    );
    final storage = harness.storage;

    await tester.tap(find.text('Trade while exploring'));
    await tester.pump();
    await tester.tap(find.text('Start'));
    await tester.pump();
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }

    // The circuit ran: the shelf was bought, not an exploration stop.
    final universe = await UniverseStorage.instance.loadUniverse();
    expect(universe.firstWhere((s) => s.id == 1).port!.getSupply('ore'), 0);
    expect(storage.lastSaved!.credits, isNot(1000));
    expect(tester.takeException(), isNull);

    await unmountShell(tester);
  });

  testWidgets('a trading autopilot moves on when this port is exhausted',
      (WidgetTester tester) async {
    await pumpExploreShell(
      tester,
      visited: const {1, 2, 3},
      sectors: [
        // The best-looking trade starts here but cannot run: no stock.
        Sector(
          id: 1,
          name: 'Alpha',
          x: 0,
          y: 0,
          warpRoutes: const [2, 3],
          hasPort: true,
          port: const Port(
            name: 'Dry Seller',
            portClass: PortClass.free,
            buyPrices: {'organics': 20.0},
            sellPrices: {'ore': 10.0},
          ),
        ),
        Sector(
          id: 2,
          name: 'Beta',
          x: 10,
          y: 0,
          warpRoutes: const [1, 3],
          hasPort: true,
          port: const Port(
            name: 'Rich Buyer',
            portClass: PortClass.free,
            buyPrices: {'ore': 100.0, 'minerals': 40.0},
            sellPrices: {'organics': 5.0},
            demand: {'ore': 100, 'minerals': 100},
            supply: {'organics': 100},
          ),
        ),
        Sector(
          id: 3,
          name: 'Gamma',
          x: 20,
          y: 0,
          warpRoutes: const [1, 2],
          hasPort: true,
          port: const Port(
            name: 'Stocked Seller',
            portClass: PortClass.free,
            buyPrices: {},
            sellPrices: {'minerals': 10.0},
            supply: {'minerals': 5},
          ),
        ),
      ],
    );

    await tester.tap(find.text('Trade while exploring'));
    await tester.pump();
    await tester.tap(find.text('Start'));
    await tester.pump();
    for (var i = 0; i < 14; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }

    // It left the dry port and worked the circuit rather than stopping.
    final universe = await UniverseStorage.instance.loadUniverse();
    expect(universe.firstWhere((s) => s.id == 3).port!.getSupply('minerals'), 0,
        reason: 'it bought at the stocked port it flew to');
    expect(
        find.textContaining('Auto-trade', skipOffstage: false), findsWidgets);
    expect(tester.takeException(), isNull);

    await unmountShell(tester);
    // The run may be mid-pause; drain its timer so nothing is pending.
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('Explore is a tab under Planet and opens its console',
      (WidgetTester tester) async {
    await pumpShell(tester, const Size(1600, 900));

    // IndexedStack builds every tab, so assert on what is *on screen*: the
    // Explore console's own title is offstage until the tab is selected.
    expect(find.text('EXPLORE'), findsNothing);

    await tester.tap(find.text('Explore'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('EXPLORE'), findsOneWidget);
    expect(find.text('AUTOPILOT'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await unmountShell(tester);
  });

  testWidgets('auto-refuel flies to the chosen emporium, buys fuel and resumes',
      (WidgetTester tester) async {
    final harness = await pumpExploreShell(
      tester,
      player: _makePlayer(energy: 100, maxEnergy: 1000, credits: 2000),
      sectors: [
        Sector(id: 1, name: 'Alpha', x: 0, y: 0, warpRoutes: const [2]),
        Sector(
          id: 2,
          name: 'Refinery',
          x: 10,
          y: 0,
          warpRoutes: const [1],
          hasPort: true,
          port: const Port(
            name: 'Fuel Depot',
            portClass: PortClass.hardwareEmporium,
            buyPrices: {},
            sellPrices: {},
          ),
        ),
      ],
      intel: {
        2: const SectorIntel(
            capturedTick: 0, hasPort: true, hardwareEmporium: true),
      },
    );
    final storage = harness.storage;

    // The emporium was charted, so the refuel switch is live.
    await tester.tap(find.text('Auto-refuel'));
    await tester.pump();

    await tester.tap(find.text('Start'));
    await tester.pump();
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }

    // Flew 1 -> 2 on the starter engine, then filled the tank to 1000.
    final warpCost = EnergyService.warpCost(_makePlayer(), hops: 1);
    final expectedCredits = 2000 - (1000 - (100 - warpCost));
    expect(storage.lastSaved!.currentSectorId, 2);
    expect(storage.lastSaved!.energy, 1000);
    expect(storage.lastSaved!.credits, expectedCredits);
    expect(find.text('LAST RUN REPORT'), findsOneWidget);
    expect(find.text('Nothing left to chart'), findsOneWidget,
        reason: 'after refuelling the run resumed and only stopped when the '
            'chart was complete');
    expect(tester.takeException(), isNull);

    await unmountShell(tester);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('auto-refuel does not start when the pilot cannot afford fuel',
      (WidgetTester tester) async {
    final harness = await pumpExploreShell(
      tester,
      player: _makePlayer(energy: 100, maxEnergy: 1000, credits: 0),
      intel: {
        2: const SectorIntel(
            capturedTick: 0, hasPort: true, hardwareEmporium: true),
      },
    );

    await tester.tap(find.text('Auto-refuel'));
    await tester.pump();
    await tester.tap(find.text('Start'));
    await tester.pump(const Duration(milliseconds: 100));

    // With no credits shouldRefuel is false, so the energy floor stops the
    // run before it flies anywhere.
    expect(find.text('LAST RUN REPORT'), findsOneWidget);
    expect(
        find.text('Energy at 100 - refuel before exploring'), findsOneWidget);
    expect(harness.storage.lastSaved, isNull,
        reason: 'nothing moved and nothing was bought');
    expect(find.text('IDLE'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await unmountShell(tester);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('auto-refuel refuses an emporium whose faction denies service',
      (WidgetTester tester) async {
    final harness = await pumpExploreShell(
      tester,
      player: _makePlayer(
        energy: 100,
        maxEnergy: 1000,
        credits: 2000,
        factionStandings: const {'duran': -60},
      ),
      sectors: [
        Sector(id: 1, name: 'Alpha', x: 0, y: 0, warpRoutes: const [2]),
        Sector(
          id: 2,
          name: 'Refinery',
          x: 10,
          y: 0,
          warpRoutes: const [1],
          hasPort: true,
          port: const Port(
            name: 'Fuel Depot',
            portClass: PortClass.hardwareEmporium,
            buyPrices: {},
            sellPrices: {},
            ownerFaction: FactionClass.duran,
          ),
        ),
      ],
      intel: {
        2: const SectorIntel(
            capturedTick: 0, hasPort: true, hardwareEmporium: true),
      },
    );

    await tester.tap(find.text('Auto-refuel'));
    await tester.pump();
    await tester.tap(find.text('Start'));
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('LAST RUN REPORT'), findsOneWidget);
    expect(
        find.text('Emporium at Sector #2 refuses service '
            '(standing -60, needs above -50)'),
        findsOneWidget);
    expect(harness.storage.lastSaved, isNull,
        reason: 'the autopilot must not fly to an emporium that refuses it');
    expect(find.text('IDLE'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await unmountShell(tester);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a hostile in the target sector stops the explore run',
      (WidgetTester tester) async {
    final harness = await pumpExploreShell(
      tester,
      player: _makePlayer(energy: 500),
      npcs: [_pirateIn(2)],
    );

    await tester.tap(find.text('Start'));
    await tester.pump();
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }

    expect(harness.storage.lastSaved!.currentSectorId, 2);
    expect(find.text('LAST RUN REPORT'), findsOneWidget);
    expect(find.text('Hostile pilot in the sector'), findsOneWidget);
    expect(find.text('IDLE'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await unmountShell(tester);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a hostile in the starting sector stops before moving',
      (WidgetTester tester) async {
    final harness = await pumpExploreShell(
      tester,
      player: _makePlayer(energy: 500),
      npcs: [_pirateIn(1)],
    );

    await tester.tap(find.text('Start'));
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('LAST RUN REPORT'), findsOneWidget);
    expect(find.text('Hostile pilot in the sector'), findsOneWidget);
    expect(harness.storage.lastSaved, isNull,
        reason: 'no flight happened: the hostile was already here');
    expect(find.text('IDLE'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await unmountShell(tester);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('Retreat moves the explorer back before ending the run',
      (WidgetTester tester) async {
    final harness = await pumpExploreShell(
      tester,
      player: _makePlayer(energy: 500),
      npcs: [_pirateIn(2)],
    );

    await tester.tap(find.text('Retreat'));
    await tester.pump();
    await tester.tap(find.text('Start'));
    await tester.pump();
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }

    expect(harness.storage.lastSaved!.currentSectorId, 1,
        reason: 'Retreat returns to previousSectorId');
    expect(find.text('LAST RUN REPORT'), findsOneWidget);
    expect(find.text('Retreated from Sector #2 to Sector #1'), findsOneWidget);
    expect(find.text('IDLE'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await unmountShell(tester);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('Retreat with no previous sector reports that and stays put',
      (WidgetTester tester) async {
    final harness = await pumpExploreShell(
      tester,
      player: _makePlayer(energy: 500),
      npcs: [_pirateIn(1)],
    );

    await tester.tap(find.text('Retreat'));
    await tester.pump();
    await tester.tap(find.text('Start'));
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('LAST RUN REPORT'), findsOneWidget);
    expect(find.text('Hostile engaged, and there is no sector to retreat to'),
        findsOneWidget);
    expect(harness.storage.lastSaved, isNull,
        reason: 'there was nowhere to retreat to, so nothing moved');
    expect(find.text('IDLE'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await unmountShell(tester);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('Relocate moves the explorer to the fallback before ending',
      (WidgetTester tester) async {
    final harness = await pumpExploreShell(
      tester,
      player: _makePlayer(energy: 500),
      npcs: [_pirateIn(2)],
      sectors: [
        Sector(id: 1, name: 'Alpha', x: 0, y: 0, warpRoutes: const [2]),
        Sector(id: 2, name: 'Beta', x: 10, y: 0, warpRoutes: const [1, 3]),
        Sector(id: 3, name: 'Gamma', x: 20, y: 0, warpRoutes: const [2]),
      ],
    );

    await tester.tap(find.text('Move to #'));
    await tester.pump();
    await tester.enterText(
        find.widgetWithText(TextField, 'Fallback sector #'), '3');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();

    await tester.tap(find.text('Start'));
    await tester.pump();
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }

    expect(harness.storage.lastSaved!.currentSectorId, 3);
    expect(find.text('LAST RUN REPORT'), findsOneWidget);
    expect(find.text('Hostile engaged - moved to Sector #3'), findsOneWidget);
    expect(find.text('IDLE'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await unmountShell(tester);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('Relocate without a fallback sector stops where the fight is',
      (WidgetTester tester) async {
    final harness = await pumpExploreShell(
      tester,
      player: _makePlayer(energy: 500),
      npcs: [_pirateIn(2)],
    );

    await tester.tap(find.text('Move to #'));
    await tester.pump();
    await tester.tap(find.text('Start'));
    await tester.pump();
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }

    expect(harness.storage.lastSaved!.currentSectorId, 2);
    expect(find.text('LAST RUN REPORT'), findsOneWidget);
    expect(find.text('Hostile engaged, and no fallback sector is set'),
        findsOneWidget);
    expect(find.text('IDLE'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await unmountShell(tester);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a tripped guardrail stops a real explore run immediately',
      (WidgetTester tester) async {
    // Hull 20% is below the default 30% hull floor.
    final harness = await pumpExploreShell(
      tester,
      player: _makePlayer(hull: 20, energy: 500),
    );

    await tester.tap(find.text('Start'));
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('LAST RUN REPORT'), findsOneWidget);
    expect(find.text('Hull at 20% - repair before exploring'), findsOneWidget);
    expect(harness.storage.lastSaved, isNull,
        reason: 'the guardrail stopped before any move or trade');
    expect(find.text('IDLE'), findsOneWidget,
        reason: 'the run must be back to idle after the report');
    expect(tester.takeException(), isNull);

    await unmountShell(tester);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('settings supply the planet economy rules to the runtime',
      (tester) async {
    final settingsStorage = _FakeSettingsStorage()
      ..stored = GameSettings.defaults().copyWith(
        planetProductionMultiplier: 2.0,
        persistentWorldMode: true,
      );
    SettingsStorage.instanceForTest = settingsStorage;
    addTearDown(() {
      SettingsStorage.instanceForTest = null;
      PlanetEconomy.resetForTest();
    });

    await pumpShell(tester, const Size(1600, 900));
    await tester.pump();

    expect(PlanetEconomy.productionMultiplier, 2.0);
    expect(PlanetEconomy.persistentWorldMode, isTrue);
    expect(Planet.constructionLengthFor(1),
        Planet.persistentLevelConstructionTicks[1]);

    await unmountShell(tester);
  });

  testWidgets(
      'the fog toggle drives the Galaxy Map and persists through the shell',
      (WidgetTester tester) async {
    final settingsStorage = _FakeSettingsStorage();
    SettingsStorage.instanceForTest = settingsStorage;
    addTearDown(() => SettingsStorage.instanceForTest = null);

    await pumpExploreShell(tester);

    GalaxyMap map() =>
        tester.widget<GalaxyMap>(find.byType(GalaxyMap, skipOffstage: false));
    expect(map().fogOfWar, isTrue);

    await tester.tap(find.text('Fog of war'));
    await tester.pump();

    expect(map().fogOfWar, isFalse, reason: 'the toggle reaches the map');
    expect(settingsStorage.stored?.fogOfWar, isFalse,
        reason: 'the toggle is persisted through settings storage');

    // A fresh shell loads the saved setting.
    await unmountShell(tester);
    await tester
        .pumpWidget(MaterialApp(home: GameShell(initialPlayer: _makePlayer())));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(map().fogOfWar, isFalse,
        reason: 'the saved setting is reloaded on the next shell');

    expect(tester.takeException(), isNull);
    await unmountShell(tester);
  });

  testWidgets(
      'pre-run cargo handling sells what it can, keeps colonists, and donates the rest',
      (WidgetTester tester) async {
    final harness = await pumpExploreShell(
      tester,
      size: const Size(1600, 900),
      openExplore: false,
      player: _makePlayer(
        cargo: const {'food': 5, 'industrial': 5, 'colonists': 2},
        cargoUsed: 12,
      ),
      sectors: [
        Sector(
          id: 1,
          name: 'Alpha',
          x: 0,
          y: 0,
          warpRoutes: const [2],
          hasPort: true,
          port: const Port(
            name: 'Home Port',
            portClass: PortClass.free,
            buyPrices: {'organics': 20.0, 'food': 10.0},
            sellPrices: {'minerals': 10.0},
            supply: {'minerals': 100},
            demand: {'organics': 100, 'food': 5},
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
            buyPrices: {'minerals': 40.0},
            sellPrices: {'organics': 10.0},
            supply: {'organics': 100},
            demand: {'minerals': 100},
          ),
        ),
      ],
    );

    await executeTradeRoute(tester, 2);
    await tester.pump();
    expect(find.text('Cargo Not Empty'), findsOneWidget);
    await tester.tap(find.text('Acknowledge & Continue'));
    await tester.pump();
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }

    final universe = await UniverseStorage.instance.loadUniverse();
    final home = universe.firstWhere((s) => s.id == 1).port!;
    // Food was sold to the port at its live bid, and the unsellable
    // industrial cargo was donated into its supply.
    expect(home.getDemand('food'), 0);
    expect(home.getSupply('industrial'), 5);
    // The run then traded normally; the donated goods are not aboard, but
    // colonists are not a commodity and stay in the hold.
    expect(harness.storage.lastSaved!.cargo['industrial'], isNull);
    expect(harness.storage.lastSaved!.cargo['colonists'], 2);
    expect(find.text('Trade Run Report'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await unmountShell(tester);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('the trade-route guardrail stops a damaged pilot and reports it',
      (WidgetTester tester) async {
    final harness = await pumpExploreShell(
      tester,
      size: const Size(1600, 900),
      openExplore: false,
      player: _makePlayer(hull: 20),
      sectors: [
        Sector(
          id: 1,
          name: 'Alpha',
          x: 0,
          y: 0,
          warpRoutes: const [2],
          hasPort: true,
          port: const Port(
            name: 'Home Port',
            portClass: PortClass.free,
            buyPrices: {'organics': 20.0},
            sellPrices: {'minerals': 10.0},
            supply: {'minerals': 100},
            demand: {'organics': 100},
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
            buyPrices: {'minerals': 40.0},
            sellPrices: {'organics': 10.0},
            supply: {'organics': 100},
            demand: {'minerals': 100},
          ),
        ),
      ],
    );

    await executeTradeRoute(tester, 2);
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }

    expect(find.text('Trade Run Report'), findsOneWidget);
    expect(
        find.descendant(
            of: find.byType(AlertDialog),
            matching: find.textContaining('Trade route stopped')),
        findsOneWidget);
    expect(
        find.descendant(
            of: find.byType(AlertDialog),
            matching: find.textContaining('Hull at 20% (floor 30%)')),
        findsOneWidget);
    expect(harness.storage.lastSaved, isNull,
        reason: 'the guardrail stops before the first trade');
    expect(tester.takeException(), isNull);

    await unmountShell(tester);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('the trade-route min-profit guardrail stops after a cycle',
      (WidgetTester tester) async {
    // Prices move as the first cycle drains stock and demand: the initial
    // round trip is 30 + 10 = 40 cr/unit; at the start of cycle 2 it is
    // 27.5 (minerals) + 9.5 (organics) = 37.
    final harness = await pumpExploreShell(
      tester,
      size: const Size(1600, 900),
      openExplore: false,
      player: _makePlayer(maxCargo: 10, energy: 500),
      sectors: [
        Sector(
          id: 1,
          name: 'Alpha',
          x: 0,
          y: 0,
          warpRoutes: const [2],
          hasPort: true,
          port: const Port(
            name: 'Home Port',
            portClass: PortClass.free,
            buyPrices: {'organics': 20.0},
            sellPrices: {'minerals': 10.0},
            supply: {'minerals': 50},
            demand: {'organics': 50},
            maxSupply: {'minerals': 100},
            maxDemand: {'organics': 100},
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
            buyPrices: {'minerals': 40.0},
            sellPrices: {'organics': 10.0},
            supply: {'organics': 50},
            demand: {'minerals': 50},
            maxSupply: {'organics': 100},
            maxDemand: {'minerals': 100},
          ),
        ),
      ],
    );

    await tester.tap(find.text('Port'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    // Lookup while the destination field is still on screen; the guardrail
    // controls are lower down in the same scroll view.
    await tester.enterText(
        find.widgetWithText(TextField, 'Destination sector #'), '2');
    await tester.tap(find.text('Lookup'));
    await tester.pump();

    await tester.ensureVisible(find.widgetWithText(TextField, 'Iterations'));
    await tester.enterText(find.widgetWithText(TextField, 'Iterations'), '2');
    await tester.pump();

    await tester.ensureVisible(find.text('Min profit/unit'));
    final minProfitRow = find
        .ancestor(of: find.text('Min profit/unit'), matching: find.byType(Row))
        .first;
    final addProfit = find.descendant(
        of: minProfitRow, matching: find.byIcon(Icons.add_rounded));
    for (var i = 0; i < 8; i++) {
      await tester.tap(addProfit);
      await tester.pump();
    }

    await tester.ensureVisible(find.text('Execute Trade Route'));
    await tester.tap(find.text('Execute Trade Route'));
    await tester.pump();
    for (var i = 0; i < 16; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }

    expect(find.text('Trade Run Report'), findsOneWidget);
    expect(
        find.descendant(
            of: find.byType(AlertDialog),
            matching: find.textContaining('Profit fell to 37 cr/unit')),
        findsOneWidget,
        reason: 'the live-price guardrail fired after the first cycle');
    expect(
        find.descendant(
            of: find.byType(AlertDialog),
            matching: find.textContaining('Cycle 1:')),
        findsOneWidget);
    expect(harness.storage.lastSaved!.credits, isNot(1000));

    await unmountShell(tester);
    await tester.pump(const Duration(seconds: 1));
  });
}

/// A player store whose writes resolve immediately, so the autopilot's
/// awaited saves can complete inside the widget test's fake clock.
class _InstantPlayerStorage extends PlayerStorage {
  _InstantPlayerStorage() : super.forTesting();

  Player? lastSaved;

  @override
  Future<List<Player>> loadPlayers() async => [];

  @override
  Future<bool> savePlayer(Player player) async {
    lastSaved = player;
    return true;
  }

  @override
  Future<void> savePlayers(List<Player> players) async {}
}

/// The player store a [pumpExploreShell] test can inspect afterwards.
class _ShellHarness {
  _ShellHarness(this.storage);

  final _InstantPlayerStorage storage;
}

/// An in-memory settings store so the fog toggle's persistence can be
/// observed without real file I/O in the fake-async test zone.
class _FakeSettingsStorage extends SettingsStorage {
  _FakeSettingsStorage() : super.forTesting();

  GameSettings? stored;

  @override
  Future<GameSettings?> load() async => stored;

  @override
  Future<void> save(GameSettings settings) async {
    stored = settings;
  }
}
