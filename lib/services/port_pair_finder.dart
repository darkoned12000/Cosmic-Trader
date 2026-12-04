import 'package:cosmic_trader/data/models/commodity.dart';
import 'package:cosmic_trader/data/models/sector.dart';
import 'package:cosmic_trader/services/npc_ai/pathfinding_service.dart';

class TradeLeg {
  final String commodity;
  final Sector buySector; // player buys here (port sells)
  final Sector sellSector; // player sells here (port buys)
  final double buyPrice;
  final double sellPrice;

  const TradeLeg({
    required this.commodity,
    required this.buySector,
    required this.sellSector,
    required this.buyPrice,
    required this.sellPrice,
  });

  double get profitPerUnit => sellPrice - buyPrice;
}

class PortPair {
  final Sector portA;
  final Sector portB;
  final int hopsBetween;
  final int hopsFromCurrent;
  final List<TradeLeg> legs; // profitable legs in either direction

  const PortPair({
    required this.portA,
    required this.portB,
    required this.hopsBetween,
    required this.hopsFromCurrent,
    required this.legs,
  });

  bool get isTwoWay {
    final aToB = legs.any((l) => l.buySector.id == portA.id);
    final bToA = legs.any((l) => l.buySector.id == portB.id);
    return aToB && bToA;
  }

  List<TradeLeg> get aToBLegs =>
      legs.where((l) => l.buySector.id == portA.id).toList();
  List<TradeLeg> get bToALegs =>
      legs.where((l) => l.buySector.id == portB.id).toList();

  double get bestAToBProfit => aToBLegs.isEmpty
      ? 0
      : aToBLegs.map((l) => l.profitPerUnit).reduce((a, b) => a > b ? a : b);
  double get bestBToAProfit => bToALegs.isEmpty
      ? 0
      : bToALegs.map((l) => l.profitPerUnit).reduce((a, b) => a > b ? a : b);

  double get roundTripProfitPerUnit => bestAToBProfit + bestBToAProfit;

  double get roundTripProfitPerHop {
    final hops = hopsBetween * 2;
    return hops > 0 ? roundTripProfitPerUnit / hops : roundTripProfitPerUnit;
  }
}

enum PortPairSort {
  roundTrip,
  twoWay,
  profitPerHop,
  hopsBetween,
  hopsFromCurrent
}

class PortPairFinderService {
  static List<PortPair> findPairs({
    required List<Sector> sectors,
    required int currentSectorId,
  }) {
    final portSectors =
        sectors.where((s) => s.hasPort && s.port != null).toList();
    final commodities = CommodityRegistry.names;
    final results = <PortPair>[];

    for (int i = 0; i < portSectors.length; i++) {
      for (int j = i + 1; j < portSectors.length; j++) {
        final a = portSectors[i];
        final b = portSectors[j];
        final aPort = a.port!;
        final bPort = b.port!;
        final legs = <TradeLeg>[];

        for (final commodity in commodities) {
          // A -> B: buy from A (A sells), sell to B (B buys)
          if (aPort.sells(commodity) && bPort.buys(commodity)) {
            final buyPrice = aPort.getSellPrice(commodity);
            final sellPrice = bPort.getBuyPrice(commodity);
            if (sellPrice - buyPrice > 0) {
              legs.add(TradeLeg(
                commodity: commodity,
                buySector: a,
                sellSector: b,
                buyPrice: buyPrice,
                sellPrice: sellPrice,
              ));
            }
          }
          // B -> A: buy from B (B sells), sell to A (A buys)
          if (bPort.sells(commodity) && aPort.buys(commodity)) {
            final buyPrice = bPort.getSellPrice(commodity);
            final sellPrice = aPort.getBuyPrice(commodity);
            if (sellPrice - buyPrice > 0) {
              legs.add(TradeLeg(
                commodity: commodity,
                buySector: b,
                sellSector: a,
                buyPrice: buyPrice,
                sellPrice: sellPrice,
              ));
            }
          }
        }

        if (legs.isEmpty) continue;

        final pathAB = PathfindingService.findPath(sectors, a.id, b.id);
        if (pathAB == null) continue;
        final hopsBetween = pathAB.length - 1;

        final pathToA =
            PathfindingService.findPath(sectors, currentSectorId, a.id);
        final pathToB =
            PathfindingService.findPath(sectors, currentSectorId, b.id);
        final hopsToA = pathToA != null ? pathToA.length - 1 : 9999;
        final hopsToB = pathToB != null ? pathToB.length - 1 : 9999;
        final hopsFromCurrent = hopsToA < hopsToB ? hopsToA : hopsToB;

        results.add(PortPair(
          portA: a,
          portB: b,
          hopsBetween: hopsBetween,
          hopsFromCurrent: hopsFromCurrent,
          legs: legs,
        ));
      }
    }
    return results;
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
