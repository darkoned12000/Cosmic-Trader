import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:cosmic_trader/data/models/game_settings.dart';
import 'package:cosmic_trader/data/models/planet.dart';
import 'package:cosmic_trader/data/models/sector_knowledge.dart';
import 'package:cosmic_trader/data/models/player.dart';
import 'package:cosmic_trader/data/models/port.dart';
import 'package:cosmic_trader/data/models/sector.dart';
import 'package:cosmic_trader/data/storage/player_exploration_storage.dart';
import 'package:cosmic_trader/screens/explore_screen.dart';
import 'package:cosmic_trader/services/explore_service.dart';

Player _player({int sector = 1, int energy = 500, int credits = 1000}) =>
    Player(
      name: 'Tester',
      currentSectorId: sector,
      hull: 100,
      maxHull: 100,
      shields: 50,
      maxShields: 50,
      cargoUsed: 0,
      maxCargo: 50,
      cargoSize: 5,
      credits: credits,
      researchPoints: 0,
      energy: energy,
      maxEnergy: 500,
    );

Sector _sector(int id, List<int> warps) =>
    Sector(id: id, name: 'S$id', x: id.toDouble(), y: 0, warpRoutes: warps);

List<Sector> _chain() => [
      _sector(1, [2]),
      _sector(2, [1, 3]),
      _sector(3, [2, 4]),
      _sector(4, [3]),
    ];

ExploreSummary _summary({ExploreStopReason? stop}) => ExploreSummary(
      startSectorId: 1,
      currentSectorId: 3,
      startCredits: 1000,
      startHull: 100,
      startEnergy: 500,
      creditsNow: 1250,
      hullNow: 90,
      energyNow: 460,
      charted: {2, 3},
      portsFound: {2},
      hazardsFound: {},
      stop: stop,
    );

Future<void> _pump(
  WidgetTester tester, {
  List<Sector>? sectors,
  Player? player,
  bool running = false,
  ExploreSummary? summary,
  ExplorePolicy policy = ExplorePolicy.coverage,
  ExploreRules rules = const ExploreRules(),
  GameSettings? settings,
  void Function(ExplorePolicy, ExploreRules)? onStart,
  VoidCallback? onStop,
  void Function(ExplorePolicy)? onPolicyChanged,
  void Function(ExploreRules)? onRulesChanged,
  ValueChanged<GameSettings>? onSettingsChanged,
}) async {
  tester.view.physicalSize = const Size(1000, 2200);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: ExploreScreen(
        player: player ?? _player(),
        sectors: sectors ?? _chain(),
        running: running,
        summary: summary,
        policy: policy,
        rules: rules,
        settings: settings ?? GameSettings.defaults(),
        onStart: onStart ?? (_, __) {},
        onStop: onStop ?? () {},
        onPolicyChanged: onPolicyChanged ?? (_) {},
        onRulesChanged: onRulesChanged ?? (_) {},
        onSettingsChanged: onSettingsChanged ?? (_) {},
      ),
    ),
  ));
  await tester.pump();
}

void main() {
  setUp(() {
    PlayerExplorationStorage.skipDiskIOForTest = true;
    PlayerExplorationStorage.resetForTest();
    PlayerExplorationStorage.instance.setActivePlayer('p1');
    // The pilot is in sector 1, so the frontier is sector 2.
    PlayerExplorationStorage.instance.ensureKnowledge(1).visit(tick: 1);
  });

  tearDown(() {
    PlayerExplorationStorage.skipDiskIOForTest = false;
    PlayerExplorationStorage.resetForTest();
  });

  testWidgets('previews the plan before starting', (tester) async {
    await _pump(tester);
    expect(find.text('EXPLORE'), findsOneWidget);
    expect(find.text('IDLE'), findsOneWidget);
    expect(find.text('#2'), findsWidgets);
    expect(find.textContaining('queued'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a policy chip reports upward, and Start uses the policy given',
      (tester) async {
    ExplorePolicy? chosen;
    ExplorePolicy? startedPolicy;
    ExploreRules? startedRules;
    await _pump(
      tester,
      onPolicyChanged: (policy) => chosen = policy,
      onStart: (policy, rules) {
        startedPolicy = policy;
        startedRules = rules;
      },
    );

    await tester.tap(find.text('Profit'));
    await tester.pump();
    expect(chosen, ExplorePolicy.profit);

    // The parent owns the selection, so it is re-pumped with the choice made.
    await tester.pumpWidget(const SizedBox());
    await _pump(
      tester,
      policy: ExplorePolicy.profit,
      onStart: (policy, rules) {
        startedPolicy = policy;
        startedRules = rules;
      },
    );
    await tester.tap(find.text('Start'));
    await tester.pump();

    expect(startedPolicy, ExplorePolicy.profit);
    expect(startedRules, isNotNull);
  });

  testWidgets('a running autopilot offers Stop and reports it', (tester) async {
    var stopped = 0;
    await _pump(
      tester,
      running: true,
      summary: _summary(),
      onStop: () => stopped++,
    );

    expect(find.text('RUNNING'), findsOneWidget);
    expect(find.text('Start'), findsNothing);
    await tester.tap(find.widgetWithText(OutlinedButton, 'Stop'));
    expect(stopped, 1);
  });

  testWidgets('guardrail steppers report a new rules value', (tester) async {
    ExploreRules? updated;
    await _pump(tester, onRulesChanged: (rules) => updated = rules);

    // Energy reserve starts at 100; the plus button raises it by 50.
    await tester.tap(find.byIcon(Icons.add_rounded).first);
    await tester.pump();

    expect(updated?.energyFloor, 150);
  });

  testWidgets('auto-trade reveals the margin control', (tester) async {
    await _pump(tester, rules: const ExploreRules(autoTrade: true));
    expect(find.text('Min trade margin'), findsOneWidget);
  });

  testWidgets('the credits target is opt-in and reports its value',
      (tester) async {
    ExploreRules? updated;
    await _pump(tester, onRulesChanged: (rules) => updated = rules);

    expect(find.text('Credits target'), findsNothing);
    await tester.tap(find.text('Stop at credits target'));
    await tester.pump();

    expect(updated?.creditsTarget, 100000);
    await tester.pumpWidget(const SizedBox());
    await _pump(tester,
        rules: const ExploreRules(creditsTarget: 100000),
        onRulesChanged: (rules) => updated = rules);
    await tester.tap(find.byIcon(Icons.add_rounded).last);
    await tester.pump();
    expect(updated?.creditsTarget, 110000);
  });

  testWidgets('Danger-marked sectors can be added to the avoid list',
      (tester) async {
    PlayerExplorationStorage.instance
        .ensureKnowledge(3)
        .tags
        .add(SectorTag.danger);
    final updated = <ExploreRules>[];
    await _pump(tester, onRulesChanged: updated.add);

    await tester.tap(find.text('Danger-marked (1)'));
    await tester.pump();

    expect(updated.last.avoidSectors, {3});
  });

  testWidgets('a sector number typed into avoid is added and removable',
      (tester) async {
    final updated = <ExploreRules>[];
    await _pump(
      tester,
      rules: const ExploreRules(avoidSectors: {7}),
      onRulesChanged: updated.add,
    );

    // Remove the existing chip.
    await tester.tap(find.descendant(
        of: find.byType(InputChip), matching: find.byIcon(Icons.clear)));
    await tester.pump();
    expect(updated.last.avoidSectors, isEmpty);

    // The parent owns the rules, so it is re-pumped with the removal applied
    // before the next edit composes on top.
    await tester.pumpWidget(const SizedBox());
    await _pump(
      tester,
      rules: const ExploreRules(avoidSectors: {}),
      onRulesChanged: updated.add,
    );

    // Type a new one.
    await tester.enterText(
        find.widgetWithText(TextField, 'Sector # to avoid'), '12');
    await tester.tap(find.byIcon(Icons.add_circle_outline_rounded));
    await tester.pump();
    expect(updated.last.avoidSectors, {12});
  });

  testWidgets('known homeworlds are offered only for visited sectors',
      (tester) async {
    PlayerExplorationStorage.instance.ensureKnowledge(2).visit(tick: 1);
    final updated = <ExploreRules>[];
    await _pump(
      tester,
      sectors: [
        _sector(1, [2]),
        Sector(
          id: 2,
          name: 'S2',
          x: 2,
          y: 0,
          warpRoutes: const [1],
          planets: [
            Planet(name: 'Capital', planetType: 'Terran', isHomeworld: true),
          ],
        ),
      ],
      onRulesChanged: updated.add,
    );

    await tester.tap(find.text('Homeworlds (1)'));
    await tester.pump();
    expect(updated.last.avoidSectors, {2});
  });

  testWidgets('the unlimited note is visible at the default value',
      (tester) async {
    // Default rules are maxSteps 50; the note must not wait for 0 to appear.
    await _pump(tester);
    expect(find.textContaining('0 = unlimited'), findsOneWidget);
  });

  testWidgets('the trade subtitle is amber, as requested', (tester) async {
    await _pump(tester);
    final subtitle = tester.widget<Text>(find.text(
        'Sells cargo where it is wanted, buys only toward a known buyer'));
    expect(subtitle.style?.color, Colors.amber.shade400);
  });

  testWidgets('the fog toggle writes through settings', (tester) async {
    GameSettings? written;
    await _pump(tester, onSettingsChanged: (settings) => written = settings);

    await tester.tap(find.text('Fog of war'));
    await tester.pump();

    expect(written?.fogOfWar, isFalse);
  });

  testWidgets('the last run report renders its numbers', (tester) async {
    await _pump(
      tester,
      summary: _summary(
        stop: const ExploreStopReason(ExploreStop.energy, 'Energy at 20'),
      ),
    );

    expect(find.text('LAST RUN REPORT'), findsOneWidget);
    expect(find.text('2'), findsOneWidget); // sectors charted
    expect(find.text('+250 cr'), findsOneWidget);
    expect(find.text('10'), findsOneWidget); // damage
    expect(find.text('Energy at 20'), findsOneWidget);
  });

  testWidgets('Start is available even with no frontier', (tester) async {
    // A fully charted galaxy is where refreshing stale intel or trading is
    // the point; the console must not refuse to run, and says why a run would
    // end immediately instead of silently doing nothing.
    await _pump(tester, sectors: [_sector(1, [])]);
    expect(find.textContaining('No unexplored sector'), findsNothing);
    final button =
        tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Start'));
    expect(button.onPressed, isNotNull);
    expect(find.textContaining('Nothing to explore'), findsOneWidget);
  });

  testWidgets('a tripped guardrail is named before starting', (tester) async {
    await _pump(tester, player: _player(energy: 10));
    expect(find.textContaining('Would stop at once'), findsOneWidget);
    expect(find.textContaining('Energy'), findsWidgets);
  });

  testWidgets('the next target is previewed on the run card', (tester) async {
    await _pump(tester);
    expect(find.textContaining('Next: Sector #2'), findsOneWidget);
  });

  testWidgets('the refuel dropdown lists only charted emporiums',
      (tester) async {
    // Sector 2 has an emporium and is in the log; sector 3 has one and is not.
    final sectors = [
      _sector(1, [2, 3]),
      Sector(
        id: 2,
        name: 'S2',
        x: 2,
        y: 0,
        warpRoutes: const [1],
        hasPort: true,
        port: const Port(
          name: 'Yard',
          portClass: PortClass.hardwareEmporium,
          buyPrices: {},
          sellPrices: {},
        ),
      ),
      Sector(
        id: 3,
        name: 'S3',
        x: 3,
        y: 0,
        warpRoutes: const [1],
        hasPort: true,
        port: const Port(
          name: 'Hidden Yard',
          portClass: PortClass.hardwareEmporium,
          buyPrices: {},
          sellPrices: {},
        ),
      ),
    ];
    PlayerExplorationStorage.instance.ensureKnowledge(2)
      ..visit(tick: 1)
      ..scan(sectors[1], tick: 1, fedSpaceEnd: 9);

    ExploreRules? updated;
    await _pump(tester, sectors: sectors, onRulesChanged: (r) => updated = r);
    await tester.tap(find.text('Auto-refuel'));
    await tester.pump();
    expect(updated?.autoRefuel, isTrue);
    expect(updated?.refuelEmporiumId, 2);

    // The parent owns the rules, so it is re-pumped with the change applied.
    await tester.pumpWidget(const SizedBox());
    await _pump(tester, sectors: sectors, rules: updated!);
    expect(find.text('Refuel at emporium'), findsOneWidget);
    await tester.tap(find.byType(DropdownButtonFormField<int>));
    await tester.pumpAndSettle();
    // Two copies means the menu is open (the closed button shows one).
    expect(find.text('Sector #2'), findsNWidgets(2));
    expect(find.text('Sector #3'), findsNothing,
        reason: 'an uncharted emporium must not be offered');
  });

  testWidgets('lays out on a 430px phone without overflowing', (tester) async {
    tester.view.physicalSize = const Size(430, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ExploreScreen(
          player: _player(),
          sectors: _chain(),
          running: false,
          summary: _summary(
            stop: const ExploreStopReason(
                ExploreStop.energy, 'Energy at 20 - refuel before exploring'),
          ),
          policy: ExplorePolicy.coverage,
          rules: const ExploreRules(autoTrade: true),
          settings: GameSettings.defaults(),
          onStart: (_, __) {},
          onStop: () {},
          onPolicyChanged: (_) {},
          onRulesChanged: (_) {},
          onSettingsChanged: (_) {},
        ),
      ),
    ));
    await tester.pump();

    expect(tester.takeException(), isNull,
        reason: 'a phone width must not throw a layout error');
  });
}
