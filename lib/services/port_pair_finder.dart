import 'dart:math' as math;

import 'package:cosmic_trader/data/models/commodity.dart';
import 'package:cosmic_trader/data/models/player.dart';
import 'package:cosmic_trader/data/models/port.dart';
import 'package:cosmic_trader/data/models/sector.dart';
import 'package:cosmic_trader/data/models/sector_knowledge.dart';
import 'package:cosmic_trader/services/npc_ai/pathfinding_service.dart';

/// Where a port's numbers came from.
///
/// The finder can run over the live universe or over the pilot's log, and the
/// difference has to be visible per port, not just as a global toggle: a list
/// that mixes a live quote with a day-old one is exactly where a bad trade
/// gets planned.
enum PortQuoteSource {
  /// Standing in the sector: this is reality.
  live,

  /// The pilot's last-seen snapshot.
  intel,

  /// Visited before snapshots existed; live prices are the best available.
  visitedNoSnapshot,
}

/// A port as one view is allowed to see it.
class PortQuote {
  const PortQuote({
    required this.sectorId,
    required this.sectorName,
    required this.portName,
    required this.portClass,
    required this.source,
    this.portType,
    this.owner,
    this.defenseLevel = 0,
    this.buyPrices = const {},
    this.sellPrices = const {},
    this.supply = const {},
    this.demand = const {},
    this.stockKnown = false,
    this.seenTick,
  });

  final int sectorId;
  final String sectorName;
  final String portName;
  final PortClass portClass;
  final String? portType;
  final String? owner;
  final int defenseLevel;

  /// What the port pays, per commodity (the player's sell side).
  final Map<String, double> buyPrices;

  /// What the port charges, per commodity (the player's buy side).
  final Map<String, double> sellPrices;

  final Map<String, int> supply;
  final Map<String, int> demand;

  /// True when [supply]/[demand] are real figures rather than an old
  /// snapshot that never recorded quantities. A known zero is "sold out";
  /// an unknown zero is "no idea", and trading decisions need the difference.
  final bool stockKnown;

  final PortQuoteSource source;

  /// Game tick the snapshot was taken on; null for live/legacy data.
  final int? seenTick;

  bool get isLive => source == PortQuoteSource.live;

  bool buys(String commodity) => buyPrices.containsKey(commodity);
  bool sells(String commodity) => sellPrices.containsKey(commodity);

  /// What the port pays for [commodity].
  double bidFor(String commodity) => buyPrices[commodity] ?? 0;

  /// What the port charges for [commodity].
  double askFor(String commodity) => sellPrices[commodity] ?? 0;

  /// Units on the shelf. A 0 is "sold out" only when [stockKnown] is true;
  /// otherwise it means unknown.
  int stockOf(String commodity) => supply[commodity] ?? 0;

  /// Room left in the port's book. A 0 is "full" only when [stockKnown] is
  /// true; otherwise it means unknown.
  int appetiteFor(String commodity) => demand[commodity] ?? 0;

  String get portClassLabel => switch (portClass) {
        PortClass.federal => 'Federal',
        PortClass.free => 'Free',
        PortClass.independent => 'Independent',
        PortClass.hardwareEmporium => 'Hardware',
      };

  /// A quote of the live universe.
  factory PortQuote.live(Sector sector, {int standing = 0}) {
    final port = sector.port!;
    return PortQuote(
      sectorId: sector.id,
      sectorName: sector.name,
      portName: port.name,
      portClass: port.portClass,
      portType: port.portType,
      owner: port.owner,
      defenseLevel: port.defenseLevel,
      buyPrices: {
        for (final c in port.buyPrices.keys)
          c: port.getEffectiveBuyPriceFor(c, standing: standing),
      },
      sellPrices: {
        for (final c in port.sellPrices.keys)
          c: port.getEffectiveSellPriceFor(c, standing: standing),
      },
      supply: {
        for (final c in port.sellPrices.keys) c: port.getSupply(c),
      },
      demand: {
        for (final c in port.buyPrices.keys) c: port.getDemand(c),
      },
      stockKnown: true,
      source: PortQuoteSource.live,
    );
  }

  /// A quote from the pilot's stored intel.
  ///
  /// Stored intel prices are captured at neutral standing (0). The viewer's
  /// current [standing] toward the port's owner faction is applied here with
  /// the same multipliers a live quote uses, so intel does not silently quote
  /// yesterday's standing when the pilot's reputation has changed.
  factory PortQuote.intel(Sector sector, SectorIntel intel,
      {int standing = 0}) {
    final buyMultiplier = Port.standingSellMultiplier(standing);
    final sellMultiplier = Port.standingBuyMultiplier(standing);
    return PortQuote(
      sectorId: sector.id,
      sectorName: sector.name,
      portName: intel.portName ?? sector.port?.name ?? 'Port',
      portClass:
          intel.portClassValue ?? sector.port?.portClass ?? PortClass.free,
      owner: intel.portOwner,
      defenseLevel: intel.portDefenseLevel,
      buyPrices: {
        for (final e in intel.buyPrices.entries)
          e.key: e.value.toDouble() * buyMultiplier,
      },
      sellPrices: {
        for (final e in intel.sellPrices.entries)
          e.key: e.value.toDouble() * sellMultiplier,
      },
      supply: intel.supply,
      demand: intel.demand,
      stockKnown: intel.supply.isNotEmpty || intel.demand.isNotEmpty,
      seenTick: intel.capturedTick,
      source: PortQuoteSource.intel,
    );
  }
}

/// A profitable one-way trade: buy [commodity] at [source], sell at [target].
class TradeLeg {
  const TradeLeg({
    required this.commodity,
    required this.source,
    required this.target,
    required this.unitCost,
    required this.unitRevenue,
    this.sourceStock,
    this.targetDemand,
  });

  final String commodity;

  /// Where the player buys.
  final PortQuote source;

  /// Where the player sells.
  final PortQuote target;

  /// Credits per unit the player pays.
  final double unitCost;

  /// Credits per unit the player receives.
  final double unitRevenue;

  /// Units available at the source; null = unknown.
  final int? sourceStock;

  /// Units the target will absorb; null = unknown.
  final int? targetDemand;

  double get profitPerUnit => unitRevenue - unitCost;

  /// Units this leg can move with [holds] of cargo space.
  ///
  /// Null on a stock figure means *unknown* (old saves, test ports with no
  /// quantity maps), never empty -- treating it as empty would erase every leg
  /// on a pre-quantity save. A known zero does mean empty.
  int unitsFor(int holds) {
    var units = holds;
    final stock = sourceStock;
    final demand = targetDemand;
    if (stock != null) units = math.min(units, stock);
    if (demand != null) units = math.min(units, demand);
    return math.max(0, units);
  }

  double profitFor(int holds) => profitPerUnit * unitsFor(holds);

  /// True when a stock figure actually caps this leg below a full hold.
  bool stockLimitedFor(int holds) =>
      unitsFor(holds) < holds && (sourceStock != null || targetDemand != null);
}

class PortPair {
  const PortPair({
    required this.portA,
    required this.portB,
    required this.hopsBetween,
    required this.hopsFromCurrent,
    required this.legs,
  });

  final PortQuote portA;
  final PortQuote portB;
  final int hopsBetween;
  final int hopsFromCurrent;
  final List<TradeLeg> legs; // profitable legs in either direction

  bool get isTwoWay {
    final aToB = legs.any((l) => l.source.sectorId == portA.sectorId);
    final bToA = legs.any((l) => l.source.sectorId == portB.sectorId);
    return aToB && bToA;
  }

  List<TradeLeg> get aToBLegs =>
      legs.where((l) => l.source.sectorId == portA.sectorId).toList();
  List<TradeLeg> get bToALegs =>
      legs.where((l) => l.source.sectorId == portB.sectorId).toList();

  TradeLeg? get bestAToB => _best(aToBLegs);
  TradeLeg? get bestBToA => _best(bToALegs);

  static TradeLeg? _best(List<TradeLeg> legs) {
    if (legs.isEmpty) return null;
    return legs.reduce((a, b) => b.profitPerUnit > a.profitPerUnit ? b : a);
  }

  double get bestAToBProfit => bestAToB?.profitPerUnit ?? 0;
  double get bestBToAProfit => bestBToA?.profitPerUnit ?? 0;

  double get roundTripProfitPerUnit => bestAToBProfit + bestBToAProfit;

  double get roundTripProfitPerHop {
    final hops = hopsBetween * 2;
    return hops > 0 ? roundTripProfitPerUnit / hops : roundTripProfitPerUnit;
  }

  /// Round-trip profit in credits for a hold of [holds], capped by the ports'
  /// stock and appetite on each leg.
  double roundTripProfitFor(int holds) =>
      (bestAToB?.profitFor(holds) ?? 0) + (bestBToA?.profitFor(holds) ?? 0);

  /// True when either direction is capped by a port's stock rather than by
  /// cargo space.
  bool stockLimitedFor(int holds) =>
      (bestAToB?.stockLimitedFor(holds) ?? false) ||
      (bestBToA?.stockLimitedFor(holds) ?? false);
}

enum PortPairSort {
  roundTrip,
  twoWay,
  profitPerHop,
  hopsBetween,
  hopsFromCurrent
}

/// The best immediate trade given where the pilot is and what they can carry.
class BestTrade {
  const BestTrade({
    required this.leg,
    required this.units,
    required this.profit,
    required this.hopsToSource,
    required this.hopsSourceToTarget,
  });

  final TradeLeg leg;
  final int units;
  final double profit;
  final int hopsToSource;
  final int hopsSourceToTarget;

  int get totalHops => hopsToSource + hopsSourceToTarget;
  double get profitPerHop => totalHops == 0 ? profit : profit / totalHops;
}

class PortPairFinderService {
  /// Quotes the finder is allowed to see.
  ///
  /// [knownIntelOnly] is the fog switch: when on, a port the pilot has never
  /// seen is not quoted at all. The current sector is always live, because
  /// standing somewhere is not a memory. A visited sector with no snapshot
  /// (pre-intel saves) is quoted live and labelled as such rather than
  /// silently dropped.
  ///
  /// [player] supplies each port's standing through [Player.standingAt], so
  /// the quote for a Duran-owned port and a Vinari-owned one apply different
  /// standing. Stored intel prices were captured at neutral standing and are
  /// re-priced with the pilot's current standing too.
  static List<PortQuote> quotesFor({
    required List<Sector> sectors,
    required int currentSectorId,
    Map<int, SectorKnowledge> knowledge = const {},
    bool knownIntelOnly = false,
    Player? player,
  }) {
    final quotes = <PortQuote>[];
    for (final sector in sectors) {
      if (!sector.hasPort || sector.port == null) continue;
      final standing = player?.standingAt(sector.port!) ?? 0;
      if (sector.id == currentSectorId) {
        quotes.add(PortQuote.live(sector, standing: standing));
        continue;
      }
      final known = knowledge[sector.id];
      final intel = known?.intel;
      if (intel != null) {
        quotes.add(PortQuote.intel(sector, intel, standing: standing));
        continue;
      }
      if (known?.visited == true) {
        quotes.add(PortQuote(
          sectorId: sector.id,
          sectorName: sector.name,
          portName: sector.port!.name,
          portClass: sector.port!.portClass,
          portType: sector.port!.portType,
          owner: sector.port!.owner,
          defenseLevel: sector.port!.defenseLevel,
          buyPrices: {
            for (final c in sector.port!.buyPrices.keys)
              c: sector.port!.getEffectiveBuyPriceFor(c, standing: standing),
          },
          sellPrices: {
            for (final c in sector.port!.sellPrices.keys)
              c: sector.port!.getEffectiveSellPriceFor(c, standing: standing),
          },
          supply: {
            for (final c in sector.port!.sellPrices.keys)
              c: sector.port!.getSupply(c),
          },
          demand: {
            for (final c in sector.port!.buyPrices.keys)
              c: sector.port!.getDemand(c),
          },
          stockKnown: true,
          source: PortQuoteSource.visitedNoSnapshot,
        ));
        continue;
      }
      if (!knownIntelOnly) {
        quotes.add(PortQuote.live(sector, standing: standing));
      }
    }
    return quotes;
  }

  static List<PortPair> findPairs({
    required List<Sector> sectors,
    required int currentSectorId,
    Map<int, SectorKnowledge> knowledge = const {},
    bool knownIntelOnly = false,
    Player? player,
  }) {
    final quotes = quotesFor(
      sectors: sectors,
      currentSectorId: currentSectorId,
      knowledge: knowledge,
      knownIntelOnly: knownIntelOnly,
      player: player,
    );
    final commodities = CommodityRegistry.names;
    final results = <PortPair>[];

    for (int i = 0; i < quotes.length; i++) {
      for (int j = i + 1; j < quotes.length; j++) {
        final a = quotes[i];
        final b = quotes[j];
        final legs = <TradeLeg>[];

        for (final commodity in commodities) {
          // A -> B: buy from A (A sells), sell to B (B buys).
          if (a.sells(commodity) && b.buys(commodity)) {
            final cost = a.askFor(commodity);
            final revenue = b.bidFor(commodity);
            if (revenue - cost > 0) {
              legs.add(TradeLeg(
                commodity: commodity,
                source: a,
                target: b,
                unitCost: cost,
                unitRevenue: revenue,
                sourceStock: a.stockKnown ? a.stockOf(commodity) : null,
                targetDemand: b.stockKnown ? b.appetiteFor(commodity) : null,
              ));
            }
          }
          // B -> A: buy from B (B sells), sell to A (A buys).
          if (b.sells(commodity) && a.buys(commodity)) {
            final cost = b.askFor(commodity);
            final revenue = a.bidFor(commodity);
            if (revenue - cost > 0) {
              legs.add(TradeLeg(
                commodity: commodity,
                source: b,
                target: a,
                unitCost: cost,
                unitRevenue: revenue,
                sourceStock: b.stockKnown ? b.stockOf(commodity) : null,
                targetDemand: a.stockKnown ? a.appetiteFor(commodity) : null,
              ));
            }
          }
        }

        if (legs.isEmpty) continue;

        final pathAB =
            PathfindingService.findPath(sectors, a.sectorId, b.sectorId);
        if (pathAB == null) continue;
        final hopsBetween = pathAB.length - 1;

        final pathA =
            PathfindingService.findPath(sectors, currentSectorId, a.sectorId);
        final pathB =
            PathfindingService.findPath(sectors, currentSectorId, b.sectorId);
        final hopsToA = pathA != null ? pathA.length - 1 : 9999;
        final hopsToB = pathB != null ? pathB.length - 1 : 9999;

        results.add(PortPair(
          portA: a,
          portB: b,
          hopsBetween: hopsBetween,
          hopsFromCurrent: math.min(hopsToA, hopsToB),
          legs: legs,
        ));
      }
    }
    return results;
  }

  /// The best single trade reachable from [currentSectorId] with [availableHolds]
  /// of space and [credits] to spend.
  ///
  /// Ranked by profit per hop travelled, not by raw profit, so a fat trade ten
  /// jumps away does not beat a slightly smaller one next door. Stock and
  /// appetite cap the units exactly as the pair list does.
  static BestTrade? bestTradeFromHere({
    required List<Sector> sectors,
    required int currentSectorId,
    required int availableHolds,
    required int credits,
    Map<int, SectorKnowledge> knowledge = const {},
    bool knownIntelOnly = false,
    Player? player,
  }) {
    final pairs = findPairs(
      sectors: sectors,
      currentSectorId: currentSectorId,
      knowledge: knowledge,
      knownIntelOnly: knownIntelOnly,
      player: player,
    );
    return bestTradeFromPairs(
      pairs: pairs,
      sectors: sectors,
      currentSectorId: currentSectorId,
      availableHolds: availableHolds,
      credits: credits,
    );
  }

  /// [bestTradeFromHere] over pairs a caller already computed.
  ///
  /// Exists because a screen showing both the pair list and the headline trade
  /// would otherwise pay for the same O(ports² × path) search twice.
  static BestTrade? bestTradeFromPairs({
    required List<PortPair> pairs,
    required List<Sector> sectors,
    required int currentSectorId,
    required int availableHolds,
    required int credits,
  }) {
    if (availableHolds <= 0) return null;
    // One BFS from here, then O(1) lookups, instead of one BFS per leg.
    final parents = PathfindingService.bfsParents(sectors, currentSectorId);
    int? hopsTo(int id) => id == currentSectorId
        ? 0
        : PathfindingService.distanceInTree(parents, id);

    BestTrade? best;
    for (final pair in pairs) {
      for (final leg in pair.legs) {
        final toSource = hopsTo(leg.source.sectorId);
        if (toSource == null) continue;
        var units = leg.unitsFor(availableHolds);
        if (leg.unitCost > 0) {
          units = math.min(units, (credits / leg.unitCost).floor());
        }
        if (units <= 0) continue;
        final candidate = BestTrade(
          leg: leg,
          units: units,
          profit: units * leg.profitPerUnit,
          hopsToSource: toSource,
          hopsSourceToTarget: pair.hopsBetween,
        );
        if (best == null ||
            candidate.profitPerHop > best.profitPerHop ||
            (candidate.profitPerHop == best.profitPerHop &&
                candidate.profit > best.profit)) {
          best = candidate;
        }
      }
    }
    return best;
  }

  static List<PortPair> filterAndSort({
    required List<PortPair> pairs,
    bool twoWayOnly = false,
    int? maxHopsBetween,
    String? commodityFilter,
    PortPairSort sortBy = PortPairSort.twoWay,
  }) {
    var filtered = pairs.where((p) {
      if (twoWayOnly && !p.isTwoWay) return false;
      if (maxHopsBetween != null && p.hopsBetween > maxHopsBetween) {
        return false;
      }
      if (commodityFilter != null) {
        final hasCommodity = p.legs.any((l) => l.commodity == commodityFilter);
        if (!hasCommodity) return false;
      }
      return true;
    }).toList();

    filtered.sort((a, b) {
      switch (sortBy) {
        case PortPairSort.twoWay:
          final tw = (b.isTwoWay ? 1 : 0).compareTo(a.isTwoWay ? 1 : 0);
          if (tw != 0) return tw;
          final rp = b.roundTripProfitPerHop.compareTo(a.roundTripProfitPerHop);
          if (rp != 0) return rp;
          return a.hopsBetween.compareTo(b.hopsBetween);
        case PortPairSort.roundTrip:
          final rp =
              b.roundTripProfitPerUnit.compareTo(a.roundTripProfitPerUnit);
          if (rp != 0) return rp;
          return b.roundTripProfitPerHop.compareTo(a.roundTripProfitPerHop);
        case PortPairSort.profitPerHop:
          final ph = b.roundTripProfitPerHop.compareTo(a.roundTripProfitPerHop);
          if (ph != 0) return ph;
          return b.roundTripProfitPerUnit.compareTo(a.roundTripProfitPerUnit);
        case PortPairSort.hopsBetween:
          final hb = a.hopsBetween.compareTo(b.hopsBetween);
          if (hb != 0) return hb;
          return b.roundTripProfitPerHop.compareTo(a.roundTripProfitPerHop);
        case PortPairSort.hopsFromCurrent:
          final hc = a.hopsFromCurrent.compareTo(b.hopsFromCurrent);
          if (hc != 0) return hc;
          return b.roundTripProfitPerHop.compareTo(a.roundTripProfitPerHop);
      }
    });

    return filtered;
  }
}
