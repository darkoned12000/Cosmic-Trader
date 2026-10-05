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
    // 1. The world shoots. Shields absorb first, exactly as they do for a ship.
    //
    // **Damage is not capped at the hull.** A battery that outguns the invader
    // kills it, and the difference matters: a defender whose guns exceed the
    // attacker's shields *and* hull is a gate, which is the only thing that makes
    // a cannon world hard to invade rather than merely annoying.
    final shieldsDamage =
        world.firepower < attackerShields ? world.firepower : attackerShields;
    final hullDamage = world.firepower - shieldsDamage;
    final attackerKilled = hullDamage >= attackerHull;

    if (attackerKilled) {
      return InvasionPlan(
        outcome: InvasionOutcome.repelled,
        drones: null,
        attackerDronesLost: 0,
        attackerDronesRemaining: attackerDrones,
        attackerShieldsDamage: shieldsDamage,
        attackerHullDamage: hullDamage,
        worldDronesLost: 0,
        worldDronesRemaining: garrison,
        garrisonFought: false,
      );
    }

    // 2. The garrison. It defends, so it fights at the defensive rating — the
    //    whole reason the tier-2 grant is worth anything.
    final fight = DroneCombatService.fight(
      attackerDrones: attackerDrones,
      defenderDrones: garrison,
      attackerOdds: attackerOdds,
      defenderOdds: DroneCombatService.defensiveOdds,
      attackerMaxPerAttack: attackerMaxDronesPerAttack,
      defenderMaxPerAttack: garrisonPerAttack,
    );

    return InvasionPlan(
      outcome: fight.defenderHeld
          ? InvasionOutcome.repelled
          : InvasionOutcome.breached,
      drones: fight,
      attackerDronesLost: fight.attackerLost,
      attackerDronesRemaining: fight.attackerRemaining,
      attackerShieldsDamage: shieldsDamage,
      attackerHullDamage: hullDamage,
      worldDronesLost: fight.defenderLost,
      worldDronesRemaining: fight.defenderRemaining,
      garrisonFought: true,
    );
  }
}
