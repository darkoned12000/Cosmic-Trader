import 'package:cosmic_trader/data/models/faction.dart';
import 'package:cosmic_trader/data/models/planet.dart';
import 'package:cosmic_trader/data/models/player.dart';
import 'package:cosmic_trader/data/models/sector.dart';
import 'package:cosmic_trader/data/storage/universe_storage.dart';
import 'package:cosmic_trader/services/world_defense_service.dart';
import 'package:cosmic_trader/screens/planet_screen.dart';
import 'package:cosmic_trader/widgets/sector_view_widgets/action_log_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/storage_fakes.dart';

/// The Attack control, driven end to end.
///
/// **These read `snapshot()`, not `loadUniverse()`.** With the shared universe
/// graph, `loadUniverse()` hands back the very object the screen just mutated, so
/// a guard reading it is satisfied by the mutation alone — and the garrison
/// control's first end-to-end guard passed with `_persist` deleted outright
/// because of exactly that. `snapshot()` decodes the serialised form, so it can
/// only see what reached storage.
void main() {
  late FaithfulUniverse store;

  /// The last player the screen emitted.
  ///
  /// **The guard has to read this.** A screen-level test that only inspects the
  /// stored world cannot see an attacker's drone count at all, because the player
  /// is handed out through `onPlayerUpdate` and never written to storage. That is
  /// exactly how "a repelled raid is free" passed: the world lost drones exactly as
  /// it should while the attacker paid nothing, because nobody was looking.
  Player? emitted;

  setUp(() {
    store = FaithfulUniverse([]);
    UniverseStorage.instanceForTest = store;
  });

  tearDown(() {
    UniverseStorage.instanceForTest = null;
    ActionLogProvider.global.clear();
  });

  /// A levelled, garrisoned world owned by someone else.
  Planet contestedWorld({
    int garrison = 20000,
    double shield = 0,
    double hull = 1000,
  }) {
    final p = Planet(
      id: 'w1',
      name: 'Ossian Reach',
      planetType: 'Terran',
      level: 3,
      scanned: true,
      owner: FactionClass.duran,
      shield: shield,
      maxShield: shield,
      hull: hull,
      maxHull: hull,
    );
    // **Stock first, then the garrison.** `assignGarrison` clamps to
    // `storedDrones`, and a fresh `Planet` has none -- so garrisoning before
    // stocking silently produced a garrison of zero. Every test in this file was
    // then fighting an undefended world, and the one that guarded against a
    // negative count passed *vacuously* on a garrison that never existed. A
    // fixture that cannot satisfy the condition it is testing.
    p.storedDrones = garrison;
    p.assignGarrison(garrison);
    expect(p.activeGarrison, garrison,
        reason: 'precondition: really garrisoned');

    // **Defence level is applied on build *completion*, not by the constructor.**
    // `Planet(level: 3)` built by hand still reports `defenseLevel` 0, so this
    // fixture was quietly producing a world with no guns at all -- the
    // world-shoots-first step was inert, and a guard written against it could
    // never reach the hull clamp it was meant to exercise. Reading the tier's own
    // figure is the honest way to stand in for a build that finished.
    p.defenseLevel = Planet.levelDefense[p.level] ?? 0;
    return p;
  }

  Future<void> pumpPlanetScreen(
    WidgetTester tester, {
    required int drones,
    int hull = 100000,
    int shields = 100000,
  }) async {
    tester.view.physicalSize = const Size(1400, 3400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(MaterialApp(
      theme: ThemeData.dark(useMaterial3: true),
      home: PlanetScreen(
        key: UniqueKey(),
        player: Player(
          name: 'Raider',
          currentSectorId: 7,
          hull: hull,
          maxHull: hull,
          shields: shields,
          maxShields: shields,
          cargoUsed: 0,
          maxCargo: 100,
          cargoSize: 100,
          credits: 1000,
          researchPoints: 0,
          faction: FactionClass.trader,
          drones: drones,
          maxDrones: drones,
        ),
        onPlayerUpdate: (p) => emitted = p,
      ),
    ));
    for (var i = 0; i < 14; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  Future<Planet> pumpAndAttack(
    WidgetTester tester, {
    required Planet planet,
    required int drones,
    int hull = 100000,
    int shields = 100000,
    bool closeResultDialog = true,
  }) async {
    await pumpPlanetScreen(tester,
        drones: drones, hull: hull, shields: shields);

    final attack = find.widgetWithIcon(
        OutlinedButton, Icons.local_fire_department_rounded);
    expect(attack, findsOneWidget, reason: 'precondition: the control exists');
    expect(
      tester.widget<OutlinedButton>(attack).onPressed,
      isNotNull,
      reason: 'and it is live -- this button was disabled with a tooltip for '
          'three commits, and a guard that only asserted its presence would have '
          'passed against that',
    );

    await tester.tap(attack);
    await tester.pump(const Duration(milliseconds: 60));
    final send = find.text('Send Drones');
    expect(send, findsOneWidget,
        reason: 'precondition: the confirmation dialog appears first');
    await tester.tap(send);
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
    // Dismiss the result dialog so any second tap would be on the button again.
    if (closeResultDialog && find.text('Close').evaluate().isNotEmpty) {
      await tester.tap(find.text('Close'));
      await tester.pump(const Duration(milliseconds: 60));
    }

    return store.snapshot().firstWhere((s) => s.id == 7).planets.single;
  }

  testWidgets('the planet artwork is 50% larger and keeps its aspect ratio',
      (tester) async {
    final planet = Planet(
      id: 'w-image',
      name: 'Eden',
      planetType: 'Terran',
      scanned: true,
      imagePath: 'assets/images/planets/Terran_World_1.gif',
    );
    store = FaithfulUniverse([
      Sector(
          id: 7,
          name: 'Kronos Reach',
          x: 0,
          y: 0,
          warpRoutes: const [],
          planets: [planet])
    ]);
    UniverseStorage.instanceForTest = store;

    await pumpPlanetScreen(tester, drones: 100);

    final imageFinder = find.byWidgetPredicate(
      (w) =>
          w is Image &&
          w.image is AssetImage &&
          (w.image as AssetImage)
              .assetName
              .startsWith('assets/images/planets/'),
    );
    expect(imageFinder, findsOneWidget);
    final image = tester.widget<Image>(imageFinder);
    expect(image.height, 150,
        reason: 'the artwork grew from 100px to 150px (50% larger)');
    expect(image.fit, BoxFit.contain,
        reason: 'BoxFit.contain scales uniformly, so the GIF is not distorted');
  });

  testWidgets('an unclaimed world offers Claim, not Attack', (tester) async {
    final planet = Planet(
      id: 'w2',
      name: 'Freehold',
      planetType: 'Terran',
      scanned: true,
      storedDrones: 27,
    );
    store = FaithfulUniverse([
      Sector(
          id: 7,
          name: 'Kronos Reach',
          x: 0,
          y: 0,
          warpRoutes: const [],
          planets: [planet])
    ]);
    UniverseStorage.instanceForTest = store;

    await pumpPlanetScreen(tester, drones: 100);

    expect(find.text('Claim'), findsOneWidget);
    expect(
        find.widgetWithIcon(
            OutlinedButton, Icons.local_fire_department_rounded),
        findsNothing,
        reason: 'why attack a world that can be claimed for free?');
  });

  testWidgets('the button is live and a raid costs drones on both sides',
      (tester) async {
    final planet = contestedWorld(garrison: 20000);

    store = FaithfulUniverse([
      Sector(
          id: 7,
          name: 'Kronos Reach',
          x: 0,
          y: 0,
          warpRoutes: const [],
          planets: [planet])
    ]);
    UniverseStorage.instanceForTest = store;

    // Far more drones than the garrison, so the raid should get through.
    final after = await pumpAndAttack(tester, planet: planet, drones: 60000);

    expect(after.owner, FactionClass.trader,
        reason: 'a raid that outnumbers the garrison takes the world');
    expect(emitted!.drones, lessThan(60000),
        reason: 'the attacker pays drones however the raid goes -- a world you '
            'cannot take still costs you the fighters you committed');
    expect(after.storedDrones, lessThan(20000),
        reason: 'and the garrison is permanently destroyed, not restored');
    expect(after.garrisonDrones, 0);
    expect(after.availableDrones, 0,
        reason: 'a world taken by force is not holding a garrison for you');
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'a raid that is repelled costs the attacker drones and takes nothing',
      (tester) async {
    final planet = contestedWorld(garrison: 60000);

    store = FaithfulUniverse([
      Sector(
          id: 7,
          name: 'Kronos Reach',
          x: 0,
          y: 0,
          warpRoutes: const [],
          planets: [planet])
    ]);
    UniverseStorage.instanceForTest = store;

    final after = await pumpAndAttack(tester, planet: planet, drones: 3000);

    expect(after.owner, FactionClass.duran,
        reason: 'a garrison that outlasts the raid keeps the world');
    expect(emitted!.drones, lessThan(3000),
        reason: 'a REPELLED raid costs the attacker drones too -- this is the '
            'grind, and if losing were free the attacker would simply try again '
            'forever');
    expect(after.storedDrones, lessThan(60000));
    expect(after.storedDrones, lessThan(60000),
        reason: 'and it still bleeds -- this is the grind, and it has to cost '
            'the defender something or the attacker would simply try forever');
    expect(tester.takeException(), isNull);
  });

  testWidgets('a hull outgunned by the battery floors at zero, never below',
      (tester) async {
    // **A fixture that can actually reach the clamp.** The first version of this
    // guard used 100,000 hull against a level-3 battery's few hundred firepower,
    // so the damage was always zero and the clamp never ran -- which is why
    // removing `.clamp(0, ...)` passed. `clamp` with an unbounded floor was only
    // ever going to be caught by something that genuinely goes under it.
    final planet = contestedWorld(garrison: 20000);

    store = FaithfulUniverse([
      Sector(
          id: 7,
          name: 'Kronos Reach',
          x: 0,
          y: 0,
          warpRoutes: const [],
          planets: [planet])
    ]);
    UniverseStorage.instanceForTest = store;

    // **Derive the fixture from the figure, and check it can reach the clamp.**
    // Two attempts used guessed hull/shield values that happened to sit above the
    // battery's firepower, so the damage was zero and removing `.clamp(0, ...)`
    // passed both times. A numeric bound that is not derived from its fixture
    // outlives it -- so the precondition is asserted rather than assumed.
    final firepower = WorldDefenseStats.forWorld(planet).firepower;
    expect(firepower, greaterThan(2),
        reason: 'precondition: a level-3 battery can outrange a 1-hull ship');
    expect(firepower - 1, greaterThan(1),
        reason:
            'precondition: the overflow reaches the hull, not just shields');

    await pumpAndAttack(tester,
        planet: planet, drones: 40000, hull: 1, shields: 1);

    final p = emitted!;
    expect(p.hull, greaterThanOrEqualTo(0),
        reason:
            'a negative hull is a nonsense figure on the HUD and then every '
            'damage calculation reads from it');
    expect(p.shields, greaterThanOrEqualTo(0));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'a raid can break the garrison while the citadel holds, and the damage persists',
      (tester) async {
    final planet = contestedWorld(garrison: 1000, shield: 5000, hull: 50000);
    store = FaithfulUniverse([
      Sector(
          id: 7,
          name: 'Kronos Reach',
          x: 0,
          y: 0,
          warpRoutes: const [],
          planets: [planet])
    ]);
    UniverseStorage.instanceForTest = store;

    final after = await pumpAndAttack(
      tester,
      planet: planet,
      drones: 3000,
      closeResultDialog: false,
    );

    expect(after.owner, FactionClass.duran,
        reason: 'the garrison is broken but the citadel still stands');
    expect(after.storedDrones, 0);
    expect(after.garrisonDrones, 0);
    expect(after.shield, 0);
    expect(after.hull, lessThan(50000),
        reason: 'the surviving drones scarred the citadel armour');
    expect(find.text('Citadel held'), findsOneWidget);

    await tester.tap(find.text('Close'));
    await tester.pump(const Duration(milliseconds: 60));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a garrison can never go negative, whatever the raid costs',
      (tester) async {
    final planet = contestedWorld(garrison: 5);

    store = FaithfulUniverse([
      Sector(
          id: 7,
          name: 'Kronos Reach',
          x: 0,
          y: 0,
          warpRoutes: const [],
          planets: [planet])
    ]);
    UniverseStorage.instanceForTest = store;

    final after = await pumpAndAttack(tester, planet: planet, drones: 50000);

    expect(after.storedDrones, greaterThanOrEqualTo(0),
        reason: 'a negative drone count is a nonsense figure on the HUD and '
            'then the space budget for every later transfer');
    expect(after.garrisonDrones, greaterThanOrEqualTo(0));
    expect(after.garrisonDrones, lessThanOrEqualTo(after.storedDrones),
        reason: 'and a garrison larger than the stock it was carved from would '
            'make `availableDrones` negative');
    expect(tester.takeException(), isNull);
  });
}
