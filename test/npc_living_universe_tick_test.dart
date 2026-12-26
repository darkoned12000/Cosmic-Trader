import 'package:flutter_test/flutter_test.dart';
import 'package:cosmic_trader/data/models/faction.dart';
import 'package:cosmic_trader/data/models/npc_ship.dart';
import 'package:cosmic_trader/data/models/planet.dart';
import 'package:cosmic_trader/data/models/sector.dart';
import 'package:cosmic_trader/data/models/ship_templates.dart';
import 'package:cosmic_trader/data/storage/npc_storage.dart';
import 'package:cosmic_trader/data/storage/player_storage.dart';
import 'package:cosmic_trader/data/storage/universe_storage.dart';
import 'package:cosmic_trader/services/game_clock.dart';
import 'package:cosmic_trader/services/game_tick_service.dart';
import 'package:cosmic_trader/services/npc_expansion_service.dart';
import 'support/storage_fakes.dart';

/// The two new living-universe passes are wired into the real tick: a faction
/// ship loads drones from its own world, and a faction ship co-located with an
/// unclaimed world claims it.
void main() {
  test('a tick arms NPC ships and expands NPC colonies through the real loop',
      () async {
    final homeworld = Planet(
      id: 'home',
      name: 'Kravos',
      planetType: 'Lava',
      owner: FactionClass.duran,
      isHomeworld: true,
      homeworldOf: FactionClass.duran,
      population: 10000,
      storedDrones: 5000,
    );
    final freeWorld = Planet(
      id: 'free',
      name: 'Freehold',
      planetType: 'Terran',
    );
    final sector = Sector(
      id: 20,
      name: 'Duran Gate',
      x: 0,
      y: 0,
      warpRoutes: const [],
      planets: [homeworld, freeWorld],
    );
    final npc = NpcShip.create(
      faction: FactionClass.duran,
      shipDef: ShipDefinition.allShips.firstWhere(
        (s) => s.shipClass == ShipClassType.battleship,
        orElse: () => ShipDefinition.allShips.first,
      ),
      currentSectorId: 20,
      startingCredits: 10000,
      seed: 7,
    ).copyWith(drones: 0);

    UniverseStorage.instanceForTest = FaithfulUniverse([sector]);
    NpcStorage.instanceForTest = FakeNpcStorage([npc]);
    PlayerStorage.instanceForTest = FakePlayerStorage([]);
    GameClock.resetForTest(NpcExpansionService.claimInterval - 1);
    addTearDown(() {
      UniverseStorage.instanceForTest = null;
      NpcStorage.instanceForTest = null;
      PlayerStorage.instanceForTest = null;
      GameClock.resetForTest(0);
    });

    await GameTickService().processTickNow();

    // Read the shared graph, not the fixture objects: FaithfulUniverse decodes
    // fresh objects on its first load.
    final after = (await UniverseStorage.instance.loadUniverse()).single;
    final afterHome = after.planets.firstWhere((p) => p.id == 'home');
    final afterFree = after.planets.firstWhere((p) => p.id == 'free');
    expect(afterFree.owner, FactionClass.duran,
        reason: 'the expansion pass claims an unclaimed world where a faction '
            'ship is present');
    expect(afterFree.population, greaterThan(0),
        reason: 'the colony pass then seeds and staffs the claimed world');
    final savedNpc =
        (await NpcStorage().loadAll()).firstWhere((n) => n.id == npc.id);
    expect(savedNpc.drones, greaterThanOrEqualTo(5000),
        reason: 'the fleet pass loads the homeworld\'s available drones');
    expect(afterHome.storedDrones, lessThan(5000),
        reason: 'loaded drones leave the world\'s store');
  });
}
