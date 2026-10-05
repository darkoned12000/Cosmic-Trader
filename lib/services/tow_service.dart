import 'dart:math' as math;

import 'package:cosmic_trader/data/models/player.dart';
import 'package:cosmic_trader/data/models/sector.dart';
import 'package:cosmic_trader/services/energy_service.dart';
import 'package:cosmic_trader/services/npc_ai/pathfinding_service.dart';

/// A reachable Emergency Tow destination.
class TowPlan {
  final int targetSectorId;
  final String targetSectorName;
  final String targetPortName;
  final int hops;

  /// True when the destination can actually refuel the player. Hardware
  /// Emporiums are the only normal refuel stations; other ports are fallback
  /// emergency stops only.
  final bool isRefuelStation;

  const TowPlan({
    required this.targetSectorId,
    required this.targetSectorName,
    required this.targetPortName,
    required this.hops,
    required this.isRefuelStation,
  });
}

/// Result of calling an Emergency Tow.
class TowResult {
  final Player player;
  final int creditsSpent;
  final int hops;
  final String targetName;
  final bool arrivedAtRefuelStation;

  const TowResult({
    required this.player,
    required this.creditsSpent,
    required this.hops,
    required this.targetName,
    required this.arrivedAtRefuelStation,
  });
}

/// Emergency recovery for a stranded ship.
///
/// Refueling is intentionally scarce — Hardware Emporium only — so this
/// service exists to prevent a hard dead-end: a player who runs out of energy
/// with no Solar Array installed still has a paid, distance-scaled recovery
/// route to the nearest refuel-capable port.
class TowService {
  TowService._();

  /// Base call-out fee for an Emergency Tow.
  static const int baseTowCredits = 2500;

  /// Additional credits charged per warp hop to the destination.
  static const int towCreditsPerHop = 750;

  /// Emergency energy reserve granted on arrival, as a percent of tank size.
  static const int emergencyEnergyPercent = 10;

  /// True when the player cannot pay for a warp right now.
  static bool needsTow(Player player) {
    return !player.hasEnergy(EnergyService.warpCost(player));
  }

  /// Finds the nearest usable tow destination.
  ///
  /// Hardware Emporiums are preferred because they can refuel. When [player]
  /// is given, servable emporiums (standing above the refusal threshold,
  /// or unowned) are preferred so a hated pilot isn't towed to a closed
  /// door — with any emporium, then any port, as fallbacks. A pirate can
  /// always be served *somewhere*: unowned emporiums serve everyone, and
  /// standing recovers through trade, so reputation is never a soft-lock.
  static TowPlan? findTowPlan(
    List<Sector> sectors,
    int currentSectorId, {
    Player? player,
  }) {
    if (sectors.isEmpty) return null;

    bool serves(Sector s) {
      final port = s.port;
      if (port == null || !port.isHardwareEmporium) return false;
      final owner = port.ownerFaction;
      if (owner == null || player == null) return true;
      return !port.deniesServiceTo(player.factionStandingWith(owner));
    }

    final refuelSectorId = PathfindingService.findNearestWhere(
          sectors,
          currentSectorId,
          serves,
        ) ??
        PathfindingService.findNearestWhere(
          sectors,
          currentSectorId,
          (s) => s.hasPort && s.port != null && s.port!.isHardwareEmporium,
        );

    final fallbackSectorId = PathfindingService.findNearestWhere(
      sectors,
      currentSectorId,
      (s) => s.hasPort && s.port != null,
    );

    final targetSectorId = refuelSectorId ?? fallbackSectorId;
    if (targetSectorId == null) return null;

    final targetSector = sectors.firstWhere(
      (s) => s.id == targetSectorId,
      orElse: () => sectors[currentSectorId - 1],
    );
    final path =
        PathfindingService.findPath(sectors, currentSectorId, targetSectorId);
    if (path == null) return null;

    return TowPlan(
      targetSectorId: targetSectorId,
      targetSectorName: targetSector.name,
      targetPortName: targetSector.port?.name ?? 'Unknown Port',
      hops: math.max(1, path.length - 1),
      isRefuelStation: refuelSectorId != null,
    );
  }

  /// Credits charged for [plan]. Never exceeds the player's credits so the
  /// tow stays available even when nearly broke.
  static int towCost(Player player, TowPlan plan) {
    final raw = baseTowCredits + towCreditsPerHop * plan.hops;
    return math.min(raw, player.credits);
  }

  /// Emergency energy granted on arrival so the ship can act after the tow.
  static int emergencyEnergy(Player player) {
    final percentReserve =
        (player.maxEnergy * emergencyEnergyPercent / 100).round();
    final twoWarps = EnergyService.warpCost(player) * 2;
    return math.max(1, math.max(percentReserve, twoWarps));
  }

  /// Performs the tow: pay, move to the destination, retract the array, and
  /// receive enough emergency energy to operate once there.
  static TowResult tow(Player player, TowPlan plan) {
    final creditsSpent = towCost(player, plan);

    // **A real warp**, found by the source scan: a tow relocates the pilot, so it
    // has to record where they came from, or the Retreat button in a screened
    // sector would send them somewhere they have never been.
    final updated = player
        .copyWith(
          currentSectorId: plan.targetSectorId,
          previousSectorId: player.currentSectorId,
          credits: player.credits - creditsSpent,
          solarArrayDeployed: false,
        )
        .refuelEnergy(emergencyEnergy(player));

    return TowResult(
      player: updated,
      creditsSpent: creditsSpent,
      hops: plan.hops,
      targetName: plan.targetSectorName,
      arrivedAtRefuelStation: plan.isRefuelStation,
    );
  }
}
