import 'package:cosmic_trader/data/models/faction.dart';
import 'package:cosmic_trader/data/models/planet.dart';
import 'package:cosmic_trader/data/models/planet_classes.dart';
import 'package:cosmic_trader/data/models/port.dart';
import 'package:cosmic_trader/data/models/sector.dart';
import 'package:cosmic_trader/data/storage/universe_storage.dart';
import 'package:cosmic_trader/services/npc_colony_service.dart';
import 'package:cosmic_trader/services/npc_ai/planet_colony_ai.dart';
import 'package:cosmic_trader/services/planet_trade_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'support/storage_fakes.dart';

/// **The tick's NPC colony pass**, driven end to end over a universe in memory.
///
/// Three things are being asserted, and they are the three that could each
/// silently do nothing while the report still looked plausible:
///
/// 1. **Staffing** — a colony with nobody on any track gets people and produces.
/// 2. **Selling** — surplus becomes an order against a real port's demand.
/// 3. **Collecting** — `accumulatedRevenue` is banked, which is the link that
///    does not exist for the player.
///
/// ## The rule this file is shaped by
///
/// **A fixture that cannot produce the situation asserts nothing.** The first
/// drafts of the selling guard seeded a colony with goods but no colonists, so
/// the production triangle returned zero, the store never filled, and "the NPC
/// sold its surplus" passed against a pass that sold nothing at all. Every
/// fixture here either staffs its tracks or seeds its store *directly*, and the
/// guards that depend on stock **assert the stock first**.
void main() {
  /// A port that will buy the commodity, with a deep enough demand pool.
  ///
  /// **Demand is seeded explicitly** because `Port`'s own demand is what a trade
  /// order reserves against; a port with an empty `demand` map can satisfy
  /// nothing and the guard would pass for the wrong reason.
  Port buyingPort({
    String? buys,
    int demand = 200000,
    FactionClass? owner,
  }) {
    // **Demand is passed to the constructor, not assigned after.** `Port`'s
    // maps default to `const {}` and are unmodifiable, so seeding one the obvious
    // way throws — which is the same trap the `Planet.productionRemainder`
    // default-parameter fix documents.
    return Port(
      name: 'Anchor',
      portClass: PortClass.independent,
      buyPrices: const {
        'minerals': 100.0,
        'organics': 300.0,
        'industrial': 600.0
      },
      sellPrices: const {},
      ownerFaction: owner,
      demand: buys == null ? const {} : {buys: demand},
      maxDemand: buys == null ? const {} : {buys: demand},
      supply: const {},
    );
  }

  /// A colony staffed to its optimum, with an optional seeded store.
  Planet colony({
    String type = 'Terran',
    FactionClass? owner = FactionClass.duran,
    int level = 1,
    int storedMinerals = 0,
    int storedOrganics = 0,
    int storedIndustrial = 0,
    bool staff = true,
    bool isHomeworld = false,
    String id = 'c1',
  }) {
    final p = Planet(
      id: id,
      name: 'Colony $id',
      planetType: type,
      level: level,
      owner: owner,
    );
    p.isHomeworld = isHomeworld;
    if (staff) {
      var minerals = 0;
      var organics = 0;
      var industrial = 0;
      var pop = 0;
      for (final track in PlanetClassSpec.tracks) {
        final spec = p.classSpec.productFor(track);
        if (!spec.isPossible) continue;
        final at = spec.optimumColonists;
        pop += at;
        switch (track) {
          case 'minerals':
            minerals = at;
          case 'organics':
            organics = at;
          case 'industrial':
            industrial = at;
        }
      }
      p
        ..colonistsMinerals = minerals
        ..colonistsOrganics = organics
        ..colonistsIndustrial = industrial
        ..population = pop;
    }
    p.storedMinerals = storedMinerals;
    p.storedOrganics = storedOrganics;
    p.storedIndustrial = storedIndustrial;
    return p;
  }

  List<Sector> universeOf(List<Planet> worlds, {Port? port, int portAt = 30}) =>
      [
        Sector(
          id: 30,
          name: 'Anchor',
          x: 300,
          y: 300,
          warpRoutes: const [20],
          port: port ?? buyingPort(),
          planets: const [],
        ),
        Sector(
          id: 20,
          name: 'Colony Sector',
          x: 200,
          y: 200,
          warpRoutes: const [30],
          planets: worlds,
        ),
      ];

  setUp(() {
    PlanetTradeService.indemnityOwed.clear();
  });

  tearDown(() {
    UniverseStorage.instanceForTest = null;
  });

  group('staffing', () {
    test('an NPC colony with nobody on a track gets staffed', () {
      final world = colony(staff: false)..population = 30000;
      final sectors = universeOf([world]);
      expect(world.outputPerDayFor('minerals'), 0,
          reason: 'precondition: the triangle returns zero for an unstaffed '
              'track, which is the whole defect');

      final report = NpcColonyService.process(sectors, tick: 1000);

      expect(report.staffedWorlds, 1);
      expect(world.colonistsMinerals, greaterThan(0));
      expect(world.outputPerDayFor('minerals'), greaterThan(0),
          reason: 'staffing must make the colony produce, not merely move '
              'numbers around');
    });

    test('a captured empty rock is seeded, a developed world is not', () {
      // **The capture case and the inherit case are different.** A breach strips
      // the garrison and transfers ownership but leaves production alone, so a
      // captured *developed* world arrives already working and re-seeding it
      // would hand the invader free people.
      final empty = colony(id: 'empty', staff: false);
      final developed = colony(id: 'dev');
      final sectors = universeOf([empty, developed]);
      final beforePopulation = developed.population;

      NpcColonyService.process(sectors, tick: 1000);

      expect(empty.population,
          greaterThanOrEqualTo(PlanetColonyAi.minimumSeedPopulation));
      expect(developed.population, beforePopulation,
          reason: 'a developed colony keeps its own people across a change of '
              'hands — that is what makes capture worth anything');
    });

    test("the player's own colonies are not the NPC's to tend", () {
      // **The exclusion is a second guard, not the only one.** The first version
      // relied on `excludedFaction` alone, and `colonist_transit_tick_test.dart`
      // constructs `GameTickService()` directly without setting it — so a caller
      // that forgot the one argument got destructive behaviour with no error.
      // The population test in `PlanetColonyAi.isUnstaffedColony` is what caught
      // the second instance; this one catches the first.
      final world = colony(owner: FactionClass.trader, storedMinerals: 40000);
      final sectors = universeOf([world], port: buyingPort(buys: 'minerals'));

      final report = NpcColonyService.process(
        sectors,
        tick: 1000,
        excludedFaction: FactionClass.trader,
      );

      expect(report.ordersPlaced, 0);
      expect(world.tradeJobs, isEmpty,
          reason: "the player's colony sells through the player's own screen, "
              'and an NPC pass selling it would spend goods the player has not '
              'chosen to sell');
      // And the same world IS tended when the exclusion names a different
      // faction, so this cannot pass by the whole service being inert.
      final other =
          colony(id: 'x', owner: FactionClass.pirate, storedMinerals: 40000);
      final sectors2 = universeOf([other], port: buyingPort(buys: 'minerals'));
      final allowed = NpcColonyService.process(
        sectors2,
        tick: 1000,
        excludedFaction: FactionClass.trader,
      );
      expect(allowed.ordersPlaced, 1, reason: 'precondition: the pass works');
    });

    test('an unclaimed world and a capital are left alone', () {
      final unclaimed = colony(owner: null, staff: false);
      final capital = colony(isHomeworld: true, staff: false);
      final sectors = universeOf([unclaimed, capital]);

      NpcColonyService.process(sectors, tick: 1000);

      expect(unclaimed.population, 0,
          reason: 'nobody owns it, so nobody is tending it — the generator '
              'and the player screen are the only other writers of track counts');
      expect(capital.colonistsMinerals, 0,
          reason: 'the generator staffs capitals and `RepopulationService` '
              'manages their population; this pass must not fight either');
    });

    test('a second pass over the same galaxy changes nothing', () {
      final world = colony(staff: false)..population = 30000;
      final sectors = universeOf([world]);

      final first = NpcColonyService.process(sectors, tick: 1000);
      final second = NpcColonyService.process(sectors, tick: 1010);

      expect(first.staffedWorlds, 1);
      expect(second.staffedWorlds, 0,
          reason: 'the tick runs this over every world every pass and writes '
              'the universe once per pass; a pass that always reports "changed" '
              'is a pass that always persists for nothing');
    });
  });

  group('selling', () {
    test('surplus becomes an order against a real port', () {
      // **The store is seeded directly** rather than produced, and asserted
      // first — a fixture relying on production to fill it can sell nothing and
      // still satisfy "it sold nothing because there was nothing".
      final world = colony(storedMinerals: 50000);
      expect(world.storedMinerals, 50000, reason: 'precondition');
      final sectors = universeOf([world], port: buyingPort(buys: 'minerals'));

      final report = NpcColonyService.process(sectors, tick: 1000);

      expect(report.ordersPlaced, 1,
          reason:
              'a colony holding 50,000 minerals against a port with 200,000 '
              'of demand has something to sell');
      expect(world.tradeJobs, isNotEmpty,
          reason: 'the order must be on the world, because the tick resolves '
              'runs and must never write a player');
      expect(world.storedMinerals, lessThan(50000),
          reason: 'a sell leaves the store at order time — the world cannot '
              'keep selling goods it has already committed');
    });

    test('a reserve is kept, so this pass cannot cause a supply warning', () {
      // Colony supply draws 8% of a day's output and a harsh world pays from
      // whatever it has, so a colony sold to zero would be told it cannot feed
      // itself with nothing on hand — this service causing the warning it would
      // be blamed for.
      final world = colony(type: 'Barren', storedMinerals: 20000);
      final sectors = universeOf([world], port: buyingPort(buys: 'minerals'));

      NpcColonyService.process(sectors, tick: 1000);

      expect(world.storedMinerals, greaterThan(0),
          reason: 'the reserve is 60 ticks of this world\'s own output, not '
              'zero, so a colony is never sold into a supply shortfall');
      expect(world.storedMinerals, lessThan(20000),
          reason: 'precondition for the assertion above: something WAS sold');
    });

    test('a world that cannot make organics keeps the organics it was shipped',
        () {
      // **Organics must be the commodity actually chosen**, because the reserve
      // is only consulted for the commodity being sold. The first draft of this
      // guard seeded more minerals than organics, so the pass sold minerals,
      // never read the organics reserve, and passed with that reserve deleted —
      // the fixture satisfied the assertion without reaching the code under
      // test.
      final world =
          colony(type: 'Lava', storedMinerals: 0, storedOrganics: 60000);
      expect(world.classSpec.productFor('organics').isPossible, isFalse,
          reason: 'precondition: Lava genuinely cannot make organics, which is '
              'the case the fallback exists for');
      final sectors = universeOf([world], port: buyingPort(buys: 'organics'));

      NpcColonyService.process(sectors, tick: 1000);

      expect(world.storedOrganics, greaterThan(0),
          reason:
              'a gap is not a rate: Lava produces none of this, so a reserve '
              'computed as a multiple of its own output would be zero and it '
              'would sell the food it depends on');
      expect(world.storedOrganics, lessThan(60000),
          reason:
              'precondition for the assertion above: something WAS sold, so '
              'the reserve is the only thing that stopped the sale going all '
              'the way');
    });

    test(
        'nothing is sold before the interval is up, and the timer is a '
        'cadence rather than a latch', () {
      final world = colony(storedMinerals: 50000);
      final sectors = universeOf([world], port: buyingPort(buys: 'minerals'));

      NpcColonyService.process(sectors, tick: 1000);
      final firstOrders = world.tradeJobs.length;
      expect(firstOrders, greaterThan(0), reason: 'precondition: it sold once');
      expect(world.colonySellTimer, 1000 + NpcColonyService.sellInterval,
          reason: 'a stamp, not a decrement — a stored countdown is one '
              'something else has to run, and there are already three of those');

      final firstDue = world.colonySellTimer;
      NpcColonyService.process(sectors,
          tick: 1000 + NpcColonyService.sellInterval - 1);
      expect(world.tradeJobs.length, firstOrders,
          reason: 'the cadence is what makes a colony\'s output a rate rather '
              'than an event, and a colony that sold every tick would drain a '
              'port\'s whole demand in one pass');

      // **The second due pass asserts the TIMER, not a second order.** A colony
      // sells down to its reserve and then has nothing left to sell, so "two
      // orders exist" cannot be satisfied by any correct implementation — the
      // fixture is what is wrong, not the code. The claim being guarded is that
      // the stamp re-arms, and the stamp is the thing to read.
      NpcColonyService.process(sectors,
          tick: 1000 + NpcColonyService.sellInterval);
      expect(world.colonySellTimer, firstDue + NpcColonyService.sellInterval,
          reason: 'the timer must re-arm, or a colony exports exactly once for '
              'the rest of the game');
    });

    test('the sell timer survives a reload', () {
      // **A stamp the save does not carry is not a cadence.** This is
      // `productionRemainder`'s lesson: the field shipped without a `toJson`
      // entry and every counter in the game went quiet while 965 tests stayed
      // green, because the tests held one long-lived object.
      final world = colony(storedMinerals: 50000);
      final sectors = universeOf([world], port: buyingPort(buys: 'minerals'));
      UniverseStorage.instanceForTest = FaithfulUniverse(sectors);

      NpcColonyService.process(sectors, tick: 1000);
      final expected = world.colonySellTimer;

      // A genuine decode, not `loadUniverse()` — storage shares one graph, so
      // reading it back would hand over the very object we just wrote and prove
      // nothing about durability.
      final decoded = Planet.fromJson(world.toJson());
      expect(decoded.colonySellTimer, expected,
          reason: 'a colony that came due would come due again on every '
              'reload, which is a per-tick export rather than a cadence');
    });

    test('a faction sells from one colony per pass, not all of them', () {
      // **The throttle is a guard in its own right**, and it was missing: a fault
      // that deleted `maxSalesPerFactionPerPass` failed nothing. The port demand
      // these orders compete for is a *finite pool the player's own orders also
      // bid on*, so a faction emptying four colonies into it in one pass is an
      // economy bug and not a throughput detail.
      final a = colony(id: 'a', storedMinerals: 30000);
      final b = colony(id: 'b', storedMinerals: 30000);
      final sectors = universeOf([a, b],
          port: buyingPort(buys: 'minerals', demand: 500000));

      final report = NpcColonyService.process(sectors, tick: 1000);

      expect(report.ordersPlaced, NpcColonyService.maxSalesPerFactionPerPass,
          reason: 'precondition: the throttle is one, so both colonies are due '
              'and both hold surplus');
      final orders = (a.tradeJobs.length) + (b.tradeJobs.length);
      expect(orders, NpcColonyService.maxSalesPerFactionPerPass,
          reason:
              'one sale per faction per pass; two would drain a finite port '
              'pool the player also trades against');
      // And the colony that did not sell still re-stamps, so it is not
      // re-examined every tick.
      final unSold = a.tradeJobs.isEmpty ? a : b;
      expect(unSold.colonySellTimer, 1000 + NpcColonyService.sellInterval,
          reason: 'a world with nothing to sell must not be re-examined next '
              'tick either, or "nothing to sell" becomes a per-tick cost');
    });

    test('an NPC sale pays no freight premium, and banks no indemnity', () {
      // The freight indemnity is a tally the *shell* drains, keyed by player id.
      // An NPC order is placed with a faction-scoped id, so if cover ever reached
      // it there would be a growing pot under a key no player has — the unpaid
      // tally the drain exists to prevent.
      //
      // **Asserting the pot alone was a guard that could not fail**: indemnity is
      // only banked when a run *fails*, and this fixture's run succeeds, so the
      // map is empty with or without cover. Fault injection proved it. The
      // observable claim is the **premium**, which is charged whether or not any
      // run fails, so that is what is pinned — and a premium on an NPC sale is
      // money leaving a world with nobody to see it go.
      final world = colony(storedMinerals: 50000);
      final sectors = universeOf([world], port: buyingPort(buys: 'minerals'));

      final report = NpcColonyService.process(sectors, tick: 1000);

      expect(report.notes.where((n) => n.contains('cover premium')), isEmpty,
          reason: 'an NPC pays no cover, so no premium may leave its world');
      expect(PlanetTradeService.indemnityOwed, isEmpty,
          reason: 'and therefore no indemnity key may exist at all');
    });
  });

  group('collecting', () {
    test('banked revenue is taken and the world is zeroed', () {
      // **This is the link that does not exist for the player** — ports have had
      // an NPC revenue collector since `buyPort` shipped, and
      // `Planet.accumulatedRevenue` was read and zeroed only by the player's
      // screen, so an NPC sale would have banked money nobody could ever move.
      final world = colony()..accumulatedRevenue = 4200;
      final sectors = universeOf([world]);

      final report = NpcColonyService.process(sectors, tick: 1000);

      expect(report.collectedCredits, 4200);
      expect(world.accumulatedRevenue, 0,
          reason: 'draining rather than reading: a getter that only read would '
              'pay the same credits every pass for as long as the app ran');
    });

    test('a world with nothing banked reports nothing collected', () {
      final world = colony();
      final report = NpcColonyService.process(universeOf([world]), tick: 1000);
      expect(report.collectedCredits, 0);
    });
  });
}
