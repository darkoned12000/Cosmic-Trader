import 'package:cosmic_trader/core/number_format.dart';
import 'package:cosmic_trader/data/models/faction.dart';
import 'package:cosmic_trader/data/models/planet.dart';
import 'package:cosmic_trader/data/models/player.dart';
import 'package:cosmic_trader/data/models/sector.dart';
import 'package:cosmic_trader/data/storage/universe_storage.dart';
import 'package:cosmic_trader/screens/planet_screen.dart';
import 'package:cosmic_trader/widgets/planet/planet_defense_card.dart';
import 'package:cosmic_trader/widgets/sector_view_widgets/action_log_provider.dart';
import 'support/storage_fakes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// The Defense card must **name the garrison separately from the stock**.
///
/// `Planet.storedFor('drones')` returns the *available* count once a garrison
/// exists, so the Transfers panel and the Load button read a smaller number than
/// the Defense card's drone row. Left unexplained, two panels on the same screen
/// disagree about what "drones" means — which is the failure this project's notes
/// already record as "the same minerals had three invented values in one screen".
///
/// Driven on the card directly: it is a pure widget, so there is no storage double
/// in this file to vouch for anything.
void main() {
  Planet world({int level = 2, int stored = 1000, int garrison = 0}) => Planet(
        id: 'w1',
        name: 'Xandor',
        planetType: 'Jungle',
        owner: FactionClass.trader,
        scanned: true,
        level: level,
        population: 50000,
        colonistsMinerals: 10000,
        colonistsOrganics: 10000,
        colonistsIndustrial: 10000,
        storedDrones: stored,
        hull: 40000,
        maxHull: 40000,
      )..assignGarrison(garrison);

  Future<void> pumpCard(WidgetTester tester, Planet planet,
      {ValueChanged<int>? onChange, VoidCallback? onRepair}) async {
    tester.view.physicalSize = const Size(1400, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData.dark(useMaterial3: true),
      home: Scaffold(
        body: PlanetDefenseCard(
          planet: planet,
          cs: ThemeData.dark(useMaterial3: true).colorScheme,
          onGarrisonChange: onChange,
          onRepair: onRepair,
        ),
      ),
    ));
    await tester.pump();
  }

  testWidgets('a garrisoned world shows the garrison and what is left',
      (tester) async {
    final planet = world()..assignGarrison(400);
    expect(planet.activeGarrison, 400, reason: 'precondition');

    await pumpCard(tester, planet);

    expect(find.text('Garrison'), findsOneWidget);
    expect(find.text('400'), findsOneWidget);
    // The other half of the split, and the reason the row above is not a
    // contradiction: the stock is 1,000 and only 600 of it can leave.
    expect(find.text('Available to load'), findsOneWidget);
    expect(find.text('600'), findsOneWidget);
  });

  testWidgets('a level-1 world says why it has no garrison', (tester) async {
    // Not silence. A player holding drones on an undefended world would
    // otherwise have no way to tell whether the Control is missing, broken, or
    // simply not unlocked yet.
    await pumpCard(tester, world(level: 1, garrison: 900));

    expect(find.textContaining('Combat Computer'), findsOneWidget,
        reason:
            'the reason must name what unlocks it, not just that it is off');
    expect(find.text('Garrison'), findsOneWidget,
        reason: 'and the row is still there, rather than having vanished');
  });

  testWidgets('stored but ungarrisoned drones are called out as non-defenders',
      (tester) async {
    await pumpCard(tester, world(level: 1, stored: 27));
    expect(find.textContaining('27 stored drones will not defend'),
        findsOneWidget);

    final asked = <int>[];
    await pumpCard(tester, world(level: 2, stored: 1000), onChange: asked.add);
    expect(
        find.textContaining(
            '1.0K stored drones are not garrisoned and will not defend.'),
        findsOneWidget);
    await tester.tap(find.textContaining('Garrison all'));
    await tester.pump();
    expect(asked, [1000],
        reason: 'the shortcut asks the screen to garrison the whole stock');
  });

  testWidgets('an ungarrisoned tier-2 world shows zero, not a missing row',
      (tester) async {
    await pumpCard(tester, world());
    expect(find.text('Garrison'), findsOneWidget);
    expect(find.text('0'), findsOneWidget);
    expect(find.text('Needs Citadel tier 2 (Combat Computer)'), findsNothing,
        reason: 'the tier IS unlocked here; showing the unlock hint would be '
            'wrong in the other direction');
  });

  group('the control that sets it', () {
    // A model method with no control is a rule with no caller: `assignGarrison`
    // shipped in the previous commit with nothing that could reach it, so the
    // whole feature was unreachable. These guards drive the buttons.
    testWidgets('plus garrisons more, minus releases, and the pair is bounded',
        (tester) async {
      final planet = world();
      final asked = <int>[];
      await pumpCard(tester, planet, onChange: asked.add);

      final step = PlanetDefenseCard.garrisonStep(planet);
      expect(step, greaterThan(0), reason: 'precondition: a usable step');
      expect(planet.availableDrones, 1000, reason: 'precondition: all free');

      await tester.tap(find.byIcon(Icons.add));
      await tester.pump();
      expect(asked, [step],
          reason: 'the control reports a SIZE, not a delta, so the model '
              'stays the only place that knows the bounds');

      asked.clear();
      final garrisoned = world()..assignGarrison(400);
      await pumpCard(tester, garrisoned, onChange: asked.add);
      await tester.tap(find.byIcon(Icons.remove));
      await tester.pump();
      expect(asked, [400 - PlanetDefenseCard.garrisonStep(garrisoned)]);
    });

    testWidgets('plus is dead on a fully-garrisoned world, and says why',
        (tester) async {
      // **Read the control, not the number.** A tap on a disabled button does
      // nothing, so asserting "the garrison did not grow" is satisfied whether the
      // button is correctly disabled *or* live and quietly clamped — which is the
      // failure this project's notes record as "a disabled button is not the same
      // as a refused order".
      final planet = world()..assignGarrison(1000);
      expect(planet.availableDrones, 0, reason: 'precondition');

      await pumpCard(tester, planet, onChange: (_) {});

      // `onPressed == null` rather than an `enabled` getter -- `IconButton` has no
      // such getter, and `onPressed` *is* its disabled state. Reading it is still a
      // read of the control rather than of the outcome, which is the point: a tap
      // on a disabled button does nothing, so asserting the garrison did not grow
      // cannot tell a correctly-disabled button from a live one quietly clamping.
      final plus = find.widgetWithIcon(IconButton, Icons.add);
      expect(tester.widget<IconButton>(plus).onPressed, isNull);

      final minus = find.widgetWithIcon(IconButton, Icons.remove);
      expect(tester.widget<IconButton>(minus).onPressed, isNotNull,
          reason: 'and the other direction is still live');

      // And the disabled one explains itself rather than sitting dead.
      final icon = tester.widget<IconButton>(plus);
      expect(icon.tooltip, isNotNull);
      expect(icon.tooltip, contains('already garrisoned'));
    });

    testWidgets('minus is dead with nothing garrisoned', (tester) async {
      await pumpCard(tester, world(), onChange: (_) {});
      final minus = find.widgetWithIcon(IconButton, Icons.remove);
      expect(tester.widget<IconButton>(minus).onPressed, isNull);
      expect(tester.widget<IconButton>(minus).tooltip,
          contains('Nothing is garrisoned'));
    });

    testWidgets('no controls at all without a handler', (tester) async {
      // The read-only rendering, which is what every other caller gets. Asserted
      // by absence *with the positive subject present*, so it cannot pass because
      // the card failed to build.
      await pumpCard(tester, world());
      expect(find.text('Garrison'), findsOneWidget);
      expect(find.byIcon(Icons.add), findsNothing);
      expect(find.byIcon(Icons.remove), findsNothing);
    });

    testWidgets('the step scales, so a large garrison is reachable',
        (tester) async {
      // A fixed step would make a five-figure garrison unreachable in practice; a
      // step of one would make a small world overshoot entirely.
      final small = world(stored: 8);
      final large = world(stored: 50000);
      expect(PlanetDefenseCard.garrisonStep(small), 1,
          reason: 'never zero, or the buttons are dead on a small world');
      expect(PlanetDefenseCard.garrisonStep(large), 5000);
      // Ten taps commits everything, whatever the size.
      expect(
          large.availableDrones ~/ PlanetDefenseCard.garrisonStep(large), 10);
    });
  });

  group('through the real screen', () {
    // The card guards above drive the card with a callback, so they never touch
    // the screen's write. That gap was found by injection: making `_setGarrison`
    // skip `_persist` entirely left the whole file green, because nothing was
    // reading what the screen wrote.
    //
    // So this reads the **stored universe**, not the widget — the lesson being
    // "measure the object the code touches". A guard that pumped the screen and
    // then read its own copy would be satisfied by the mutation alone and would
    // pass with no write at all.
    testWidgets('a press garrisons drones and persists them', (tester) async {
      final planet = world(level: 3);
      expect(planet.storedDrones, 1000, reason: 'precondition');

      final store = FaithfulUniverse([
        Sector(
            id: 7,
            name: 'Kronos Reach',
            x: 0,
            y: 0,
            warpRoutes: const [],
            planets: [planet])
      ]);
      UniverseStorage.instanceForTest = store;
      addTearDown(() => UniverseStorage.instanceForTest = null);
      addTearDown(ActionLogProvider.global.clear);

      tester.view.physicalSize = const Size(1400, 3200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(MaterialApp(
        theme: ThemeData.dark(useMaterial3: true),
        home: PlanetScreen(
          key: UniqueKey(),
          player: Player(
            name: 'Tester',
            currentSectorId: 7,
            hull: 1000,
            maxHull: 1000,
            shields: 500,
            maxShields: 500,
            cargoUsed: 0,
            maxCargo: 1000,
            cargoSize: 1000,
            credits: 500000,
            researchPoints: 0,
            faction: FactionClass.trader,
          ),
          onPlayerUpdate: (_) {},
        ),
      ));
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 60));
      }

      final add = find.widgetWithIcon(IconButton, Icons.add);
      expect(add, findsOneWidget, reason: 'precondition: the control is there');
      expect(tester.widget<IconButton>(add).onPressed, isNotNull);

      await tester.tap(add);
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 60));
      }

      // **Read the stored blob, not the shared graph.** This is the durability
      // boundary and getting it wrong is invisible: `loadUniverse()` hands back the
      // very object the screen just mutated, so a test reading it is satisfied by
      // the mutation alone -- and passed with `_persist` removed entirely, which is
      // how this gap was found. `snapshot()` decodes the serialised form, so it can
      // only see what actually reached storage.
      final stored =
          store.snapshot().firstWhere((s) => s.id == 7).planets.single;
      expect(stored.garrisonDrones, PlanetDefenseCard.garrisonStep(planet),
          reason: 'the press must reach the file, not just the widget');
      expect(
          stored.availableDrones, stored.storedDrones - stored.garrisonDrones);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets(
      'a damaged citadel offers Repair with its cost, and only when damaged',
      (tester) async {
    final damaged = world()
      ..maxShield = 5000
      ..shield = 2000
      ..maxHull = 40000
      ..hull = 10000;
    var repairs = 0;
    await pumpCard(tester, damaged, onRepair: () => repairs++);

    final expectedCost = damaged.defenseRepairCost;
    expect(expectedCost, greaterThan(0));
    final button = find.textContaining('Repair citadel');
    expect(button, findsOneWidget);
    await tester.tap(button);
    await tester.pump();
    expect(repairs, 1);

    // A healthy world has nothing to repair, so no control is offered.
    final healthy = world()
      ..maxShield = 5000
      ..shield = 5000
      ..maxHull = 40000
      ..hull = 40000;
    await pumpCard(tester, healthy, onRepair: () => repairs++);
    expect(find.textContaining('Repair citadel'), findsNothing);

    // A read-only caller (no handler) hides the control too.
    await pumpCard(tester, damaged);
    expect(find.textContaining('Repair citadel'), findsNothing);
  });

  testWidgets('the real screen repairs a damaged citadel and persists it',
      (tester) async {
    final planet = world(level: 3)
      ..maxShield = 5000
      ..shield = 2000
      ..maxHull = 40000
      ..hull = 10000;
    final store = FaithfulUniverse([
      Sector(
          id: 7,
          name: 'Kronos Reach',
          x: 0,
          y: 0,
          warpRoutes: const [],
          planets: [planet])
    ]);
    UniverseStorage.instanceForTest = store;
    addTearDown(() => UniverseStorage.instanceForTest = null);
    addTearDown(ActionLogProvider.global.clear);

    var live = Player(
      name: 'Tester',
      currentSectorId: 7,
      hull: 1000,
      maxHull: 1000,
      shields: 500,
      maxShields: 500,
      cargoUsed: 0,
      maxCargo: 1000,
      cargoSize: 1000,
      credits: 500000,
      researchPoints: 0,
      faction: FactionClass.trader,
    );

    tester.view.physicalSize = const Size(1400, 3200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(MaterialApp(
      theme: ThemeData.dark(useMaterial3: true),
      home: PlanetScreen(
        key: UniqueKey(),
        player: live,
        onPlayerUpdate: (p) => live = p,
      ),
    ));
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }

    final repair = find.textContaining('Repair citadel');
    expect(repair, findsOneWidget, reason: 'the owner sees the repair control');
    await tester.tap(repair);
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }

    final stored = store.snapshot().firstWhere((s) => s.id == 7).planets.single;
    expect(stored.shield, 5000);
    expect(stored.hull, 40000);
    expect(live.credits, 500000 - 330000);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the stock row still reports the total', (tester) async {
    // The guard against "fixing" the disagreement by making both panels show the
    // same smaller number -- the player would then have no figure for what the
    // world actually holds.
    final planet = world()..assignGarrison(400);
    await pumpCard(tester, planet);
    // Derived from the model rather than a literal, so retuning the compaction
    // thresholds does not turn this into a test of the formatter.
    //
    // The point is that this row reports the **total** and deliberately not the
    // available figure above it: two panels on one screen, same vocabulary, and
    // neither reporting the other's number.
    expect(
      find.text('${compact(planet.storedDrones)}/${compact(planet.maxDrones)}'),
      findsOneWidget,
      reason: 'the drone row is the total stock over its cap',
    );
    expect(compact(planet.storedDrones), isNot(compact(planet.availableDrones)),
        reason: 'precondition: the two figures differ, so this row cannot be '
            'quietly reporting the available count');
  });
}
