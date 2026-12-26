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
      expect(plan.shipDestroyed, isTrue);
      expect(plan.garrisonFought, isFalse);
      expect(plan.worldDronesLost, 0,
          reason: 'a defender whose guns win spends no drones at all');
      expect(plan.attackerDronesLost, 99999,
          reason: 'the committed drones are lost with the destroyed ship');
      expect(plan.attackerDronesRemaining, 0);
      expect(plan.attackerShieldsDamage, 500,
          reason: 'shields absorb before the hull');
      expect(plan.attackerHullDamage, 3500);
    });

    test('a citadel with no garrison still fires one opening volley', () {
      final emptyCitadel = WorldDefenseStats(
        defenseLevel: 2,
        shields: 2000,
        maxShields: 2000,
        hull: 10000,
        maxHull: 10000,
        firepower: 100,
        specialAbility: PortSpecialAbility.none,
      );
      final plan = raid(world: emptyCitadel, garrison: 0);
      expect(plan.worldVolleys, 1);
      expect(plan.attackerShieldsDamage, 100);
      expect(plan.attackerHullDamage, 0);
      expect(plan.attackerDronesLost, 0,
          reason: 'no garrison means nothing for drones to fight');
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
      expect(depleted.structureHeld, isTrue,
          reason: 'the garrison is gone but the citadel still absorbs '
              'the survivors');
      expect(depleted.worldShieldsDamage, greaterThan(0));
      expect(depleted.worldHullDamage, greaterThan(0));
      expect(fresh.worldDronesLost, greaterThan(0),
          reason: 'a repelled raid still costs the defender drones');
      expect(fresh.attackerDronesLost, greaterThan(0),
          reason: 'and it costs the attacker, which is why grinding is a '
              'commitment rather than a tactic');
    });

    test('repeated raids deplete a garrison, and both sides bleed', () {
      var garrison = 40000;
      var world = durableWorld;
      var attackerLost = 0;
      var raids = 0;
      var breached = false;

      while (!breached && raids < 100) {
        final plan =
            raid(world: world, garrison: garrison, attackerDrones: 3000);
        garrison = plan.worldDronesRemaining;
        attackerLost += plan.attackerDronesLost;
        breached = plan.breached;
        world = WorldDefenseStats(
          defenseLevel: world.defenseLevel,
          shields: plan.worldShieldsRemaining,
          maxShields: world.maxShields,
          hull: plan.worldHullRemaining,
          maxHull: world.maxHull,
          firepower: world.firepower,
          specialAbility: world.specialAbility,
        );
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

  group('the citadel is the last layer', () {
    test('surviving drones spend shields before armour', () {
      final world = WorldDefenseStats(
        defenseLevel: 2,
        shields: 5000,
        maxShields: 5000,
        hull: 10000,
        maxHull: 10000,
        firepower: 1,
        specialAbility: PortSpecialAbility.none,
      );
      // 1,000 surviving drones deal 10,000 structural damage.
      final plan = raid(world: world, garrison: 0, attackerDrones: 1000);
      expect(plan.worldShieldsDamage, 5000);
      expect(plan.worldShieldsRemaining, 0);
      expect(plan.worldHullDamage, 5000);
      expect(plan.worldHullRemaining, 5000);
      expect(plan.structureHeld, isTrue,
          reason: 'the armour still has hit points left');
      expect(plan.breached, isFalse);
    });

    test('a higher citadel resists more than a lower one', () {
      final outpost = WorldDefenseStats(
        defenseLevel: 0,
        shields: 0,
        maxShields: 0,
        hull: 1000,
        maxHull: 1000,
        firepower: 0,
        specialAbility: PortSpecialAbility.none,
      );
      final zenith = WorldDefenseStats(
        defenseLevel: 4,
        shields: 34000,
        maxShields: 34000,
        hull: 120000,
        maxHull: 120000,
        firepower: 0,
        specialAbility: PortSpecialAbility.none,
      );
      final small = raid(world: outpost, garrison: 0, attackerDrones: 6000);
      final large = raid(world: zenith, garrison: 0, attackerDrones: 6000);
      expect(small.breached, isTrue);
      expect(large.structureHeld, isTrue,
          reason: '60,000 damage is not enough for 154,000 structure');
      expect(large.worldShieldsRemaining, 0);
      expect(large.worldHullRemaining, 120000 - 26000);
    });

    test('enough surviving drones break the citadel too', () {
      final zenith = WorldDefenseStats(
        defenseLevel: 4,
        shields: 34000,
        maxShields: 34000,
        hull: 120000,
        maxHull: 120000,
        firepower: 0,
        specialAbility: PortSpecialAbility.none,
      );
      final plan = raid(world: zenith, garrison: 0, attackerDrones: 16000);
      expect(plan.breached, isTrue);
      expect(plan.worldShieldsRemaining, 0);
      expect(plan.worldHullRemaining, 0);
      expect(plan.worldShieldsDamage, 34000);
      expect(plan.worldHullDamage, 120000);
    });

    test('a raid that loses to the garrison does not touch the citadel', () {
      final plan = raid(
        world: durableWorld,
        garrison: 40000,
        attackerDrones: 3000,
      );
      expect(plan.repelled, isTrue);
      expect(plan.worldShieldsDamage, 0);
      expect(plan.worldHullDamage, 0);
      expect(plan.worldShieldsRemaining, durableWorld.shields);
      expect(plan.worldHullRemaining, durableWorld.hull);
    });
  });
}
