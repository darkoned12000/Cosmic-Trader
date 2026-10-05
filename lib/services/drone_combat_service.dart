/// Drone attrition: the exchange between a ship's fighters and a screen.
///
/// Pure arithmetic. No Flutter, no storage, no clock, no RNG — the entire system
/// is two odds multipliers and two wave sizes, so the whole of it is a function
/// of its arguments and can be reasoned about without running the game.
///
/// ## The exchange
///
/// Each side commits at most one *wave* per round, and the side whose waves run
/// out first loses. A side's odds describe how much of the other side one of its
/// drones kills:
///
///     attacker strength = attackerSent x (attackerOdds / defenderOdds)
///     defender strength = defenderSent
///
/// Whichever strength is lower is the one that gets wiped, and the winner loses
/// drones in proportion. At equal odds this is 1-for-1; at 1.6:1 against a
/// neutral defender, 10 drones kill 16. That is the TradeWars rule the numbers
/// come from, and the direction of the divisor is what makes a *defender*
/// stronger rather than the attacker.
///
/// **A defender's odds sit above 1.0** ([defensiveOdds]). Staying home is rated
/// higher than attacking, so a defensive-only garrison genuinely fights better
/// than an offensive one rather than being given a bonus to compensate. That
/// value is a balance choice, not a derivation — see the constant's comment.
library;

/// Why an engagement ended.
enum DroneEngagementOutcome {
  /// The defender committed more drones than the attacker's odds could remove,
  /// so the invasion was repelled. The defender keeps the world.
  repelled,

  /// The attacker's odds could remove every drone the defender had, so the
  /// invasion succeeded. What happens to the world is the caller's decision —
  /// capture and destruction are separate questions.
  breached,

  /// The attacker withdrew between waves. The canonical outcome: a standoff that
  /// costs both sides drones and decides nothing.
  standoff,
}

/// One round of attrition.
class DroneWave {
  const DroneWave({
    required this.attackerSent,
    required this.defenderSent,
    required this.attackerLost,
    required this.defenderLost,
  });

  /// Drones the attacker committed this round, capped by its per-attack limit.
  final int attackerSent;

  /// Drones the defender committed this round, capped by its own limit.
  final int defenderSent;

  /// Attacker drones destroyed.
  final int attackerLost;

  /// Defender drones destroyed.
  final int defenderLost;

  /// Whether the attacker kept drones in reserve — i.e. the defender's wave ran
  /// out first and the attacker is still shooting.
  bool get attackerHolding => attackerLost < attackerSent;

  /// Whether the defender kept drones in reserve.
  bool get defenderHolding => defenderLost < defenderSent;
}

/// The whole engagement.
class DroneEngagement {
  const DroneEngagement({
    required this.waves,
    required this.attackerLost,
    required this.defenderLost,
    required this.attackerRemaining,
    required this.defenderRemaining,
    required this.outcome,
  });

  final List<DroneWave> waves;

  /// Total drones the attacker lost, including its uncommitted reserve.
  final int attackerLost;

  /// Total drones the defender lost. **Permanent** — there is no regeneration
  /// inside an engagement, which is why a garrison is a stockpile and not a
  /// stat.
  final int defenderLost;

  final int attackerRemaining;
  final int defenderRemaining;
  final DroneEngagementOutcome outcome;

  /// Whether the invasion went through.
  bool get attackerWon => outcome == DroneEngagementOutcome.breached;

  /// Whether the defender held.
  bool get defenderHeld => outcome == DroneEngagementOutcome.repelled;
}

/// Drone attrition between two sides.
class DroneCombatService {
  const DroneCombatService._();

  /// The odds a purely defensive screen fights at.
  ///
  /// **A balance number, chosen rather than derived.** The TradeWars specs state
  /// ship offensive odds precisely and never state a defensive screen's rating,
  /// so there is nothing to source this from. It sits above 1.0 because that is
  /// the whole mechanism: a defender is rated stronger *because* it is not
  /// attacking, so a garrison set to defend only genuinely fights better than
  /// the same drones set to engage on entry.
  ///
  /// One place, deliberately. Six 1.2s across the codebase would be six balance
  /// changes.
  static const double defensiveOdds = 1.2;

  /// Fights an engagement to a conclusion.
  ///
  /// [maxWaves] bounds the loop as a safety net; it is not reached in play, since
  /// every wave destroys at least one drone on one side. A 100,000-drone garrison
  /// against a 3,000-per-attack battleship resolves in about 34 waves.
  ///
  /// **Withdrawal is the caller's, not this function's.** Pass `maxWaves: n` to
  /// stop after n waves and read [DroneEngagementOutcome.standoff] — that is a
  /// retreat out of the sector, the option the whole wave rule exists to create.
  static DroneEngagement fight({
    required int attackerDrones,
    required int defenderDrones,
    required double attackerOdds,
    required double defenderOdds,
    required int attackerMaxPerAttack,
    required int defenderMaxPerAttack,
    int maxWaves = 128,
  }) {
    assert(attackerOdds > 0, 'odds must be positive — a zero has no exchange');
    assert(defenderOdds > 0, 'odds must be positive — a zero has no exchange');
    assert(attackerMaxPerAttack > 0, 'a wave size of zero never fights');
    assert(defenderMaxPerAttack > 0, 'a wave size of zero never fights');

    final ratio = attackerOdds / defenderOdds;
    final waves = <DroneWave>[];

    var attackerLeft = attackerDrones < 0 ? 0 : attackerDrones;
    var defenderLeft = defenderDrones < 0 ? 0 : defenderDrones;

    // Sub-unit casualties are carried rather than rounded away.
    //
    // 100 attackers at 1.6:1 lose 6.25 drones, and flooring that to 6 every time
    // hands the attacker a permanent 0.25-drone edge per engagement — a bias that
    // compounds over a long siege and is invisible in any single fight. The
    // remainder is held here and spent by a later wave. This is the same lesson as
    // `productionRemainder` and `Port.regenRemainder`: a per-wave rate that is
    // truncated per wave quietly becomes a different rule than the one written.
    var attackerCarry = 0.0;
    var defenderCarry = 0.0;

    var outcome = DroneEngagementOutcome.standoff;

    for (var wave = 0; wave < maxWaves; wave++) {
      if (attackerLeft <= 0) {
        outcome = DroneEngagementOutcome.repelled;
        break;
      }
      if (defenderLeft <= 0) {
        outcome = DroneEngagementOutcome.breached;
        break;
      }

      final aSent = attackerLeft < attackerMaxPerAttack
          ? attackerLeft
          : attackerMaxPerAttack;
      final dSent = defenderLeft < defenderMaxPerAttack
          ? defenderLeft
          : defenderMaxPerAttack;

      final aStrength = aSent * ratio;
      final dStrength = dSent.toDouble();

      int aLost;
      int dLost;

      if (aStrength >= dStrength) {
        // The defender's wave is gone. The attacker pays for it at its own odds.
        dLost = dSent;
        final (charged, left) = _spend(dStrength / ratio, aSent, attackerCarry);
        aLost = charged;
        attackerCarry = left;
      } else {
        // The attacker's wave is gone. The defender kills only what it outlasts.
        aLost = aSent;
        final (charged, left) = _spend(aStrength, dSent, defenderCarry);
        dLost = charged;
        defenderCarry = left;
      }

      attackerLeft -= aLost;
      defenderLeft -= dLost;

      waves.add(DroneWave(
        attackerSent: aSent,
        defenderSent: dSent,
        attackerLost: aLost,
        defenderLost: dLost,
      ));
    }

    // Flush the carries so a finished engagement is not systematically cheap for
    // whoever was rounding down. An attacker that ends a siege owing half a drone
    // owes it.
    var totalAttackerLost = attackerDrones - attackerLeft;
    var totalDefenderLost = defenderDrones - defenderLeft;
    if (attackerCarry > 0 && attackerLeft > 0) {
      attackerLeft -= 1;
      totalAttackerLost += 1;
      attackerCarry = 0;
    }
    if (defenderCarry > 0 && defenderLeft > 0) {
      defenderLeft -= 1;
      totalDefenderLost += 1;
      defenderCarry = 0;
    }

    // A wave limit reached with both sides intact is a standoff, whatever the
    // loop's `break` above did not already decide.
    return DroneEngagement(
      waves: List.unmodifiable(waves),
      attackerLost: totalAttackerLost,
      defenderLost: totalDefenderLost,
      attackerRemaining: attackerLeft < 0 ? 0 : attackerLeft,
      defenderRemaining: defenderLeft < 0 ? 0 : defenderLeft,
      outcome: outcome,
    );
  }

  /// Whole drones to charge this wave, plus what the carry keeps for the next.
  ///
  /// Returns `(charged, carry)`. The carry is whatever the exact figure had past
  /// the last whole drone — floored, so it can only ever be a fraction of one,
  /// and it is added to the *next* wave's exact figure rather than discarded.
  static (int, double) _spend(double exact, int available, double carry) {
    final total = exact + carry;
    final whole = total.floor();
    final charged = whole > available ? available : whole;
    return (charged, total - charged);
  }
}
