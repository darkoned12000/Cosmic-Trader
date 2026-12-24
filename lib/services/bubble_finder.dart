import 'dart:math' as math;

import 'package:cosmic_trader/data/models/player.dart';
import 'package:cosmic_trader/data/models/sector.dart';
import 'package:cosmic_trader/data/models/sector_knowledge.dart';
import 'package:cosmic_trader/services/npc_ai/pathfinding_service.dart';
import 'package:cosmic_trader/services/port_pair_finder.dart';

/// A pocket of the warp graph bounded by bridges, as far as the pilot has
/// charted it.
///
/// Defined as a 2-edge-connected component: inside it you can fly between any
/// two sectors without crossing an edge whose removal would cut you off. That
/// is what makes it a *bubble* rather than a cluster -- a cluster can have
/// several ways out, and a bubble has a fixed number of doors.
///
/// ## Earning it
///
/// A bubble is only reported once the pilot has earned it: they have visited
/// the [gateSectorId] (the sector outside the single entrance) or at least one
/// sector inside. That is the whole point of a bubble *finder* -- the galaxy's
/// dead ends are not public. Standing in the gate and seeing that one of its
/// warps leads to a sector with no way onward is how you learn a dead end
/// exists, and it is why the interior is reported even when it has never been
/// entered.
class SectorBubble {
  const SectorBubble({
    required this.sectorIds,
    required this.chain,
    required this.portSectorIds,
    required this.exitSectorIds,
    required this.gateSectorId,
    required this.entrySectorId,
    required this.visitedSectorIds,
    required this.bestPair,
    required this.hopsFromCurrent,
  });

  final Set<int> sectorIds;

  /// The bubble's sectors from the entrance inward, BFS order. Deterministic
  /// (ties break on id) so the display does not reshuffle between builds.
  final List<int> chain;

  /// Ports in the bubble the pilot may see, sorted.
  final List<int> portSectorIds;

  /// Outside sectors this bubble connects to, one per bridge.
  final List<int> exitSectorIds;

  /// The sector on the other side of the only exit, or null when there are
  /// several doors (then there is no single gate to name).
  final int? gateSectorId;

  /// The sector inside the bubble the gate opens onto.
  final int entrySectorId;

  final Set<int> visitedSectorIds;

  /// Best two-way pair entirely inside, if any.
  final PortPair? bestPair;

  /// Hops from the pilot to the gate (or the nearest sector when there is no
  /// single gate).
  final int hopsFromCurrent;

  int get size => sectorIds.length;
  int get portCount => portSectorIds.length;
  int get exitCount => exitSectorIds.length;

  /// The classic cul-de-sac: one sector, one way in or out.
  bool get isDeadEnd => size == 1 && exitCount == 1;

  /// One door in and out, whatever the size.
  bool get isChamber => exitCount == 1;

  bool get isIsolated => exitCount == 0;

  bool contains(int sectorId) => sectorIds.contains(sectorId);
  bool isVisited(int sectorId) => visitedSectorIds.contains(sectorId);

  double get bestRoundTripPerUnit => bestPair?.roundTripProfitPerUnit ?? 0;

  /// Lowest sector id, for stable display and identity.
  int get anchorId => sectorIds.reduce(math.min);
}

/// Finds the bubbles a pilot has charted.
///
/// Structure only: the warp graph analysis uses every sector because warps are
/// drawn on the galaxy map and the pilot standing at a gate can see where its
/// neighbours lead. Ports inside a bubble are filtered by the same known-intel
/// rule as the pair finder, because *what a port pays* is not public.
class BubbleFinderService {
  BubbleFinderService._();

  static List<SectorBubble> findBubbles({
    required List<Sector> sectors,
    required int currentSectorId,
    Map<int, SectorKnowledge> knowledge = const {},
    bool knownIntelOnly = false,
    Player? player,
    List<PortPair>? pairs,
    int maxBubbles = 200,
  }) {
    if (sectors.isEmpty) return const [];
    final byId = {for (final s in sectors) s.id: s};

    // Undirected, de-duplicated adjacency. A warp listed in both sectors (or
    // twice in one) is one edge; counting it twice would hide a bridge.
    final adjacency = <int, Set<int>>{for (final s in sectors) s.id: <int>{}};
    for (final sector in sectors) {
      for (final other in sector.warpRoutes) {
        if (!byId.containsKey(other) || other == sector.id) continue;
        adjacency[sector.id]!.add(other);
        adjacency[other]!.add(sector.id);
      }
    }

    final bridges = _bridges(adjacency);

    // Components with every bridge removed.
    final componentOf = <int, int>{};
    final components = <List<int>>[];
    for (final id in adjacency.keys) {
      if (componentOf.containsKey(id)) continue;
      final index = components.length;
      final members = <int>[];
      final queue = <int>[id];
      componentOf[id] = index;
      while (queue.isNotEmpty) {
        final currentId = queue.removeLast();
        members.add(currentId);
        for (final next in adjacency[currentId]!) {
          if (bridges.contains(_edge(currentId, next))) continue;
          if (componentOf.containsKey(next)) continue;
          componentOf[next] = index;
          queue.add(next);
        }
      }
      components.add(members);
    }

    // Each bridge connects two components; record both ends as exits.
    final exits = List<List<({int inside, int outside})>>.generate(
        components.length, (_) => []);
    for (final bridge in bridges) {
      final a = bridge.$1;
      final b = bridge.$2;
      final ca = componentOf[a]!;
      final cb = componentOf[b]!;
      exits[ca].add((inside: a, outside: b));
      exits[cb].add((inside: b, outside: a));
    }

    final visited = <int>{
      for (final k in knowledge.values)
        if (k.visited) k.sectorId,
    };

    final parents = PathfindingService.bfsParents(sectors, currentSectorId);
    int hopsOf(int id) => id == currentSectorId
        ? 0
        : (PathfindingService.distanceInTree(parents, id) ?? 1 << 20);

    final quotes = PortPairFinderService.quotesFor(
      sectors: sectors,
      currentSectorId: currentSectorId,
      knowledge: knowledge,
      knownIntelOnly: knownIntelOnly,
      player: player,
    );
    final visiblePorts = quotes.map((q) => q.sectorId).toSet();

    final allPairs = pairs ??
        PortPairFinderService.findPairs(
          sectors: sectors,
          currentSectorId: currentSectorId,
          knowledge: knowledge,
          knownIntelOnly: knownIntelOnly,
          player: player,
        );
    final bestPairByComponent = <int, PortPair>{};
    for (final pair in allPairs) {
      final component = componentOf[pair.portA.sectorId];
      if (component == null || component != componentOf[pair.portB.sectorId]) {
        continue;
      }
      final current = bestPairByComponent[component];
      if (current == null ||
          pair.roundTripProfitPerUnit > current.roundTripProfitPerUnit) {
        bestPairByComponent[component] = pair;
      }
    }

    final bubbles = <SectorBubble>[];
    for (var i = 0; i < components.length; i++) {
      final members = components[i];
      final memberSet = members.toSet();
      final componentExits = exits[i];

      // The earned rule: you know a bubble because you have been at its door or
      // inside it. Merely being adjacent is not enough -- you have not seen
      // where its warps go.
      final hasVisitedInside = members.any(visited.contains);
      final hasVisitedGate =
          componentExits.any((e) => visited.contains(e.outside));
      if (!hasVisitedInside && !hasVisitedGate) continue;

      final gate =
          componentExits.length == 1 ? componentExits.single.outside : null;
      final entry = componentExits.isEmpty
          ? (members.toList()..sort()).first
          : componentExits.reduce((a, b) {
              final ha = hopsOf(a.outside);
              final hb = hopsOf(b.outside);
              if (ha != hb) return ha < hb ? a : b;
              return a.outside < b.outside ? a : b;
            }).inside;

      final chain = _chainFrom(entry, memberSet, adjacency);
      final ports = [
        for (final id in members)
          if (visiblePorts.contains(id)) id,
      ]..sort();

      final bubble = SectorBubble(
        sectorIds: memberSet,
        chain: chain,
        portSectorIds: ports,
        exitSectorIds: componentExits.map((e) => e.outside).toList()..sort(),
        gateSectorId: gate,
        entrySectorId: entry,
        visitedSectorIds: {
          for (final id in members)
            if (visited.contains(id)) id,
        },
        bestPair: bestPairByComponent[i],
        hopsFromCurrent:
            gate != null ? hopsOf(gate) : members.map(hopsOf).reduce(math.min),
      );

      // A single sector with no port and several doors is a corridor
      // waypoint, not a destination. An isolated rock is not either. Keep the
      // one-door case: that is the dead end the finder exists for.
      if (bubble.size == 1 && bubble.portCount == 0 && !bubble.isChamber) {
        continue;
      }
      bubbles.add(bubble);
    }

    bubbles.sort((a, b) {
      final hops = a.hopsFromCurrent.compareTo(b.hopsFromCurrent);
      if (hops != 0) return hops;
      final doors = a.exitCount.compareTo(b.exitCount);
      if (doors != 0) return doors;
      final profit = b.bestRoundTripPerUnit.compareTo(a.bestRoundTripPerUnit);
      if (profit != 0) return profit;
      return a.anchorId.compareTo(b.anchorId);
    });
    return bubbles.length > maxBubbles
        ? bubbles.sublist(0, maxBubbles)
        : bubbles;
  }

  /// BFS inside one component from [entry], so the display reads
  /// "gate → first sector → …".
  static List<int> _chainFrom(
      int entry, Set<int> members, Map<int, Set<int>> adjacency) {
    final order = <int>[entry];
    final seen = <int>{entry};
    final queue = <int>[entry];
    var head = 0;
    while (head < queue.length) {
      final current = queue[head++];
      final next = adjacency[current]!.where(members.contains).toList()..sort();
      for (final id in next) {
        if (!seen.add(id)) continue;
        order.add(id);
        queue.add(id);
      }
    }
    // A component is connected by definition, but a corrupt save can carry a
    // warp one way only; append anything the BFS could not reach rather than
    // dropping it from the display.
    for (final id in members) {
      if (!seen.contains(id)) order.add(id);
    }
    return order;
  }

  /// Bridges (cut edges) via Tarjan's low-link DFS.
  static Set<(int, int)> _bridges(Map<int, Set<int>> adjacency) {
    final discovery = <int, int>{};
    final low = <int, int>{};
    final bridges = <(int, int)>{};
    var time = 0;

    void dfs(int u, int? parent) {
      discovery[u] = time;
      low[u] = time;
      time++;
      for (final v in adjacency[u]!) {
        if (v == parent) continue;
        if (discovery.containsKey(v)) {
          low[u] = math.min(low[u]!, discovery[v]!);
        } else {
          dfs(v, u);
          low[u] = math.min(low[u]!, low[v]!);
          if (low[v]! > discovery[u]!) {
            bridges.add(_edge(u, v));
          }
        }
      }
    }

    for (final id in adjacency.keys) {
      if (!discovery.containsKey(id)) dfs(id, null);
    }
    return bridges;
  }

  static (int, int) _edge(int a, int b) => a < b ? (a, b) : (b, a);
}
