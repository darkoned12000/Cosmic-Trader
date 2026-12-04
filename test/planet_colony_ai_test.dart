import 'package:cosmic_trader/data/models/faction.dart';
import 'package:cosmic_trader/data/models/npc_ship.dart';
import 'package:cosmic_trader/data/models/planet.dart';
import 'package:cosmic_trader/data/models/planet_classes.dart';
import 'package:cosmic_trader/data/models/port.dart';
import 'package:cosmic_trader/data/models/sector.dart';
import 'package:cosmic_trader/data/models/ship_templates.dart';
import 'package:cosmic_trader/services/npc_ai/planet_colony_ai.dart';
import 'package:cosmic_trader/services/npc_ai/planet_invasion_ai.dart';
import 'package:flutter_test/flutter_test.dart';

/// **The NPC colony rules and the NPC conquest valuation.** Both are pure, so
/// they are tested here rather than through the tick — which is the whole reason
/// they are in two files with no storage in them.
///
/// The recurring lesson this file is shaped by: **a fixture that cannot produce
/// the situation asserts nothing.** Several of the first drafts here had a world
/// with no colonists on any track, which means the production triangle returns
/// zero for every track — so a "the AI takes worth-having worlds" guard would
/// have passed against an AI that takes *nothing*. Every fixture here is staffed
/// explicitly, and several guards assert the staffing first.
void main() {
  /// A world staffed to the optimum of every track it can make.
  ///
  /// **Staffing is explicit rather than done by a helper under test**, so a bug
  /// in [PlanetColonyAi.workforceFor] cannot be masked by the fixture using it.
  Planet staffed({
    String type = 'Ocean',
    int level = 1,
    FactionClass? owner,
    int? seedPopulation,
  }) {
    final p = Planet(id: 'w', name: 'W', planetType: type, level: level);
    var pop = 0;
    var minerals = 0;
    var organics = 0;
    var industrial = 0;
    for (final track in PlanetClassSpec.tracks) {
      final product = p.classSpec.productFor(track);
      if (!product.isPossible) continue;
      final at = product.optimumColonists;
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
      ..population = seedPopulation ?? pop;
    if (owner != null) p.owner = owner;
    return p;
  }

  Sector sectorOf(
    Planet world, {
    required int id,
    List<int> routes = const [],
  }) =>
      Sector(
        id: id,
        name: 'Sector $id',
        x: 100,
        y: 100,
        warpRoutes: routes,
        planets: [world],
        port: Port(
          name: 'P',
          portClass: PortClass.free,
          buyPrices: const {},
          sellPrices: const {},
        ),
      );

  NpcShip pilot({
    FactionClass faction = FactionClass.duran,
    int drones = 20000,
    int atSector = 20,
  }) =>
      NpcShip.create(
        faction: faction,
        shipDef: ShipDefinition.allShips.firstWhere(
          (s) =>
              s.faction == faction && s.shipClass == ShipClassType.battleship,
          orElse: () => ShipDefinition.allShips.first,
        ),
        currentSectorId: atSector,
        startingCredits: 10000,
        seed: faction.index * 100 + atSector,
      ).copyWith(drones: drones);

  group('the valuation', () {
    test('a staffed world is worth what the triangle says it is', () {
      // **Transcribed from the reproduction of the published TradeWars figures,
      // not from the implementation.** `planet_classes.dart` documents Ocean at
      // 3,733 fighters/day at its optimum; if the valuation agrees with that, it
      // is reading the same rule the guard in `planet_class_test.dart` pins.
      final ocean = staffed(type: 'Ocean');
      expect(ocean.outputPerDayFor('minerals'), 5000);
      expect(ocean.outputPerDayFor('organics'), 50000);
      expect(ocean.outputPerDayFor('industrial'), 1000);
      expect(PlanetInvasionAi.droneRatePerDay(ocean), 3733,
          reason: 'the published Class O fighter figure, so the valuation is '
              'reading the triangle rather than a second opinion about it');
    });

    test('an unstaffed world is worth nothing, which is the whole drain case',
        () {
      final empty = Planet(id: 'w', name: 'W', planetType: 'Ocean', level: 1);
      expect(empty.population, 0);
      expect(PlanetInvasionAi.droneRatePerDay(empty), 0);
      expect(
          PlanetInvasionAi.isWorthTaking(
            empty,
            actorFaction: FactionClass.duran,
            allWorlds: [empty],
          ),
          isFalse);
    });

    test('a low tier that is *developed* still outranks a high empty one', () {
      // **The premise of "a level 3 or below might be best to drain and destroy"
      // is tested rather than assumed.** It only holds when the low tier is also
      // *empty* — level is not the variable, production is.
      final poorButBusy = staffed(type: 'Barren', level: 1);
      final mightyButEmpty =
          Planet(id: 'e', name: 'E', planetType: 'Barren', level: 6);

      expect(PlanetInvasionAi.droneRatePerDay(poorButBusy), greaterThan(0));
      expect(PlanetInvasionAi.droneRatePerDay(mightyButEmpty), 0);
      expect(
        PlanetInvasionAi.isWorthTaking(
          poorButBusy,
          actorFaction: FactionClass.duran,
          allWorlds: [poorButBusy, mightyButEmpty],
        ),
        isTrue,
        reason: 'a working level-1 outpost is a colony; a level-6 rock nobody '
            'lives on is a flag',
      );
    });

    test('reading the rate does not consume the production remainder', () {
      // **The getter that advances state cannot be used for display, and nothing
      // about a valuation makes it an exception.** `droneOutput` is per *tick*
      // and consumes the carry; the valuation reads the per-day form, so a
      // faction merely *considering* a world must not bank its output.
      final world = staffed(type: 'Terran');
      final first = PlanetInvasionAi.droneRatePerDay(world);
      world.produce();
      final remainderBefore = world.productionRemainder['minerals'];
      final second = PlanetInvasionAi.droneRatePerDay(world);
      expect(world.productionRemainder['minerals'], remainderBefore,
          reason:
              'valuing a world must be free — the same defect as the colony '
              'card banking production by being read');
      expect(second, first);
    });
  });

  group('the colony cap', () {
    test('four colonies is four, and the fifth is refused', () {
      // **Counted from the universe, not a tally on the AI**, so this asserts the
      // cap against worlds that actually exist. Injected as a pure function.
      final worlds = <Planet>[
        for (var i = 0; i < PlanetColonyAi.maxColoniesPerFaction; i++)
          Planet(
              id: 'c$i',
              name: 'C$i',
              planetType: 'Terran',
              owner: FactionClass.duran),
      ];
      expect(
        PlanetColonyAi.mayTakeAnotherColony(
          worlds: worlds,
          factionName: FactionClass.duran.name,
        ),
        isFalse,
        reason: 'precondition: the faction really is at the cap',
      );
      expect(
        PlanetColonyAi.mayTakeAnotherColony(
          worlds: worlds.take(3).toList(),
          factionName: FactionClass.duran.name,
        ),
        isTrue,
      );
    });

    test('another faction\'s colonies are not your cap', () {
      final worlds = [
        for (var i = 0; i < 5; i++)
          Planet(
              id: 'p$i',
              name: 'P$i',
              planetType: 'Terran',
              owner: FactionClass.pirate),
      ];
      expect(
        PlanetColonyAi.mayTakeAnotherColony(
          worlds: worlds,
          factionName: FactionClass.duran.name,
        ),
        isTrue,
        reason: 'a shared cap would let one faction freeze every other one out '
            'of colonisation entirely',
      );
    });

    test('a capital is not a colony', () {
      final world = Planet(
          id: 'h', name: 'H', planetType: 'Lava', owner: FactionClass.duran)
        ..isHomeworld = true
        ..homeworldOf = FactionClass.duran;
      final many = <Planet>[
        for (var i = 0; i < 6; i++)
          Planet(
              id: 'c$i',
              name: 'C$i',
              planetType: 'Terran',
              owner: FactionClass.duran),
        world,
      ];
      expect(
        PlanetColonyAi.mayTakeAnotherColony(
            worlds: many, factionName: FactionClass.duran.name),
        isFalse,
        reason: 'precondition: six non-capital colonies exceed the cap',
      );
      // With only the capital held, the faction is free.
      expect(
        PlanetColonyAi.mayTakeAnotherColony(
            worlds: [world], factionName: FactionClass.duran.name),
        isTrue,
        reason: 'the generator already staffs capitals and '
            '`RepopulationService` manages them, so counting one against a '
            'colonisation cap would be double-counting the same world',
      );
    });
  });

  group('stewardship', () {
    test('every possible track goes to its optimum', () {
      final world = staffed(type: 'Jungle');
      // Seed *wrong* on purpose, so the guard cannot pass because the fixture
      // was already correct.
      world.colonistsMinerals = 0;
      world.colonistsOrganics = 1;
      expect(PlanetColonyAi.assignWorkforce(world), isTrue);
      final target = PlanetColonyAi.workforceFor(world);
      expect(world.colonistsMinerals, target.minerals);
      expect(world.colonistsOrganics, target.organics);
      expect(world.colonistsIndustrial, target.industrial);
      expect(world.colonistsOrganics,
          world.classSpec.productFor('organics').optimumColonists);
    });

    test('a harsh type is never staffed onto the track it cannot farm', () {
      final world = staffed(type: 'Lava');
      PlanetColonyAi.assignWorkforce(world);
      expect(world.colonistsOrganics, 0,
          reason: 'Lava cannot produce organics at all; staffing the track '
              'would hold colonists who will never work');
      expect(world.colonistsMinerals,
          world.classSpec.productFor('minerals').optimumColonists);
    });

    test('a truncated colony is staffed across every track, not just one', () {
      // **Proportional, not trimmed.** Drones are derived from all three tracks'
      // output, so a colony short of people that kept only its minerals track
      // would report a fleet a fraction of what the same people on one track
      // could staff — the triangle would be right and the number wrong.
      final world = staffed(type: 'Jungle', seedPopulation: 100);
      final target = PlanetColonyAi.workforceFor(world);
      final full = PlanetColonyAi.workforceFor(staffed(type: 'Jungle'));
      expect(full.minerals, greaterThan(0));
      expect(full.organics, greaterThan(0));
      expect(full.industrial, greaterThan(0));
      expect(target.minerals, greaterThan(0));
      expect(target.organics, greaterThan(0));
      expect(target.industrial, greaterThan(0));
      expect(target.minerals + target.organics + target.industrial,
          lessThanOrEqualTo(world.population),
          reason: 'tracks summing past the population is the one invariant the '
              'colony card enforces, and it renders as over-100% assigned');
    });

    test('assigning twice reports no change the second time', () {
      // **Seeded deliberately wrong**, because the first draft of this guard
      // built an already-correct colony and then asserted the *first* call
      // reported a change — so it failed against correct code, and would have
      // passed against a service that never assigns anything at all.
      final world = staffed(type: 'Ocean')
        ..colonistsMinerals = 0
        ..colonistsOrganics = 0
        ..colonistsIndustrial = 0;
      expect(PlanetColonyAi.assignWorkforce(world), isTrue,
          reason: 'precondition: the colony really did need staffing');
      expect(PlanetColonyAi.assignWorkforce(world), isFalse,
          reason: 'the tick runs this over every NPC world and writes the '
              'universe once per pass; a service that always reports "changed" '
              'is a service that always persists');
    });

    test('the seed population is a fraction of the cap, on every type', () {
      for (final type in ['Terran', 'Ocean', 'Barren', 'Toxic']) {
        final world = Planet(id: 's', name: 'S', planetType: type, level: 1);
        final seeded = PlanetColonyAi.seedPopulationFor(world);
        expect(
            seeded, greaterThanOrEqualTo(PlanetColonyAi.minimumSeedPopulation),
            reason: 'a colony below the floor cannot be staffed to even one '
                'track optimum, so it is a population the tick cannot use');
        expect(seeded, lessThan(world.colonistMax),
            reason: 'a fully-mature colony on capture is not a colony, it is '
                'an economy event ($type)');
      }
    });

    test('an unstaffed colony is recognised, and an ambiguous one is not', () {
      final empty = Planet(id: 'e', name: 'E', planetType: 'Ocean')
        ..owner = FactionClass.pirate;
      expect(empty.population, 0, reason: 'precondition');
      expect(PlanetColonyAi.isUnstaffedColony(empty), isTrue);

      // **The ambiguous case, and it is the one that cost 629,000 colonists.**
      // "Has people, but nobody on a track" is what a world looks like mid-
      // recruitment, and what a player's own freshly claimed world looks like.
      // Re-seeding it hands out population nobody asked for.
      final midRecruit = Planet(id: 'm', name: 'M', planetType: 'Ocean')
        ..owner = FactionClass.trader
        ..population = 1010;
      expect(midRecruit.colonistsMinerals, 0, reason: 'precondition');
      expect(PlanetColonyAi.isUnstaffedColony(midRecruit), isFalse,
          reason: 'an AI must not act on an ambiguous case, and this one had '
              'every colonist in transit at the time');

      final working = staffed(type: 'Ocean', owner: FactionClass.pirate);
      PlanetColonyAi.assignWorkforce(working);
      expect(PlanetColonyAi.isUnstaffedColony(working), isFalse,
          reason:
              're-seeding a working colony would hand a faction free people '
              'every time it ran dry');

      final unowned = staffed(type: 'Ocean');
      expect(PlanetColonyAi.isUnstaffedColony(unowned), isFalse,
          reason: 'an unclaimed world is not an NPC colony to be tended');
    });
  });

  group('taking a world', () {
    test('a pilot with the drones takes the world worth most', () {
      // **Two candidates of different value in the same sector.** The cheap one
      // is in the pilot's own sector and the valuable one is not, so "value
      // first, distance second" is asserted rather than "nearest wins" — and the
      // fixture cannot pass by picking the only thing in range.
      final home = sectorOf(staffed(type: 'Barren', owner: FactionClass.pirate),
          id: 20, routes: [21]);
      final rich = sectorOf(staffed(type: 'Ocean', owner: FactionClass.pirate),
          id: 21, routes: [20]);

      final npc = pilot(atSector: 20);
      final target = PlanetInvasionAi.findTarget(npc, sectors: [home, rich]);
      expect(target, isNotNull);
      expect(target!.planetId, rich.planets.first.id,
          reason: 'the Ocean world is worth several times the Barren one and '
              'is only one hop further');
    });

    test('nothing worth having means no target', () {
      final empty = Planet(id: 'e', name: 'E', planetType: 'Ocean')
        ..owner = FactionClass.pirate;
      final s = sectorOf(empty, id: 20);
      expect(PlanetInvasionAi.findTarget(pilot(), sectors: [s]), isNull,
          reason: 'an unstaffed rock is a plunder case, not a conquest');
    });

    test('a pilot too small to field two waves is refused outright', () {
      final target =
          sectorOf(staffed(type: 'Ocean', owner: FactionClass.pirate), id: 20);
      expect(
        PlanetInvasionAi.findTarget(pilot(drones: 100), sectors: [target]),
        isNull,
        reason:
            'spending the hold to discover you cannot win is the port raid\'s '
            '"beat it" check, and it is the same rule',
      );
      expect(
        PlanetInvasionAi.findTarget(pilot(), sectors: [target]),
        isNotNull,
        reason:
            'precondition: the world is takeable by a properly sized pilot, '
            'so the refusal above is about the pilot and not the world',
      );
    });

    test('an undefended world is free to take, at any garrison size', () {
      // **This is the half of "can the AI tell a defended world from an open
      // one" that is currently true, and it is worth pinning because it is the
      // property the *tier-1* ability rests on.**
      //
      // ## The half that is NOT pinned, and why
      //
      // The obvious companion assertion — "a level-6 Citadel is NOT takeable by
      // one battleship" — **fails against the shipped code**, and it is
      // recorded here rather than asserted:
      //
      // > Measured, a level-7 Zenith (34,000 shields, 120,000 armour) is
      // > breached by **6,000 drones** — the same cost as a defenseless
      // > level-1 rock. `InvasionService.plan` reads the world's shield pool and
      // > armour and never writes them: nothing in an invasion spends them. So
      // > `levelShield` rises 34,000-fold from tier 1 to tier 7 and changes
      // > nothing, and **no gate can distinguish a defended world from an
      // > undefended one.**
      //
      // Asserting the broken half would be a guard pinning a defect, which
      // outlives its reason and reads as a specification. The fix needs a
      // damage rate for drones against structures, which has no source figure
      // (the source prices a world's *output* in ore, not a drone's effect on a
      // citadel), so it is a design decision rather than a defect this test can
      // encode. It is written up as the blocker in `citadel-info.md` Part X.9.
      final npc = pilot();
      final open = staffed(type: 'Ocean', owner: FactionClass.pirate)
        ..defenseLevel = 0
        ..level = 1;
      expect(
        PlanetInvasionAi.canBeat(npc, planet: open, attackerDrones: npc.drones),
        isTrue,
        reason: 'the source table calls level 1 "defenseless … can be taken by '
            'anyone who lands", and `WorldDefenseStats.forWorld` zeroes its '
            'guns for that reason — so this must not become false as garrison '
            'numbers change',
      );
    });

    test('a pilot never targets its own faction, at any level', () {
      final own =
          sectorOf(staffed(type: 'Ocean', owner: FactionClass.duran), id: 20);
      expect(PlanetInvasionAi.findTarget(pilot(), sectors: [own]), isNull);
      expect(
        PlanetInvasionAi.hasTarget(pilot(), sectors: [own]),
        isFalse,
      );
    });

    test('the adjacency gate cannot miss a target findTarget would take', () {
      // **A gate that says false for a real target is a goal that never runs.**
      // Injected as a three-sector chain, which is the shape where a cheap gate
      // and an expensive scan would disagree.
      final a = sectorOf(staffed(type: 'Barren', owner: FactionClass.pirate),
          id: 20, routes: [21]);
      final b = sectorOf(staffed(type: 'Ocean', owner: FactionClass.pirate),
          id: 21, routes: [20, 22]);
      final c = sectorOf(staffed(type: 'Lava', owner: FactionClass.pirate),
          id: 22, routes: [21]);
      final sectors = [a, b, c];
      final npc = pilot(atSector: 20);
      expect(PlanetInvasionAi.hasTarget(npc, sectors: sectors), isTrue);
      expect(PlanetInvasionAi.findTarget(npc, sectors: sectors), isNotNull,
          reason: 'precondition: the gate says yes and the scan must agree');
    });
  });
}
