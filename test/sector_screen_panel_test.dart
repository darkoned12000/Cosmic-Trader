import 'package:cosmic_trader/data/models/faction.dart';
import 'package:cosmic_trader/data/models/player.dart';
import 'package:cosmic_trader/data/models/sector.dart';
import 'package:cosmic_trader/widgets/sector_view_widgets/sector_screen_panel.dart';
import 'package:cosmic_trader/widgets/shared/panel_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// The drone screen deployment control.
///
/// Two things here are guards against dishonesty rather than against crashes:
/// the disabled states, and the note that says the screen is not in combat yet.
/// Both were earned. The Attack button shipped three times as a live control that
/// logged an attack and did nothing, and a panel that quietly dropped its caveat
/// once combat landed half-way would be the same defect wearing better manners.
void main() {
  Player pilot(
          {int drones = 1000, FactionClass faction = FactionClass.trader}) =>
      Player(
        name: 'Tester',
        currentSectorId: 7,
        hull: 100,
        maxHull: 100,
        shields: 50,
        maxShields: 50,
        cargoUsed: 0,
        maxCargo: 10,
        cargoSize: 10,
        credits: 0,
        researchPoints: 0,
        drones: drones,
        maxDrones: 20000,
      );

  Sector sector({
    int deployed = 0,
    FactionClass? owner,
    DroneStance stance = DroneStance.none,
  }) =>
      Sector(
        id: 7,
        name: 'Kronos Reach',
        x: 0,
        y: 0,
        warpRoutes: const [],
      )
        ..sectorDrones = deployed
        ..sectorDroneOwner = owner
        ..droneStance = stance;

  Future<void> pump(
    WidgetTester tester, {
    required Sector sector,
    required Player player,
    ValueChanged<int>? onDeploy,
    ValueChanged<int>? onRecall,
    ValueChanged<DroneStance>? onStance,
    bool framed = false,
  }) async {
    tester.view.physicalSize = const Size(1000, 2000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData.dark(useMaterial3: true),
      home: Scaffold(
        body: SingleChildScrollView(
          child: SectorScreenPanel(
            sector: sector,
            player: player,
            onDeploy: onDeploy,
            onRecall: onRecall,
            onStanceChange: onStance,
            framed: framed,
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  group('the control that sets a screen', () {
    testWidgets('plus leaves drones and minus recalls them, reporting sizes',
        (tester) async {
      final deployed = <int>[];
      final recalled = <int>[];
      final s = sector();
      final p = pilot(drones: 1000);

      await pump(tester,
          sector: s, player: p, onDeploy: deployed.add, onRecall: recalled.add);

      final step = SectorScreenPanel.step(available: 1000);
      expect(step, greaterThan(0), reason: 'precondition: a usable step');

      await tester.tap(find.byIcon(Icons.add));
      await tester.pumpAndSettle();
      expect(deployed, [step],
          reason: 'reports a SIZE, not a delta, so the screen owns the bounds');

      await tester.tap(find.byIcon(Icons.remove));
      await tester.pumpAndSettle();
      expect(recalled, isEmpty,
          reason: 'nothing is deployed yet, so minus must be dead -- and a tap '
              'on a disabled button does nothing, so this cannot tell a dead '
              'button from a clamped no-op');
    });

    testWidgets('both buttons read as live only when they would do something',
        (tester) async {
      // **Read the control, not the outcome.** Every assertion here is on
      // `onPressed`, because a tap on a disabled button silently does nothing and
      // "the count did not change" is satisfied by a live control quietly clamping.
      await pump(tester,
          sector: sector(deployed: 0, owner: FactionClass.trader),
          player: pilot(drones: 0),
          onDeploy: (_) {},
          onRecall: (_) {});

      IconButton button(IconData icon) =>
          tester.widget<IconButton>(find.widgetWithIcon(IconButton, icon));

      expect(button(Icons.add).onPressed, isNull,
          reason: 'no drones aboard to leave here');
      expect(button(Icons.remove).onPressed, isNull,
          reason: 'nothing deployed to recall');
      expect(button(Icons.add).tooltip, isNotNull,
          reason: 'and each says which, since the playtest report for these '
              'controls was "nothing happens"');

      // Now with something aboard and something deployed: both live.
      await pump(tester,
          sector: sector(deployed: 500, owner: FactionClass.trader),
          player: pilot(drones: 500),
          onDeploy: (_) {},
          onRecall: (_) {});
      expect(button(Icons.add).onPressed, isNotNull);
      expect(button(Icons.remove).onPressed, isNotNull);
    });

    testWidgets('the step scales, so a large screen is reachable',
        (tester) async {
      expect(SectorScreenPanel.step(available: 8), 1,
          reason: 'never zero, or the buttons are dead on a small escort');
      expect(SectorScreenPanel.step(available: 75000), 7500);
      expect(75000 ~/ SectorScreenPanel.step(available: 75000), 10,
          reason: 'ten taps commits everything, whatever the size');
    });
  });

  group('someone else\'s screen', () {
    testWidgets('is read-only, and says whose it is', (tester) async {
      // Asserted by **absence with the positive subject present**, so it cannot
      // pass because the panel failed to build.
      await pump(tester,
          sector: sector(
              deployed: 4000,
              owner: FactionClass.pirate,
              stance: DroneStance.offensive),
          player: pilot(drones: 1000),
          onDeploy: (_) {},
          onRecall: (_) {},
          onStance: (_) {});

      expect(find.textContaining('4.0K'), findsOneWidget,
          reason: 'the count has to be visible to anyone deciding to enter');
      expect(find.textContaining('Pirate'), findsOneWidget);
      expect(find.byIcon(Icons.add), findsNothing,
          reason: 'no topping up a rival screen');
      expect(find.byIcon(Icons.remove), findsNothing);
      expect(find.byType(SegmentedButton<DroneStance>), findsNothing,
          reason: 'and no changing its stance');
    });
  });

  group('it lives inside Sector Contents, not beside it', () {
    testWidgets('unframed, it draws no card of its own', (tester) async {
      // **Nested bordered cards read as two separate sections**, which is the
      // exact thing this block was folded into Sector Contents to avoid. The
      // positive subject is present, so an absent PanelCard means "not framed"
      // rather than "failed to build".
      await pump(tester, sector: sector(), player: pilot());
      expect(find.textContaining('Aboard:'), findsOneWidget);
      expect(find.byType(PanelCard), findsNothing);

      // And the standalone form still frames itself, for any other caller.
      await pump(tester, sector: sector(), player: pilot(), framed: true);
      expect(find.byType(PanelCard), findsOneWidget);
    });

    testWidgets('every control still works unframed', (tester) async {
      // A fold-in is a mechanical change and mechanical changes are exactly when
      // a control silently stops being reachable. So the same press, on the
      // embedded form.
      final deployed = <int>[];
      await pump(tester,
          sector: sector(),
          player: pilot(drones: 1000),
          onDeploy: deployed.add);
      await tester.tap(find.byIcon(Icons.add));
      await tester.pumpAndSettle();
      expect(deployed, [SectorScreenPanel.step(available: 1000)]);
    });
  });

  group('the honesty note', () {
    testWidgets('says the screen is not in combat yet', (tester) async {
      // **The guard against the Attack button's defect.** Deploying takes drones
      // off your ship and currently buys nothing else; if that caveat is dropped
      // the panel is lying, and a comment cannot answer for it -- only the text a
      // pilot reads can.
      await pump(tester, sector: sector(), player: pilot(), onDeploy: (_) {});

      expect(find.textContaining('not in combat yet'), findsOneWidget,
          reason: 'the panel must state on its face that it does nothing yet');
      expect(find.textContaining('costs'), findsOneWidget,
          reason: 'and that the cost is real');
    });

    testWidgets('the note stays even once drones are deployed', (tester) async {
      // The tempting edit is to drop the caveat the moment combat lands
      // *partially*. It has to be removed deliberately, in the change that makes
      // it untrue -- not by whoever wires up the card and assumes the note is now
      // redundant.
      await pump(tester,
          sector: sector(
              deployed: 3000,
              owner: FactionClass.trader,
              stance: DroneStance.defensive),
          player: pilot(),
          onDeploy: (_) {});
      expect(find.textContaining('not in combat yet'), findsOneWidget);
    });
  });

  group('the stance control', () {
    testWidgets('offers the three stances and reports the chosen one',
        (tester) async {
      final chosen = <DroneStance>[];
      await pump(tester,
          sector: sector(
              deployed: 1000,
              owner: FactionClass.trader,
              stance: DroneStance.defensive),
          player: pilot(),
          onStance: chosen.add);

      expect(find.text('Defensive'), findsOneWidget);
      expect(find.text('Offensive'), findsOneWidget);
      expect(find.text('Stand down'), findsOneWidget);

      await tester.tap(find.text('Offensive'));
      await tester.pumpAndSettle();
      expect(chosen, [DroneStance.offensive]);
    });

    testWidgets('is hidden with nothing deployed', (tester) async {
      // A stance on an empty screen is a claim about a threat that is not there,
      // so the control does not appear at all rather than appearing inert.
      await pump(tester, sector: sector(), player: pilot(), onStance: (_) {});
      expect(find.byType(SegmentedButton<DroneStance>), findsNothing);
    });
  });

  group('the panel cannot describe a threat that is not there', () {
    // The invariant the screen writes. Asserted on the model, because it is a
    // property of the data rather than of any one control.
    test('a screen needs both drones and an owner', () {
      expect(sector(deployed: 0, owner: FactionClass.trader).hasDroneScreen,
          isFalse,
          reason: 'an owner with no drones is not a screen');
      expect(sector(deployed: 5, owner: null).hasDroneScreen, isFalse,
          reason: 'drones nobody owns is not a screen either');
      expect(sector(deployed: 5, owner: FactionClass.trader).hasDroneScreen,
          isTrue);
    });

    test('standing down leaves no screen behind', () {
      final s = sector(deployed: 100, owner: FactionClass.trader);
      // What `_applyScreen` writes when the last drone is recalled.
      s.sectorDrones = 0;
      s.sectorDroneOwner = null;
      s.droneStance = DroneStance.none;
      expect(s.hasDroneScreen, isFalse);
      expect(s.droneStance, DroneStance.none,
          reason: 'a stance left on an empty screen is a lie about a threat');
    });
  });
}
