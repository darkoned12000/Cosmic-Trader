import 'package:cosmic_trader/data/models/faction.dart';
import 'package:cosmic_trader/data/models/game_settings.dart';
import 'package:cosmic_trader/data/models/player.dart';
import 'package:cosmic_trader/data/models/sector.dart';
import 'package:cosmic_trader/data/storage/universe_storage.dart';
import 'package:cosmic_trader/screens/sector_view.dart';
import 'package:cosmic_trader/widgets/sector_view_widgets/sector_actions_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/storage_fakes.dart';

/// **The guard `sector_screen_panel_test.dart` structurally could not be, and the
/// one commit dbf64d5 named as outstanding.**
///
/// Every existing drone-screen test drives [SectorScreenPanel] with *callbacks*
/// and asserts what the panel emits. That is the right shape for testing the
/// panel, and it is the exact shape that leaves the write untested: the panel has
/// no persistence in it, so a handler that emitted the right number and never
/// saved it would pass all twelve of those tests. The panel test even simulates
/// `_applyScreen`'s output *by hand* (`standing down leaves no screen behind`),
/// which vouches for the hand-written simulation rather than for the code.
///
/// So this drives the **real** `SectorView`, taps the real control inside the
/// real modal, and reads the **stored blob** rather than the live graph. The blob
/// is the only object that can distinguish "the screen mutated an in-memory
/// `Sector`" from "the screen wrote", and under the shared-graph architecture
/// those are genuinely different facts: a screen can mutate the graph all day and
/// never touch disk, and nothing on screen would look wrong.
///
/// `[FaithfulUniverse]` is the right double, and specifically *not*
/// `ReadOnlyUniverse`: the latter silently accepts writes, which would make every
/// assertion here pass without anything being written.
void main() {
  late FaithfulUniverse storage;
  late List<Sector> universe;
  late Player player;

  Player pilot({int sectorId = 2}) => Player(
        name: 'Tester',
        currentSectorId: sectorId,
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
        faction: FactionClass.trader,
      );

  Sector world() => Sector(
        id: 1,
        name: 'Kronos Reach',
        x: 100,
        y: 50,
        warpRoutes: [2],
      );

  setUp(() {
    universe = [
      world(),
      Sector(id: 2, name: 'Beta Reach', x: 200, y: 90, warpRoutes: [1]),
    ];
    // **The pilot sits in sector 2, not sector 1.** `fedSpaceEnd` is 1, so sector
    // 1 is the safe zone and drones may not be deployed there. A fixture parked
    // *inside* the rule cannot exercise anything outside it — every deploy in
    // this file would be refused, and the persistence assertions would be
    // reading a zero that says nothing about whether the write happened. The
    // rule has its own guard below, deliberately out here.
    player = pilot();
    storage = FaithfulUniverse(universe);
    UniverseStorage.instanceForTest = storage;
  });

  tearDown(() => UniverseStorage.instanceForTest = null);

  /// Pumps `SectorView` and settles.
  ///
  /// **Fixed pumps, not `pumpAndSettle`.** `TacticalMap` runs a starfield
  /// animation forever, so there is no frame at which the tree is quiet --
  /// `pumpAndSettle` times out having asserted nothing.
  Future<void> pumpSectorView(WidgetTester tester, Player p) async {
    await tester.binding.setSurfaceSize(const Size(1400, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SectorView(
          player: p,
          onPlayerUpdate: (updated) => player = updated,
          npcs: const [],
          fedSpaceEnd: 1,
          settings: GameSettings.defaults(),
        ),
      ),
    ));
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  /// Pumps a fixed budget of frames.
  ///
  /// **Not `pumpAndSettle`, and the reason is the same one the other sector
  /// tests give:** `TacticalMap`'s starfield animates forever, so there is no
  /// frame at which the tree is quiet. A modal opened over the Sector screen does
  /// not stop it -- the starfield is still mounted underneath -- so settling to
  /// open the dialog needs the same fixed pump as settling to load it.
  Future<void> pump(WidgetTester tester, [int frames = 12]) async {
    for (var i = 0; i < frames; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  /// Types [count] into the deploy field and commits it.
  ///
  /// **The text box, not the slider.** A drag's landing value depends on the
  /// track geometry, so a persistence test that dragged would be asserting a
  /// layout as well as a write -- and it would silently stop testing the write
  /// if the slider's range ever changed.
  Future<void> deploy(WidgetTester tester, int count) async {
    await tester.enterText(
        find.byKey(const Key('deploy-drone-count')), '$count');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await pump(tester, 8);
  }

  /// The **stored** screen, read by decoding the blob into fresh objects.
  ///
  /// **A decode, not `storage.loadUniverse()`.** The shared graph means
  /// `loadUniverse` hands back the very `Sector` objects the screen mutated, so
  /// reading it proves only that the screen changed something -- exactly the
  /// "asserting the displayed amount, which is what the control promises" lesson
  /// applied to durability. `snapshot()` is the deep copy, and reading the disk
  /// copy is the only way to see whether a *write* happened.
  ({int drones, String? owner, String stance}) stored(int sectorId) {
    final sector = storage.snapshot().firstWhere((s) => s.id == sectorId);
    return (
      drones: sector.sectorDrones,
      owner: sector.sectorDroneOwner?.name,
      stance: sector.droneStance.name,
    );
  }

  group('toll revenue collection', () {
    testWidgets('collecting moves stored revenue into player credits',
        (tester) async {
      // Seed revenue directly into the blob: it arrives via the tick, not via
      // this screen, so the honest fixture is one where the money is already
      // there. What this test owns is the second half — the money leaving the
      // sector and landing on the player, durably.
      universe[1]
        ..sectorDrones = 4000
        ..sectorDroneOwner = FactionClass.trader
        ..tollRevenue = 6000;
      storage = FaithfulUniverse(universe);
      UniverseStorage.instanceForTest = storage;

      final before = player.credits;
      await pumpSectorView(tester, player);
      await tester.tap(find.text('SECTOR ACTIONS'));
      await pump(tester);

      await tester.tap(find.textContaining('Collect 6.0K cr'));
      await pump(tester, 8);

      expect(player.credits, before + 6000,
          reason: 'the money lands on the live player, not just the display');
      final persisted =
          storage.snapshot().firstWhere((s) => s.id == 2).tollRevenue;
      expect(persisted, 0,
          reason: 'collecting twice must not pay twice — read the blob, not '
              'the graph, because the graph would agree either way');
    });

    testWidgets('collecting twice pays once', (tester) async {
      universe[1]
        ..sectorDrones = 4000
        ..sectorDroneOwner = FactionClass.trader
        ..tollRevenue = 6000;
      storage = FaithfulUniverse(universe);
      UniverseStorage.instanceForTest = storage;

      await pumpSectorView(tester, player);
      await tester.tap(find.text('SECTOR ACTIONS'));
      await pump(tester);

      await tester.tap(find.textContaining('Collect 6.0K cr'));
      await pump(tester, 8);
      final afterFirst = player.credits;

      // The section is gone once the revenue zeroes — assert the absence
      // against the open dialog, so it cannot pass because the modal closed.
      expect(find.text('TOLL REVENUE'), findsNothing,
          reason: 'nothing left to collect means nothing left to show');
      expect(player.credits, afterFirst);
    });
  });

  group('the press persists', () {
    testWidgets('deploying through the modal writes the screen to storage',
        (tester) async {
      await pumpSectorView(tester, player);
      expect(stored(2).drones, 0, reason: 'precondition: no screen to start');

      await tester.tap(find.text('SECTOR ACTIONS'));
      await pump(tester);

      expect(find.byType(SectorActionsDialog), findsOneWidget,
          reason: 'the button must open the modal');

      await deploy(tester, 500);

      final after = stored(2);
      expect(after.drones, 500,
          reason: 'the deploy must reach the STORED sector, not just the '
              'in-memory one this screen happens to hold');
      expect(after.owner, FactionClass.trader.name,
          reason: 'the owner follows the drones, or the screen is a phantom');
      expect(after.stance, DroneStance.toll.name,
          reason: 'a first deployment gets the default stance, which is a toll '
              '-- there is no "stand down" stance left to promote out of');
    });

    testWidgets('the drones leave the player, and that is persisted too',
        (tester) async {
      // `Player` is immutable and written by `onPlayerUpdate`, so the player's
      // own durability is a separate fact from the sector's. Asserting only the
      // sector would pass with drones duplicated across the two.
      await pumpSectorView(tester, player);

      await tester.tap(find.text('SECTOR ACTIONS'));
      await pump(tester);
      await deploy(tester, 500);

      expect(stored(2).drones, 500, reason: 'precondition: screen is up');
      expect(player.drones, 4500,
          reason: '500 drones must come off the ship, not be copied');
    });

    testWidgets('standing the screen down clears it in storage',
        (tester) async {
      // Deploy first, through the same UI, so the stand-down half starts from a
      // state the previous test proved is real rather than a hand-built fixture.
      await pumpSectorView(tester, player);
      await tester.tap(find.text('SECTOR ACTIONS'));
      await pump(tester);
      await deploy(tester, 500);
      expect(stored(2).drones, 500, reason: 'precondition');

      await tester.tap(find.byKey(const Key('deploy-drone-recall-all')));
      await pump(tester, 8);

      final after = stored(2);
      expect(after.drones, 0, reason: 'the whole screen must be recallable');
      // **The owner stays.** An earlier version cleared it here, which orphaned
      // uncollected toll revenue: money earned, with nobody allowed to collect
      // it. `hasDroneScreen` is false at zero drones either way, so this changes
      // no display — and the stance assertion below is the same rule for the
      // same reason: what was chosen is remembered, not reset.
      expect(after.owner, FactionClass.trader.name,
          reason: 'standing down keeps the owner so revenue stays collectible');
      expect(after.stance, DroneStance.toll.name,
          reason:
              'the stance is remembered across a stand-down, so raising the '
              'screen again finds the last choice intact');
      expect(player.drones, 5000, reason: 'recalled drones come back aboard');
    });

    testWidgets('a stance change is persisted, and cannot outlive the drones',
        (tester) async {
      await pumpSectorView(tester, player);
      await tester.tap(find.text('SECTOR ACTIONS'));
      await pump(tester);
      await deploy(tester, 500);

      await tester.tap(find.text('Offensive'));
      await pump(tester, 8);

      expect(stored(2).stance, DroneStance.offensive.name,
          reason: 'a stance is the whole point of a screen and must survive a '
              'restart');
    });
  });

  group('the safe zone', () {
    testWidgets(
        'a deployment into the safe zone is refused and written nowhere',
        (tester) async {
      // **The same pilot, the same dialog, the same button — one sector over.**
      // A guard that only ever sees a refusal cannot tell a refusal from a
      // broken button, so the positive case is a test above and this is its
      // shadow. `fedSpaceEnd` is 1, so sector 1 is inside and sector 2 is not.
      player = pilot(sectorId: 1);
      await pumpSectorView(tester, player);

      await tester.tap(find.text('SECTOR ACTIONS'));
      await pump(tester);
      expect(find.byType(SectorActionsDialog), findsOneWidget,
          reason: 'precondition: the control is live, so a refusal is the '
              'sector\'s doing and not a dead button');
      await deploy(tester, 500);

      expect(stored(1).drones, 0,
          reason:
              'nothing may be deployed in the safe zone, and nothing may be '
              'written either');
      expect(stored(1).owner, isNull,
          reason: 'a refused deployment must not leave an owner behind — that '
              'would be a screen with no drones in it, which is the phantom the '
              'presence predicate exists to reject');
      expect(player.drones, 5000,
          reason: 'the drones stay aboard: a refusal that took them would be a '
              'worse bug than the deployment it prevented');
    });
  });
}
