import 'package:flutter_test/flutter_test.dart';
import 'package:cosmic_trader/data/models/faction.dart';
import 'package:cosmic_trader/data/models/npc_ship.dart';
import 'package:cosmic_trader/data/models/planet.dart';
import 'package:cosmic_trader/data/models/planet_classes.dart';
import 'package:cosmic_trader/data/models/sector.dart';
import 'package:cosmic_trader/data/models/ship_templates.dart';
import 'package:cosmic_trader/services/npc_ai/npc_ai_service.dart';
import 'package:cosmic_trader/services/npc_ai/npc_goal.dart';

/// The NPC invasion goal, driven through the real `processTurn`.
NpcShip _npc({
  FactionClass faction = FactionClass.duran,
  int drones = 20000,
}) =>
    NpcShip.create(
      faction: faction,
      shipDef: ShipDefinition.allShips.firstWhere(
        (s) => s.shipClass == ShipClassType.battleship,
        orElse: () => ShipDefinition.allShips.first,
      ),
      currentSectorId: 20,
      startingCredits: 10000,
      seed: 3,
    ).copyWith(drones: drones);

Planet _staffedWorld({
  String id = 'w1',
  FactionClass owner = FactionClass.pirate,
  int level = 1,
  double shield = 0,
  double hull = 1000,
  int garrison = 0,
}) {
  final p = Planet(
    id: id,
    name: 'Providence',
    planetType: 'Ocean',
    owner: owner,
    level: level,
    shield: shield,
    maxShield: shield,
    hull: hull,
    maxHull: hull,
  );
  var pop = 0;
  var minerals = 0;
  var organics = 0;
  var industrial = 0;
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
  if (garrison > 0) {
    if (p.level < Planet.combatComputerLevel) {
      p.level = Planet.combatComputerLevel;
    }
    p.storedDrones = garrison;
    p.assignGarrison(garrison);
  }
  return p;
}

Sector _sector(Planet world) => Sector(
      id: 20,
      name: 'Sector 20',
      x: 0,
      y: 0,
      warpRoutes: const [],
      planets: [world],
    );

void main() {
  test('an NPC invades and captures a world it can beat', () {
    final world = _staffedWorld(
      shield: 2000,
      hull: 4000,
      garrison: 2000,
    );
    final sector = _sector(world);
    final npc = _npc(drones: 20000).copyWith(
      currentGoal: NpcGoal(
        type: NpcGoalType.invadePlanet,
        status: NpcGoalStatus.travelling,
        createdAt: DateTime.now(),
        params: {'targetSectorId': 20, 'planetId': world.id},
      ),
    );

    final after = NpcAiService.processTurn(npc, [sector], [], [npc]);

    expect(world.owner, FactionClass.duran,
        reason: 'the invasion breached the citadel and captured the world');
    expect(after.drones, lessThan(20000),
        reason: 'the attacker pays drones for the assault');
    expect(after.currentGoal?.type, isNot(NpcGoalType.tradeRoute));
  });

  test('an NPC calls off an invasion it can no longer win', () {
    final world = _staffedWorld(
      level: 7,
      shield: 34000,
      hull: 120000,
    )..defenseLevel = 4;
    final sector = _sector(world);
    final npc = _npc(drones: 6000).copyWith(
      currentGoal: NpcGoal(
        type: NpcGoalType.invadePlanet,
        status: NpcGoalStatus.travelling,
        createdAt: DateTime.now(),
        params: {'targetSectorId': 20, 'planetId': world.id},
      ),
    );

    NpcAiService.processTurn(npc, [sector], [], [npc]);

    expect(world.owner, FactionClass.pirate,
        reason: 'the citadel is too strong for 6,000 drones');
    expect(world.shield, 34000,
        reason: 'a called-off invasion does not damage the world');
  });

  test('an NPC never targets a world owned by its own faction', () {
    final world = _staffedWorld(owner: FactionClass.duran);
    final sector = _sector(world);
    final npc = _npc(drones: 20000).copyWith(
      currentGoal: NpcGoal(
        type: NpcGoalType.invadePlanet,
        status: NpcGoalStatus.travelling,
        createdAt: DateTime.now(),
        params: {'targetSectorId': 20, 'planetId': world.id},
      ),
    );

    NpcAiService.processTurn(npc, [sector], [], [npc]);

    expect(world.owner, FactionClass.duran);
  });
}
