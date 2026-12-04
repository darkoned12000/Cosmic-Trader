import 'dart:io';

import 'package:cosmic_trader/data/models/faction.dart';
import 'package:cosmic_trader/data/models/game_settings.dart';
import 'package:cosmic_trader/data/models/npc_ship.dart';
import 'package:cosmic_trader/data/models/player.dart';
import 'package:cosmic_trader/data/models/port.dart';
import 'package:cosmic_trader/data/models/sector.dart';
import 'package:cosmic_trader/data/storage/universe_storage.dart';
import 'package:cosmic_trader/screens/sector_view.dart';
import 'package:cosmic_trader/widgets/sector_view_widgets/sector_interaction_panel.dart';
import 'package:cosmic_trader/widgets/sector_view_widgets/warp_console.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/storage_fakes.dart';

/// **"The drones need to be seen by everyone"** -- i.e. a deployed screen has to
/// be *visible in the sector*, not only behind a button a pilot has to already know
/// about.
///
/// Three surfaces carry that, and each answers a different question:
///
/// | surface | question |
/// |---|---|
/// | Sector Contents row | what is in here, and is it mine? |
/// | Warp chip tooltip | is the sector I am *about to enter* held, and at what price? |
/// | Tactical map marker | is this node held, and by whom? |
///
/// The warp chip is the one that matters most and costs the least: it is the only
/// place a pilot can learn about a screen **before** committing to a warp, and the
/// chip is pinned by an existing guard to be a bare number, so the tooltip is the
/// only channel that adds information without costing layout.
void main() {
  Player pilot({FactionClass faction = FactionClass.trader}) => Player(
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
        drones: 5000,
        maxDrones: 20000,
        faction: faction,
      );

  /// [warpRoutes] is a parameter rather than a constant because `WarpConsole`
  /// resolves adjacency from the **current** sector's routes --
  /// `currentSector.warpRoutes.contains(s.id)` -- so a fixture that routes the
  /// current sector to itself renders its own chip and no neighbour's. That was
  /// this file's first version, and it failed with a bare "Bad state: No element"
  /// from the finder rather than anything that named the fixture.
  Sector sector({
    int id = 1,
    int drones = 0,
    FactionClass? owner,
    DroneStance stance = DroneStance.toll,
    bool hasPort = false,
    List<int>? warpRoutes,
  }) =>
      Sector(
        id: id,
        name: id == 1 ? 'Kronos Reach' : 'Beta Reach',
        x: id * 100.0,
        y: id * 50.0,
        warpRoutes: warpRoutes ?? [id == 1 ? 2 : 1],
        sectorDrones: drones,
        sectorDroneOwner: owner,
        droneStance: stance,
        hasPort: hasPort,
      );

  Future<void> pumpContents(
    WidgetTester tester, {
    required Sector sector,
    Player? player,
    VoidCallback? onOpenSectorActions,
    List<NpcShip> npcs = const [],
  }) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: SectorInteractionPanel(
            currentSector: sector,
            npcs: npcs,
            player: player ?? pilot(),
            onPlayerUpdate: (_) {},
            onOpenSectorActions: onOpenSectorActions,
            settings: GameSettings.defaults(),
          ),
        ),
      ),
    ));
    await tester.pump();
  }

  group('the Sector Contents row', () {
    testWidgets('a screen shows up as an entry', (tester) async {
      await pumpContents(
        tester,
        sector: sector(drones: 5000, owner: FactionClass.pirate),
      );

      expect(find.textContaining('DEPLOYED DRONES'), findsOneWidget,
          reason: 'the whole point: a pilot who has never heard of the Sector '
              'Actions button must be able to see the sector is held');
      expect(find.textContaining('Pirates'), findsOneWidget);
      expect(find.textContaining('5.0K drones'), findsOneWidget);
    });

    testWidgets("a rival's toll is quoted in the row", (tester) async {
      await pumpContents(
        tester,
        sector: sector(
          drones: 5000,
          owner: FactionClass.pirate,
          stance: DroneStance.toll,
        ),
      );

      // **The number, not the category.** A row reading "TOLL" tells a pilot they
      // face a toll; a row reading "2.5K cr toll" lets them decide whether to pay
      // it. Half a credit per drone, so 5,000 drones is 2,500 credits.
      // **One, because this drives the contents panel alone** -- the Sector
      // Actions button quotes the same figure on the real screen, which the
      // end-to-end test below asserts separately.
      expect(find.textContaining('2.5K cr toll'), findsOneWidget);
    });

    testWidgets('your own screen is labelled as yours', (tester) async {
      await pumpContents(
        tester,
        sector: sector(drones: 2000, owner: FactionClass.trader),
        player: pilot(),
      );

      expect(find.text('YOUR DEPLOYED DRONES'), findsOneWidget);
      expect(find.textContaining('Pirates'), findsNothing);
    });

    testWidgets('a defensive screen is named, with no price', (tester) async {
      await pumpContents(
        tester,
        sector: sector(
          drones: 5000,
          owner: FactionClass.pirate,
          stance: DroneStance.defensive,
        ),
      );

      expect(find.textContaining('defensive'), findsOneWidget);
      expect(find.textContaining('cr toll'), findsNothing,
          reason: 'a defensive screen lets nobody through, so quoting a price '
              'would be quoting for something not on offer');
    });

    testWidgets('drones with no owner are NOT a row', (tester) async {
      // **The phantom threat.** `hasDroneScreen` is the gate, never
      // `sectorDrones > 0` -- a row claiming an enemy garrison that does not exist
      // is worse than no row at all.
      await pumpContents(tester, sector: sector(drones: 9000, owner: null));

      expect(find.textContaining('DEPLOYED DRONES'), findsNothing);
      expect(find.textContaining('9.0K drones'), findsNothing);
    });

    testWidgets('an empty sector still reads as clear', (tester) async {
      await pumpContents(tester, sector: sector());
      expect(find.textContaining('SECTOR CLEAR'), findsOneWidget);
    });

    testWidgets(
        'the clear message mentions screens, because there is now a '
        'screen row', (tester) async {
      await pumpContents(tester, sector: sector());
      expect(find.textContaining('No ships, deployed drones, hazards'),
          findsOneWidget,
          reason: 'a pilot reading SECTOR CLEAR must not have a live garrison '
              'one row below');
    });

    testWidgets('the DEPLOY button opens the dialog', (tester) async {
      // **Select-then-act needs a button in the act state.** This is the guard
      // for the specific defect of adding an entry type without giving it
      // actions: `_interactionButtons` has no `default`, so an unhandled type
      // falls through to SCAN + HAIL + ATTACK, all three of which are wrapped in
      // `if (entry.npcShip case final npc?)` and are therefore no-ops here.
      var opened = 0;
      await pumpContents(
        tester,
        sector: sector(drones: 5000, owner: FactionClass.trader),
        onOpenSectorActions: () => opened++,
      );

      await tester.tap(find.text('[ SELECT ]'));
      await tester.pump();
      expect(opened, 0, reason: 'selecting must not act');

      await tester.tap(find.text('DEPLOY'));
      await tester.pump();
      expect(opened, 1, reason: 'the row must be able to do something');
    });

    testWidgets('a rival screen offers DEPLOY, because the panel is read-only',
        (tester) async {
      // You cannot *add to* somebody else's screen -- but opening the deploy
      // panel is still the right thing to offer, because that panel is what tells
      // you so, along with the count and the toll. Hiding the action would hide
      // the information with it, which is the ownership-gates-information mistake
      // again, one level up.
      var opened = 0;
      await pumpContents(
        tester,
        sector: sector(drones: 5000, owner: FactionClass.pirate),
        onOpenSectorActions: () => opened++,
      );

      await tester.tap(find.text('[ SELECT ]'));
      await tester.pump();
      await tester.tap(find.text('DEPLOY'));
      await tester.pump();

      expect(opened, 1);
    });

    testWidgets('with no handler the action is NAMED unavailable, not absent',
        (tester) async {
      // "You cannot deploy here" and "deploying is not offered" are different
      // answers, and a control that vanishes gives the pilot neither. Same rule
      // as the dock button.
      await pumpContents(
        tester,
        sector: sector(drones: 5000, owner: FactionClass.trader),
        onOpenSectorActions: null,
      );

      await tester.tap(find.text('[ SELECT ]'));
      await tester.pump();

      expect(find.text('DEPLOY'), findsNothing);
      expect(find.text('DEPLOY UNAVAILABLE'), findsOneWidget);
    });
  });

  group('the warp chip tooltip', () {
    Future<void> pumpChips(
      WidgetTester tester, {
      required Sector current,
      required List<Sector> all,
      Player? player,
    }) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: WarpConsole(
            currentSector: current,
            allSectors: all,
            player: player ?? pilot(),
            onWarp: (_) async {},
          ),
        ),
      ));
      await tester.pump();
    }

    String tooltipFor(WidgetTester tester, int sectorId) {
      final chip = tester.widget<ChoiceChip>(
        find.widgetWithText(ChoiceChip, '$sectorId'),
      );
      return chip.tooltip ?? '';
    }

    testWidgets('a neighbour holding a screen says so, before you warp',
        (tester) async {
      final neighbour = sector(
        id: 2,
        drones: 5000,
        owner: FactionClass.pirate,
        stance: DroneStance.toll,
      );
      await pumpChips(
        tester,
        current: sector(),
        all: [sector(), neighbour],
      );

      final tip = tooltipFor(tester, 2);
      expect(tip, contains('DEPLOYED DRONES'));
      expect(tip, contains('Pirates'));
      expect(tip, contains('5.0K'));
      expect(tip, contains('2.5K cr toll'),
          reason: 'the price is the point -- a pilot decides pay-or-fight '
              '*before* committing to the warp, not after arriving');
    });

    testWidgets('a portless neighbour with a screen still gets a tooltip',
        (tester) async {
      // **Built from the parts, not gated on `hasPort`.** The first version reused
      // the port gate, which would have shown nothing on every portless
      // neighbour -- which is most of them, and exactly the sectors where a
      // screen is the only thing there is to know.
      await pumpChips(
        tester,
        current: sector(),
        all: [sector(), sector(id: 2, drones: 1000, owner: FactionClass.duran)],
      );

      expect(tooltipFor(tester, 2), contains('DEPLOYED DRONES'));
      expect(tooltipFor(tester, 2), contains('Duran'));
    });

    testWidgets('an empty neighbour still gets its name, or no tooltip',
        (tester) async {
      await pumpChips(
        tester,
        current: sector(),
        all: [sector(), sector(id: 2)],
      );

      final tip = tooltipFor(tester, 2);
      expect(tip, isNot(contains('DEPLOYED DRONES')),
          reason: 'no screen means no claim about a screen');
    });

    testWidgets('the chip is still a bare number', (tester) async {
      // The existing guard pins this, and the tooltip is the reason it can stay
      // true: information added here must cost no layout.
      await pumpChips(
        tester,
        current: sector(),
        all: [
          sector(),
          sector(id: 2, drones: 5000, owner: FactionClass.pirate),
        ],
      );

      final chip = tester.widget<ChoiceChip>(
        find.widgetWithText(ChoiceChip, '2'),
      );
      expect(chip.avatar, isNull);
      expect(
        find.descendant(
          of: find.byWidget(chip),
          matching: find.byType(Icon),
        ),
        findsNothing,
        reason: 'an icon crowds the number and throws off the wrap',
      );
    });

    testWidgets('a port tooltip is unchanged by the screen clause',
        (tester) async {
      final withPort = Sector(
        id: 2,
        name: 'Beta Reach',
        x: 200,
        y: 90,
        warpRoutes: [1],
        hasPort: true,
        port: Port(
          name: 'Forge Hardware',
          portClass: PortClass.independent,
          buyPrices: const {},
          sellPrices: const {},
          defenseLevel: 3,
        ),
      );
      await pumpChips(tester, current: sector(), all: [sector(), withPort]);

      final tip = tooltipFor(tester, 2);
      expect(tip, contains('Forge Hardware'));
      expect(tip, isNot(contains('DEPLOYED DRONES')));
    });
  });

  group('the painter actually asks', () {
    // **A source scan, for a structural fact -- and only for one.**
    //
    // The unit tests below cover the *rule*; nothing covers whether
    // `_TacticalMapPainter.shouldRepaint` calls it, and the painter is private so
    // no test can drive it. Deleting the call made every other test in this file
    // pass, which is the definition of an unguarded obligation. "Does X call Y"
    // is exactly what a scan is for; the scan asserts **one identifier**, not a
    // multi-line boolean, so it cannot be defeated by reformatting the way the
    // gravity `if (portsRegened` scan was.
    test('shouldRepaint consults the deployed drones', () {
      final source = File('lib/widgets/sector_view_widgets/tactical_map.dart')
          .readAsLinesSync()
          .join('\n');

      expect(
        source.contains('currentSector.droneScreenDiffersFrom('),
        isTrue,
        reason: 'the tactical map will not repaint a newly deployed screen '
            'without this -- with FX off, a pilot deploys and sees nothing until '
            'they warp away and back',
      );
    });

    test('the map draws the screen from the derived predicate', () {
      final source = File('lib/widgets/sector_view_widgets/tactical_map.dart')
          .readAsLinesSync()
          .join('\n');

      expect(source.contains('sector.hasDroneScreen'), isTrue,
          reason: 'the marker must be gated on hasDroneScreen, never on '
              'sectorDrones > 0 -- drones with no owner are a phantom garrison');
      // **Fixed white, never `factionColor`.** The marker used to wear the owner
      // faction colour, and a Vinari screen read as a Hardware Emporium at a
      // glance -- deep purple against deepPurpleAccent. Whose the screen is lives
      // in words (the contents row, the button subtitle), where there is room to
      // say it; the map only says *that* one is here.
      expect(source.contains('factionColor(sector.sectorDroneOwner!)'), isFalse,
          reason: 'the marker must NOT be faction-coloured');
    });
  });

  group('the map repaints when a screen changes', () {
    // **The rule is on the model because the painter is untestable.**
    // `_TacticalMapPainter` is private, so a guard written against its own
    // `shouldRepaint` cannot be constructed by a test and a source scan of a
    // multi-line boolean is a formatting trap. `Sector.droneScreenDiffersFrom`
    // is the pure function both the painter and this test call -- so this asserts
    // the rule, and the painter's only remaining obligation is to call it.
    test('two sectors with the same screen are the same screen', () {
      final a = sector(drones: 5000, owner: FactionClass.pirate);
      final b = sector(drones: 5000, owner: FactionClass.pirate);
      expect(a.droneScreenDiffersFrom(b), isFalse);
    });

    test('deploying is a difference', () {
      final empty = sector();
      final held = sector(drones: 5000, owner: FactionClass.pirate);
      expect(held.droneScreenDiffersFrom(empty), isTrue,
          reason: 'a newly raised screen has to repaint the map');
    });

    test('changing the count is a difference, in both directions', () {
      final few = sector(drones: 5000, owner: FactionClass.pirate);
      final many = sector(drones: 6000, owner: FactionClass.pirate);
      expect(many.droneScreenDiffersFrom(few), isTrue);
      expect(few.droneScreenDiffersFrom(many), isTrue);
    });

    test('changing the owner is a difference -- it changes the colour', () {
      final pirated = sector(drones: 5000, owner: FactionClass.pirate);
      final duran = sector(drones: 5000, owner: FactionClass.duran);
      expect(duran.droneScreenDiffersFrom(pirated), isTrue);
    });

    test('a stance change is NOT a difference, because nothing draws it', () {
      // **Stated because it is a judgement, not an oversight.** The stance is not
      // painted on the map, so repainting on every toggle would be work for no
      // visible change. The cost of that decision is that the *count* has to carry
      // a stance change for the map to notice -- and it always does, because
      // changing stance requires drones to be deployed in the first place.
      final toll = sector(
          drones: 5000, owner: FactionClass.pirate, stance: DroneStance.toll);
      final offensive = sector(
          drones: 5000,
          owner: FactionClass.pirate,
          stance: DroneStance.offensive);
      expect(offensive.droneScreenDiffersFrom(toll), isFalse);
    });

    test('the shared graph is why this is needed at all', () {
      // **The defect, stated as the thing that makes it necessary.** Two painters
      // holding the *same* mutable `Sector` cannot detect a change to it by
      // comparing it with itself -- which is what every `old.x != new.x` in the
      // original `shouldRepaint` did, and why a deploy was invisible with FX off.
      final held = sector(drones: 5000, owner: FactionClass.pirate);
      expect(identical(held, held), isTrue, reason: 'precondition');

      held.sectorDrones = 9000;
      // The very comparison the old painter relied on:
      expect(held.sectorDrones != held.sectorDrones, isFalse,
          reason: 'comparing a field with itself cannot fail');
      // And the one that can:
      expect(
          held.droneScreenDiffersFrom(
              sector(drones: 5000, owner: FactionClass.pirate)),
          isTrue);
    });
  });

  group('the Sector screen shows it end to end', () {
    testWidgets('a screen in the sector is visible without opening anything',
        (tester) async {
      // The whole claim, driven through the real screen: a rival is holding the
      // sector the pilot is standing in, and the fact is on the Sector Contents
      // card before a single control is touched.
      UniverseStorage.instanceForTest = FaithfulUniverse([
        sector(
            drones: 5000, owner: FactionClass.pirate, stance: DroneStance.toll),
        sector(id: 2),
      ]);
      addTearDown(() => UniverseStorage.instanceForTest = null);

      await tester.binding.setSurfaceSize(const Size(1400, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SectorView(
            player: pilot(),
            onPlayerUpdate: (_) {},
            npcs: const [],
            fedSpaceEnd: 1,
            settings: GameSettings.defaults(),
          ),
        ),
      ));
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 60));
      }

      // **The exact row label, not a substring.** The map legend now also reads
      // "DEPLOYED DRONES (ringed)", so `textContaining('DEPLOYED DRONES')`
      // matches two widgets and a `findsOneWidget` here would be reporting the
      // legend's wording rather than the row's presence. A name-based finder
      // that happens to be unique is a finder that will silently find the
      // wrong thing the next time a second surface uses the same words.
      expect(find.text('${FactionClass.pirate.displayName} DEPLOYED DRONES'),
          findsOneWidget,
          reason: 'the contents list is where "everyone can see the drones" is '
              'actually delivered');
      // **Two, and both are correct.** The Sector Actions button's subtitle and
      // the contents row each quote it, and that is the point of the change: the
      // price is on screen without anything being opened.
      expect(find.textContaining('2.5K cr toll'), findsNWidgets(2),
          reason:
              'quoted on the contents row AND on the Sector Actions button, '
              'so the figure is visible before the pilot touches anything');
      expect(find.textContaining('DEPLOYED DRONES (ringed)'), findsOneWidget,
          reason: 'the tactical map marker must be in the legend, or it is an '
              'unexplained mark on the map');
    });
  });
}
