import 'package:cosmic_trader/data/models/faction.dart';
import 'package:cosmic_trader/data/models/game_settings.dart';
import 'package:cosmic_trader/data/models/sector.dart';
import 'package:cosmic_trader/services/npc_ai/npc_ai_service.dart';
import 'package:flutter_test/flutter_test.dart';

/// The toll rule: **five credits per ten drones**, so half a credit each.
///
/// This is pure arithmetic on the model, so it is tested here rather than through
/// the UI — and it is tested on the *figures the design was specified in* rather
/// than on the rate constant, because a guard written as
/// `expect(toll, drones ~/ 2)` re-derives the implementation and would pass if the
/// rate were retuned in both places at once. The numbers below are the ones the
/// rule was given as examples, transcribed once.
void main() {
  Sector screen({
    required int drones,
    DroneStance stance = DroneStance.toll,
    FactionClass? owner = FactionClass.pirate,
  }) =>
      Sector(
        id: 1,
        name: 'Kronos Reach',
        x: 1,
        y: 1,
        warpRoutes: const [2],
        sectorDrones: drones,
        sectorDroneOwner: owner,
        droneStance: stance,
      );

  test('the rate is five credits per ten drones', () {
    expect(Sector.tollCreditsPerDrone, 0.5);
    // **Stated as a rate and as a ratio of the two constants**, because the
    // integer pair is what the calculation actually uses and a reader checking the
    // arithmetic needs to see both halves agree.
    expect(Sector.creditsPerTollDrone / Sector.dronesPerTollCharge, 0.5);
  });

  test('the worked examples from the rule', () {
    expect(screen(drones: 100).droneTollCredits, 50);
    expect(screen(drones: 1000).droneTollCredits, 500);
    expect(screen(drones: 10000).droneTollCredits, 5000);
  });

  test('it is exact at every drone count, not rounded per drone', () {
    // Half a credit is exact in binary floating point, so a single rounding at the
    // total is enough -- and rounding *per drone* is the trap the Resources card
    // already hit with its sub-unit production remainder.
    for (final drones in [1, 2, 3, 7, 99, 101, 1234, 9999, 75000]) {
      final toll = screen(drones: drones).droneTollCredits;
      expect(toll, (drones * 0.5).round(),
          reason: 'the toll on $drones drones');

      // **Exact for an even count, at most one credit off for an odd one.**
      // Credits are integers and half a credit is not, so an odd drone count has
      // to round somewhere; `.round()` takes it up, never down, which means a
      // pilot is never undercharged by rounding in their own favour's disfavour.
      // The exactness claim is about the *rate* being a power of two -- so the
      // error cannot accumulate across a screen of ten thousand, which is the
      // Resources card's sub-unit-remainder trap again.
      final exact = drones * 0.5;
      expect((toll - exact).abs(), lessThanOrEqualTo(0.5),
          reason: 'the rounding error on $drones drones is never more than a '
              'single credit');
      if (drones.isEven) {
        expect(toll, exact,
            reason: '$drones drones is a whole number of credits');
      }
    }
  });

  test('the toll is proportional -- no bracket, no minimum', () {
    // **A flat per-drone rate is the point**: the figure on the dialog is the
    // figure the payer is quoted, with nothing to look up. Doubling the screen
    // must double the toll.
    for (final drones in [50, 500, 5000]) {
      final single = screen(drones: drones).droneTollCredits;
      final doubled = screen(drones: drones * 2).droneTollCredits;
      expect(doubled, single * 2, reason: 'at $drones drones');
    }
  });

  test('no screen means no toll -- not a free one', () {
    // An absent toll is not a toll of zero somebody is offering; it is nothing
    // to pay. This distinction matters because this is the number a transwarp
    // cost will be built on: quoting for open space would be inventing a price.
    expect(screen(drones: 0).droneTollCredits, 0);
  });

  test('drones with no owner are not a screen, so not a toll', () {
    // The phantom-threat case `hasDroneScreen` exists to reject. A toll quoted
    // for ownerless drones would be a price for a garrison that does not exist.
    final orphaned = screen(drones: 10000, owner: null);
    expect(orphaned.hasDroneScreen, isFalse, reason: 'precondition');
    expect(orphaned.droneTollCredits, 0);
  });

  test('only a toll stance charges anything', () {
    expect(
        screen(drones: 1000, stance: DroneStance.toll).droneTollCredits, 500);
    // A defensive screen lets nobody through at all, so quoting a price would be
    // quoting for something not on offer.
    expect(screen(drones: 1000, stance: DroneStance.defensive).droneTollCredits,
        0);
    expect(screen(drones: 1000, stance: DroneStance.offensive).droneTollCredits,
        0);
  });

  group('the removed `none` stance migrates forward', () {
    /// **A removed enum value is a save-format change, and it is the one kind of
    /// change that nothing complains about.** No call site fails to compile; the
    /// `firstWhere` silently falls through to its `orElse` and every pre-existing
    /// screen quietly becomes something else. The only question worth a test is
    /// whether it becomes the *right* something else.
    Sector fromSave(Object? stance) => Sector.fromJson({
          'id': 1,
          'name': 'Kronos Reach',
          'x': 1.0,
          'y': 1.0,
          'warpRoutes': <int>[],
          'sectorDrones': 4000,
          'sectorDroneOwner': 'pirate',
          'droneStance': stance,
        });

    test('a save written with `none` reads as a toll', () {
      // **`none` meant two things at once**: "no screen" and "drones told to hold
      // fire". The second half is precisely a toll screen under a name nobody
      // could say out loud, so reading it as `toll` is a *translation* of the old
      // meaning rather than a coercion of a corrupt value -- and every drone count
      // round-trips unchanged, which is the part a player would actually notice.
      final loaded = fromSave('none');
      expect(loaded.droneStance, DroneStance.toll);
      expect(loaded.sectorDrones, 4000);
      expect(loaded.hasDroneScreen, isTrue);
      expect(loaded.droneTollCredits, 2000);
    });

    test('an unrecognised stance degrades to a toll, not to offensive', () {
      // **The direction matters more than the value.** An unknown engagement rule
      // must never silently become an *offensive* one, because that turns a
      // pilot's own drones loose on anyone who warps in.
      for (final name in ['nonsense', 'DEFENSIVE', '', 'hold_fire']) {
        expect(fromSave(name).droneStance, DroneStance.toll,
            reason: 'the saved stance "$name"');
      }
    });

    test('a known stance round-trips unchanged', () {
      for (final stance in DroneStance.values) {
        final reloaded =
            Sector.fromJson(screen(drones: 1000, stance: stance).toJson());
        expect(reloaded.droneStance, stance, reason: 'the stance $stance');
      }
    });

    test('one border, two readers', () {
      // **The AI's safe zone and the player's safe zone are one rule**, and they
      // were two typed constants that agreed by luck: the service default was
      // 10 while `GameSettings.defaults().fedSpaceEnd` is 9, so anything reading
      // the service before `GameShell` synced it policed one sector more than the
      // player's own deploy guard did. A mirrored constant is a second
      // implementation, and it was already wrong.
      expect(
        NpcAiService.safeZoneEnd,
        GameSettings.defaults().fedSpaceEnd,
        reason: 'the boundary is a setting, not a number somebody typed twice; '
            're-inject a literal here and this is the test that fires',
      );
    });

    test('an absent stance field reads as a toll', () {
      // A pre-drone save has no field at all, and must not read as "no screen,
      // standing down" any more.
      final loaded = Sector.fromJson({
        'id': 1,
        'name': 'Kronos Reach',
        'x': 1.0,
        'y': 1.0,
        'warpRoutes': <int>[],
        'sectorDrones': 0,
      });
      expect(loaded.droneStance, DroneStance.toll);
    });
  });
}
