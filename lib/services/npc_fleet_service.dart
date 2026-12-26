import 'package:cosmic_trader/data/models/faction.dart';
import 'package:cosmic_trader/data/models/npc_ship.dart';
import 'package:cosmic_trader/data/models/planet.dart';
import 'package:cosmic_trader/data/models/sector.dart';

/// What one fleet-arming pass did.
class NpcFleetReport {
  const NpcFleetReport({
    required this.shipsArmed,
    required this.dronesLoaded,
  });

  final int shipsArmed;
  final int dronesLoaded;

  bool get isQuiet => dronesLoaded == 0;

  @override
  String toString() =>
      'NpcFleetReport(ships: $shipsArmed, drones: $dronesLoaded)';
}

/// Loads drones from faction-held worlds onto co-located NPC ships.
///
/// World drone stocks are the NPC fleets' replenishment source: a homeworld or
/// colony produces drones through `Planet.produce`, and a ship in that sector
/// can draw them up to its class capacity (`ShipDefinition.maxDrones`) to man
/// sector screens, fight through them, and invade worlds. Without this pass
/// NPCs only ever had the handful of drones they were created with, so the NPC
/// drone-screen and invasion systems had no way to act in a living universe.
class NpcFleetService {
  const NpcFleetService._();

  /// Fills co-located ships from their faction's worlds up to class capacity.
  ///
  /// [excludedFaction] is the playing faction: the player's own worlds are
  /// theirs to manage, exactly as `NpcColonyService` and
  /// `PlanetProductionService` scope by the same value. Only non-garrison
  /// drones (`Planet.availableDrones`) are taken, so a world's garrison is
  /// never stripped by a fleet pass.
  static NpcFleetReport armShips(
    List<Sector> sectors,
    List<NpcShip> npcs, {
    FactionClass? excludedFaction,
  }) {
    final byId = {for (final s in sectors) s.id: s};
    var shipsArmed = 0;
    var dronesLoaded = 0;

    for (var i = 0; i < npcs.length; i++) {
      final npc = npcs[i];
      if (npc.isDestroyed) continue;
      if (excludedFaction != null && npc.faction == excludedFaction) continue;

      final capacity = npc.shipDef.maxDrones;
      var room = capacity - npc.drones;
      if (room <= 0) continue;

      final sector = byId[npc.currentSectorId];
      if (sector == null) continue;

      var gained = 0;
      for (final planet in sector.planets) {
        if (room <= 0) break;
        if (planet.isDestroyed) continue;
        if (!_heldBy(planet, npc.faction)) continue;
        final available = planet.availableDrones;
        if (available <= 0) continue;
        final take = available < room ? available : room;
        planet.storedDrones -= take;
        room -= take;
        gained += take;
      }

      if (gained > 0) {
        npcs[i] = npc.copyWith(drones: npc.drones + gained);
        shipsArmed++;
        dronesLoaded += gained;
      }
    }

    return NpcFleetReport(
      shipsArmed: shipsArmed,
      dronesLoaded: dronesLoaded,
    );
  }

  static bool _heldBy(Planet planet, FactionClass faction) =>
      planet.owner == faction ||
      (planet.owner == null &&
          planet.isHomeworld &&
          planet.homeworldOf == faction);
}
