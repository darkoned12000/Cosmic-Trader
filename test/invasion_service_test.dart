import 'package:cosmic_trader/data/models/port_defense_config.dart';
import 'package:cosmic_trader/services/drone_combat_service.dart';
import 'package:cosmic_trader/services/invasion_service.dart';
import 'package:cosmic_trader/services/world_defense_service.dart';
import 'package:flutter_test/flutter_test.dart';

/// Invasion of a world that defends itself.
///
/// The load-bearing guard here is **the grind**: a determined invader who keeps
/// coming depletes a garrison over repeated raids, at the cost of drones on both
/// sides. That is the mechanic the whole uncapped-screen design exists to create,
/// so it is asserted directly rather than inferred from a single engagement.
void main() {
  /// A world tough enough that the invoker always survives its guns, so these
  /// guards are about the *garrison* and not about who out-ranges whom.
  final durableWorld = WorldDefenseStats(
    defenseLevel: 2,
    shields: 5000,
    maxShields: 5000,
    hull: 50000,
    maxHull: 50000,
    firepower: 100,
    specialAbility: PortSpecialAbility.none,
  );

  InvasionPlan raid({
    required WorldDefenseStats world,
    required int garrison,
    int attackerDrones = 3000,
    double attackerOdds = 1.0,
    int perAttack = 3000,
  }) =>
      InvasionService.plan(
        world: world,
        garrison: garrison,
        garrisonPerAttack: perAttack,
        attackerDrones: attackerDrones,
        attackerOdds: attackerOdds,
        attackerMaxDronesPerAttack: 3000,
        attackerHull: 100000,
        attackerMaxHull: 100000,
        attackerShields: 1000,
        attackerMaxShields: 1000,
      );

  group('the world shoots first', () {
    test(
        'a battery that outguns the invader kills it before the garrison fires',
        () {
      // **The Quasar Cannon's reason to exist.** It is damage that is not spent,
      // so it weakens an invader who outnumbers the garrison anyway — which is why
      // tier 4 is not merely a larger tier 3.
      //
      // The assertion that matters is that the garrison is *untouched*: a world
      // that spends nothing is a world that cannot be ground down, so the guns
      // are a gate rather than an inconvenience.
      final gunned = WorldDefenseStats(
        defenseLevel: 4,
        shields: 5000,
        maxShields: 5000,
        hull: 50000,
        maxHull: 50000,
        firepower: 4000,
        specialAbility: PortSpecialAbility.none,
      );
      final plan = InvasionService.plan(
        world: gunned,
        garrison: 50000,
        garrisonPerAttack: 3000,
        attackerDrones: 99999,
        attackerOdds: 9.9,
        attackerMaxDronesPerAttack: 99999,
        attackerHull: 1000,
        attackerMaxHull: 1000,
        attackerShields: 500,
        attackerMaxShields: 500,
      );

      expect(plan.repelled, isTrue);
      expect(plan.garrisonFought, isFalse);
      expect(plan.worldDronesLost, 0,
          reason: 'a defender whose guns win spends no drones at all');
      expect(plan.attackerShieldsDamage, 500,
          reason: 'shields absorb before the hull');
      expect(plan.attackerHullDamage, 3500);
    });

    test('shields absorb before the hull, and a survivor carries the damage',
        () {
      final plan = raid(world: durableWorld, garrison: 100);
      expect(plan.attackerShieldsDamage, durableWorld.firepower);
      expect(plan.attackerHullDamage, 0,
          reason: 'a 100-power battery does not get through 1,000 shields');
      expect(plan.garrisonFought, isTrue);
    });

    test('a level-1 world fires nothing at all', () {
      // `PortDefenseConfig.defenseStats(0)` grants 30 firepower, which is right for
      // an undefended port and wrong for a citadel: the source table is explicit
      // that a level-1 world "will not defend and can be taken by anyone who
      // lands", so a tier whose whole identity is being walkable-into must not
      // carry a gun.
      final undefended = WorldDefenseStats(
        defenseLevel: 0,
        shields: 0,
        maxShields: 0,
        hull: 100,
        maxHull: 100,
        firepower: 0,
        specialAbility: PortSpecialAbility.none,
      );
      final plan = raid(world: undefended, garrison: 0);
      expect(plan.attackerShieldsDamage, 0);
      expect(plan.breached, isTrue,
          reason: 'walk in unopposed, which is the tier-1 identity');
    });
  });

  group('the garrison fights at the defensive rating', () {
    test('a defending garrison does worse than a neutral one would', () {
      // Same drones, same attacker. If the garrison were rated neutral it would
      // kill more, and the tier-2 grant would be worth less than nothing -- it
      // would be a *penalty* for engaging from home.
      // The service picks the garrison's odds; the guard's job is to notice if it
      // ever stops. So the comparison is between the invasion's own result and the
      // same exchange run through the engine at neutral -- not a reimplementation
      // of either.
      final viaInvasion = raid(
              world: durableWorld,
              garrison: 4000,
              attackerDrones: 1000,
              perAttack: 1000)
          .worldDronesLost;
      final atNeutral = DroneCombatService.fight(
        attackerDrones: 1000,
        defenderDrones: 4000,
        attackerOdds: 1.0,
        defenderOdds: 1.0,
        attackerMaxPerAttack: 1000,
        defenderMaxPerAttack: 1000,
      ).defenderLost;

      expect(atNeutral, 1000,
          reason: 'precondition: a neutral garrison trades one for one');
      expect(viaInvasion, lessThan(atNeutral),
          reason: 'a defending garrison must kill fewer drones than a neutral '
              'one, or engaging from home is a penalty');
    });
  });

  group('the grind', () {
    test('a fresh garrison repels a raid that a depleted one cannot', () {
      // The deterrence, asserted as the thing it actually is: the same invader
      // loses against a screen and wins against what is left of it.
      final fresh = raid(world: durableWorld, garrison: 40000);
      // 1,000, not 3,000: the garrison fights at the defensive rating, so an
      // evenly-matched screen *repels* -- which is the whole point of it. Three
      // thousand against three thousand is not a depleted garrison, it is a fair
      // fight the defender wins.
      final depleted = raid(world: durableWorld, garrison: 1000);
      expect(raid(world: durableWorld, garrison: 3000).repelled, isTrue,
          reason: 'precondition: an even garrison holds, because it defends');

      expect(fresh.repelled, isTrue);
      expect(depleted.breached, isTrue,
          reason: 'this is the prize for winning the grind -- an entry with no '
              'garrison left to meet it');
      expect(fresh.worldDronesLost, greaterThan(0),
          reason: 'a repelled raid still costs the defender drones');
      expect(fresh.attackerDronesLost, greaterThan(0),
          reason: 'and it costs the attacker, which is why grinding is a '
              'commitment rather than a tactic');
    });

    test('repeated raids deplete a garrison, and both sides bleed', () {
      var garrison = 40000;
      var attackerLost = 0;
      var raids = 0;
      var breached = false;

      while (!breached && raids < 100) {
        final plan =
            raid(world: durableWorld, garrison: garrison, attackerDrones: 3000);
        garrison = plan.worldDronesRemaining;
        attackerLost += plan.attackerDronesLost;
        breached = plan.breached;
        raids++;
      }

      expect(breached, isTrue,
          reason: 'a determined invader who keeps coming gets in');
      expect(garrison, 0);
      expect(raids, greaterThan(1),
          reason: '40,000 drones cannot be cleared by one 3,000-drone raid');
      expect(attackerLost, greaterThan(3000),
          reason:
              'the ratchet is symmetric -- the invader pays drones per raid');
    });
  });
}
