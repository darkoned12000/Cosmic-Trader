import 'package:flutter_test/flutter_test.dart';
import 'package:cosmic_trader/data/models/faction.dart';
import 'package:cosmic_trader/data/models/npc_ship.dart';
import 'package:cosmic_trader/data/models/planet.dart';
import 'package:cosmic_trader/data/models/sector.dart';
import 'package:cosmic_trader/data/models/ship_templates.dart';
import 'package:cosmic_trader/services/npc_expansion_service.dart';

NpcShip _ship(
  FactionClass faction, {
  int sector = 20,
}) =>
    NpcShip.create(
      faction: faction,
      shipDef: ShipDefinition.allShips.first,
      currentSectorId: sector,
      startingCredits: 10000,
      seed: 1,
    );

Planet _world(String id, {FactionClass? owner, bool homeworld = false}) =>
    Planet(
      id: id,
      name: 'World $id',
      planetType: 'Terran',
      owner: owner,
      isHomeworld: homeworld,
      homeworldOf: homeworld ? owner : null,
    );

Sector _sector(int id, List<Planet> planets) => Sector(
      id: id,
      name: 'S$id',
      x: id.toDouble(),
      y: 0,
      warpRoutes: const [],
      planets: planets,
    );

void main() {
  test('does nothing off the claim interval', () {
    final world = _world('w1');
    final sector = _sector(20, [world]);
    final report = NpcExpansionService.process(
      [sector],
      [_ship(FactionClass.duran)],
      tick: NpcExpansionService.claimInterval - 1,
    );
    expect(report.isQuiet, isTrue);
    expect(world.owner, isNull);
  });

  test('a faction ship co-located with an unclaimed world claims it', () {
    final world = _world('w1');
    final sector = _sector(20, [world]);
    final report = NpcExpansionService.process(
      [sector],
      [_ship(FactionClass.duran)],
      tick: NpcExpansionService.claimInterval,
    );
    expect(report.claimed, ['World w1']);
    expect(world.owner, FactionClass.duran);
  });

  test('homeworlds, owned worlds, and the excluded faction are skipped', () {
    final homeworld =
        _world('home', owner: FactionClass.duran, homeworld: true);
    final owned = _world('owned', owner: FactionClass.vinari);
    final sector = _sector(20, [homeworld, owned]);
    final report = NpcExpansionService.process(
      [sector],
      [_ship(FactionClass.duran)],
      tick: NpcExpansionService.claimInterval,
    );
    expect(report.isQuiet, isTrue);
    expect(homeworld.owner, FactionClass.duran);
    expect(owned.owner, FactionClass.vinari);

    final free = _world('free');
    final freeSector = _sector(21, [free]);
    final excluded = NpcExpansionService.process(
      [freeSector],
      [_ship(FactionClass.trader, sector: 21)],
      tick: NpcExpansionService.claimInterval,
      excludedFaction: FactionClass.trader,
    );
    expect(excluded.isQuiet, isTrue);
    expect(free.owner, isNull);
  });

  test('the per-faction colony cap is respected', () {
    final worlds = <Planet>[
      for (var i = 0; i < 4; i++) _world('c$i', owner: FactionClass.duran),
      _world('free'),
    ];
    final sector = _sector(20, worlds);
    final report = NpcExpansionService.process(
      [sector],
      [_ship(FactionClass.duran)],
      tick: NpcExpansionService.claimInterval,
    );
    expect(report.isQuiet, isTrue, reason: 'four held colonies is the cap');
    expect(worlds.last.owner, isNull);
  });
}
