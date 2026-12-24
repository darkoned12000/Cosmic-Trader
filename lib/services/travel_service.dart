import 'package:cosmic_trader/data/models/player.dart';
import 'package:cosmic_trader/data/models/sector.dart';
import 'package:cosmic_trader/services/energy_service.dart';
import 'package:cosmic_trader/services/npc_ai/pathfinding_service.dart';

/// How a pilot covers a route.
enum TravelMode {
  /// One warp per hop along the shortest path, entering every sector on it.
  /// This is what normal engines do, and it is what fills in the map.
  standard,

  /// One jump straight to the destination, bypassing the path.
  ///
  /// No transwarp drive exists in the game yet. The mode is implemented and
  /// tested now so the drive is a caller change rather than a rework of the
  /// travel rules when it lands.
  transwarp,
}

/// One arrival: the sector entered and what it cost to enter it.
class TravelHop {
  const TravelHop(this.sectorId, this.energyCost);
  final int sectorId;
  final int energyCost;
}

/// What actually happened when a plan met an energy pool.
class TravelRun {
  const TravelRun({
    required this.from,
    required this.hops,
    required this.energySpent,
    required this.complete,
  });

  final int from;
  final List<TravelHop> hops;
  final int energySpent;

  /// False when the energy pool ran out before the destination.
  final bool complete;

  bool get moved => hops.isNotEmpty;

  /// The last sector reached (the origin when nothing moved).
  int get lastSectorId => hops.isEmpty ? from : hops.last.sectorId;
}

/// A planned trip: the arrivals in order and what each costs.
class TravelPlan {
  const TravelPlan({
    required this.mode,
    required this.from,
    required this.to,
    required this.hops,
    required this.reachable,
  });

  final TravelMode mode;
  final int from;
  final int to;
  final List<TravelHop> hops;

  /// False when the warp graph has no route at all.
  final bool reachable;

  int get hopCount => hops.length;

  int get totalEnergy => hops.fold(0, (sum, hop) => sum + hop.energyCost);

  /// The full path including the origin.
  List<int> get path => [from, ...hops.map((hop) => hop.sectorId)];

  /// Splits the plan at the last hop [energy] can pay for.
  ///
  /// A prefix rather than all-or-nothing: a pilot halfway across the galaxy
  /// should end up as far as their tank takes them, with the shortfall
  /// reported, instead of being refused at the origin. The caller decides how
  /// to say it.
  TravelRun runWith(int energy) {
    var spent = 0;
    final done = <TravelHop>[];
    for (final hop in hops) {
      if (spent + hop.energyCost > energy) {
        return TravelRun(
          from: from,
          hops: done,
          energySpent: spent,
          complete: false,
        );
      }
      spent += hop.energyCost;
      done.add(hop);
    }
    return TravelRun(
      from: from,
      hops: done,
      energySpent: spent,
      complete: true,
    );
  }
}

/// Plans travel so the map, the warp console and the charge cannot disagree.
///
/// The two modes are deliberately one function: a direct jump and a hop-by-hop
/// trip are the same route priced differently, and keeping them apart is how
/// one of them ends up free (which the galaxy map's direct move already was).
class TravelService {
  TravelService._();

  static TravelPlan plan({
    required List<Sector> sectors,
    required int from,
    required int to,
    required Player player,
    TravelMode mode = TravelMode.standard,
    Set<int> avoid = const {},
  }) {
    final route = (avoid.isEmpty
            ? PathfindingService.findPath(sectors, from, to)
            : PathfindingService.findPathAvoiding(sectors, from, to, avoid)) ??
        const <int>[];
    if (route.isEmpty) {
      return TravelPlan(
        mode: mode,
        from: from,
        to: to,
        hops: const [],
        reachable: false,
      );
    }

    final hopCount = route.length - 1;
    // One hop's price, charged per hop. Engine efficiency is constant along
    // the trip, and per-hop rounding is what the warp console already does -
    // summing a whole-route quote instead would make the two disagree by a
    // credit or two.
    final perHop = EnergyService.warpCost(player, hops: 1);

    switch (mode) {
      case TravelMode.standard:
        return TravelPlan(
          mode: mode,
          from: from,
          to: to,
          reachable: true,
          hops: [
            for (final id in route.skip(1)) TravelHop(id, perHop),
          ],
        );
      case TravelMode.transwarp:
        // Priced at exactly what flying the route would cost: the drive buys
        // time, not a discount. Its own cost rule (a premium, a flat fee, an
        // interdiction cost) is a balance decision that does not exist yet,
        // and this is the one placeholder that cannot silently undercut
        // normal travel.
        return TravelPlan(
          mode: mode,
          from: from,
          to: to,
          reachable: true,
          hops: [
            if (hopCount > 0) TravelHop(to, perHop * hopCount),
          ],
        );
    }
  }
}
