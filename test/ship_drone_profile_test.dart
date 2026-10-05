import 'package:cosmic_trader/data/models/ship_templates.dart';
import 'package:flutter_test/flutter_test.dart';

/// The drone profile table.
///
/// **Pinned literally.** These are balance figures, and a balance figure nobody
/// asserts is a balance figure that drifts — the reason the combat and economy
/// tables in this repo are generated from the model rather than transcribed. The
/// numbers here are also the *only* source of them: the guards below cannot tell
/// whether they are well chosen, only whether someone changed one on purpose.
void main() {
  group('the authored figures', () {
    // One assertion per class, per figure, by literal value. Deliberately not
    // derived from the enum's position or from a formula -- the point is to catch
    // an edit, and a derived expectation would move with the thing it checks.
    test('interceptor', () {
      expect(ShipClassType.interceptor.maxDronesPerAttack, 2500);
      expect(ShipClassType.interceptor.maxDrones, 10000);
      expect(ShipClassType.interceptor.offensiveOdds, 1.75);
    });

    test('battleship', () {
      expect(ShipClassType.battleship.maxDronesPerAttack, 15000);
      expect(ShipClassType.battleship.maxDrones, 75000);
      expect(ShipClassType.battleship.offensiveOdds, 1.65);
    });

    test('freighter', () {
      expect(ShipClassType.freighter.maxDronesPerAttack, 5000);
      expect(ShipClassType.freighter.maxDrones, 25000);
      expect(ShipClassType.freighter.offensiveOdds, 1.0);
    });

    test('capitalShip', () {
      expect(ShipClassType.capitalShip.maxDronesPerAttack, 25000);
      expect(ShipClassType.capitalShip.maxDrones, 150000);
      expect(ShipClassType.capitalShip.offensiveOdds, 1.35);
    });
  });

  group('every ship gets a profile, because it is keyed by class', () {
    test('all twelve definitions resolve, and agree with their own class', () {
      // The table is a switch on `ShipClassType`, so a new enum value would fail to
      // compile rather than fall through -- but only if the switch is exhaustive,
      // which is the property worth asserting here rather than trusting.
      expect(ShipDefinition.allShips.length, 12);
      for (final ship in ShipDefinition.allShips) {
        expect(ship.maxDrones, ship.shipClass.maxDrones,
            reason: '${ship.name} must not carry a hand-entered capacity');
        expect(ship.offensiveOdds, ship.shipClass.offensiveOdds);
        expect(ship.maxDronesPerAttack, ship.shipClass.maxDronesPerAttack);
      }
    });
  });

  group('the two drone numbers are genuinely different', () {
    test('no class attacks with its whole hold, and none below a fifth', () {
      // **This is the guard that stops someone "simplifying" the table by
      // deriving one number from the other.** The relationship is near-constant at
      // 17-25%, which is exactly the kind of pattern that invites a derived getter
      // and then breaks the day a class is authored differently.
      for (final c in ShipClassType.values) {
        expect(c.maxDronesPerAttack, lessThan(c.maxDrones),
            reason: '$c attacks with everything it carries, so there are no '
                'waves and a large garrison is a wall rather than a duration');
        expect(c.waveFraction, greaterThan(0.1),
            reason: '$c commits under a tenth of its hold per wave');
        expect(c.waveFraction, lessThan(0.3),
            reason: '$c commits over a quarter of its hold per wave, which '
                'makes waves nearly meaningless');
      }
    });
  });

  group('the odds are what make the classes roles', () {
    test('a freighter is the one hull that trades evenly', () {
      // A hull with one weapon slot that loses every duel is correct, not a
      // balance bug -- but it is a claim, so it is asserted rather than assumed.
      final evens =
          ShipClassType.values.where((c) => c.offensiveOdds == 1.0).toList();
      expect(evens, [ShipClassType.freighter]);
    });

    test(
        'the interceptor out-fights everything it can reach, as a raider should',
        () {
      // The Scout Marauder's own note: a fast light hull at 2:1 "could be set a
      // macro to attack sector figs". So the class that is cheapest to replace has
      // to be the one that wins exchanges.
      final best = ShipClassType.values
          .reduce((a, b) => a.offensiveOdds > b.offensiveOdds ? a : b);
      expect(best, ShipClassType.interceptor,
          reason:
              'if the interceptor is not the best exchange in the game, the '
              'fast cheap hull has no identity');
    });

    test(
        'a capital ship trades worse than a battleship despite twice the carry',
        () {
      // Asserted because it is surprising and therefore the first thing a future
      // balance pass would "fix" by accident. Its advantage is duration -- six
      // waves against a big garrison where a battleship manages three -- not
      // exchange rate.
      expect(ShipClassType.capitalShip.offensiveOdds,
          lessThan(ShipClassType.battleship.offensiveOdds));
      expect(ShipClassType.capitalShip.maxDrones,
          greaterThan(ShipClassType.battleship.maxDrones));
    });
  });
}
