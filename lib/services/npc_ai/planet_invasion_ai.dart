import 'package:cosmic_trader/data/models/faction.dart';
import 'package:cosmic_trader/data/models/npc_ship.dart';
import 'package:cosmic_trader/data/models/planet.dart';
import 'package:cosmic_trader/data/models/sector.dart';
import 'package:cosmic_trader/services/invasion_service.dart';
import 'package:cosmic_trader/services/npc_ai/pathfinding_service.dart';
import 'package:cosmic_trader/services/npc_ai/planet_colony_ai.dart';
import 'package:cosmic_trader/services/world_defense_service.dart';

/// **Which worlds a faction should take, and whether its pilot can take one.**
///
/// ## The motive is economic, and the model already has the number
///
/// A world is not worth taking because it is undefended or because a faction
/// needs a capital. It is worth taking because **it is a production asset**, and
/// because of one specific output:
///
/// - **Goods** are sellable at live port prices, so a world is `credits/day`.
/// - **Drones have no liquid market.** They cannot be sold (`DECISION — no
///   selling drones` in `planets.md`); the only way a drone becomes credits is
///   the emporium at 15,000 cr + 100 scrap metal + 5 scrap tech. So a world's
///   drone output is a **military budget** — a garrison, an invasion force, and
///   loadout capacity — and *not* an income line.
///
/// Which is exactly why planets are the cheapest drones in the game, and why
/// taking one is worth more to an NPC than taking a port.
///
/// Measured, fully staffed at each track's optimum, level 1:
///
/// | type | colonists | drones/day | goods/day at live prices |
/// |---|---|---|---|
/// | Ocean | 300,000 | 3,733 | ~6.2M cr |
/// | Lava | 100,000 | 1,002 | ~2.1M cr |
/// | Mountain | 60,000 | 1,250 | ~1.1M cr |
/// | Jungle | 90,000 | 1,125 | ~1.3M cr |
/// | Terran | 45,000 | 829 | ~0.7M cr |
/// | Desert | 60,000 | 682 | ~0.45M cr |
/// | Barren | 40,000 | 381 | ~0.33M cr |
///
/// ## Capture is not denial, which is what makes the two outcomes differ
///
/// A breach strips the garrison and transfers ownership. **Production is
/// untouched** — the tracks are still staffed by colonists the invader did not
/// remove. So capturing a developed world means the *new owner* starts
/// collecting its output, and taking it is worth credits on that account alone.
///
/// The corollary decides the other branch. An undefended world with **nobody on
/// any track** produces literally zero, so taking it gains nothing and garrisoning
/// it costs drones. Those are the **plunder and destroy** worlds, and they fall
/// out of the same arithmetic as the captures rather than being a special case:
/// it is [droneRatePerDay] with the population term left in.
///
/// ## Why NPCs do not destroy a player's colony
///
/// Griefing is available — the Atomic Detonator is the player's version of it,
/// already priced at `ReputationActions.destroyWorld = -128` and charged against
/// `creatorFaction ?? owner` so it cannot be laundered by capturing first. But
/// `NpcShip.notoriety` is the AI's **threat scalar**, not a reputation, and a
/// second reputation axis on NPCs is a system this feature does not otherwise
/// need. So destruction is gated on profitability, which puts
/// plunder-and-destroy on the low-value branch and spite on nothing at all.
/// Spite, if it is ever wanted, should be its own decision with its own cost.
class PlanetInvasionAi {
  const PlanetInvasionAi._();

  /// A drone rate at or above this is a world worth garrisoning.
  ///
  /// **A rate, not a threshold on level or on ownership.** The brief this came
  /// from asked for "a level 3 or below might be best to drain and destroy";
  /// that falls out of the same arithmetic rather than being coded separately,
  /// because a low tier is only cheap when it is also *empty*, and emptiness is
  /// what the drone rate measures. A developed level-1 world out-produces an
  /// undeveloped level-6 one, because the triangle scales with colonists.
  ///
  /// 250 is chosen against the sector screen's own sizing — `citadel-info.md`
  /// records 250 as "a nuisance", ~1,000 as "a squadron and a real screen". So a
  /// world below this is not worth the garrison that defending it would demand.
  static const int minimumDroneRatePerDay = 250;

  /// How many drones the pilot must have to attempt an invasion at all.
  ///
  /// **Two `InvasionService.defaultGarrisonWave`s.** The wave is the number of
  /// drones the garrison commits per wave, so a pilot that cannot field two waves
  /// is spending its whole hold discovering it cannot win. Same reasoning as the
  /// port raid's "beat it" check, and for the same reason.
  static int get minimumAssaultDrones =>
      InvasionService.defaultGarrisonWave * 2;

  /// This world's drone output per day, at its **current** staffing.
  ///
  /// **The valuation, and every input is already on the model.** It is the sum of
  /// what the three tracks actually produce divided by the class's
  /// `colonistsPerDrone` — the same expression `Planet.droneOutput` consumes per
  /// tick, read through the non-consuming per-day form. Reading the per-*tick*
  /// getter would be wrong here twice over: it is ~1/2,880 of the figure, and it
  /// *consumes* the production remainder, so valuing a world by reading it would
  /// bank its output as a side effect of looking at it.
  static int droneRatePerDay(Planet planet) {
    final perDrone = planet.classSpec.colonistsPerDrone;
    if (perDrone <= 0) return 0;
    final total = planet.outputPerDayFor('minerals') +
        planet.outputPerDayFor('organics') +
        planet.outputPerDayFor('industrial');
    return total ~/ perDrone;
  }

  /// Every world in the galaxy, flattened out of its sectors.
  ///
  /// **Because `Planet` has no back-reference to its sector.** The sector owns
  /// `planets`, and a world can be renamed, so neither the world nor the sector
  /// is the right thing to key on — `Planet.id` is. Every caller needs the flat
  /// list, so it is built once here rather than by each caller.
  static List<Planet> allWorlds(List<Sector> sectors) {
    final out = <Planet>[];
    for (final s in sectors) {
      out.addAll(s.planets);
    }
    return out;
  }

  /// Whether a faction ought to take this world at all.
  ///
  /// Four independent refusals, and each is a different kind of wrong to skip:
  ///
  /// 1. **Not worth garrisoning** — no drone rate worth a garrison. That is the
  ///    drain-and-destroy branch's precondition, checked by the caller rather
  ///    than here, because destroying is a *different action* with a different
  ///    cost and it must never be reached by falling out of this function.
  /// 2. **Already held** — including by this faction, or the AI would go take
  ///    its own colony.
  /// 3. **The faction is at its colony cap** — the economy guard.
  /// 4. **Nothing to staff it with** — a world with no population cannot be a
  ///    colony, and a faction taking one it cannot populate has made the world
  ///    worse. (A *developed* world keeps its own people, so this only refuses
  ///    empty rocks.)
  static bool isWorthTaking(
    Planet planet, {
    required FactionClass actorFaction,
    required List<Planet> allWorlds,
  }) {
    if (planet.isDestroyed) return false;
    if (planet.owner == actorFaction) return false;
    if (droneRatePerDay(planet) < minimumDroneRatePerDay) return false;
    if (!PlanetColonyAi.mayTakeAnotherColony(
      worlds: allWorlds,
      factionName: actorFaction.name,
    )) {
      return false;
    }
    if (planet.population <= 0) {
      // An empty rock: capturing it yields nothing and garrisoning it costs
      // drones. That is the *plunder* case, not a conquest.
      return false;
    }
    return true;
  }

  /// Whether this pilot could plausibly take [planet], given what is defending it.
  ///
  /// **A dry run of the real plan, not an odds estimate.** It calls
  /// [InvasionService.plan] with this pilot's own stats and asks whether the
  /// world shoots them dead. That means this check and the execution cannot
  /// disagree — the alternative is a second opinion about who would win, and a
  /// second opinion is a second implementation.
  ///
  /// `attackerDrones` is passed in rather than read from the pilot so a convoy
  /// can be evaluated as a group, and so a test can drive the branch without
  /// inventing a ship.
  static bool canBeat(
    NpcShip npc, {
    required Planet planet,
    required int attackerDrones,
  }) {
    if (attackerDrones < minimumAssaultDrones) return false;
    final plan = InvasionService.plan(
      world: WorldDefenseStats.forWorld(planet),
      garrison: planet.activeGarrison,
      garrisonPerAttack: InvasionService.defaultGarrisonWave,
      attackerDrones: attackerDrones,
      attackerOdds: npc.shipDef.offensiveOdds,
      attackerMaxDronesPerAttack: npc.shipDef.maxDronesPerAttack,
      attackerHull: npc.hull,
      attackerMaxHull: npc.maxHull,
      attackerShields: npc.shields,
      attackerMaxShields: npc.maxShields,
    );
    return plan.breached;
  }

  /// The best world to take: the highest drone rate within reach that this pilot
  /// can actually beat.
  ///
  /// **Value first, distance second.** A world worth four times as much four hops
  /// further away is worth taking, because a faction's whole reason for holding
  /// planets is the rate they produce. Distance is only the tie-break, so two
  /// equal-rate worlds resolve to the nearer one rather than to whichever came
  /// last in the list.
  static ({int sectorId, String planetId, int droneRate})? findTarget(
    NpcShip npc, {
    required List<Sector> sectors,
    int maxTravelDistance = 12,
  }) {
    if (npc.drones < minimumAssaultDrones) return null;

    // Reachability once, then a flat filter — rather than a BFS per candidate,
    // which would be the shape of a denial-of-service on a large galaxy. One
    // `bfsParents` tree, with hops read off it, is the whole cost.
    final tree = PathfindingService.bfsParents(sectors, npc.currentSectorId);
    final worlds = allWorlds(sectors);

    ({int sectorId, String planetId, int droneRate})? best;
    var bestDistance = 1 << 30;

    for (final sector in sectors) {
      final distance = PathfindingService.distanceInTree(tree, sector.id);
      if (distance == null) continue;
      if (distance > maxTravelDistance) continue;
      for (final planet in sector.planets) {
        if (!isWorthTaking(
          planet,
          actorFaction: npc.faction,
          allWorlds: worlds,
        )) {
          continue;
        }
        final rate = droneRatePerDay(planet);
        if (!canBeat(npc, planet: planet, attackerDrones: npc.drones)) continue;

        final better = best == null ||
            rate > best.droneRate ||
            (rate == best.droneRate && distance < bestDistance);
        if (better) {
          best = (sectorId: sector.id, planetId: planet.id, droneRate: rate);
          bestDistance = distance;
        }
      }
    }
    return best;
  }

  /// Whether any world is worth taking, for the goal-weight gate.
  ///
  /// **Cheaper than [findTarget], and it must be — this runs for every pilot on
  /// every goal selection.** The viable check asks "is there a reason to consider
  /// this goal at all"; instantiation asks "which one". A pilot whose answer to
  /// the first is yes and to the second is null must not have burned a full
  /// scan on the chance.
  ///
  /// The cheap filter is **adjacency**: it checks the pilot's own sector and its
  /// immediate neighbours, which is where a pilot that could take something would
  /// look first. That is a heuristic, and it is recorded as one — it can report
  /// true when [findTarget] then returns null, which costs one wasted selection
  /// and no more. It cannot report false for a target [findTarget] would accept,
  /// because every sector it checks is reachable by definition.
  static bool hasTarget(
    NpcShip npc, {
    required List<Sector> sectors,
  }) {
    if (npc.drones < minimumAssaultDrones) return false;
    final worlds = allWorlds(sectors);
    for (final sector in sectors) {
      final adjacent = sector.id == npc.currentSectorId ||
          sector.warpRoutes.contains(npc.currentSectorId);
      if (!adjacent) continue;
      for (final planet in sector.planets) {
        if (!isWorthTaking(
          planet,
          actorFaction: npc.faction,
          allWorlds: worlds,
        )) {
          continue;
        }
        if (canBeat(npc, planet: planet, attackerDrones: npc.drones)) {
          return true;
        }
      }
    }
    return false;
  }
}
