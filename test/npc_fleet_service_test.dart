import 'package:flutter_test/flutter_test.dart';
import 'package:cosmic_trader/data/models/faction.dart';
import 'package:cosmic_trader/data/models/npc_ship.dart';
import 'package:cosmic_trader/data/models/planet.dart';
import 'package:cosmic_trader/data/models/sector.dart';
import 'package:cosmic_trader/data/models/ship_templates.dart';
import 'package:cosmic_trader/services/npc_fleet_service.dart';

NpcShip _ship({
  FactionClass faction = FactionClass.duran,
  int sector = 1,
  ShipClassType shipClass = ShipClassType.battleship,
  int drones = 0,
}) =>
    NpcShip.create(
      faction: faction,
      shipDef: ShipDefinition.allShips.firstWhere(
        (s) => s.shipClass == shipClass,
        orElse: () => ShipDefinition.allShips.first,
      ),
      currentSectorId: sector,
      startingCredits: 10000,
      seed: 1,
    ).copyWith(drones: drones);

Planet _world({
  FactionClass? owner = FactionClass.duran,
  int storedDrones = 0,
  int garrison = 0,
}) {
  final p = Planet(
    id: 'w',
    name: 'World',
    planetType: 'Terran',
    owner: owner,
    storedDrones: storedDrones,
  );
  if (garrison > 0) {
    p.level = Planet.combatComputerLevel;
    p.assignGarrison(garrison);
  }
  return p;
}

Sector _sector(int id, List<Planet> planets, {List<int> warps = const []}) =>
    Sector(
      id: id,
      name: 'S$id',
      x: id.toDouble(),
      y: 0,
      warpRoutes: warps,
      planets: planets,
    );

void main() {
  test('loads available drones onto a co-located faction ship', () {
    final world = _world(storedDrones: 5000, garrison: 1000);
    final sectors = [
      _sector(20, [world])
    ];
    final npcs = [_ship(sector: 20)];

    final report = NpcFleetService.armShips(sectors, npcs);

    expect(report.dronesLoaded, 4000);
    expect(report.shipsArmed, 1);
    expect(npcs.single.drones, 4000);
    expect(world.storedDrones, 1000, reason: 'the garrison is not fleet stock');
    expect(world.activeGarrison, 1000);
  });

  test('never loads more than the ship class can carry', () {
    final world = _world(storedDrones: 100000);
    final sectors = [
      _sector(20, [world])
    ];
    final npcs = [_ship(sector: 20, shipClass: ShipClassType.interceptor)];

    final report = NpcFleetService.armShips(sectors, npcs);

    expect(report.dronesLoaded, ShipClassType.interceptor.maxDrones);
    expect(npcs.single.drones, ShipClassType.interceptor.maxDrones);
    expect(world.storedDrones, 100000 - ShipClassType.interceptor.maxDrones);
  });

  test('ignores other factions\' worlds, distant worlds, and excluded ships',
      () {
    final otherFactionWorld =
        _world(owner: FactionClass.vinari, storedDrones: 5000);
    final traderWorld = _world(owner: FactionClass.trader, storedDrones: 5000);
    final distantWorld = _world(owner: FactionClass.duran, storedDrones: 5000);
    final sectors = [
      _sector(20, [otherFactionWorld]),
      _sector(21, [traderWorld]),
      _sector(30, [distantWorld]),
    ];
    final duran = _ship(faction: FactionClass.duran, sector: 20);
    final trader = _ship(faction: FactionClass.trader, sector: 21);
    final npcs = [duran, trader];

    final report = NpcFleetService.armShips(
      sectors,
      npcs,
      excludedFaction: FactionClass.trader,
    );

    expect(report.dronesLoaded, 0);
    expect(npcs[0].drones, 0);
    expect(npcs[1].drones, 0,
        reason: 'the playing faction\'s ships are not armed by the tick');
    expect(otherFactionWorld.storedDrones, 5000);
    expect(traderWorld.storedDrones, 5000);
    expect(distantWorld.storedDrones, 5000);
  });
}
