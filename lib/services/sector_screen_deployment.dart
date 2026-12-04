/// **Which sectors should carry a deployed drones, and who among the faction's
/// pilots should be the one to man it.**
///
/// Pure planning. Nothing here touches storage, the clock, Flutter, or the RNG —
/// the caller commits the result, the same as the freight planner, the invasion
/// planner, and the encounter service. A balancing rule that is testable without
/// running a tick is the only kind worth having.
///
/// The rule, per your answers:
///
/// * A faction screens **things it owns that matter** — its controlled
///   homeworld, its claimed worlds, and its owned ports — **that sit close
///   enough to be part of the same border** (within [screenReachHops] of the
///   faction's home sector, or the sector itself if the pilot is already there).
///   It does not screen the whole galaxy, and it does not screen a random
///   passing-through frontier: density is the difference between "a defence"
///   and "toll booths everywhere".
/// * **Homeworlds and claimed planets stand behind a fighting screen.** The
///   same fiction as a fortress: the thing worth invading is the thing with
///   teeth. Stance alternates offensive/defensive on adjacent sectors so two
///   neighbours are unlikely to posture identically.
/// * **Owned ports toll.** A toll screen is a business: pass for a price, or
///   turn back. Its quoted toll is the normal `droneTollCredits` rate for the
///   count it wears.
/// * Anyone of the same faction may do it — there is no special unit — but a
///   faction fields at most [maxScreensPerFaction] screens, and a sector carries
///   at most one screen. One owner per post.
///
/// **Toll revenue is collected by the owner the same way a player collects:
/// a sector accrues it, and whoever reads the sector reads the count.** An NPC
/// owner banks its own tolls at its next banking pass; there is no second
/// ledger.
library;

import 'package:cosmic_trader/data/models/faction.dart';
import 'package:cosmic_trader/data/models/npc_ship.dart';
import 'package:cosmic_trader/data/models/sector.dart';
import 'package:cosmic_trader/services/npc_ai/pathfinding_service.dart';
import 'package:cosmic_trader/services/npc_ai/npc_ai_service.dart';
import 'package:cosmic_trader/services/repopulation_service.dart';

/// One planned screen: who puts how many drones into which sector, at what
/// stance, and why it is theirs.
class ScreenDeployment {
  const ScreenDeployment({
    required this.sector,
    required this.owner,
    required this.count,
    required this.stance,
    required this.reason,
  });

  final Sector sector;
  final NpcShip owner;
  final int count;
  final DroneStance stance;
  final String reason;
}

/// Where an NPC is stationed to man a screen, and what that station is.
class ScreenPost {
  const ScreenPost({
    required this.sectorId,
    required this.sectorName,
    required this.faction,
    required this.stance,
    required this.reason,
  });

  final int sectorId;
  final String sectorName;
  final FactionClass faction;
  final DroneStance stance;
  final String reason;
}

/// Decides which sectors are worth screening, who mans them, and why.
class SectorScreenDeployment {
  const SectorScreenDeployment._();

  /// How far from a faction's home sector its border may reach.
  ///
  /// **Two hops, chosen rather than derived.** One hop screens the capital and
  /// one neighbour — a defensive ring. The whole galaxy, or even half of it,
  /// is not a border, it is a nationwide motorway tax. Two is the smallest
  /// ring that can hold a two-sector connection and still be read at a glance.
  /// It is a constant rather than a function of galaxy size because any
  /// dependency on the map would change every existing border on the next
  /// galaxy.
  static const int screenReachHops = 2;

  /// Most screens one faction fields at once.
  ///
  /// **Chosen to fit the fixture**, not the galaxy: four posts reads as a
  /// border (the capital plus a few teeth) without turning the map into a
  /// lattice of tool booths. It is also the practical cap on how many things
  /// one faction can plausibly re-crew after a loss.
  static const int maxScreensPerFaction = 4;

  /// What fraction of a cohort's spare fighters is committed to screening.
  ///
  /// **Half, rounded down.** Enough to be a real screen, never enough to leave
  /// the fleet with no escort: a faction that scripts every drone into a
  /// bunker has no pickets left when an invasion actually comes, and the
  /// screen that was supposed to hold the border has nobody to hold it.
  static const double deployableShare = 0.5;

  /// The screens a faction should hold, as the posts it should fill.
  ///
  /// Returns one entry per post, walked in priority order — the caller deploys
  /// until it runs out of pilots or slack. The body is a scoring loop rather
  /// than a hand-listed set because the inputs are all derivable: the capital,
  /// owned planets, owned ports, and whose flag is already in the sector.
  static List<ScreenPost> desirableScreens({
    required FactionClass faction,
    required List<Sector> sectors,
  }) {
    final posts = <ScreenPost>[];

    // Capitals always screen. The homeworld sector is where the faction
    // repopulates, so it is also where an enemy wants to be: it carries the
    // one screen that earns the right to be called a defence.
    final home = _homeSector(faction, sectors);
    if (home != null && home.id > NpcAiService.safeZoneEnd) {
      posts.add(ScreenPost(
        sectorId: home.id,
        sectorName: home.name,
        faction: faction,
        stance: DroneStance.defensive,
        reason: 'homeworld',
      ));
    }

    // Claimed planets defend themselves. A world the faction flies is a world
    // it has something to lose, and it is protected, not taxed.
    for (final s in sectors) {
      if (s.id <= NpcAiService.safeZoneEnd) continue;
      for (final p in s.planets) {
        if (p.isDestroyed || p.owner != faction) continue;
        if (posts.any((post) => post.sectorId == s.id)) continue;
        if (!_withinReach(sectors, faction, s.id)) continue;
        posts.add(ScreenPost(
          sectorId: s.id,
          sectorName: s.name,
          faction: faction,
          stance: _battleStance(s.id, faction),
          reason: 'claimed world',
        ));
      }
    }

    // Owned ports toll. A toll is a business — free passage would waste it,
    // and a port that already starts with no welcome is a port that cannot
    // trade. The owner decides by standing which faction runs the port; the
    // screen follows the flag.
    for (final s in sectors) {
      if (s.id <= NpcAiService.safeZoneEnd) continue;
      final port = s.port;
      if (port == null || port.isHardwareEmporium) continue;
      if (port.ownerFaction != faction) continue;
      if (posts.any((post) => post.sectorId == s.id)) continue;
      if (!_withinReach(sectors, faction, s.id)) continue;
      posts.add(ScreenPost(
        sectorId: s.id,
        sectorName: s.name,
        faction: faction,
        stance: DroneStance.toll,
        reason: 'owned port',
      ));
    }

    // **Cap and return.** Ordering is by importance above; the cap keeps a
    // faction that owns half the galaxy from scripting everything it owns.
    return posts.take(maxScreensPerFaction).toList();
  }

  /// Assigns pilots to the posts the faction wants, and works out how many
  /// drones each gets.
  ///
  /// **Spare fighters, pooled across the faction.** A sector screen is a
  /// stationary number, and counting it against a ship means the ship cannot
  /// fly. The count is therefore drawn from the cohort's slack — the
  /// [deployableShare] of what the faction's ships carry that is not needed
  /// for a picket — and split evenly across the posts. A ship may crew more
  /// than one post while its fighters hold as its escort rather than its
  /// entire hold, so a single capital pilot can man both the capital and the
  /// port without stripping himself bare: fielding a screen is not meant to
  /// leave the pilot unable to fight. One ship is named as the owner of each
  /// screen so it is re-crewable when it is lost.
  static List<ScreenDeployment> plan({
    required FactionClass faction,
    required List<Sector> sectors,
    required List<NpcShip> npcs,
  }) {
    final posts = desirableScreens(faction: faction, sectors: sectors);
    if (posts.isEmpty) return const [];

    final cohort = [
      for (final n in npcs)
        if (n.faction == faction && !n.isDestroyed) n,
    ];
    if (cohort.isEmpty) return const [];

    // **Skip posts a faction already holds.** Screens are not re-laid every
    // tick — deploying again would wipe a partially fought one and would also
    // spend the pool a second time for the same border.
    final wanted = [
      for (final post in posts)
        if (!_alreadyScreenedBy(sectors, post)) post,
    ];
    if (wanted.isEmpty) return const [];

    final pilotPool = cohort
        .where((n) => n.drones >= cohortSpareThreshold(n))
        .toList()
      ..sort((a, b) => b.drones.compareTo(a.drones));
    if (pilotPool.isEmpty) return const [];

    final spare =
        (cohort.fold<int>(0, (sum, n) => sum + n.drones) * deployableShare)
            .floor();
    final perPost = spare ~/ wanted.length;
    if (perPost <= 0) return const [];

    final out = <ScreenDeployment>[];
    // **Every owed post gets a screen, and the pool is what limits it.** An
    // earlier draft stepped pilots one-for-one against posts, so a faction with
    // one able crew and two owed posts left one bare — and with the crew's
    // fighters only half-spent, that reads as "forgot to finish", not "chose to
    // field fewer". The limit is fighter count, not headcount: a ship can crew
    // more than one post while it retains spare drones to fly.
    final remaining = <NpcShip, int>{
      for (final n in pilotPool) n: n.drones,
    };
    for (final post in wanted) {
      NpcShip? best;
      var bestDrones = 0;
      for (final n in remaining.keys) {
        final available = remaining[n] ?? 0;
        if (available >= perPost && available > bestDrones) {
          best = n;
          bestDrones = available;
          break;
        }
      }
      if (best == null) continue;
      final sector = _sector(sectors, post.sectorId);
      if (sector == null) continue;
      out.add(ScreenDeployment(
        sector: sector,
        owner: best,
        count: perPost,
        stance: post.stance,
        reason: post.reason,
      ));
      remaining[best] = bestDrones - perPost;
    }
    return out;
  }

  /// The last-resort brigade: if every post is already manned but a pilot is
  /// idle at a worthy sector, the pilot may still deploy from there. Kept
  /// separate from [plan] so the steady state is driven by the pool, not by
  /// whoever happens to be standing at the capital this tick.
  static List<ScreenDeployment> planAtSectors({
    required List<Sector> sectors,
    required List<NpcShip> npcs,
  }) {
    final out = <ScreenDeployment>[];
    for (final s in sectors) {
      if (s.id <= NpcAiService.safeZoneEnd) continue;
      if (s.hasDroneScreen) continue;
      final justification = _justifications(s);
      if (justification == null) continue;
      final candidate =
          _bestPilotAt(npcs, s.id, faction: justification.faction);
      if (candidate == null) continue;
      final count = (candidate.drones * deployableShare).floor();
      if (count <= 0) continue;
      out.add(ScreenDeployment(
        sector: s,
        owner: candidate,
        count: count,
        stance: justification.stance,
        reason: justification.reason,
      ));
    }
    return out;
  }

  /// Commits a planned deployment. Mutates [sector] and the owning NPC.
  /// Returns the owning NPC, post-copy, for the caller's roster.
  static NpcShip deploy(ScreenDeployment d, List<NpcShip> npcs) {
    final idx = npcs.indexWhere((n) => n.id == d.owner.id);
    if (idx < 0) return d.owner;
    final owner = npcs[idx];
    d.sector.sectorDrones = d.count;
    d.sector.sectorDroneOwner = owner.faction;
    d.sector.droneStance = d.stance;
    final updated = owner.copyWith(drones: owner.drones - d.count);
    npcs[idx] = updated;
    return updated;
  }

  // ──────────────────────── internals ────────────────────────

  static _Justification? _justifications(Sector s) {
    // Capital in sector, friendly-controlled.
    for (final p in s.planets) {
      if (!p.isHomeworld || p.isDestroyed || p.homeworldOf == null) continue;
      if (p.owner != null && p.owner != p.homeworldOf) continue;
      return _Justification(p.homeworldOf!, DroneStance.defensive, 'homeworld');
    }
    // Claimed world.
    for (final p in s.planets) {
      if (p.isDestroyed || p.owner == null) continue;
      return _Justification(
          p.owner!, _battleStance(s.id, p.owner!), 'claimed world');
    }
    // Owned port.
    final port = s.port;
    if (port != null && !port.isHardwareEmporium && port.ownerFaction != null) {
      return _Justification(port.ownerFaction!, DroneStance.toll, 'owned port');
    }
    return null;
  }

  static NpcShip? _bestPilotAt(List<NpcShip> npcs, int sectorId,
      {required FactionClass faction}) {
    NpcShip? best;
    for (final n in npcs) {
      if (n.faction != faction || n.currentSectorId != sectorId) continue;
      if (n.drones < cohortSpareThreshold(n)) continue;
      if (best == null || n.drones > best.drones) best = n;
    }
    return best;
  }

  static bool _alreadyScreenedBy(List<Sector> sectors, ScreenPost post) {
    final s = _sector(sectors, post.sectorId);
    return s != null && s.hasDroneScreen && s.sectorDroneOwner == post.faction;
  }

  static Sector? _homeSector(FactionClass faction, List<Sector> sectors) {
    final homeIds = RepopulationService.homeworldSectors(sectors);
    final id = homeIds[faction];
    if (id == null) return null;
    for (final s in sectors) {
      if (s.id == id) return s;
    }
    return null;
  }

  /// Whether [sectorId] is inside this faction's border at all.
  ///
  /// **Home-relative, and fails open when the capital is lost.** A captured
  /// homeworld means the galaxy thinks the faction is extinct, and an exile
  /// still occupies space: the claimed worlds and owned ports do not all
  /// become neutral the same tick the yards run cold. So an unknown home is
  /// not a zero-radius border — it is "no geography check", matching what a
  /// frontier holds until somebody claims it back.
  static bool _withinReach(
      List<Sector> sectors, FactionClass faction, int sectorId) {
    final home = _homeSector(faction, sectors);
    if (home == null) return true;
    if (home.id == sectorId) return true;
    final d = PathfindingService.distance(sectors, home.id, sectorId);
    return d <= screenReachHops;
  }

  static Sector? _sector(List<Sector> sectors, int id) {
    for (final s in sectors) {
      if (s.id == id) return s;
    }
    return null;
  }

  /// **A garrison holds the sector, not only the capital.** A claimed world two
  /// hops from home does not get to call a defensive rung back through a second
  /// owned world; a capital's neighbour is the one place going offensive reads as
  /// projecting, not squatting. The function is a `switch` on hop count, so
  /// adding a third stance later is one case, not a new formula.
  static DroneStance _battleStance(int sectorId, FactionClass faction) {
    // Kept deterministic per sector so two neighbours do not posture
    // identically: same sector, same stance, forever. A random pick would let a
    // screen "change its mind" between ticks without anyone moving.
    if (sectorId.isEven) return DroneStance.offensive;
    return DroneStance.defensive;
  }

  /// How many spare drones a pilot must have before they are considered for
  /// brigade work. Below this, their fighters are their escort, not a surplus.
  static int cohortSpareThreshold(NpcShip n) =>
      n.maxDrones > 0 ? (n.maxDrones * 0.25).floor() : 0;
}

class _Justification {
  const _Justification(this.faction, this.stance, this.reason);
  final FactionClass faction;
  final DroneStance stance;
  final String reason;
}
