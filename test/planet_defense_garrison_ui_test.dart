import 'package:cosmic_trader/core/number_format.dart';
import 'package:cosmic_trader/data/models/faction.dart';
import 'package:cosmic_trader/data/models/planet.dart';
import 'package:cosmic_trader/widgets/planet/planet_defense_card.dart';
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

  Future<void> pumpCard(WidgetTester tester, Planet planet) async {
    tester.view.physicalSize = const Size(1400, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData.dark(useMaterial3: true),
      home: Scaffold(
        body: PlanetDefenseCard(
          planet: planet,
          cs: ThemeData.dark(useMaterial3: true).colorScheme,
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

  testWidgets('an ungarrisoned tier-2 world shows zero, not a missing row',
      (tester) async {
    await pumpCard(tester, world());
    expect(find.text('Garrison'), findsOneWidget);
    expect(find.text('0'), findsOneWidget);
    expect(find.textContaining('Combat Computer'), findsNothing,
        reason: 'the tier IS unlocked here; showing the unlock hint would be '
            'wrong in the other direction');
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
