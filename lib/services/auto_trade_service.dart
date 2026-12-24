import 'dart:math' as math;

import 'package:cosmic_trader/data/models/player.dart';
import 'package:cosmic_trader/data/models/port.dart';

/// One leg of an automatic trade.
class AutoTradeLine {
  const AutoTradeLine({
    required this.commodity,
    required this.buying,
    required this.units,
    required this.unitPrice,
  });

  final String commodity;
  final bool buying;
  final int units;
  final double unitPrice;

  int get total => (unitPrice * units).round();
}

/// What the autopilot intends to do at one port.
class AutoTradePlan {
  const AutoTradePlan(this.lines);
  final List<AutoTradeLine> lines;

  bool get isEmpty => lines.isEmpty;
  bool get isNotEmpty => lines.isNotEmpty;

  Iterable<AutoTradeLine> get sales => lines.where((l) => !l.buying);
  Iterable<AutoTradeLine> get purchases => lines.where((l) => l.buying);

  int get unitsSold => sales.fold(0, (sum, l) => sum + l.units);
  int get unitsBought => purchases.fold(0, (sum, l) => sum + l.units);

  /// Credits in minus credits out, before owner fees on either side.
  int get grossCreditsDelta =>
      sales.fold(0, (sum, l) => sum + l.total) -
      purchases.fold(0, (sum, l) => sum + l.total);
}

/// The port and player after a plan was applied, plus what to tell the player.
class AutoTradeOutcome {
  const AutoTradeOutcome({
    required this.port,
    required this.player,
    required this.lines,
    required this.creditsDelta,
  });

  final Port port;
  final Player player;
  final List<AutoTradeLine> lines;

  /// Actual credits moved, owner fees included.
  final int creditsDelta;
}

/// The one rule for buying and selling at a port.
///
/// The trade-route executor and the exploring autopilot both move cargo and
/// credits against `Port.supply`/`demand`, and two copies of that arithmetic
/// drift the first time one is retuned. [plan] decides *what* to trade (optionally
/// restricted by commodities and a hold ceiling) and [apply] is the single
/// implementation of moving it; callers with their own [AutoTradePlan] can still
/// use [apply] directly.
class AutoTradeService {
  AutoTradeService._();

  /// The share of a transaction's value taken as the port owner's fee.
  ///
  /// Zero for an unowned port, and zero for the pilot who owns it (matched by
  /// name, the same test the Port screen uses). One rule for buys, sells and
  /// every caller.
  static double ownerFeeRate(Port port, Player player) =>
      port.isOwned && !player.ownsPort(port.name) ? port.ownerTaxRate : 0;

  /// The owner's cut of a transaction worth [value], in whole credits.
  static int ownerFee(Port port, Player player, double value) =>
      (value * ownerFeeRate(port, player)).round();

  /// How many units at [ask] the pilot's [credits] can buy, up to [maxUnits],
  /// using the same rounding [apply] charges: rounded line value plus the
  /// rounded owner fee on that value. A fractional ask can therefore differ by
  /// a credit from a naive `credits / (ask * (1 + rate))` estimate, and this
  /// is the one both [plan] and [apply] use.
  static int _affordableUnits(
    Port port,
    Player player,
    double ask,
    int credits, {
    required int maxUnits,
  }) {
    if (ask <= 0 || credits <= 0 || maxUnits <= 0) return 0;
    int cost(int units) {
      final value = ask * units;
      return value.round() + ownerFee(port, player, value);
    }

    if (cost(maxUnits) <= credits) return maxUnits;
    var lo = 0;
    var hi = maxUnits;
    while (lo < hi) {
      final mid = lo + ((hi - lo + 1) >> 1);
      if (cost(mid) <= credits) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    return lo;
  }

  /// Plans sells of everything the port buys, then buys the most profitable
  /// goods [bestBids] says can be sold elsewhere.
  ///
  /// [bestBids] is the best price known at another port, per commodity -- the
  /// caller owns that judgement (and its fog), so a plan cannot quietly use a
  /// price the pilot has not seen. A commodity with no known bid is never
  /// bought: hauling a hold to nowhere is not a trade.
  ///
  /// [commodities] restricts both sides of the plan to those goods; null
  /// means anything. The trade-route executor uses it so a route configured
  /// for one commodity does not sell something else out of the hold on the
  /// way past. [holdsCap] overrides [Player.maxCargo] as the cargo ceiling.
  static AutoTradePlan plan({
    required Port port,
    required Player player,
    required Map<String, double> bestBids,
    Set<String>? commodities,
    int? holdsCap,
    double minMargin = 1,
    int maxUnitsPerCommodity = 1 << 20,
  }) {
    final standing = player.standingAt(port);
    // A port that refuses service to the pilot is not a place to trade,
    // whatever the spread says.
    if (port.deniesServiceTo(standing)) return const AutoTradePlan([]);

    final lines = <AutoTradeLine>[];
    var cargoUsed = player.cargoUsed;
    var credits = player.credits;

    // Sell first: it frees holds and funds the purchases.
    final cargo = Map<String, int>.from(player.cargo);
    final cargoKeys = cargo.keys.toList()..sort();
    for (final commodity in cargoKeys) {
      final held = cargo[commodity] ?? 0;
      if (held <= 0 || !port.buys(commodity)) continue;
      if (commodities != null && !commodities.contains(commodity)) continue;
      final demand = port.getDemand(commodity);
      final price = port.getEffectiveBuyPriceFor(commodity, standing: standing);
      if (demand <= 0 || price <= 0) continue;
      final units = math.min(held, math.min(demand, maxUnitsPerCommodity));
      if (units <= 0) continue;
      lines.add(AutoTradeLine(
        commodity: commodity,
        buying: false,
        units: units,
        unitPrice: price,
      ));
      cargo[commodity] = held - units;
      cargoUsed -= units;
      final value = price * units;
      credits += value.round() - ownerFee(port, player, value);
    }

    final capacity = holdsCap ?? player.maxCargo;
    final affordable = <String, double>{};
    for (final entry in bestBids.entries) {
      final commodity = entry.key;
      if (commodities != null && !commodities.contains(commodity)) continue;
      if (!port.sells(commodity)) continue;
      if (port.getSupply(commodity) <= 0) continue;
      final ask = port.getEffectiveSellPriceFor(commodity, standing: standing);
      if (ask <= 0) continue;
      // Same rounding as [apply] charges for one unit: the rounded line
      // value plus the rounded owner fee on it.
      final unitCost = ask.round() + ownerFee(port, player, ask);
      final margin = entry.value - unitCost;
      if (margin < minMargin) continue;
      affordable[commodity] = margin;
    }

    final ranked = affordable.keys.toList()
      ..sort((a, b) {
        final byMargin = affordable[b]!.compareTo(affordable[a]!);
        return byMargin != 0 ? byMargin : a.compareTo(b);
      });
    for (final commodity in ranked) {
      final free = capacity - cargoUsed;
      if (free <= 0) break;
      final ask = port.getEffectiveSellPriceFor(commodity, standing: standing);
      if (ask <= 0) continue;
      final supply = port.getSupply(commodity);
      final cap = [free, supply, maxUnitsPerCommodity].reduce(math.min);
      final units = _affordableUnits(port, player, ask, credits, maxUnits: cap);
      if (units <= 0) continue;
      lines.add(AutoTradeLine(
        commodity: commodity,
        buying: true,
        units: units,
        unitPrice: ask,
      ));
      cargoUsed += units;
      final value = ask * units;
      credits -= value.round() + ownerFee(port, player, value);
    }

    return AutoTradePlan(lines);
  }

  /// Applies [plan] to [port] and [player], returning the updated copies.
  ///
  /// Every unit is checked against live supply/demand/credits/cargo, so a plan
  /// built from a stale snapshot can only do less than it promised -- never
  /// drive a value negative or create goods.
  ///
  /// [commodities] and [holdsCap] mirror [plan]'s parameters so a stale plan
  /// cannot step outside the route's commodity selection or configured hold
  /// ceiling.
  static AutoTradeOutcome apply(
    Port port,
    Player player,
    AutoTradePlan plan, {
    Set<String>? commodities,
    int? holdsCap,
  }) {
    final standing = player.standingAt(port);
    if (port.deniesServiceTo(standing)) {
      return AutoTradeOutcome(
        port: port,
        player: player,
        lines: const [],
        creditsDelta: 0,
      );
    }
    var p = port;
    var pl = player;
    final applied = <AutoTradeLine>[];
    var creditsDelta = 0;
    final capacity = holdsCap ?? player.maxCargo;

    for (final line in plan.lines) {
      if (commodities != null && !commodities.contains(line.commodity)) {
        continue;
      }
      if (line.buying) {
        final supply = p.supply[line.commodity] ?? 0;
        final ask =
            p.getEffectiveSellPriceFor(line.commodity, standing: standing);
        final free = capacity - pl.cargoUsed;
        final cap = [line.units, supply, free].reduce(math.min);
        final units = _affordableUnits(p, pl, ask, pl.credits, maxUnits: cap);
        if (units <= 0) continue;

        final supplyMap = Map<String, int>.from(p.supply);
        supplyMap[line.commodity] = supply - units;
        final cargo = Map<String, int>.from(pl.cargo);
        cargo[line.commodity] = (cargo[line.commodity] ?? 0) + units;
        final value = ask * units;
        final fee = ownerFee(p, pl, value);
        final cost = value.round() + fee;
        p = p.copyWith(
          supply: supplyMap,
          portCredits: p.portCredits + value,
          accumulatedRevenue: p.accumulatedRevenue + fee,
        );
        pl = pl.copyWith(
          cargo: cargo,
          cargoUsed: pl.cargoUsed + units,
          credits: pl.credits - cost,
        );
        creditsDelta -= cost;
        applied.add(AutoTradeLine(
          commodity: line.commodity,
          buying: true,
          units: units,
          unitPrice: ask,
        ));
      } else {
        final held = pl.cargo[line.commodity] ?? 0;
        final demand = p.demand[line.commodity] ?? 0;
        final bid =
            p.getEffectiveBuyPriceFor(line.commodity, standing: standing);
        if (bid <= 0) continue;
        final units = [line.units, held, demand].reduce(math.min);
        if (units <= 0) continue;

        final demandMap = Map<String, int>.from(p.demand);
        demandMap[line.commodity] = demand - units;
        final cargo = Map<String, int>.from(pl.cargo);
        cargo[line.commodity] = held - units;
        if ((cargo[line.commodity] ?? 0) <= 0) cargo.remove(line.commodity);
        final value = bid * units;
        final fee = ownerFee(p, pl, value);
        final proceeds = value.round() - fee;
        p = p.copyWith(
          demand: demandMap,
          // A port's purse cannot go negative; the manual trade path
          // (PortTradeView._sell) clamps for the same reason.
          portCredits: math.max(0.0, p.portCredits - value),
          accumulatedRevenue: p.accumulatedRevenue + fee,
        );
        pl = pl.copyWith(
          cargo: cargo,
          cargoUsed: pl.cargoUsed - units,
          credits: pl.credits + proceeds,
        );
        creditsDelta += proceeds;
        applied.add(AutoTradeLine(
          commodity: line.commodity,
          buying: false,
          units: units,
          unitPrice: bid,
        ));
      }
    }

    return AutoTradeOutcome(
      port: p,
      player: pl,
      lines: applied,
      creditsDelta: creditsDelta,
    );
  }
}
