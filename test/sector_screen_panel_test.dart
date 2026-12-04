import 'package:cosmic_trader/data/models/faction.dart';
import 'package:cosmic_trader/data/models/player.dart';
import 'package:cosmic_trader/data/models/sector.dart';
import 'package:cosmic_trader/widgets/shared/panel_card.dart';
import 'package:cosmic_trader/widgets/sector_view_widgets/sector_screen_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// The drone deployment panel: the count control and the three stances.
///
/// **The count control was a `+`/`-` pair and is now a slider plus a text box.**
/// Every guard here that used to read `find.byIcon(Icons.add)` therefore had to
/// be rewritten, and that is the point worth recording: a mechanical-looking
/// change to a control is a change to every test that drove it, and a test suite
/// that keeps passing after one is testing something other than the control.
void main() {
  final deployments = <int>[];
  final recalls = <int>[];
  final stances = <DroneStance>[];

  Player pilot({int drones = 5000}) => Player(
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
        faction: FactionClass.trader,
      );

  Sector sector({
    int deployed = 0,
    FactionClass? owner,
    DroneStance stance = DroneStance.toll,
  }) =>
      Sector(
        id: 1,
        name: 'Kronos Reach',
        x: 100,
        y: 50,
        warpRoutes: const [2],
        sectorDrones: deployed,
        sectorDroneOwner: owner,
        droneStance: stance,
      );

  Future<void> pumpPanel(
    WidgetTester tester, {
    required Sector sector,
    Player? player,
    bool framed = false,
    bool withHandlers = true,
  }) async {
    deployments.clear();
    recalls.clear();
    stances.clear();

    await tester.pumpWidget(MaterialApp(
      theme: ThemeData.dark(useMaterial3: true),
      home: Scaffold(
        body: SingleChildScrollView(
          child: SectorScreenPanel(
            sector: sector,
            player: player ?? pilot(),
            onDeploy: withHandlers ? deployments.add : null,
            onRecall: withHandlers ? recalls.add : null,
            onStanceChange: withHandlers ? stances.add : null,
            framed: framed,
          ),
        ),
      ),
    ));
    await tester.pump();
  }

  TextField countField(WidgetTester tester) =>
      tester.widget<TextField>(find.byKey(const Key('deploy-drone-count')));

  group('the count control', () {
    testWidgets('shows what is deployed and what is aboard', (tester) async {
      await pumpPanel(
        tester,
        sector: sector(deployed: 2000, owner: FactionClass.trader),
      );

      expect(find.textContaining('In sector: 2.0K'), findsOneWidget);
      expect(find.textContaining('Aboard: 5.0K'), findsOneWidget);
    });

    testWidgets('a typed count is deployed as a SIZE, not a delta',
        (tester) async {
      // **The contract the old stepper had and this one must keep.** Every
      // caller asks for the total it wants, because the screen clamps against
      // what is already there. A control that emitted a delta would need the
      // screen to add it, and the two would then be able to disagree about what
      // "deployed" means.
      await pumpPanel(tester, sector: sector());

      await tester.enterText(
          find.byKey(const Key('deploy-drone-count')), '1500');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();

      expect(deployments, [1500],
          reason: 'typing a count is asking for that many drones here');
      expect(recalls, isEmpty);
    });

    testWidgets('a typed count below what is deployed recalls to it',
        (tester) async {
      await pumpPanel(
        tester,
        sector: sector(deployed: 2000, owner: FactionClass.trader),
      );

      await tester.enterText(
          find.byKey(const Key('deploy-drone-count')), '500');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();

      expect(recalls, [500]);
      expect(deployments, isEmpty,
          reason: 'lowering the number is a recall, not a deploy of negative '
              'drones');
    });

    testWidgets('a count above what you hold is clamped, not refused',
        (tester) async {
      // **Gate on "is this possible at all", not on the current amount.** Asking
      // for more drones than you have is a request the screen trims, and the
      // button that can trim it should not also be refusing it -- that is the
      // overrunning-stepper defect.
      await pumpPanel(tester, sector: sector(), player: pilot(drones: 300));

      await tester.enterText(
          find.byKey(const Key('deploy-drone-count')), '9999');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();

      expect(deployments, [300],
          reason:
              'clamped to drones aboard, which is all the pilot could field');
    });

    testWidgets('a negative or empty count does not deploy a negative screen',
        (tester) async {
      await pumpPanel(tester, sector: sector());

      // Digits-only input formatting means a minus cannot even be typed, so the
      // reachable bad input is the empty string.
      await tester.enterText(find.byKey(const Key('deploy-drone-count')), '');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();

      expect(deployments, isEmpty,
          reason: 'an empty field is not a request for zero drones -- zero is '
              'what "Recall all" is for, and conflating them would stand a '
              'screen down on a stray backspace');
      expect(recalls, isEmpty, reason: 'and it is not a recall to zero either');
      expect(countField(tester).controller?.text, '0',
          reason:
              'the field is restored to the committed value rather than left '
              'blank, because a field that reverts silently reads as ignored');
    });

    testWidgets('only digits can be typed', (tester) async {
      await pumpPanel(tester, sector: sector());

      await tester.enterText(
          find.byKey(const Key('deploy-drone-count')), '12a');
      await tester.pump();

      expect(countField(tester).controller?.text, '12',
          reason: 'the formatter rejects the letters, so "12abc" cannot reach '
              'an int.tryParse that would silently do nothing');
    });

    testWidgets('clearing the field does not stand a live screen down',
        (tester) async {
      // **This is the case the guard above cannot see, and finding that out took
      // a fault injection.** The empty-field test starts from an *empty* sector,
      // where "recall to zero" and "do nothing" are the same event -- so a panel
      // that treated a blank field as zero passed it. The defect is only visible
      // against a screen that is actually up, which is the only situation where
      // clearing the box could cost a pilot their garrison.
      await pumpPanel(
        tester,
        sector: sector(deployed: 2000, owner: FactionClass.trader),
      );

      await tester.enterText(find.byKey(const Key('deploy-drone-count')), '');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();

      expect(recalls, isEmpty,
          reason:
              'a blank field is not a request for zero drones. Zero is what '
              '"Recall all" is for, and a stray backspace must not disarm a '
              'sector the pilot still wants.');
      expect(countField(tester).controller?.text, '2000',
          reason: 'the field snaps back to what is actually deployed');
    });

    testWidgets('dragging the slider sets a draft and commits on release',
        (tester) async {
      await pumpPanel(tester, sector: sector());

      final slider = find.byKey(const Key('deploy-drone-slider'));
      await tester.drag(slider, const Offset(100, 0));
      await tester.pump();

      expect(find.textContaining('In sector:'), findsOneWidget,
          reason:
              'the draft is visible immediately -- a slider that only moves '
              'on release feels broken while it is being dragged');

      await tester.pumpAndSettle();
      expect(deployments, hasLength(1),
          reason: 'exactly one write per drag; committing per frame would fill '
              'the action log with one line per pixel of travel');
    });

    testWidgets('typing and dragging are two views of ONE number',
        (tester) async {
      // The panel keeps a single draft. If the text box and the slider each had
      // their own value they would drift the moment a pilot typed a number the
      // slider had no position for.
      await pumpPanel(tester, sector: sector());

      await tester.enterText(
          find.byKey(const Key('deploy-drone-count')), '2500');
      await tester.pump();

      expect(countField(tester).controller?.text, '2500');
      expect(find.textContaining('In sector: 2.5K'), findsOneWidget,
          reason:
              'the readout follows the field WHILE it has focus. Leaving it '
              'on the committed value puts "In sector: 0" next to a field '
              'reading 2500, which is the two-copies drift this control exists to '
              'remove -- and a test that only ever checked the field after '
              'committing could not tell the two designs apart.');
    });

    testWidgets('Recall all stands the screen down in one press',
        (tester) async {
      // A slider is for setting a number, and "take them all back" is an action.
      // Dragging to zero is the value a pilot wants most and the furthest from
      // the thumb.
      await pumpPanel(
        tester,
        sector: sector(deployed: 2000, owner: FactionClass.trader),
      );

      await tester.tap(find.byKey(const Key('deploy-drone-recall-all')));
      await tester.pump();

      expect(recalls, [0]);
    });

    testWidgets('Recall all is disabled with nothing deployed', (tester) async {
      await pumpPanel(tester, sector: sector());
      final button = tester
          .widget<TextButton>(find.byKey(const Key('deploy-drone-recall-all')));
      expect(button.onPressed, isNull,
          reason: 'asserted on the control, not on the outcome: a tap on a '
              'disabled button does nothing, so "nothing happened" cannot '
              'distinguish disabled from clamped');
    });

    testWidgets('the slider states its ceiling', (tester) async {
      // The "Max" defect: a slider with no labelled maximum is a control whose
      // promise the pilot cannot check.
      await pumpPanel(
        tester,
        sector: sector(deployed: 2000, owner: FactionClass.trader),
      );
      expect(find.textContaining('of 7.0K available'), findsOneWidget,
          reason: 'the ceiling is drones aboard PLUS deployed, because topping '
              'an existing screen up is the common case');
    });
  });

  group('the stances', () {
    testWidgets('offers Toll, Defensive and Offensive -- and nothing else',
        (tester) async {
      await pumpPanel(
        tester,
        sector: sector(deployed: 1000, owner: FactionClass.trader),
      );

      expect(find.text('Toll'), findsOneWidget);
      expect(find.text('Defensive'), findsOneWidget);
      expect(find.text('Offensive'), findsOneWidget);
      expect(find.text('Stand down'), findsNothing,
          reason: 'there is no stand-down stance any more. Whether a screen '
              'exists is hasDroneScreen\'s question, not the enum\'s');
    });

    testWidgets('choosing one reports it', (tester) async {
      await pumpPanel(
        tester,
        sector: sector(deployed: 1000, owner: FactionClass.trader),
      );

      await tester.tap(find.text('Offensive'));
      await tester.pump();
      expect(stances, [DroneStance.offensive]);

      // **Re-pump with the sector actually updated.** The panel's `selected:` set
      // reads `sector.droneStance`, and this fake never writes it back -- so the
      // 'Toll' segment is still the selected one and tapping it changes nothing.
      // That is a fact about `SegmentedButton`, not a defect, but it means the
      // second half of this test has to start from the state the screen would
      // really be in.
      await pumpPanel(
        tester,
        sector: sector(
          deployed: 1000,
          owner: FactionClass.trader,
          stance: DroneStance.offensive,
        ),
      );
      await tester.tap(find.text('Toll'));
      await tester.pump();
      expect(stances, [DroneStance.toll]);
    });

    testWidgets('is hidden with nothing deployed', (tester) async {
      await pumpPanel(tester, sector: sector());
      expect(find.byType(SegmentedButton<DroneStance>), findsNothing,
          reason: 'hidden, not inert: a stance on an empty screen is a claim '
              'about a threat that is not there');
    });
  });

  group('a toll screen', () {
    testWidgets('states its price and who decides', (tester) async {
      await pumpPanel(
        tester,
        sector: sector(
          deployed: 2000,
          owner: FactionClass.trader,
          stance: DroneStance.toll,
        ),
      );

      expect(find.textContaining('1.0K cr'), findsOneWidget,
          reason: '2000 drones at half a credit each');
      expect(find.textContaining('pay it, or fight'), findsOneWidget,
          reason:
              'the decision is the payer\'s, and that is the whole point of '
              'a toll over a blockade');
    });

    testWidgets('shows no toll on a defensive screen', (tester) async {
      await pumpPanel(
        tester,
        sector: sector(
          deployed: 2000,
          owner: FactionClass.trader,
          stance: DroneStance.defensive,
        ),
      );
      expect(find.textContaining('cr to pass'), findsNothing,
          reason: 'a defensive screen charges nothing because it does not let '
              'anyone through at all -- quoting a price would be quoting for '
              'something not on offer');
    });
  });

  group('a rival screen', () {
    testWidgets('is read-only, and says whose it is', (tester) async {
      await pumpPanel(
        tester,
        sector: sector(deployed: 4000, owner: FactionClass.pirate),
      );

      // **'Pirates', not 'Pirate'** -- `displayName` is the full faction name, and
      // "Independent Traders Guild" is 24 characters. That length is the reason
      // the banner row needs `Expanded`; a test that used the enum name would have
      // hidden it.
      expect(find.textContaining('Pirates drones'), findsOneWidget);
      // **Absence with a positive subject present**, so this cannot pass because
      // the panel failed to build.
      expect(find.byKey(const Key('deploy-drone-slider')), findsNothing);
      expect(find.byKey(const Key('deploy-drone-count')), findsNothing);
      expect(find.byType(SegmentedButton<DroneStance>), findsNothing);
      expect(find.text('Not yours. You cannot add to it or change its stance.'),
          findsOneWidget);
    });

    testWidgets('a long faction name does not overflow', (tester) async {
      // The unwrapped `Text` in the banner overflowed by 43px at 430px once the
      // panel moved into the narrower dialog. Asserting the row's own width
      // rather than trusting a RenderFlex exception.
      //
      // **The `Expanded` in `_foreignBanner` is not what this guards**, and
      // dropping it leaves this green: `RenderFlex` only gives non-flex children
      // unbounded width when the `Row` has a flex child, so without it the
      // `Text` wraps rather than overflows. The original overflow had a
      // different cause. That is written on the panel, because a comment
      // explaining a fix whose mechanism was never verified is the thing this
      // repo has paid for repeatedly.
      await tester.binding.setSurfaceSize(const Size(430, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await pumpPanel(
        tester,
        sector: sector(deployed: 999999, owner: FactionClass.vinari),
      );
      expect(tester.takeException(), isNull);

      final text = tester.getSize(
        find.textContaining('Vinari Collective drones'),
      );
      expect(text.width, lessThanOrEqualTo(430));
    });
  });

  group('framing', () {
    testWidgets('unframed, it draws no card of its own', (tester) async {
      await pumpPanel(tester, sector: sector(), framed: false);
      expect(find.byType(PanelCard), findsNothing);
      expect(find.textContaining('Aboard:'), findsOneWidget,
          reason: 'the positive subject, so an absent PanelCard means "not '
              'framed" rather than "failed to build"');
    });

    testWidgets('framed, it titles itself "Deploy Drones"', (tester) async {
      await pumpPanel(tester, sector: sector(), framed: true);
      expect(find.byType(PanelCard), findsOneWidget);
      expect(find.text('Deploy Drones'), findsOneWidget,
          reason: 'the title is what a pilot reads in the contents list, and '
              '"Drone Screen" named the *concept* rather than the action');
    });

    testWidgets('every control still works framed', (tester) async {
      // A fold-in is a mechanical change, and mechanical changes are exactly
      // when a control silently stops being reachable.
      await pumpPanel(
        tester,
        sector: sector(),
        framed: true,
      );

      await tester.enterText(
          find.byKey(const Key('deploy-drone-count')), '900');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(deployments, [900]);
    });

    testWidgets('with no handlers every control is disabled', (tester) async {
      await pumpPanel(
        tester,
        sector: sector(deployed: 1000, owner: FactionClass.trader),
        withHandlers: false,
      );

      expect(countField(tester).enabled, isFalse);
      expect(
        tester
            .widget<Slider>(find.byKey(const Key('deploy-drone-slider')))
            .onChanged,
        isNull,
      );
    });
  });
}
