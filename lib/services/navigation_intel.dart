import 'package:cosmic_trader/data/models/player.dart';
import 'package:cosmic_trader/data/models/sector.dart';
import 'package:cosmic_trader/data/models/sector_knowledge.dart';
import 'package:cosmic_trader/services/energy_service.dart';

/// The "nearest known…" queries the Navigation Computer offers.
enum NearestKind {
  port,
  hardwareEmporium,
  unvisited,
  ownedPort,
  safeZone,
}

/// One search result, with why it matched so the UI does not have to guess.
class NavigationHit {
  const NavigationHit({
    required this.sector,
    required this.knowledge,
    required this.reason,
    required this.hops,
  });

  final Sector sector;
  final SectorKnowledge? knowledge;
  final String reason;
  final int? hops;
}

/// One warning on a planned route.
class RouteWarning {
  const RouteWarning(this.sectorId, this.message);
  final int sectorId;
  final String message;
}

/// A planned jump: the path, what it costs, and what is known to be on it.
class RoutePreview {
  const RoutePreview({
    required this.path,
    required this.energyCost,
    required this.warnings,
  });

  final List<int> path;

  /// Energy for the whole route, engine-adjusted.
  final int energyCost;

  final List<RouteWarning> warnings;

  int get hops => path.isEmpty ? 0 : path.length - 1;
  bool get isReachable => path.isNotEmpty;

  /// True when any hop beyond the first has no recorded intel.
  bool get crossesUncharted => warnings.any((w) => w.message == 'Uncharted');
}

/// Pure reading, searching and routing over one galaxy plus one pilot's log.
///
/// Every answer obeys the same fog rule: a sector id and its adjacency are
/// always knowable, but a sector's name, contents and prices are only returned
/// for a sector the pilot has actually visited. A "nearest port" that scanned
/// every sector would hand the player the whole galaxy through a search box.
class NavigationIntel {
  NavigationIntel({
    required this.sectors,
    required this.knowledge,
    required this.currentSectorId,
    required this.fedSpaceEnd,
  });

  final List<Sector> sectors;
  final Map<int, SectorKnowledge> knowledge;
  final int currentSectorId;
  final int fedSpaceEnd;

  late final Map<int, Sector> _byId = {
    for (final s in sectors) s.id: s,
  };

  late final Map<int, int> _parents = _bfsParents();

  late final Map<int, int> _hops = _bfsHops();

  Map<int, int> _bfsParents() {
    final parents = <int, int>{currentSectorId: -1};
    final queue = <int>[currentSectorId];
    var head = 0;
    while (head < queue.length) {
      final cur = queue[head++];
      final sector = _byId[cur];
      if (sector == null) continue;
      for (final next in sector.warpRoutes) {
        if (!_byId.containsKey(next) || parents.containsKey(next)) continue;
        parents[next] = cur;
        queue.add(next);
      }
    }
    return parents;
  }

  /// Hop distance from the current sector for every reachable sector.
  ///
  /// A separate BFS from [_bfsParents] rather than walking each path back: the
  /// parent walk is O(path) per sector and O(n²) on a long galaxy, while this
  /// is O(sectors + warps) once.
  Map<int, int> _bfsHops() {
    final hops = <int, int>{currentSectorId: 0};
    final queue = <int>[currentSectorId];
    var head = 0;
    while (head < queue.length) {
      final cur = queue[head++];
      final d = hops[cur]!;
      final sector = _byId[cur];
      if (sector == null) continue;
      for (final next in sector.warpRoutes) {
        if (!_byId.containsKey(next) || hops.containsKey(next)) continue;
        hops[next] = d + 1;
        queue.add(next);
      }
    }
    return hops;
  }

  /// Hops from the current sector, or null when the sector is unreachable.
  int? hopsTo(int sectorId) => _hops[sectorId];

  Sector? sectorById(int id) => _byId[id];

  bool isVisited(int sectorId) => knowledge[sectorId]?.visited ?? false;

  int get totalSectors => sectors.length;

  /// Sectors with any record at all: seen, entered or with intel.
  int get knownSectors => knowledge.values.where((k) => k.known).length;

  /// Sectors the pilot has physically entered.
  int get visitedSectors => knowledge.values.where((k) => k.visited).length;

  double get exploredFraction =>
      totalSectors == 0 ? 0 : knownSectors / totalSectors;

  /// The log's entries, most recently visited first.
  List<SectorKnowledge> recentJumps({int limit = 10}) {
    final rows = knowledge.values
        .where((k) => k.lastVisited != null || k.lastSeenTick != null)
        .toList()
      ..sort((a, b) {
        final ta = a.lastVisited?.millisecondsSinceEpoch ??
            (a.lastSeenTick ?? 0) * 1000;
        final tb = b.lastVisited?.millisecondsSinceEpoch ??
            (b.lastSeenTick ?? 0) * 1000;
        if (ta != tb) return tb.compareTo(ta);
        return a.sectorId.compareTo(b.sectorId);
      });
    return rows.take(limit).toList();
  }

  /// Sectors found for the first time, newest first.
  List<SectorKnowledge> recentDiscoveries({int limit = 10}) {
    final rows = knowledge.values.where((k) => k.discovered).toList()
      ..sort((a, b) {
        final ta = a.firstDiscovered?.millisecondsSinceEpoch ?? 0;
        final tb = b.firstDiscovered?.millisecondsSinceEpoch ?? 0;
        if (ta != tb) return tb.compareTo(ta);
        return a.sectorId.compareTo(b.sectorId);
      });
    return rows.take(limit).toList();
  }

  /// Nearest sector of [kind] by warp distance, or null if none is known.
  ///
  /// Ties break on the lower sector id so the answer is stable across runs.
  int? nearest(NearestKind kind) {
    int? best;
    var bestHops = 1 << 30;
    for (final sector in sectors) {
      final hops = hopsTo(sector.id);
      if (hops == null) continue;
      if (!_matchesNearest(kind, sector)) continue;
      if (hops < bestHops ||
          (hops == bestHops && (best == null || sector.id < best))) {
        best = sector.id;
        bestHops = hops;
      }
    }
    return best;
  }

  bool _matchesNearest(NearestKind kind, Sector sector) {
    final k = knowledge[sector.id];
    final visited = k?.visited ?? false;
    final intel = k?.intel;
    switch (kind) {
      case NearestKind.port:
        if (!visited) return false;
        return intel?.hasPort ?? sector.hasPort;
      case NearestKind.hardwareEmporium:
        if (!visited) return false;
        return intel != null
            ? intel.hardwareEmporium
            : (sector.port?.isHardwareEmporium ?? false);
      case NearestKind.unvisited:
        return !visited;
      case NearestKind.ownedPort:
        if (!visited) return false;
        return intel != null
            ? intel.ownedPort
            : (sector.port?.isOwned ?? false);
      case NearestKind.safeZone:
        return fedSpaceEnd > 0 && sector.id <= fedSpaceEnd;
    }
  }

  /// Searches by id, name, note, tag, port type/owner and hazard.
  ///
  /// [tags] is an AND filter: a sector must carry every selected tag. An empty
  /// [query] with no tags returns nothing rather than the whole galaxy.
  List<NavigationHit> search(String query, {Set<SectorTag> tags = const {}}) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty && tags.isEmpty) return const [];

    final hits = <NavigationHit>[];
    for (final sector in sectors) {
      final k = knowledge[sector.id];
      final visited = k?.visited ?? false;
      final intel = k?.intel;

      if (tags.isNotEmpty && !tags.every((t) => k?.tags.contains(t) ?? false)) {
        continue;
      }

      String? reason;
      if (q.isEmpty) {
        reason = 'Tag';
      } else if (sector.id.toString().contains(q)) {
        reason = 'Sector ID';
      } else if (visited && sector.name.toLowerCase().contains(q)) {
        reason = 'Name';
      } else if (k != null && k.notes.toLowerCase().contains(q)) {
        reason = 'Note';
      } else if (k != null &&
          k.tags.any((t) => t.label.toLowerCase().contains(q))) {
        reason = 'Tag';
      } else if (visited) {
        // Detailed facts are only known once the pilot has been there. The
        // intel snapshot wins over live data when present: it is what they
        // actually saw, even if the port has changed since.
        final port = sector.port;
        if (intel != null) {
          if ((intel.portName ?? '').toLowerCase().contains(q)) {
            reason = 'Port';
          } else if ((intel.portClass ?? '').toLowerCase().contains(q)) {
            reason = 'Port type';
          } else if ((intel.portOwner ?? '').toLowerCase().contains(q)) {
            reason = 'Port owner';
          } else if (intel.navHaz && 'nav hazard'.contains(q)) {
            reason = 'Nav hazard';
          } else if ((intel.anomaly ?? '').toLowerCase().contains(q)) {
            reason = 'Anomaly';
          }
        } else if (port != null) {
          if (port.name.toLowerCase().contains(q)) {
            reason = 'Port';
          } else if (port.portClass.name.toLowerCase().contains(q)) {
            reason = 'Port type';
          } else if ((port.owner ?? '').toLowerCase().contains(q)) {
            reason = 'Port owner';
          }
        }
        reason ??= _liveHazardReason(sector, q);
      }

      if (reason != null) {
        hits.add(NavigationHit(
          sector: sector,
          knowledge: k,
          reason: reason,
          hops: hopsTo(sector.id),
        ));
      }
    }
    hits.sort((a, b) {
      final ha = a.hops ?? 1 << 30;
      final hb = b.hops ?? 1 << 30;
      if (ha != hb) return ha.compareTo(hb);
      return a.sector.id.compareTo(b.sector.id);
    });
    return hits.take(50).toList();
  }

  String? _liveHazardReason(Sector sector, String q) {
    if (sector.navHaz && 'nav hazard'.contains(q)) return 'Nav hazard';
    if (sector.anomaly != null && sector.anomaly!.toLowerCase().contains(q)) {
      return 'Anomaly';
    }
    return null;
  }

  /// Builds the jump plan to [targetSectorId] for [player].
  RoutePreview routeTo(int targetSectorId, Player player) {
    if (targetSectorId == currentSectorId) {
      return const RoutePreview(path: [], energyCost: 0, warnings: []);
    }
    if (!_parents.containsKey(targetSectorId)) {
      return const RoutePreview(path: [], energyCost: 0, warnings: []);
    }

    final path = <int>[targetSectorId];
    var cur = targetSectorId;
    while (cur != currentSectorId) {
      cur = _parents[cur]!;
      path.add(cur);
    }
    final ordered = path.reversed.toList();
    final hops = ordered.length - 1;

    final warnings = <RouteWarning>[];
    for (var i = 1; i < ordered.length; i++) {
      final id = ordered[i];
      final k = knowledge[id];
      final intel = k?.intel;
      final visited = k?.visited ?? false;
      if (!visited && intel == null) {
        warnings.add(RouteWarning(id, 'Uncharted'));
        continue;
      }
      if (intel == null) continue;
      if (intel.hasHazard) {
        warnings.add(RouteWarning(
            id,
            intel.anomaly != null
                ? 'Anomaly: ${intel.anomaly}'
                : 'Nav hazard'));
      }
      if (intel.drones > 0) {
        warnings.add(RouteWarning(
            id,
            'Drone screen: ${intel.droneOwner ?? 'unknown owner'}'
            '${intel.droneStance != null ? ' (${intel.droneStance})' : ''}'));
      }
      if (intel.pirateCount > 0) {
        warnings.add(RouteWarning(id, 'Pirates reported'));
      }
    }

    return RoutePreview(
      path: ordered,
      energyCost: EnergyService.warpCost(player, hops: hops < 1 ? 1 : hops),
      warnings: warnings,
    );
  }
}
