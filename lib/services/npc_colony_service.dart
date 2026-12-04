import 'package:cosmic_trader/data/models/faction.dart';
import 'package:cosmic_trader/data/models/planet.dart';
import 'package:cosmic_trader/data/models/sector.dart';
import 'package:cosmic_trader/data/models/trade_job.dart';
import 'package:cosmic_trader/services/game_event_log.dart';
import 'package:cosmic_trader/services/npc_ai/planet_colony_ai.dart';
import 'package:cosmic_trader/services/planet_trade_service.dart';

/// **What the tick does for the worlds an NPC faction holds.** The third link in
/// NPC colonisation, and the one that makes a conquest pay.
///
/// `PlanetColonyAi` decides who should be tending a world and to what; this
/// commits it, once per tick, over the whole universe.
///
/// ## Why it is a single pass rather than three
///
/// The three links — staff the tracks, place a sell order, collect the revenue —
/// have to agree about which worlds they are acting on, and a tick that runs
/// them as three independent sweeps over the galaxy will eventually disagree:
/// a world staffed by one sweep and sold by another, a revenue collector that
/// pays a faction for goods it does not have. One pass, one filter, one
/// predicate ([PlanetColonyAi.isTendedColony]) is the cheap way to make that
/// structurally impossible rather than merely unlikely.
///
/// ## Deterministic, and deliberately so
///
/// **No random number is drawn anywhere in this service.** The shipped planner
/// picks ports nearest-first, the surplus rule picks the largest surplus, and
/// the reserve is arithmetic — so every pass is reproducible from the same
/// universe. A coin flip here would buy nothing and would make "why did that
/// colony sell ore this pass and organics the next" unanswerable, which is the
/// trade system's whole lesson about naming a reason.
///
/// ## Nothing here writes a player
///
/// **The rule that ate colonist recruits twice.** `GameTickService` loads players
/// and never saves them — it holds a start-of-pass snapshot — so crediting one
/// here would be discarded by the next save. Every effect in this file lands on
/// a `Planet` or a `Port`, both of which the tick owns through the shared
/// universe graph. This is the same reasoning `PlanetTradeService.advanceAll`
/// is built on, and the reason an NPC colony's sale proceeds sit on the *world*
/// until a collector takes them.
///
/// ## The NPC gets no better a deal than the player
///
/// Orders are placed through [PlanetTradeService.createOrder] — the same
/// planner, the same live port prices, the same reservation accounting. The only
/// differences are the ones that are about *who* is selling, not *what* it pays:
/// no freight cover (so no indemnity is ever generated, and
/// `indemnityOwed` never accumulates a key nobody drains), and the revenue is
/// banked on the faction's behalf rather than withdrawn by a pilot.
class NpcColonyService {
  const NpcColonyService._();

  /// Ticks between colony sales.
  ///
  /// **Every 240 ticks, matching `RepopulationService.colonistInfusionTicks`, and
  /// for the same reason.** A game day is 2,880 ticks = 24 hours of *actual
  /// play*, so a daily sale would mean most sessions never see one. 240 ticks is
  /// two hours of play, so a session contains a few.
  static const int sellInterval = 240;

  /// How much stock a colony keeps back before it sells any.
  ///
  /// **A reserve, and the reason is the supply bill.** Colony supply draws 8% of
  /// a day's output, and a harsh type can be billed in the one commodity it
  /// cannot make — it pays from whatever it has. A colony that sold down to zero
  /// would then be told it cannot feed itself with nothing on hand, so the
  /// reserve is what stops this service from *causing* the supply warning it
  /// would otherwise be blamed for.
  ///
  /// Expressed in ticks of output rather than units, so it scales with the
  /// world: a fixed unit count is trivial for a large colony and the whole
  /// store for a small one, which is the trap this model has already met three
  /// times.
  static const int reserveTicksOfOutput = 60;

  /// How many colonies one faction may have selling on the same pass.
  ///
  /// **A per-pass throttle, because the colony cap bounds holdings and not
  /// throughput.** Four colonies all coming due on the same tick would place
  /// four orders in one pass, and the ports they bid for are a finite pool — so
  /// this is both an economy guard and a load guard.
  static const int maxSalesPerFactionPerPass = 1;

  /// What one pass did. Returned so the tick can log it and a test can read it.
  static NpcColonyReport process(
    List<Sector> sectors, {
    required int tick,
    FactionClass? excludedFaction,
  }) {
    var staffed = 0;
    var seeded = 0;
    var ordersPlaced = 0;
    var collected = 0;
    final perFactionSales = <String, int>{};
    final overflow = <String>[];

    final allWorlds = <Planet>[];
    for (final s in sectors) {
      allWorlds.addAll(s.planets);
    }

    for (final world in allWorlds) {
      if (!PlanetColonyAi.isTendedColony(world)) continue;
      // **The player's own worlds are not ours to tend.**
      //
      // This is the "no player in the tick" rule arriving from an unexpected
      // direction: the tick knows *which* faction is playing, and without this
      // exclusion the pass would reach into the player's colony — and the first
      // guard that caught it was `colonist_transit_tick_test.dart`, which
      // recruited 1,000 colonists onto an unstaffed world and found 630,010 on
      // disk the next tick, because a world with nobody on a track looked
      // exactly like a freshly captured rock.
      //
      // `PlanetProductionService.process` scopes by `creditFaction` for the same
      // reason, and the tick passes the same value to both. **The tick cannot
      // pass a player, so it passes the player's *faction*, and everything keyed
      // to a principal is scoped by it.**
      if (excludedFaction != null && world.owner == excludedFaction) continue;

      // A colony nobody has staffed is the acquisition's whole problem: capture
      // transfers ownership and leaves the tracks as the previous owner left
      // them, which for a captured *developed* world means the new owner
      // inherits a working colony, and for an empty one means a population that
      // produces nothing.
      if (PlanetColonyAi.isUnstaffedColony(world)) {
        world.population = PlanetColonyAi.seedPopulationFor(world);
        seeded++;
      }
      if (PlanetColonyAi.assignWorkforce(world)) {
        staffed++;
      }

      final faction = world.owner;
      if (faction == null) continue;

      // ---- Collect. Banked on the faction, not on a pilot. ----
      //
      // Ports have had an NPC revenue collector since `buyPort` shipped
      // (`npc_goal_executor.dart`); this is its sibling for planets, and the
      // asymmetry was that `Planet.accumulatedRevenue` was only ever read and
      // zeroed by the *player's* screen, so an NPC sale would have banked money
      // that nobody could ever take.
      //
      // **Why banked rather than spent.** A faction's money is not a ship's
      // money. `NpcShip.credits` is per-pilot and a faction has many pilots, so
      // paying one of them from a shared treasury needs an account that does not
      // exist. Keeping it on the world is the same answer the trade system
      // already gave for the player, and it is honest: the money is the world's
      // until somebody with the standing to move it does.
      if (world.accumulatedRevenue > 0) {
        collected += world.accumulatedRevenue;
        GameEventLog.global
            .system('${world.name} banked ${world.accumulatedRevenue} cr');
        world.accumulatedRevenue = 0;
      }

      // ---- Sell. ----
      if (!world.sellTimerDue(tick)) continue;
      // **Re-stamped before the throttle, not after.** A colony skipped because
      // its faction's quota for this pass is spent must not be left due, or the
      // next tick re-examines it — which is exactly the per-tick cost the
      // throttle exists to avoid, reintroduced on the colonies it excludes. The
      // first draft stamped after the sale, so a throttled world was retried
      // every tick; the guard for it found that by asserting the stamp rather
      // than the order count.
      world.colonySellTimer = tick + sellInterval;
      final alreadySold = perFactionSales[faction.name] ?? 0;
      if (alreadySold >= maxSalesPerFactionPerPass) continue;

      final sale = _sellSurplus(world: world, sectors: sectors);
      if (sale.units > 0) {
        perFactionSales[faction.name] = alreadySold + 1;
        ordersPlaced++;
        // **The premium is reported, not silently dropped.** A per-order cover
        // charge on an NPC sale would be money leaving a world nobody can see it
        // leave, and the indemnity it buys would be banked under a key the shell
        // never drains. Recording it makes both observable rather than assumed.
        if (sale.premium > 0) {
          overflow.add('${world.name} paid a $sale.premium cr cover premium');
        }
        overflow.add('${world.name} sold ${sale.units} unit(s)');
      }
      // The stamp was set above, before the throttle.
    }

    return NpcColonyReport(
      staffedWorlds: staffed,
      seededColonies: seeded,
      ordersPlaced: ordersPlaced,
      collectedCredits: collected,
      notes: overflow,
    );
  }

  /// Places at most one sell order for this world's best surplus commodity.
  ///
  /// **`sectors` rather than a route: the shipped planner finds its own ports.**
  /// An NPC has no ship on this transaction — the same reasoning that made the
  /// player's planet trade a port-side freighter rather than a cargo run — so
  /// there is no hull to weigh, no position to route from, and no reason this
  /// service would do port selection itself.
  ///
  /// **One commodity, one order, per colony per interval.** The shipped planner
  /// can split an order across several ports by itself, so splitting here as
  /// well would be two systems doing one job — and the per-commodity loop would
  /// let a single large colony place four orders in one pass and drain four
  /// ports' demand, which is the same finite pool the player's orders compete
  /// for.
  ///
  /// **Which commodity is picked by size, not by rule.** The largest surplus is
  /// the one whose sale moves the most credits, and an NPC has no reason to
  /// prefer ore over food. Ties break on a fixed order rather than a coin flip,
  /// so two identical colonies sell the same thing — a random tie-break would
  /// make the galaxy's freight pattern irreproducible for no gain.
  static ({int units, int premium}) _sellSurplus({
    required Planet world,
    required List<Sector> sectors,
  }) {
    var bestCommodity = '';
    var bestUnits = 0;

    for (final commodity in PlanetTradeService.sellableCommodities) {
      final reserve = _reserveFor(world, commodity);
      final surplus = world.storedFor(commodity) - reserve;
      if (surplus > bestUnits) {
        bestUnits = surplus;
        bestCommodity = commodity;
      }
    }
    if (bestUnits <= 0) return (units: 0, premium: 0);

    final result = PlanetTradeService.createOrder(
      planet: world,
      universe: sectors,
      // **A faction-scoped id, not a pilot's.** It is only ever a key on
      // `indemnityOwed`, and NPCs never buy cover, so nothing is ever banked
      // under it — asserted by `test/npc_colony_tick_test.dart`, because an
      // accumulating key that nobody drains is exactly the unpaid-tally bug the
      // freight indemnity drain exists to prevent.
      playerId: 'faction:${world.owner!.name}',
      commodity: bestCommodity,
      direction: TradeDirection.sell,
      volume: bestUnits,
      actorFaction: world.owner!.name,
      // **No cover.** A premium priced off a risk the NPC cannot insure would
      // be a charge with no benefit attached, and it would put an entry in
      // `indemnityOwed` that nothing drains.
      insurance: TradeInsurance.none,
    );
    // **Non-nullable, and `placedUnits` is the real answer.** `createOrder`
    // returns a record rather than an optional because a planner that finds no
    // port still has something to report — the shortfall. An order that placed
    // nothing is not a failure to create, it is an order of zero units, and
    // treating it as "nothing happened" would hide a port selection that
    // silently matched nothing.
    return (units: result.placedUnits, premium: result.premium);
  }

  /// What this world keeps back before selling [commodity].
  static int _reserveFor(Planet world, String commodity) {
    // An organic reserve for a world that cannot make organics, because it will
    // be billed for them and cannot grow them. Without this a harsh world sells
    // the organics it was shipped and then has none.
    final perDay = world.outputPerDayFor(commodity);
    final perTick = perDay / 2880.0;
    var reserve = (perTick * reserveTicksOfOutput).floor();
    if (commodity == 'organics' &&
        !world.classSpec.productFor('organics').isPossible) {
      // **A gap is not a rate.** A harsh type produces none of this, so a
      // multiple of zero is zero and it would sell the lot.
      reserve = world.classSpec.productFor('minerals').maxOutputPerDay ~/ 8;
    }
    return reserve < 0 ? 0 : reserve;
  }
}

/// What one pass did.
class NpcColonyReport {
  const NpcColonyReport({
    required this.staffedWorlds,
    required this.seededColonies,
    required this.ordersPlaced,
    required this.collectedCredits,
    required this.notes,
  });

  /// Worlds whose track assignment this pass changed.
  final int staffedWorlds;

  /// Colonies that were empty and got a seeded population.
  final int seededColonies;

  /// Sell orders placed.
  final int ordersPlaced;

  /// Credits banked off worlds' accumulated revenue.
  final int collectedCredits;

  /// Per-world notes, for the tick log. Bounded by colony count, not by galaxy
  /// size, because only tended colonies appear.
  final List<String> notes;

  @override
  String toString() => 'NpcColonyReport(staffed: $staffedWorlds, '
      'seeded: $seededColonies, orders: $ordersPlaced, '
      'collected: $collectedCredits)';
}
