import 'package:cosmic_trader/data/models/faction.dart';
import 'package:cosmic_trader/data/models/planet.dart';
import 'package:cosmic_trader/data/models/player.dart';
import 'package:cosmic_trader/data/models/sector.dart';
import 'package:cosmic_trader/widgets/sector_view_widgets/sector_actions_button.dart';
import 'package:cosmic_trader/widgets/sector_view_widgets/sector_actions_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// The Sector Actions surface: the button that opens it, the summary it carries,
/// and the modal it opens.
///
/// **The summary is the point of this file.** Moving the deployed drones behind a
/// button removed a figure that used to be painted on the Sector screen at all
/// times. That is a genuine loss of information, and `sectorActionsSummary` is the
/// only thing offsetting it -- so the guards below are mostly about whether it can
/// go silent, which is the failure that would make the screen invisible rather
/// than merely inconvenient.
void main() {
  Player pilot(
          {FactionClass faction = FactionClass.trader, int drones = 5000}) =>
      Player(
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
        drones: drones,
        maxDrones: 20000,
        faction: faction,
      );

  Sector sector({
    int drones = 0,
    FactionClass? owner,
    DroneStance stance = DroneStance.toll,
    bool navHaz = false,
    String? anomaly,
    List<Planet> planets = const [],
    int tollRevenue = 0,
  }) =>
      Sector(
        id: 1,
        name: 'Kronos Reach',
        x: 100,
        y: 50,
        warpRoutes: const [2],
        sectorDrones: drones,
        sectorDroneOwner: owner,
        droneStance: stance,
        navHaz: navHaz,
        anomaly: anomaly,
        planets: planets,
        tollRevenue: tollRevenue,
      );

  Future<void> pumpButton(
    WidgetTester tester, {
    required Sector sector,
    required Player player,
  }) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SectorActionsButton(
          sector: sector,
          readPlayer: () => player,
          npcs: const [],
        ),
      ),
    ));
    await tester.pump();
  }

  group('the summary cannot go silent about a screen', () {
    test('an empty sector says so, rather than saying nothing', () {
      expect(
        sectorActionsSummary(sector(), pilot()),
        'No deployed drones',
      );
    });

    test('your own screen is named as yours', () {
      final s = sector(
        drones: 12000,
        owner: FactionClass.trader,
        stance: DroneStance.defensive,
      );
      final summary = sectorActionsSummary(s, pilot());

      expect(summary, contains('Your deployed drones'),
          reason: 'a pilot must be able to tell their own garrison from a '
              'threat at a glance');
      // **'12.0K', not '12K'** -- `compact` keeps one decimal on the thousands
      // rung. Asserting the digit sequence rather than the formatted figure is
      // deliberate: a reformat of the number formatter must not read as a broken
      // summary, and the number being *present* is what this test is about.
      expect(summary, contains('12.0K'),
          reason: 'the count is the whole reason the figure is here');
      expect(summary, contains('defensive'),
          reason:
              'a defensive screen and an offensive one with the same drones '
              'mean very different things to someone deciding whether to enter');
    });

    test("a rival's screen is named as theirs -- this is the case that matters",
        () {
      final s = sector(
        drones: 5000,
        owner: FactionClass.pirate,
        stance: DroneStance.offensive,
      );
      final summary =
          sectorActionsSummary(s, pilot(faction: FactionClass.trader));

      expect(summary, contains('Pirate'),
          reason: 'the whole point of moving the panel behind a button is that '
              'the count must still say WHOSE screen it is without being opened');
      expect(summary, isNot(contains('Your deployed drones')),
          reason: 'a rival screen described as yours is worse than no summary');
      expect(summary, contains('offensive'));
    });

    test('the two cases are distinguishable, not merely different in length',
        () {
      // "these renders differ" cannot detect a difference being *removed*, so
      // this asserts the specific claim each string makes rather than comparing
      // them to each other.
      final mine = sectorActionsSummary(
        sector(drones: 4000, owner: FactionClass.trader),
        pilot(faction: FactionClass.trader),
      );
      final theirs = sectorActionsSummary(
        sector(drones: 4000, owner: FactionClass.pirate),
        pilot(faction: FactionClass.trader),
      );

      expect(mine, isNot(contains('Pirate')));
      expect(theirs, isNot(contains('Your')));
    });

    test('drones with no owner are not reported as a screen', () {
      // The phantom-threat case `hasDroneScreen` exists to reject. A summary
      // reading `sectorDrones > 0` directly would invent a garrison here.
      final orphaned = sector(drones: 9000, owner: null);
      expect(orphaned.hasDroneScreen, isFalse, reason: 'precondition');
      expect(
        sectorActionsSummary(orphaned, pilot()),
        'No deployed drones',
        reason:
            'an ownerless drone count must not read as a screen anyone owns',
      );
    });

    test('a toll screen is quoted with its price, not its stance name', () {
      // **'2.5K cr toll', not 'toll'.** The decision a pilot makes on arrival is
      // "pay or fight", and a stance word does not let them make it. The figure
      // comes from the same getter the panel and any future transwarp prompt
      // would use, so the three cannot drift.
      final s = sector(
        drones: 5000,
        owner: FactionClass.pirate,
        stance: DroneStance.toll,
      );
      final summary = sectorActionsSummary(s, pilot());
      expect(summary, contains('2.5K cr toll'));
      expect(summary, isNot(contains(' - toll')),
          reason: 'the bare stance word is exactly what the price replaces');
    });

    test('a defensive screen is named plainly, with no price', () {
      final s = sector(
        drones: 5000,
        owner: FactionClass.pirate,
        stance: DroneStance.defensive,
      );
      final summary = sectorActionsSummary(s, pilot());
      expect(summary, contains('defensive'));
      expect(summary, isNot(contains('cr toll')),
          reason: 'a defensive screen lets nobody through, so quoting a price '
              'would be quoting for something not on offer');
    });
  });

  group('the button', () {
    testWidgets('shows the summary, not just a label', (tester) async {
      await pumpButton(
        tester,
        sector: sector(drones: 7500, owner: FactionClass.pirate),
        player: pilot(),
      );

      expect(find.text('SECTOR ACTIONS'), findsOneWidget);
      expect(find.textContaining('Pirate'), findsOneWidget,
          reason: 'the subtitle is the discoverability guarantee; a button '
              'labelled only "SECTOR ACTIONS" hides the screen again');
    });

    testWidgets('a rival screen marks the button as a warning', (tester) async {
      await pumpButton(
        tester,
        sector: sector(drones: 5000, owner: FactionClass.pirate),
        player: pilot(),
      );

      expect(find.byIcon(Icons.shield_rounded), findsOneWidget,
          reason: 'someone else is holding this sector, and the control that '
              'tells you so should not look like ordinary chrome');
      expect(find.byIcon(Icons.tune_rounded), findsNothing);
    });

    testWidgets('your own screen does not wear the warning mark',
        (tester) async {
      await pumpButton(
        tester,
        sector: sector(
          drones: 5000,
          owner: FactionClass.trader,
          stance: DroneStance.defensive,
        ),
        player: pilot(),
      );

      expect(find.byIcon(Icons.tune_rounded), findsOneWidget);
      expect(find.byIcon(Icons.shield_rounded), findsNothing);
    });

    testWidgets('an empty sector is not styled as a threat', (tester) async {
      await pumpButton(tester, sector: sector(), player: pilot());
      expect(find.byIcon(Icons.shield_rounded), findsNothing);
      expect(find.text('No deployed drones'), findsOneWidget);
    });
  });

  group('the modal', () {
    /// [withHandlers] defaults to **true** because most of these tests are about
    /// controls being present in their new home. It is spelled out rather than
    /// implicit because the panel hides its stance control when no handler is
    /// supplied, and a test that forgot to pass one would fail on a missing
    /// control rather than on the thing it meant to check.
    int collected = 0;
    Future<void> pumpDialog(
      WidgetTester tester, {
      required Sector sector,
      Player? player,
      bool withHandlers = true,
      int fedSpaceEnd = 0,
    }) async {
      collected = 0;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => TextButton(
              onPressed: () => showSectorActions(
                ctx,
                sector: sector,
                readPlayer: () => player ?? pilot(),
                npcs: const [],
                fedSpaceEnd: fedSpaceEnd,
                onDeploy: withHandlers ? (_) {} : null,
                onRecall: withHandlers ? (_) {} : null,
                onStanceChange: withHandlers ? (_) {} : null,
                onCollectToll: withHandlers
                    ? () {
                        collected++;
                      }
                    : null,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    testWidgets('says where it is', (tester) async {
      await pumpDialog(tester, sector: sector());

      expect(find.byType(SectorActionsDialog), findsOneWidget);
      expect(find.text('SECTOR ACTIONS'), findsOneWidget);
      expect(find.text('Kronos Reach'), findsOneWidget,
          reason: 'a modal about a sector must name it');
    });

    testWidgets('carries the deploy panel, controls and all', (tester) async {
      // **A relocation is exactly when a control silently stops being reachable**,
      // so this asserts the controls are present in their new home rather than
      // trusting the mount.
      await pumpDialog(tester, sector: sector());

      expect(find.byKey(const Key('deploy-drone-slider')), findsOneWidget);
      expect(find.byKey(const Key('deploy-drone-count')), findsOneWidget,
          reason: 'the count can be typed here');
      expect(find.byKey(const Key('deploy-drone-recall-all')), findsOneWidget);
      expect(find.text('Deploy Drones'), findsNothing,
          reason: 'the dialog supplies its own header, so the panel must not '
              'also introduce a section -- that was the reason it is unframed');
    });

    testWidgets('offers no stance control on an empty screen', (tester) async {
      await pumpDialog(tester, sector: sector());
      expect(find.byType(SegmentedButton<DroneStance>), findsNothing,
          reason: 'a stance on an empty screen is a claim about a threat that '
              'is not there');
    });

    testWidgets('offers the three stances once drones are up', (tester) async {
      await pumpDialog(
        tester,
        sector: sector(
          drones: 1000,
          owner: FactionClass.trader,
          stance: DroneStance.toll,
        ),
      );

      expect(find.text('Toll'), findsOneWidget);
      expect(find.text('Defensive'), findsOneWidget);
      expect(find.text('Offensive'), findsOneWidget);
      expect(find.textContaining('cr to pass'), findsOneWidget,
          reason: 'a toll screen quotes its price where the pilot chooses it');
    });

    testWidgets('offers no port section in a portless sector', (tester) async {
      await pumpDialog(tester, sector: sector());
      expect(find.text('PORT'), findsNothing);
      expect(find.textContaining('Dock'), findsNothing);
    });

    testWidgets('quotes a toll to a caller that cannot change the stance',
        (tester) async {
      // **Found by rendering, not by reading.** The toll note was gated on
      // `onStanceChange != null`, on the reasoning that it sits under the stance
      // buttons -- so a read-only caller saw no price at all. The reader who most
      // needs to know what a screen charges is exactly the one with no handlers:
      // you cannot reconfigure someone else toll, but you can decide whether to
      // pay it. Hiding a fact because you cannot change it is the hidden-stance
      // defect, inverted.
      await pumpDialog(
        tester,
        sector: sector(
          drones: 1000,
          owner: FactionClass.pirate,
          stance: DroneStance.toll,
        ),
        withHandlers: false,
      );

      expect(find.byType(SegmentedButton<DroneStance>), findsNothing,
          reason: 'the control is correctly hidden');
      expect(find.textContaining('cr to pass'), findsOneWidget,
          reason:
              'but the price it names is a fact about the sector, and facts '
              'do not need a control to go with them');
      expect(find.textContaining('Pirates drones'), findsOneWidget,
          reason: 'and it is a rival deployment being quoted');
    });

    testWidgets('shows uncollected toll revenue to anyone', (tester) async {
      // **Revenue is information; collecting is the control.** A rival's
      // uncollected tolls are worth knowing about, so the row shows whenever
      // money is waiting, whoever is reading.
      await pumpDialog(
        tester,
        sector: sector(
          drones: 4000,
          owner: FactionClass.pirate,
          tollRevenue: 6000,
        ),
        player: pilot(),
      );

      expect(find.text('TOLL REVENUE'), findsOneWidget);
      expect(find.textContaining('6.0K cr uncollected'), findsOneWidget);
      expect(find.textContaining('Pirates toll booth'), findsOneWidget,
          reason: 'whose toll booth this is');
    });

    testWidgets('collects for the owning faction', (tester) async {
      await pumpDialog(
        tester,
        sector: sector(
          drones: 4000,
          owner: FactionClass.trader,
          tollRevenue: 6000,
        ),
        player: pilot(),
      );

      await tester.tap(find.textContaining('Collect 6.0K cr'));
      await tester.pump();

      expect(collected, 1,
          reason: 'the dialog reports the request; the screen owns the write, '
              'as with every other control here');
    });

    testWidgets('a rival cannot collect, and the button says so',
        (tester) async {
      await pumpDialog(
        tester,
        sector: sector(
          drones: 4000,
          owner: FactionClass.pirate,
          tollRevenue: 6000,
        ),
        player: pilot(),
      );

      expect(find.text('Collect — owner only'), findsOneWidget);
      await tester.tap(find.text('Collect — owner only'));
      await tester.pump();
      expect(collected, 0, reason: 'a disabled button does nothing');
    });

    testWidgets('no section with no revenue', (tester) async {
      await pumpDialog(
        tester,
        sector: sector(drones: 4000, owner: FactionClass.trader),
      );
      expect(find.text('TOLL REVENUE'), findsNothing,
          reason: 'a section header for money that is not there is chrome '
              'claiming something is missing');
    });

    testWidgets('names where the per-contact interactions went',
        (tester) async {
      await pumpDialog(tester, sector: sector());

      expect(
        find.textContaining('Sector Contents'),
        findsOneWidget,
        reason: 'the modal does not hail, trade or attack. Saying so is the '
            'difference between a briefing and a control set that silently lost '
            'three buttons.',
      );
    });

    // **These are the removals, asserted as absences.** A section that was cut
    // has no guard of its own, so the only thing pinning it gone is a test that
    // fails if it returns -- and an absence assertion has to be read against
    // something that *is* on screen, or it passes because the dialog never built.
    testWidgets('states no roster of what is in the sector', (tester) async {
      await pumpDialog(
        tester,
        sector: sector(navHaz: true, anomaly: 'Derelict hulk'),
      );

      expect(find.text('IN THIS SECTOR'), findsNothing,
          reason:
              'the roster restated Sector Contents, which already lists and '
              'counts what is present');
      expect(find.text('Contacts'), findsNothing);
      expect(find.textContaining('Derelict hulk'), findsNothing,
          reason: 'an anomaly string is not an action, and the modal is for '
              'actions');
      // The positive subject, so the absences above mean "removed" and not
      // "the dialog failed to build".
      expect(find.text('SECTOR ACTIONS'), findsOneWidget);
      expect(find.byKey(const Key('deploy-drone-slider')), findsOneWidget);
    });

    testWidgets('offers no landing section at all', (tester) async {
      await pumpDialog(
        tester,
        sector: sector(
          planets: [
            Planet(
              id: 'w1',
              name: 'Ashgate',
              planetType: 'Barren',
              scanned: true,
              owner: FactionClass.pirate,
            ),
          ],
        ),
      );

      expect(find.text('LAND ON'), findsNothing,
          reason:
              'the landing verb takes no argument -- the planet screen does '
              'its own selection -- so a row per world could not have named '
              'which world it meant');
      expect(find.text('Ashgate'), findsNothing,
          reason: 'asserted with a world actually present, so this cannot pass '
              'because the fixture failed to attach one');
      expect(find.text('Worlds'), findsNothing);
      expect(find.byKey(const Key('deploy-drone-slider')), findsOneWidget);
    });

    testWidgets('in the safe zone it says why, and still lets you withdraw',
        (tester) async {
      // **A refusal the pilot cannot see is the defect, not the fix.** The
      // screen refuses a deployment in the safe zone, so a modal rendering the
      // controls as though they worked would be offering a transaction that
      // never happens. Asserted against the same panel the positive test above
      // asserts is live, because a note cannot pass by rendering nothing.
      var deploys = 0;
      var recalls = 0;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => TextButton(
              onPressed: () => showSectorActions(
                ctx,
                sector: sector(),
                readPlayer: pilot,
                npcs: const [],
                fedSpaceEnd: 1,
                onDeploy: (_) => deploys++,
                onRecall: (_) => recalls++,
                onStanceChange: (_) {},
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.textContaining('safe zone'), findsOneWidget,
          reason: 'the rule is the reason; a pilot who cannot change it needs '
              'to be told it exists');

      // Commit a number LARGER than the sector holds, which is the path that
      // deploys. The handler must not be reached -- the dialog does not even
      // offer the write, so the screen's refusal is the second line of defence.
      await tester.enterText(
          find.byKey(const Key('deploy-drone-count')), '900');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(deploys, 0,
          reason: 'no deployment may be requested inside the border, and the '
              'pilot must not be left believing one was');

      // ...and the withdrawal path is still live, because recall is not the
      // thing the safe zone forbids.
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('deploy-drone-count')))
            .enabled,
        isTrue,
        reason: 'the controls stay usable so drones already here can be '
            'withdrawn -- the rule gates deployment, not information or exit',
      );
    });

    testWidgets('fits a phone, with a rival, a long name and the note',
        (tester) async {
      // **What this covers, exactly:** nothing throws a `RenderFlex` overflow at
      // phone width in the worst content this modal can be handed. **What it
      // does not cover:** the foreign banner's `Expanded`. Re-injecting that
      // fault leaves this green, because `RenderFlex` only hands non-flex
      // children *unbounded* width when the `Row` has a flex child — delete it
      // and the `Text` is bounded and simply wraps. Recorded on the panel
      // rather than asserted here, because a guard that cannot fail is worse
      // than no guard.
      //
      // The fixture had to be built twice before it measured anything: the
      // pilot defaults to the Traders, so an owner in the Traders faction means
      // the *foreign* banner never renders at all, and the first version was a
      // clean bill of health for an empty panel. It also wants the LONGEST
      // faction name for the same reason.
      await tester.binding.setSurfaceSize(const Size(430, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await pumpDialog(
        tester,
        sector: sector(
          drones: 750000,
          owner: FactionClass.trader,
          stance: DroneStance.offensive,
        ),
        player: pilot(faction: FactionClass.vinari),
      );
      expect(find.textContaining('Independent Traders Guild'), findsOneWidget,
          reason:
              'precondition: the foreign banner is really on screen, or the '
              'absence of an overflow says nothing at all');
      expect(tester.takeException(), isNull,
          reason: 'a rival faction name plus a seven-figure drone count is the '
              'worst case this modal can be handed');

      // ...and again with the safe-zone note, which is the widest prose here.
      await tester.pumpWidget(const SizedBox.shrink());
      await pumpDialog(
        tester,
        sector: sector(
          drones: 750000,
          owner: FactionClass.trader,
          stance: DroneStance.toll,
        ),
        player: pilot(faction: FactionClass.vinari),
        fedSpaceEnd: 99,
      );
      expect(find.textContaining('safe zone'), findsOneWidget,
          reason: 'precondition: the note is really on screen, so the absence '
              'of an overflow is about the note and not about nothing');
      expect(tester.takeException(), isNull);
    });
  });
}
