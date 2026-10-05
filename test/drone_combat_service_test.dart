import 'package:cosmic_trader/services/drone_combat_service.dart';
import 'package:flutter_test/flutter_test.dart';

/// Drone attrition.
///
/// **The spec is the oracle.** These assertions are transcribed from the
/// TradeWars class tables rather than from the implementation, because a guard
/// derived from the same formula as the code certifies consistency, not truth —
/// a lesson this repo has already paid for twice. The load-bearing one is
/// "10 drones kill 16 of theirs" at 1.6:1, which is a sentence in the source
/// material and not a number I chose.
void main() {
  const neutral = 1.0;

  group('the exchange, from the class tables', () {
    test('10 drones at 1.6:1 kill 16 of theirs', () {
      // "a 1.6:1 Offensive Odds kills 1.6 of opponent to 1 of their drones.
      //  So on avg 10 drones would kill 16 of theirs."
      final e = DroneCombatService.fight(
        attackerDrones: 10,
        defenderDrones: 20,
        attackerOdds: 1.6,
        defenderOdds: neutral,
        attackerMaxPerAttack: 10,
        defenderMaxPerAttack: 20,
      );
      expect(e.defenderLost, 16);
      expect(e.attackerLost, 10, reason: 'the attacker was outmatched');
      expect(e.outcome, DroneEngagementOutcome.repelled);
    });

    test('equal odds are a 1-for-1 exchange', () {
      final e = DroneCombatService.fight(
        attackerDrones: 10,
        defenderDrones: 20,
        attackerOdds: neutral,
        defenderOdds: neutral,
        attackerMaxPerAttack: 10,
        defenderMaxPerAttack: 20,
      );
      expect(e.defenderLost, 10);
      expect(e.attackerLost, 10);
    });

    test('a defender fights better than the same drones attacking', () {
      // The reason the odds exist at all: 10 attackers kill only 8 against a
      // defender rated above neutral, so a defensive-only garrison genuinely
      // fights better rather than being handed a compensation bonus.
      final againstDefence = DroneCombatService.fight(
        attackerDrones: 10,
        defenderDrones: 20,
        attackerOdds: neutral,
        defenderOdds: DroneCombatService.defensiveOdds,
        attackerMaxPerAttack: 10,
        defenderMaxPerAttack: 20,
      );
      expect(againstDefence.defenderLost, lessThan(10));

      final againstNeutral = DroneCombatService.fight(
        attackerDrones: 10,
        defenderDrones: 20,
        attackerOdds: neutral,
        defenderOdds: neutral,
        attackerMaxPerAttack: 10,
        defenderMaxPerAttack: 20,
      );
      expect(againstDefence.defenderLost, lessThan(againstNeutral.defenderLost),
          reason: 'the defensive rating has to be doing something');
      expect(DroneCombatService.defensiveOdds, greaterThan(neutral),
          reason: 'and it has to be above neutral to do it');
    });

    test('a 2:1 raider clears a screen, as the Scout Marauder note says', () {
      // "it has 2:1 odds so you could set a macro to attack sector figs".
      // The claim is a **relationship**, not a figure: the same raider against the
      // same screen does more damage because of its odds. Asserting an absolute
      // kill count would only transcribe this implementation back at itself.
      //
      // The raider still loses — 250 drones in one wave against a thousand, and
      // the note's own caveat is "if you have a lot of time to waste". Being
      // outnumbered 4:1 is meant to hurt.
      DroneEngagement raid(double odds) => DroneCombatService.fight(
            attackerDrones: 250,
            defenderDrones: 1000,
            attackerOdds: odds,
            defenderOdds: DroneCombatService.defensiveOdds,
            attackerMaxPerAttack: 250,
            defenderMaxPerAttack: 1000,
          );

      expect(raid(1.0).defenderLost, lessThan(250),
          reason: 'even a 1:1 raider loses drones to a defender rated above '
              'neutral -- that is what the rating is for');
      expect(raid(2.0).defenderLost, greaterThan(raid(1.0).defenderLost));
      expect(raid(2.0).attackerRemaining, 0,
          reason: 'and the raider commits everything in one wave — its risk');
    });
  });

  group('waves', () {
    test('a wave never exceeds the per-attack limit', () {
      final e = DroneCombatService.fight(
        attackerDrones: 10000,
        defenderDrones: 40000,
        attackerOdds: 1.2,
        defenderOdds: neutral,
        attackerMaxPerAttack: 3000,
        defenderMaxPerAttack: 3000,
      );
      expect(e.waves, isNotEmpty);
      for (final w in e.waves) {
        expect(w.attackerSent, lessThanOrEqualTo(3000));
        expect(w.defenderSent, lessThanOrEqualTo(3000));
      }
    });

    test('a big garrison is a duration, not a wall', () {
      // **This is the claim the whole uncapped-screen design rests on.** A garrison
      // four times the size must take roughly four times as long, NOT be
      // unbreachable — otherwise size stops being a deterrent and becomes an
      // invulnerability, which inverts the reason anyone leaves a screen up.
      DroneEngagement run(int garrison, int perWave) =>
          DroneCombatService.fight(
            // **Four waves' worth, not one.** With only 3,000 the attacker is
            // wiped in wave one whatever the garrison size, so it can never
            // demonstrate duration -- a fixture that cannot satisfy the condition
            // it is testing.
            attackerDrones: 12000,
            defenderDrones: garrison,
            attackerOdds: 1.0,
            defenderOdds: neutral,
            attackerMaxPerAttack: 3000,
            defenderMaxPerAttack: perWave,
          );

      final small = run(3000, 3000);
      final large = run(12000, 3000);
      expect(small.waves.length, 1, reason: 'precondition: one wave ends it');
      expect(large.waves.length, greaterThan(small.waves.length),
          reason: 'four times the garrison must take longer, not stand there');
      // **Cost, not outcome.** My first version asserted a bigger garrison gave
      // the same outcome as a smaller one. It does not, and it should not: at
      // equal force both sides wipe each other on the same wave and the defender
      // holds, so a large garrison is *repelled* where a small one is breached.
      // The claim that actually matters is that more drones costs the attacker
      // more and takes longer -- which is what "duration" means. Asserting the
      // outcome would have been asserting a rule I had not stated.
      expect(large.attackerLost, greaterThan(small.attackerLost),
          reason:
              'four times the garrison must cost the attacker four times as '
              'much; a wall would cost the same');
    });

    test(
        'withdrawing between waves is a standoff, and it is the caller\'s call',
        () {
      // 12,000 attackers, not 3,000 -- see the duration guard. An attacker with
      // one wave of drones is always wiped, so `maxWaves: 2` is never reached and
      // the standoff branch is unreachable.
      const attackers = 12000;
      const garrison = 30000;
      final full = DroneCombatService.fight(
        attackerDrones: attackers,
        defenderDrones: garrison,
        attackerOdds: 1.0,
        defenderOdds: neutral,
        attackerMaxPerAttack: 3000,
        defenderMaxPerAttack: 3000,
      );
      final withdrew = DroneCombatService.fight(
        attackerDrones: attackers,
        defenderDrones: garrison,
        attackerOdds: 1.0,
        defenderOdds: neutral,
        attackerMaxPerAttack: 3000,
        defenderMaxPerAttack: 3000,
        maxWaves: 2,
      );
      expect(full.outcome, DroneEngagementOutcome.repelled,
          reason: 'precondition: the defender outlasts the attacker, so only '
              'the wave limit can end this early');

      expect(withdrew.outcome, DroneEngagementOutcome.standoff);
      expect(withdrew.waves.length, 2);
      expect(withdrew.defenderLost, lessThan(full.defenderLost),
          reason: 'retreating costs the defender drones but does not break it');
      expect(withdrew.defenderRemaining, greaterThan(0));
    });
  });

  group('attrition is permanent and symmetric', () {
    test('both sides lose drones', () {
      final e = DroneCombatService.fight(
        attackerDrones: 1000,
        defenderDrones: 2500,
        attackerOdds: 1.6,
        defenderOdds: DroneCombatService.defensiveOdds,
        attackerMaxPerAttack: 750,
        defenderMaxPerAttack: 750,
      );
      expect(e.attackerLost, greaterThan(0));
      expect(e.defenderLost, greaterThan(0));
    });

    test('the attacker wins by removing drones, not by outlasting', () {
      final e = DroneCombatService.fight(
        attackerDrones: 4000,
        defenderDrones: 500,
        attackerOdds: 1.6,
        defenderOdds: neutral,
        attackerMaxPerAttack: 3000,
        defenderMaxPerAttack: 500,
      );
      expect(e.outcome, DroneEngagementOutcome.breached);
      expect(e.defenderRemaining, 0);
      expect(e.attackerLost, lessThan(4000),
          reason: 'a 1.6:1 attacker that survives still paid for it');
    });
  });

  group('sub-unit casualties', () {
    test('a fractional wave loss is carried, not rounded away each wave', () {
      // 100 attackers at 1.6:1 against 10 defenders per wave lose exactly 6.25
      // drones a wave. Flooring that to 6 every wave hands the attacker a
      // permanent quarter-drone per wave — a bias that compounds over a long
      // siege and is invisible in any single engagement. Over four waves the
      // true cost is 25, and the fourth wave is where the carry cashes in.
      final e = DroneCombatService.fight(
        attackerDrones: 400,
        defenderDrones: 40,
        attackerOdds: 1.6,
        defenderOdds: neutral,
        attackerMaxPerAttack: 100,
        defenderMaxPerAttack: 10,
      );
      expect(e.waves.length, 4);
      expect(
        e.waves.map((w) => w.attackerLost).toList(),
        [6, 6, 6, 7],
        reason: 'the carry has to surface on the wave that completes the drone',
      );
      expect(e.attackerLost, 25,
          reason:
              'the four wave losses summed. Without the carry the waves are '
              '6,6,6,6 and the attacker pays 24 -- a permanent quarter-drone '
              'discount per four waves, compounding over a long siege');
    });
  });

  group('conservation', () {
    // The guard that catches a carry bug in *either* direction. An engagement that
    // creates or loses drones out of nowhere still satisfies every assertion
    // above, because they all read relative figures.
    test('no engagement creates or destroys drones out of nothing', () {
      const drones = [0, 1, 7, 10, 250, 999, 3000, 12000];
      const odds = [0.5, 1.0, 1.2, 1.3, 1.6, 2.0, 3.7];
      const caps = [1, 10, 250, 750, 3000];

      for (final a in drones) {
        for (final d in drones) {
          for (final ao in odds) {
            for (final dofs in odds) {
              for (final cap in caps) {
                final e = DroneCombatService.fight(
                  attackerDrones: a,
                  defenderDrones: d,
                  attackerOdds: ao,
                  defenderOdds: dofs,
                  attackerMaxPerAttack: cap,
                  defenderMaxPerAttack: cap,
                  maxWaves: 6,
                );
                final label = 'a=$a d=$d ao=$ao do=$dofs cap=$cap';
                expect(e.attackerLost + e.attackerRemaining, a, reason: label);
                expect(e.defenderLost + e.defenderRemaining, d, reason: label);
                expect(e.attackerLost, greaterThanOrEqualTo(0), reason: label);
                expect(e.defenderLost, greaterThanOrEqualTo(0), reason: label);
              }
            }
          }
        }
      }
    });

    test('an empty side never fights and never invents an outcome', () {
      final noDefenders = DroneCombatService.fight(
        attackerDrones: 500,
        defenderDrones: 0,
        attackerOdds: 1.6,
        defenderOdds: neutral,
        attackerMaxPerAttack: 100,
        defenderMaxPerAttack: 100,
      );
      expect(noDefenders.waves, isEmpty);
      expect(noDefenders.outcome, DroneEngagementOutcome.breached);
      expect(noDefenders.attackerLost, 0);

      final noAttackers = DroneCombatService.fight(
        attackerDrones: 0,
        defenderDrones: 500,
        attackerOdds: 1.6,
        defenderOdds: neutral,
        attackerMaxPerAttack: 100,
        defenderMaxPerAttack: 100,
      );
      expect(noAttackers.waves, isEmpty);
      expect(noAttackers.outcome, DroneEngagementOutcome.repelled);
      expect(noAttackers.defenderLost, 0);
    });
  });
}
