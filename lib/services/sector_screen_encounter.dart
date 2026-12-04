/// What a deployed drones does to an NPC that tries to enter its sector.
///
/// Pure planning. Nothing here touches storage, the clock, Flutter, or the RNG —
/// the caller commits the result. Same rule as the freight planner, the invasion
/// planner, and the drone exchange, and for the same reason: a decision that can
/// be tested without pumping a screen or running a tick.
///
/// ## The three stances, as decisions
///
/// A screen engages **non-allies only**. Same faction as the owner passes free —
/// that is the one definition of "ally" this system has, and it is deliberately
/// narrow: standings-based allyship would make every screen's behaviour depend on
/// a matrix no pilot can see, and a toll booth that sometimes charges friends is
/// not a business.
///
/// | stance | the entrant's choice |
/// |---|---|
/// | toll | pay the quoted toll, or turn back to where they came from |
/// | defensive | fight the screen with their own drones, or turn back |
/// | offensive | no choice — the screen opens fire |
///
/// An NPC with no drones cannot fight, so on a defensive or offensive screen
/// they turn back. There is no rule for drones damaging a hull directly — the
/// exchange is fighters against fighters — and inventing one here would be a
/// second combat system hiding inside a movement hook.
library;

import 'package:cosmic_trader/data/models/faction.dart';
import 'package:cosmic_trader/data/models/npc_ship.dart';
import 'package:cosmic_trader/data/models/sector.dart';
import 'package:cosmic_trader/services/drone_combat_service.dart';
import 'package:cosmic_trader/services/invasion_service.dart';

/// How an attempted entry ended.
enum ScreenEncounterOutcome {
  /// Same faction as the owner. No decision, no cost, no memory.
  allyPassage,

  /// Paid the quoted toll and entered. The toll accrues on the sector for the
  /// owner to collect — the tick never saves players, so crediting the owner
  /// directly would be discarded with the pass snapshot.
  paidToll,

  /// Fought the screen and broke it. Entered with what drones survived.
  foughtThrough,

  /// Fought the screen and lost. Did not enter; the survivors turned back.
  repelled,

  /// Chose not to engage. Did not enter, lost nothing.
  turnedAway,
}

/// A resolved entry, before anything is committed.
///
/// The sector's new drone count and owner travel as **values**, not as a mutated
/// sector, so the caller — which owns the sector objects — applies them. That is
/// the InvasionPlan shape: the plan says what happened, the caller decides it
/// happened.
class ScreenEncounter {
  const ScreenEncounter({
    required this.outcome,
    required this.npc,
    required this.sectorDronesRemaining,
    required this.sectorOwnerRemaining,
    required this.tollPaid,
    required this.logLine,
  });

  final ScreenEncounterOutcome outcome;

  /// The entrant, with drones, credits, and screen-block memory updated.
  final NpcShip npc;

  /// Drones left on the sector after the encounter.
  final int sectorDronesRemaining;

  /// Who owns those drones. Null only when the save predates ownership or the
  /// value is corrupt — a wiped screen keeps its owner so uncollected toll
  /// revenue stays collectible, and a voluntary stand-down does the same.
  final FactionClass? sectorOwnerRemaining;

  /// Credits taken from the entrant. Zero unless [outcome] is
  /// [ScreenEncounterOutcome.paidToll].
  final int tollPaid;

  /// One line describing what happened, for the world feed.
  final String logLine;

  bool get entered =>
      outcome == ScreenEncounterOutcome.allyPassage ||
      outcome == ScreenEncounterOutcome.paidToll ||
      outcome == ScreenEncounterOutcome.foughtThrough;
}

/// Resolves drone-screen encounters.
class SectorScreenEncounter {
  const SectorScreenEncounter._();

  /// Drones a sector screen commits per wave.
  ///
  /// There is no per-screen wave figure — a screen is a count plus an owner,
  /// not a ship class — so this reuses the garrison default rather than
  /// inventing a second one. One constant for "how many fighters a static
  /// position commits at once" is enough; two would drift.
  static int get screenWaveSize => InvasionService.defaultGarrisonWave;

  /// Whether [npc] would win a fight against [sector]'s screen, by the quick
  /// estimate rather than a full engagement.
  ///
  /// **An estimate, not a simulation, on purpose.** Running the real fight to
  /// decide and then running it again to resolve is two computations for one
  /// answer — and worse, the simulation's exact losses would then be visible
  /// before the decision, which is information the pilot does not have. A pilot
  /// eyeballs the odds; this is the eyeball: committed fighters times their
  /// exchange rate, each side.
  static bool wouldWinFight(NpcShip npc, Sector sector) {
    if (npc.drones <= 0 || !sector.hasDroneScreen) return false;
    final attack = npc.drones * npc.shipDef.offensiveOdds;
    final defence = sector.sectorDrones * DroneCombatService.defensiveOdds;
    return attack >= defence;
  }

  /// Resolves [npc]'s attempt to enter [sector] from [fromSectorId].
  ///
  /// [fromSectorId] is where a retreat goes — the sector they came from — and
  /// it only matters for the log line, because a retreat is implemented as
  /// *not entering*: the caller keeps the NPC where it is. Moving in and then
  /// moving back would spend two warps and write two log lines for one decision.
  static ScreenEncounter resolve({
    required NpcShip npc,
    required Sector sector,
    required int fromSectorId,
  }) {
    final owner = sector.sectorDroneOwner;

    // No screen, or their own — nothing to decide.
    if (!sector.hasDroneScreen || owner == null) {
      return ScreenEncounter(
        outcome: ScreenEncounterOutcome.allyPassage,
        npc: npc,
        sectorDronesRemaining: sector.sectorDrones,
        sectorOwnerRemaining: owner,
        tollPaid: 0,
        logLine: '',
      );
    }
    if (npc.faction == owner) {
      return ScreenEncounter(
        outcome: ScreenEncounterOutcome.allyPassage,
        npc: npc,
        sectorDronesRemaining: sector.sectorDrones,
        sectorOwnerRemaining: owner,
        tollPaid: 0,
        logLine: '',
      );
    }

    switch (sector.droneStance) {
      case DroneStance.toll:
        return _resolveToll(
            npc: npc, sector: sector, fromSectorId: fromSectorId);
      case DroneStance.defensive:
        return _resolveDefensive(
            npc: npc, sector: sector, fromSectorId: fromSectorId);
      case DroneStance.offensive:
        return _resolveOffensive(
            npc: npc, sector: sector, fromSectorId: fromSectorId);
    }
  }

  static ScreenEncounter _resolveToll({
    required NpcShip npc,
    required Sector sector,
    required int fromSectorId,
  }) {
    final toll = sector.droneTollCredits;

    // A zero toll is a free pass with a receipt. It happens when the screen is
    // small enough to round to nothing — and charging nothing while calling it
    // a toll would be the "absent toll is not a free one" distinction collapsing.
    if (toll <= 0) {
      return ScreenEncounter(
        outcome: ScreenEncounterOutcome.paidToll,
        npc: npc,
        sectorDronesRemaining: sector.sectorDrones,
        sectorOwnerRemaining: sector.sectorDroneOwner,
        tollPaid: 0,
        logLine: '[${npc.pilotName}] Passed ${sector.name}\u2019s screen '
            'unharmed — toll waived (0 cr)',
      );
    }

    if (npc.credits >= toll) {
      return ScreenEncounter(
        outcome: ScreenEncounterOutcome.paidToll,
        npc: npc.copyWith(credits: npc.credits - toll),
        sectorDronesRemaining: sector.sectorDrones,
        sectorOwnerRemaining: sector.sectorDroneOwner,
        tollPaid: toll,
        logLine:
            '[${npc.pilotName}] Paid $toll cr toll to enter ${sector.name}',
      );
    }

    // Cannot pay means turn back — there is no credit, no fight, no third
    // option. A toll screen does not extend payment plans.
    return ScreenEncounter(
      outcome: ScreenEncounterOutcome.turnedAway,
      npc: npc.copyWith(
        memory: npc.memory.withBlockedScreen(sector.id),
      ),
      sectorDronesRemaining: sector.sectorDrones,
      sectorOwnerRemaining: sector.sectorDroneOwner,
      tollPaid: 0,
      logLine: '[${npc.pilotName}] Turned back from ${sector.name} — '
          'could not pay the $toll cr toll, retreated to Sector $fromSectorId',
    );
  }

  static ScreenEncounter _resolveDefensive({
    required NpcShip npc,
    required Sector sector,
    required int fromSectorId,
  }) {
    // No fighters means no fight. This is not cowardice, it is arithmetic:
    // the exchange is drones against drones, and zero drones commit zero.
    if (npc.drones <= 0) {
      return ScreenEncounter(
        outcome: ScreenEncounterOutcome.turnedAway,
        npc: npc.copyWith(
          memory: npc.memory.withBlockedScreen(sector.id),
        ),
        sectorDronesRemaining: sector.sectorDrones,
        sectorOwnerRemaining: sector.sectorDroneOwner,
        tollPaid: 0,
        logLine: '[${npc.pilotName}] Turned back from ${sector.name} — '
            'no fighters to meet the screen with, retreated to '
            'Sector $fromSectorId',
      );
    }

    // The pilot's call: fight when the eyeball says win, or when aggression
    // says fight anyway. A warlord does not do arithmetic.
    final aggression = npc.personalityConfig.aggression;
    final fight = wouldWinFight(npc, sector) || aggression >= 0.8;
    if (!fight) {
      return ScreenEncounter(
        outcome: ScreenEncounterOutcome.turnedAway,
        npc: npc.copyWith(
          memory: npc.memory.withBlockedScreen(sector.id),
        ),
        sectorDronesRemaining: sector.sectorDrones,
        sectorOwnerRemaining: sector.sectorDroneOwner,
        tollPaid: 0,
        logLine: '[${npc.pilotName}] Turned back from ${sector.name} — '
            'outgunned by the screen, retreated to Sector $fromSectorId',
      );
    }

    return _fight(
      npc: npc,
      sector: sector,
      fromSectorId: fromSectorId,
      forced: false,
    );
  }

  static ScreenEncounter _resolveOffensive({
    required NpcShip npc,
    required Sector sector,
    required int fromSectorId,
  }) {
    // Same arithmetic as defensive: an unarmed ship cannot answer an
    // offensive screen, so it turns back rather than feeding itself to one.
    if (npc.drones <= 0) {
      return ScreenEncounter(
        outcome: ScreenEncounterOutcome.turnedAway,
        npc: npc.copyWith(
          memory: npc.memory.withBlockedScreen(sector.id),
        ),
        sectorDronesRemaining: sector.sectorDrones,
        sectorOwnerRemaining: sector.sectorDroneOwner,
        tollPaid: 0,
        logLine: '[${npc.pilotName}] Turned back from ${sector.name} — '
            'no fighters to answer the screen with, retreated to '
            'Sector $fromSectorId',
      );
    }

    return _fight(
      npc: npc,
      sector: sector,
      fromSectorId: fromSectorId,
      forced: true,
    );
  }

  /// The drone exchange itself, shared by both fighting stances.
  ///
  /// [forced] is whether the entrant chose this (defensive) or the screen
  /// opened fire without asking (offensive) — it changes the log line and
  /// nothing else, because the arithmetic does not care who wanted the fight.
  static ScreenEncounter _fight({
    required NpcShip npc,
    required Sector sector,
    required int fromSectorId,
    required bool forced,
  }) {
    final fight = DroneCombatService.fight(
      attackerDrones: npc.drones,
      defenderDrones: sector.sectorDrones,
      attackerOdds: npc.shipDef.offensiveOdds,
      defenderOdds: DroneCombatService.defensiveOdds,
      attackerMaxPerAttack: npc.shipDef.maxDronesPerAttack,
      defenderMaxPerAttack: screenWaveSize,
    );

    final updatedNpc = npc.copyWith(drones: fight.attackerRemaining);

    if (fight.attackerWon) {
      // The screen is gone, but the owner stays: uncollected toll revenue
      // belongs to whoever held the sector, and clearing the owner would orphan
      // it. `hasDroneScreen` is false at zero drones either way, so this
      // changes no display. The stance stays too — if the owner redeploys,
      // their last choice is intact rather than silently reset, which is the
      // same rule a voluntary stand-down follows.
      return ScreenEncounter(
        outcome: ScreenEncounterOutcome.foughtThrough,
        npc: updatedNpc,
        sectorDronesRemaining: 0,
        sectorOwnerRemaining: sector.sectorDroneOwner,
        tollPaid: 0,
        logLine: forced
            ? '[${npc.pilotName}] Fought through ${sector.name}\u2019s screen '
                '— lost ${fight.attackerLost} fighters, screen destroyed'
            : '[${npc.pilotName}] Broke ${sector.name}\u2019s screen '
                '— lost ${fight.attackerLost} fighters, screen destroyed',
      );
    }

    // Repelled or standoff: the pilot keeps what survived and goes back where
    // they came from, remembering the sector so the goal does not march them
    // straight back into it next tick.
    return ScreenEncounter(
      outcome: ScreenEncounterOutcome.repelled,
      npc: updatedNpc.copyWith(
        memory: updatedNpc.memory.withBlockedScreen(sector.id),
      ),
      sectorDronesRemaining: fight.defenderRemaining,
      sectorOwnerRemaining: sector.sectorDroneOwner,
      tollPaid: 0,
      logLine: forced
          ? '[${npc.pilotName}] Repelled at ${sector.name} — lost '
              '${fight.attackerLost} fighters, retreated to Sector $fromSectorId'
          : '[${npc.pilotName}] Failed to break ${sector.name}\u2019s screen — '
              'lost ${fight.attackerLost} fighters, retreated to '
              'Sector $fromSectorId',
    );
  }
}
