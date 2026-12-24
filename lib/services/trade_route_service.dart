import 'dart:math' as math;

import 'package:cosmic_trader/data/models/player.dart';
import 'package:cosmic_trader/data/models/sector.dart';
import 'package:cosmic_trader/data/models/sector_knowledge.dart';
import 'package:cosmic_trader/services/energy_service.dart';
import 'package:cosmic_trader/services/npc_ai/pathfinding_service.dart';

/// How dangerous a planned trade route looks.
enum TradeRisk { low, medium, high }

/// One thing worth knowing before pressing Execute.
class TradeRouteWarning {
  const TradeRouteWarning(this.message, {this.sectorId, this.severe = false});
  final String message;
  final int? sectorId;
  final bool severe;
}

/// A commodity leg in either direction between the two ports.
class RouteLegQuote {
  const RouteLegQuote({
    required this.commodity,
    required this.fromHere,
    required this.buyPrice,
    required this.sellPrice,
    required this.buySectorId,
    required this.sellSectorId,
    required this.buyAmount,
    required this.sellAmount,
  });

  final String commodity;

  /// True when the leg buys at the port the pilot is docked at.
  final bool fromHere;
  final double buyPrice;
  final double sellPrice;
  final int buySectorId;
  final int sellSectorId;

  /// Supply at the buy port, demand at the sell port.
  ///
  /// Null means unknown (a legacy snapshot with no quantities); zero means a
  /// known empty book and caps the leg to nothing. Treating zero as unknown
  /// let a sold-out port promise a full hold of profit.
  final int? buyAmount;
  final int? sellAmount;

  double get profitPerUnit => sellPrice - buyPrice;

  int unitsFor(int holds) {
    var units = holds;
    final stock = buyAmount;
    final demand = sellAmount;
    if (stock != null) units = math.min(units, stock);
    if (demand != null) units = math.min(units, demand);
    return math.max(0, units);
  }

  double profitFor(int holds) => profitPerUnit * unitsFor(holds);
}

/// What a route would cost, earn and risk, computed from what the pilot knows.
class TradeRoutePreview {
  const TradeRoutePreview({
    required this.hopsOut,
    required this.hopsBack,
    required this.energyPerCycle,
    required this.legs,
    required this.holds,
    required this.warnings,
  });

  final int hopsOut;
  final int hopsBack;
  final int energyPerCycle;
  final List<RouteLegQuote> legs;
  final int holds;
  final List<TradeRouteWarning> warnings;

  bool get hasRoute => hopsOut > 0 && hopsBack > 0;
  int get hopsPerCycle => hopsOut + hopsBack;

  bool get isTwoWay =>
      legs.any((l) => l.fromHere) && legs.any((l) => !l.fromHere);

  RouteLegQuote? get bestOut => _best(legs.where((l) => l.fromHere), holds);
  RouteLegQuote? get bestBack => _best(legs.where((l) => !l.fromHere), holds);

  /// The leg that earns the most at [holds] -- not the one with the best
  /// unit price, which may be out of stock and earn nothing.
  static RouteLegQuote? _best(Iterable<RouteLegQuote> legs, int holds) {
    RouteLegQuote? best;
    for (final leg in legs) {
      if (best == null || leg.profitFor(holds) > best.profitFor(holds)) {
        best = leg;
      }
    }
    return best;
  }

  double get profitPerUnit =>
      (bestOut?.profitPerUnit ?? 0) + (bestBack?.profitPerUnit ?? 0);

  /// Best round-trip profit for one cycle at [holds], stock-capped per leg.
  double get profitPerCycle =>
      (bestOut?.profitFor(holds) ?? 0) + (bestBack?.profitFor(holds) ?? 0);

  double get profitPerHop =>
      hopsPerCycle == 0 ? 0 : profitPerCycle / hopsPerCycle;

  double get profitPerEnergy =>
      energyPerCycle == 0 ? 0 : profitPerCycle / energyPerCycle;

  /// True when the best round trip can actually move units and earn.
  ///
  /// A positive per-unit spread is not enough: a sold-out port quotes a spread
  /// but `profitPerCycle` is zero.
  bool get hasProfit => profitPerCycle > 0;

  TradeRisk get risk {
    if (warnings.any((w) => w.severe)) return TradeRisk.high;
    if (warnings.isNotEmpty) return TradeRisk.medium;
    return TradeRisk.low;
  }

  String get riskLabel => switch (risk) {
        TradeRisk.low => 'LOW RISK',
        TradeRisk.medium => 'MEDIUM RISK',
        TradeRisk.high => 'HIGH RISK',
      };
}

/// Plans and scores two-port trade routes.
///
/// Pure but for the clock value it is handed: the same preview is used by the
/// widget before a run and by the executor's guardrails during one, so the
/// number quoted and the number checked cannot disagree.
class TradeRouteService {
  TradeRouteService._();

  static String commodityLabel(String commodity) => commodity.isEmpty
      ? commodity
      : commodity[0].toUpperCase() + commodity.substring(1);

  /// Legs between two ports for [commodities], in both directions, priced at
  /// the effective (not base) price -- what a trade actually costs and pays.
  ///
  /// Each port applies the pilot's standing toward **its own** owner faction,
  /// resolved through [Player.standingAt], so the quote matches what the Port
  /// screen would charge. [player] is optional only so pure tests can quote an
  /// unowned pair; pass it whenever a real pilot is trading.
  static List<RouteLegQuote> legs({
    required Sector a,
    required Sector b,
    required Set<String> commodities,
    Player? player,
  }) {
    final portA = a.port;
    final portB = b.port;
    if (portA == null || portB == null) return const [];
    final standingA = player?.standingAt(portA) ?? 0;
    final standingB = player?.standingAt(portB) ?? 0;
    final legs = <RouteLegQuote>[];
    for (final commodity in commodities) {
      if (portA.sells(commodity) && portB.buys(commodity)) {
        final buy =
            portA.getEffectiveSellPriceFor(commodity, standing: standingA);
        final sell =
            portB.getEffectiveBuyPriceFor(commodity, standing: standingB);
        if (sell - buy > 0) {
          legs.add(RouteLegQuote(
            commodity: commodity,
            fromHere: true,
            buyPrice: buy,
            sellPrice: sell,
            buySectorId: a.id,
            sellSectorId: b.id,
            buyAmount: portA.getSupply(commodity),
            sellAmount: portB.getDemand(commodity),
          ));
        }
      }
      if (portB.sells(commodity) && portA.buys(commodity)) {
        final buy =
            portB.getEffectiveSellPriceFor(commodity, standing: standingB);
        final sell =
            portA.getEffectiveBuyPriceFor(commodity, standing: standingA);
        if (sell - buy > 0) {
          legs.add(RouteLegQuote(
            commodity: commodity,
            fromHere: false,
            buyPrice: buy,
            sellPrice: sell,
            buySectorId: b.id,
            sellSectorId: a.id,
            buyAmount: portB.getSupply(commodity),
            sellAmount: portA.getDemand(commodity),
          ));
        }
      }
    }
    legs.sort((x, y) => y.profitPerUnit.compareTo(x.profitPerUnit));
    return legs;
  }

  /// Full preview for the route [fromSectorId] -> [toSectorId].
  static TradeRoutePreview preview({
    required List<Sector> sectors,
    required int fromSectorId,
    required int toSectorId,
    required Set<String> commodities,
    required int holds,
    required Player player,
    required Map<int, SectorKnowledge> knowledge,
    required int nowTick,
  }) {
    final byId = {for (final s in sectors) s.id: s};
    final from = byId[fromSectorId];
    final to = byId[toSectorId];
    final warnings = <TradeRouteWarning>[];

    final pathOut =
        PathfindingService.findPath(sectors, fromSectorId, toSectorId);
    final pathBack =
        PathfindingService.findPath(sectors, toSectorId, fromSectorId);
    final hopsOut = pathOut == null ? 0 : math.max(0, pathOut.length - 1);
    final hopsBack = pathBack == null ? 0 : math.max(0, pathBack.length - 1);
    if (hopsOut == 0 || hopsBack == 0) {
      warnings.add(const TradeRouteWarning('No warp route between these ports',
          severe: true));
    }

    final quoted = from == null || to == null
        ? const <RouteLegQuote>[]
        : legs(a: from, b: to, commodities: commodities, player: player);

    // A profitable spread with nothing behind it is not a route: say so, so
    // the risk badge cannot read LOW while the cycle earns nothing.
    for (final leg in quoted) {
      if (leg.buyAmount == 0) {
        warnings.add(TradeRouteWarning('Out of stock at #${leg.buySectorId}',
            sectorId: leg.buySectorId, severe: true));
      } else if (leg.sellAmount == 0) {
        warnings.add(TradeRouteWarning('No demand at #${leg.sellSectorId}',
            sectorId: leg.sellSectorId, severe: true));
      }
    }

    final energyPerCycle =
        (hopsOut + hopsBack) * EnergyService.warpCost(player, hops: 1);
    if (energyPerCycle > player.energy) {
      warnings.add(TradeRouteWarning(
          'One cycle needs $energyPerCycle energy; you have ${player.energy}',
          severe: true));
    }
    if (quoted.isEmpty) {
      warnings.add(const TradeRouteWarning(
          'No profitable trade for the selected commodities',
          severe: true));
    }

    // Intel freshness at both ends: a route planned on a day-old price is a
    // route that may not be profitable when it arrives.
    for (final id in [fromSectorId, toSectorId]) {
      if (id == player.currentSectorId) continue;
      final known = knowledge[id];
      final freshness = known?.freshnessAt(nowTick) ?? IntelFreshness.unknown;
      if (freshness == IntelFreshness.unknown) {
        warnings
            .add(TradeRouteWarning('No intel on the port here', sectorId: id));
      } else if (freshness == IntelFreshness.stale) {
        warnings.add(TradeRouteWarning('Port intel is stale', sectorId: id));
      }
    }

    // Transit risk, from intel only: the autopilot cannot know what it has
    // not seen, and must not be told.
    final transit = <int>{
      ...?pathOut?.skip(1).take(math.max(0, hopsOut - 1)),
      ...?pathBack?.skip(1).take(math.max(0, hopsBack - 1)),
    };
    var uncharted = 0;
    for (final id in transit) {
      final intel = knowledge[id]?.intel;
      if (intel == null) {
        uncharted++;
        continue;
      }
      if (intel.drones > 0) {
        warnings.add(TradeRouteWarning('Drone screen on the route',
            sectorId: id, severe: true));
      } else if (intel.hasHazard) {
        warnings.add(TradeRouteWarning('Hazard on the route', sectorId: id));
      }
    }
    if (uncharted > 0) {
      warnings.add(TradeRouteWarning(
          '$uncharted transit sector${uncharted == 1 ? '' : 's'} uncharted'));
    }

    final defense = to?.port?.defenseLevel ?? 0;
    if (defense >= 3) {
      warnings.add(TradeRouteWarning('Destination port defenses level $defense',
          sectorId: toSectorId));
    }

    return TradeRoutePreview(
      hopsOut: hopsOut,
      hopsBack: hopsBack,
      energyPerCycle: energyPerCycle,
      legs: quoted,
      holds: holds,
      warnings: warnings,
    );
  }

  /// The first guardrail a running trade route has tripped, or null.
  ///
  /// Checked between cycles rather than mid-hop so the ship is always at a
  /// port when the run ends. Pure: the caller supplies the live player, the
  /// current sector list, whether a hostile is present, and elapsed time, so
  /// the rule is unit-testable without pumping a route. The live-price profit
  /// check uses `player.currentSectorId` as the origin port and [toSectorId]
  /// as the destination.
  static String? guardrail({
    required Player player,
    required List<Sector> sectors,
    required int toSectorId,
    required Set<String> commodities,
    required bool hostileInSector,
    required Duration elapsed,
    int hullFloorPercent = 0,
    int shieldFloorPercent = 0,
    int maxRuntimeMinutes = 0,
    int minProfitPerUnit = 0,
    bool stopOnHostile = false,
  }) {
    final hullPercent =
        player.maxHull <= 0 ? 0 : (player.hull * 100 / player.maxHull).round();
    if (hullFloorPercent > 0 && hullPercent <= hullFloorPercent) {
      return 'Hull at $hullPercent% (floor $hullFloorPercent%)';
    }
    final shieldPercent = player.maxShields <= 0
        ? 0
        : (player.shields * 100 / player.maxShields).round();
    if (shieldFloorPercent > 0 && shieldPercent <= shieldFloorPercent) {
      return 'Shields at $shieldPercent% '
          '(floor $shieldFloorPercent%)';
    }
    if (stopOnHostile && hostileInSector) {
      return 'Hostile pilot in the sector';
    }
    if (maxRuntimeMinutes > 0 && elapsed.inMinutes >= maxRuntimeMinutes) {
      return 'Runtime limit ($maxRuntimeMinutes min)';
    }
    if (minProfitPerUnit > 0) {
      // Live prices, not the ones the route was planned at: a route that
      // stopped paying is exactly what this guard is for.
      Sector? here;
      Sector? there;
      for (final sector in sectors) {
        if (sector.id == player.currentSectorId) here = sector;
        if (sector.id == toSectorId) there = sector;
      }
      if (here?.port != null && there?.port != null) {
        final quoted = legs(
          a: here!,
          b: there!,
          commodities: commodities,
          player: player,
        );
        double best(bool fromHere) =>
            quoted.where((l) => l.fromHere == fromHere).fold(0.0,
                (best, l) => l.profitPerUnit > best ? l.profitPerUnit : best);
        final roundTrip = best(true) + best(false);
        if (roundTrip < minProfitPerUnit) {
          return 'Profit fell to ${roundTrip.toStringAsFixed(0)} cr/unit '
              '(floor $minProfitPerUnit)';
        }
      }
    }
    return null;
  }
}
