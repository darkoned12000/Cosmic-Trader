import 'package:cosmic_trader/data/models/faction.dart';
import 'package:cosmic_trader/data/models/planet.dart';
import 'package:flutter_test/flutter_test.dart';

/// Citadel tier 2: the **Combat Computer** — a drone garrison.
///
/// The garrison is carved out of [Planet.storedDrones] rather than granted on top
/// of it, and that is the whole design: the drones you leave behind are the
/// drones you cannot take with you. So the allocation has an immediate cost even
/// though nothing attacks a world yet, which is what makes this tier buildable
/// before invasion combat exists rather than a control that does nothing.
void main() {
  Planet world({
    int level = 2,
    int stored = 1000,
    bool destroyed = false,
  }) =>
      Planet(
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
        storedMinerals: 1000,
        storedOrganics: 1000,
        storedIndustrial: 1000,
        storedDrones: stored,
        hull: 1000,
        maxHull: 1000,
        isDestroyed: destroyed,
      );

  group('the tier gates the garrison', () {
    test('a level-1 world cannot hold one', () {
      // The source tables are explicit that level 1 is "defenseless... can be taken
      // by anyone who lands", so this is where that stops being only prose.
      final p = world(level: 1);
      expect(p.canGarrison, isFalse);
      expect(p.assignGarrison(500), 0,
          reason: 'the tier is the gate, not a label on a live control');
      expect(p.garrisonDrones, 0);
    });

    test('tier 2 and above can', () {
      expect(world(level: 2).canGarrison, isTrue);
      expect(world(level: 7).canGarrison, isTrue,
          reason: 'the gate is a floor, not a single level');
      expect(Planet.combatComputerLevel, 2,
          reason:
              'and the floor is the Combat Computer, not an arbitrary tier');
    });

    test('a world below the tier fields none, however it got there', () {
      // Not a mutation path but a *state a save can arrive in*: an old file, an
      // edited one, or a future demotion. So this is driven through `fromJson`,
      // and it is why the rule lives in `activeGarrison` rather than in
      // `assignGarrison` -- a rule enforced only on the paths that can reach it
      // is not a rule.
      final saved = world(level: 2)..assignGarrison(400);
      final demoted = Planet.fromJson({...saved.toJson(), 'level': 1});

      expect(demoted.garrisonDrones, 400, reason: 'the save still says so');
      expect(demoted.activeGarrison, 0,
          reason: 'but the world cannot field it');
      expect(demoted.availableDrones, 1000,
          reason:
              'the drones are still on the world -- they must become loadable '
              'again rather than vanish');
      expect(demoted.storedDrones, 1000, reason: 'and the stock is untouched');
    });
  });

  group('the garrison is carved out of the stock', () {
    test('it costs the player the ability to load those drones', () {
      // **This is the load-bearing property.** A garrison that could be loaded
      // anyway would be a number on a card rather than a decision.
      final p = world();
      expect(p.availableDrones, 1000);

      p.assignGarrison(600);
      expect(p.garrisonDrones, 600);
      expect(p.availableDrones, 400);
      expect(p.storedFor('drones'), 400,
          reason: 'every caller already reads `storedFor`, so this is what the '
              'transfer rows and the Load clamp see');
    });

    test('and the player can take them back', () {
      final p = world()..assignGarrison(600);
      p.assignGarrison(0);
      expect(p.availableDrones, 1000);
    });

    test('it cannot exceed what the world actually has', () {
      final p = world(stored: 250);
      expect(p.assignGarrison(9999), 250);
      expect(p.availableDrones, 0);
      // Never negative, whatever nonsense is asked for.
      p.assignGarrison(0);
      expect(p.availableDrones, 250);
    });

    test('a garrison larger than the stock cannot go negative', () {
      // The store can be *reduced* under a garrison by a detonation, a raid, or a
      // load that raced the assignment. Clamped at the read so the figure on the
      // card is never a negative number.
      final p = world(stored: 100)..assignGarrison(100);
      p.storedDrones = 40;
      expect(p.availableDrones, greaterThanOrEqualTo(0));
      expect(p.availableDrones, 0);
    });

    test('the total is unchanged by garrisoning -- it is the same drones', () {
      final p = world();
      final before = p.storedDrones;
      p.assignGarrison(500);
      expect(p.storedDrones, before,
          reason: 'a garrison is an allocation, not a production');
      expect(p.garrisonDrones + p.availableDrones, before);
    });
  });

  group('durability', () {
    test('the garrison survives a reload', () {
      // A counter that is not persisted is not a counter -- the
      // `productionRemainder` lesson, where 13 of 26 production tracks banked
      // nothing and 965 tests stayed green because each held one long-lived
      // `Planet`.
      final p = world()..assignGarrison(375);
      final reloaded = Planet.fromJson(p.toJson());
      expect(reloaded.garrisonDrones, 375);
      expect(reloaded.availableDrones, 625);
    });

    test('a legacy save with no garrison loads as none', () {
      final json = world().toJson()..remove('garrisonDrones');
      expect(Planet.fromJson(json).garrisonDrones, 0);
    });

    test('destroying the world releases the garrison', () {
      final p = world()..assignGarrison(400);
      p.destroy();
      expect(p.garrisonDrones, 0,
          reason: 'the drones were on this world, not somewhere else');
    });
  });
}
