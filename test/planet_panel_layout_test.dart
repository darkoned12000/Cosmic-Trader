import 'package:cosmic_trader/data/models/faction.dart';
import 'package:cosmic_trader/data/models/planet.dart';
import 'package:cosmic_trader/data/models/player.dart';
import 'package:cosmic_trader/data/models/sector.dart';
import 'package:cosmic_trader/data/storage/universe_storage.dart';
import 'package:cosmic_trader/screens/planet_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'support/storage_fakes.dart';

/// Transfers, Levelling and the Market must read as **three things**, not one
/// box with three sections in it.
///
/// All three lived inside a single `Card` with an "Owned by" header above them,
/// so the only thing separating "move goods between your hold and this world"
/// from "sell goods at a port" was whitespace. Enabling Modules then made the
/// market quote appear *inside* the box the transfer rows were in, which reads as
/// a continuation of the transfers rather than a separate market.
///
/// This exists because **the full suite passed on that change without noticing
/// it.** A pure-presentation edit is exactly the case where green means nothing,
/// so the structure is pinned rather than assumed.
void main() {
  late FaithfulUniverse store;

  Planet ownedWorld() => Planet(
        id: 'w-1',
        name: 'Xandor',
        planetType: 'Jungle',
        owner: FactionClass.trader,
        scanned: true,
        level: 3,
        population: 100000,
        colonistsMinerals: 20000,
        colonistsOrganics: 20000,
        colonistsIndustrial: 20000,
        storedMinerals: 5000,
        storedOrganics: 5000,
        storedIndustrial: 5000,
        hull: 40000,
        maxHull: 40000,
      );

  Player pilot() => Player(
        name: 'Tester',
        currentSectorId: 7,
        hull: 1000,
        maxHull: 1000,
        shields: 500,
        maxShields: 500,
        cargoUsed: 500,
        maxCargo: 1000,
        cargoSize: 1000,
        credits: 500000,
        researchPoints: 0,
        faction: FactionClass.trader,
        cargo: const {'minerals': 500},
      );

  Future<void> pumpScreen(WidgetTester tester, {bool modules = true}) async {
    store = FaithfulUniverse([
      Sector(
          id: 7,
          name: 'Kronos Reach',
          x: 0,
          y: 0,
          warpRoutes: const [],
          planets: [ownedWorld()])
    ]);
    UniverseStorage.instanceForTest = store;
    addTearDown(() => UniverseStorage.instanceForTest = null);
    // Tall, and deliberately so: the panel is a long lazily-built column, so a
    // finder that returns nothing means *not built* rather than *not there*.
    tester.view.physicalSize = const Size(1400, 3200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData.dark(useMaterial3: true),
      home: PlanetScreen(
        key: UniqueKey(),
        player: pilot(),
        onPlayerUpdate: (_) {},
        planetTradingEnabled: modules,
      ),
    ));
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  /// The `Card` a heading sits inside.
  Element cardAround(WidgetTester tester, String heading) {
    final headingFinder = find.text(heading);
    expect(headingFinder, findsOneWidget,
        reason: 'precondition: the "$heading" section is on screen');
    final cards = find
        .ancestor(of: headingFinder, matching: find.byType(Card))
        .evaluate();
    expect(cards, isNotEmpty, reason: '"$heading" is not inside a Card');
    return cards.first;
  }

  testWidgets('the three sections sit in three different cards',
      (WidgetTester tester) async {
    await pumpScreen(tester);

    // Positive first, so the absence check below has a subject that exists.
    final transfers = cardAround(tester, 'Transfers');
    final levelling = cardAround(tester, 'Level Up');
    final market = cardAround(tester, 'Market');

    // The property itself: not one box with three headings in it.
    expect(identical(transfers, levelling), isFalse,
        reason: 'Transfers and Level Up are in the same Card, so the boundary '
            'between them is whitespace');
    expect(identical(transfers, market), isFalse,
        reason: 'the Market quote is inside the Transfers card');
    expect(identical(levelling, market), isFalse);
  });

  testWidgets('and the faction header above them is gone', (tester) async {
    await pumpScreen(tester);
    // Positive subject first: if the sections were not on screen this absence
    // would pass for the wrong reason, which is the usual way a negative
    // assertion goes quietly green.
    cardAround(tester, 'Transfers');
    cardAround(tester, 'Level Up');

    expect(find.textContaining('Owned by'), findsNothing,
        reason: 'it labelled the box below it while being a fact about the '
            'world, which the Status block and the header row already say');
  });

  testWidgets('the sections still stack on a phone width', (tester) async {
    // The restructure removed the outer Card, so the narrow-width fallback that
    // prevents the two-up row from overflowing is the thing most at risk. Two
    // `Expanded` halves at 430px leave each panel ~198px and a transfer row needs
    // its label, the stored/max readout and two buttons — that overflowed by 84px
    // before.
    await pumpScreen(tester);
    tester.view.physicalSize = const Size(430, 3200);
    await tester.pump();
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }

    expect(tester.takeException(), isNull,
        reason: 'no RenderFlex overflow at phone width');
    expect(find.text('Transfers'), findsOneWidget);
  });
}
