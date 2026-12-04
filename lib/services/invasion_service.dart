/// Invasion: taking a world that defends itself.
///
/// Pure planning. Nothing here touches storage, the clock or Flutter — the
/// caller commits the result. That is the same rule the freight planner and the
/// drone exchange follow, and it is what makes a permanent, three-sided fight
/// testable without pumping a screen.
///
/// ## Order of operations
///
/// 1. **The world shoots first.** A levelled citadel's guns engage the incoming
///    ship *before* its garrison is committed. This is the Quasar Cannon's whole
///    reason to exist and it is why tier 4 is not merely a larger tier 3: the
///    cannon is damage that **is not spent**, so it weakens an invader who
///    outnumbers the garrison anyway. At tiers 1-3 the guns are the standard
///    port battery and this step is a formality; from tier 4 it is a gate.
/// 2. **The garrison fights.** [DroneCombatService] resolves it in waves, and
///    the garrison fights at [DroneCombatService.defensiveOdds] because it is
///    defending.
/// 3. **Capture or repelled.** A broken garrison with a surviving invader takes
///    the world. Nothing here decides whether the world is captured or
///    destroyed — those are separate questions and the caller's to ask.
library;

import 'package:cosmic_trader/services/drone_combat_service.dart';
import 'package:cosmic_trader/services/world_defense_service.dart';

/// How an invasion ended.
enum InvasionOutcome {
  /// The invader died to the world's guns, or the garrison outlasted it.
  repelled,

  /// The garrison was stripped and the invader survived. **The world still
  /// stands** — whether it is captured or destroyed is not decided here.
  breached,
}

/// A planned invasion, before anything is committed.
class InvasionPlan {
  const InvasionPlan({
    required this.outcome,
    required this.drones,
    required this.attackerDronesLost,
    required this.attackerDronesRemaining,
    required this.attackerShieldsDamage,
    required this.attackerHullDamage,
    required this.worldDronesLost,
    required this.worldDronesRemaining,
    required this.garrisonFought,
  });

  final InvasionOutcome outcome;

  /// The drone exchange, or `null` when the guns killed the invader before the
  /// garrison was committed — a world that spends nothing is a world that
  /// cannot be ground down, which is the point of the cannon.
  final DroneEngagement? drones;

  final int attackerDronesLost;
  final int attackerDronesRemaining;

  final int attackerShieldsDamage;
  final int attackerHullDamage;

  /// Drones permanently destroyed in the garrison.
  final int worldDronesLost;
  final int worldDronesRemaining;

  /// Whether the garrison was committed at all.
  final bool garrisonFought;

  bool get repelled => outcome == InvasionOutcome.repelled;
  bool get breached => outcome == InvasionOutcome.breached;
}

/// Resolves invasions.
class InvasionService {
  const InvasionService._();

  /// Drones a planetary garrison commits per wave.
  ///
  /// **A chosen placeholder, and flagged as one.** The source tables state Max
  /// Fighters Per Attack for every *ship class* and say nothing about a world's
  /// garrison, so there is nothing to source this from. It is a constant rather
  /// than something derived from the garrison size on purpose: deriving it would
  /// look principled and would silently change every existing garrison the moment
  /// production lands and stocks grow, which is the same trap as deriving a ship's
  /// per-attack from its capacity — a relationship that holds near 20% and breaks
  /// on the class that was authored differently.
  ///
  /// The caller may pass its own; this is the default, not the rule.
  static const int defaultGarrisonWave = 3000;

  /// Plans an invasion of [world] by an attacker.
  ///
  /// [attackerMaxDronesPerAttack] and [attackerOdds] are the invoker's own
  /// class figures. The world's garrison commits `garrisonPerAttack` drones a
  /// wave, which is **not** derived from its size: a world's wave ceiling is a
  /// property of its citadel, not of its stock, and deriving one from the other
  /// would quietly change every existing garrison the moment production lands.
  static InvasionPlan plan({
    required WorldDefenseStats world,
    required int garrison,
    required int garrisonPerAttack,
    required int attackerDrones,
    required double attackerOdds,
    required int attackerMaxDronesPerAttack,
    required int attackerHull,
    required int attackerMaxHull,
    required int attackerShields,
    required int attackerMaxShields,
  }) {
    // 1. The world shoots — **once per garrison wave**, not once per invasion.
    //
    // ## This was one volley for the whole engagement, and it made the citadel
    // // spine decorative
    //
    // The original code applied `world.firepower` a single time, before the
    // garrison fight, so the world's entire defensive half was one number
    // regardless of how long the invasion ran. **Measured consequence:** a
    // level-7 Zenith Citadel (34,000 shields, 120,000 armour) was breached by
    // 6,000 drones — *the same cost as a defenseless level-1 rock*. `levelShield`
    // rose 34,000-fold from tier 1 to tier 7 and changed nothing, because the
    // attacker only ever had to out-survive one volley.
    //
    // That is this project's most-repeated defect — a displayed number that does
    // nothing is worse than an absent one — and it was found by a guard written
    // for an unrelated purpose (an NPC conquest refusing to recommend a suicide
    // run against a walled world) which failed against the shipped behaviour.
    //
    // ## Why per-wave is the rule and not a tuning change
    //
    // The comment this replaced said the defence that matters is "a defender
    // whose guns exceed the attacker's shields *and* hull is a gate". That is
    // true of a **single volley**, which is why the mechanism was there. But the
    // tables the world is built from — a shield *pool* and an armour *rating* —
    // are only meaningful against repeated fire: the pool is what decides how
    // many volleys the world survives, and the rating is what each one costs.
    // A one-shot reading of a pool is a number with no meaning.
    //
    // So the world now fires once for every wave the garrison fight runs, and
    // the pool is spent as it goes. This is derived from the waves the engine
    // already produced rather than approximated, so the world's firepower and the
    // garrison's attrition stay in step by construction.
    //
    // **The attacker's own shields are spent first**, then its hull — the same
    // rule a ship follows against another ship, and the reason a shielded world
    // is a *delay* rather than a wall: the invader walks through the shields and
    // then starts taking hull damage, which is what can still kill it.
    var attackerShieldsLeft = attackerShields;
    var attackerHullLeft = attackerHull;
    var totalShieldDamage = 0;
    var totalHullDamage = 0;
    var killedByGuns = false;
    // **Which volley killed the attacker, and therefore whether the garrison got
    // to commit at all.** `garrisonFought` means "the garrison spent drones", and
    // a world whose guns outrange the invader kills it *before* the garrison's
    // first wave resolves — so a world that wins outright spends nothing, which
    // is the property `test/invasion_service_test.dart` pins with the reason
    // "a defender whose guns win spends no drones at all". Deriving this from the
    // volley index rather than a flag is what keeps that true once the world
    // fires more than once.
    var killedAtWave = -1;

    // 2. The garrison. It defends, so it fights at the defensive rating — the
    //    whole reason the tier-2 grant is worth anything.
    //
    // **The world's volleys are interleaved into the engagement** rather than
    // run before it, so a world whose guns outrange the invader still kills it on
    // wave one — the "gate" the original comment described — while a world with
    // a deep shield pool buys waves rather than buying immunity.
    final fight = DroneCombatService.fight(
      attackerDrones: attackerDrones,
      defenderDrones: garrison,
      attackerOdds: attackerOdds,
      defenderOdds: DroneCombatService.defensiveOdds,
      attackerMaxPerAttack: attackerMaxDronesPerAttack,
      defenderMaxPerAttack: garrisonPerAttack,
    );

    for (var wave = 0; wave < fight.waves.length; wave++) {
      final againstShields = world.firepower < attackerShieldsLeft
          ? world.firepower
          : attackerShieldsLeft;
      attackerShieldsLeft -= againstShields;
      totalShieldDamage += againstShields;
      final againstHull = world.firepower - againstShields;
      if (againstHull > 0) {
        attackerHullLeft -= againstHull;
        totalHullDamage += againstHull;
      }
      if (attackerHullLeft <= 0) {
        killedByGuns = true;
        killedAtWave = wave;
        break;
      }
    }

    if (killedByGuns) {
      return InvasionPlan(
        outcome: InvasionOutcome.repelled,
        drones: null,
        attackerDronesLost: 0,
        attackerDronesRemaining: attackerDrones,
        attackerShieldsDamage: totalShieldDamage,
        attackerHullDamage: totalHullDamage,
        worldDronesLost: 0,
        worldDronesRemaining: garrison,
        garrisonFought: killedAtWave > 0,
      );
    }

    return InvasionPlan(
      outcome: fight.defenderHeld
          ? InvasionOutcome.repelled
          : InvasionOutcome.breached,
      drones: fight,
      attackerDronesLost: fight.attackerLost,
      attackerDronesRemaining: fight.attackerRemaining,
      attackerShieldsDamage: totalShieldDamage,
      attackerHullDamage: totalHullDamage,
      worldDronesLost: fight.defenderLost,
      worldDronesRemaining: fight.defenderRemaining,
      garrisonFought: true,
    );
  }
}
