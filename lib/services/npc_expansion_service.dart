import 'package:cosmic_trader/data/models/faction.dart';
import 'package:cosmic_trader/data/models/npc_ship.dart';
import 'package:cosmic_trader/data/models/planet.dart';
import 'package:cosmic_trader/data/models/sector.dart';
import 'package:cosmic_trader/services/game_event_log.dart';
import 'package:cosmic_trader/services/npc_ai/planet_colony_ai.dart';

/// What one NPC expansion pass did.
class NpcExpansionReport {
  const NpcExpansionReport({required this.claimed});

  /// Names of worlds newly claimed, in claim order.
  final List<String> claimed;

  bool get isQuiet => claimed.isEmpty;

  @override
  String toString() => 'NpcExpansionReport(claimed: ${claimed.length})';
}

/// Lets NPC factions establish new colonies on unclaimed worlds.
///
/// This is the "create" half of NPC planet life: `NpcColonyService` staffs,
/// seeds and sells from worlds a faction already owns, but without this a
/// faction could only ever gain worlds by invasion. A faction ship in a sector
/// with an unclaimed non-homeworld world may plant a colony there, at the same
/// colony cap `PlanetColonyAi` enforces everywhere else.
///
/// Throttled to one claim per faction per [claimInterval] ticks so the galaxy
/// fills gradually rather than every unclaimed world being taken on the first
/// tick. Deterministic: sectors and planets are visited in list order.
class NpcExpansionService {
  const NpcExpansionService._();

  /// Ticks between expansion attempts (360 ticks = 3 hours of play).
  static const int claimInterval = 360;

  static NpcExpansionReport process(
    List<Sector> sectors,
    List<NpcShip> npcs, {
    required int tick,
    FactionClass? excludedFaction,
  }) {
    if (tick <= 0 || tick % claimInterval != 0) {
      return const NpcExpansionReport(claimed: []);
    }

    final allWorlds = <Planet>[];
    for (final sector in sectors) {
      allWorlds.addAll(sector.planets);
    }
    final claimed = <String>[];

    for (final faction in FactionClass.values) {
      if (excludedFaction != null && faction == excludedFaction) continue;
      if (!PlanetColonyAi.mayTakeAnotherColony(
        worlds: allWorlds,
        factionName: faction.name,
      )) {
        continue;
      }

      for (final npc in npcs) {
        if (npc.isDestroyed || npc.faction != faction) continue;
        final sector = _sectorById(sectors, npc.currentSectorId);
        if (sector == null) continue;

        Planet? target;
        for (final planet in sector.planets) {
          if (planet.isDestroyed || planet.isHomeworld) continue;
          if (planet.owner != null) continue;
          target = planet;
          break;
        }
        if (target == null) continue;

        target.owner = faction;
        claimed.add(target.name);
        GameEventLog.global.system(
          '[${npc.pilotName}] established a ${faction.name} colony on '
          '${target.name} in Sector #${sector.id}',
        );
        break;
      }
    }

    return NpcExpansionReport(claimed: claimed);
  }

  static Sector? _sectorById(List<Sector> sectors, int id) {
    for (final sector in sectors) {
      if (sector.id == id) return sector;
    }
    return null;
  }
}
