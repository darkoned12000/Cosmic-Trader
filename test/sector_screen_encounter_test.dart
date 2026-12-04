import 'package:cosmic_trader/data/models/faction.dart';
import 'package:cosmic_trader/data/models/npc_ship.dart';
import 'package:cosmic_trader/data/models/sector.dart';
import 'package:cosmic_trader/data/models/ship_templates.dart';
import 'package:cosmic_trader/services/npc_ai/npc_memory.dart';
import 'package:cosmic_trader/services/npc_ai/npc_personality.dart';
import 'package:cosmic_trader/services/sector_screen_encounter.dart';
import 'package:flutter_test/flutter_test.dart';

/// NPCs meeting deployed deployed drones.
///
/// **The rule this file pins, per stance:**
///
/// | stance | entrant's choice |
/// |---|---|
/// | toll | pay the quoted toll, or turn back |
/// | defensive | fight with their own drones, or turn back |
/// | offensive | no choice — the screen opens fire |
///
/// Same faction as the owner always passes free. An NPC with no drones cannot
/// fight, so on a fighting stance they turn back. A retreat is implemented as
/// *not entering* and is remembered in `NpcMemory.blockedScreens`, so the goal
/// does not march them straight back in next tick.
void main() {
  NpcShip npc({
    FactionClass faction = FactionClass.trader,
    int drones = 5000,
    int credits = 10000,
    int sector = 1,
    ShipDefinition? shipDef,
    NpcPersonality? personality,
    NpcMemory? memory,
  }) {
    var ship = NpcShip.create(
      faction: faction,
      shipDef: shipDef ?? ShipDefinition.allShips.first,
      currentSectorId: sector,
      startingCredits: credits,
      seed: 42,
    );
    return ship.copyWith(
      drones: drones,
      currentSectorId: sector,
      personality: personality ?? ship.personality,
      memory: memory ?? ship.memory,
    );
  }

  Sector screened({
    int drones = 4000,
    FactionClass? owner = FactionClass.pirate,
    DroneStance stance = DroneStance.toll,
  }) =>
      Sector(
        id: 2,
        name: 'Kronos Reach',
        x: 100,
        y: 50,
        warpRoutes: const [1],
        sectorDrones: drones,
        sectorDroneOwner: owner,
        droneStance: stance,
      );

  group('allies pass free', () {
    test('same faction as the owner pays nothing and decides nothing', () {
      final s = screened(owner: FactionClass.trader, stance: DroneStance.toll);
      final entrant = npc(faction: FactionClass.trader, credits: 0);

      final r = SectorScreenEncounter.resolve(
          npc: entrant, sector: s, fromSectorId: 1);

      expect(r.outcome, ScreenEncounterOutcome.allyPassage);
      expect(r.entered, isTrue);
      expect(r.tollPaid, 0);
      expect(r.npc.credits, 0, reason: 'not a credit moved');
      expect(r.npc.drones, 5000, reason: 'not a drone moved');
      expect(r.sectorDronesRemaining, 4000);
    });

    test('allies pass an offensive screen too', () {
      final s =
          screened(owner: FactionClass.trader, stance: DroneStance.offensive);
      final r = SectorScreenEncounter.resolve(
        npc: npc(faction: FactionClass.trader),
        sector: s,
        fromSectorId: 1,
      );
      expect(r.outcome, ScreenEncounterOutcome.allyPassage);
      expect(r.entered, isTrue);
    });

    test('no screen means no encounter at all', () {
      final empty =
          Sector(id: 2, name: 'Empty', x: 0, y: 0, warpRoutes: const [1]);
      final r = SectorScreenEncounter.resolve(
          npc: npc(), sector: empty, fromSectorId: 1);
      expect(r.outcome, ScreenEncounterOutcome.allyPassage);
      expect(r.logLine, isEmpty,
          reason: 'nothing happened, so nothing is said');
    });
  });

  group('toll: pay or turn back', () {
    test('an entrant who can afford it pays and enters', () {
      // 4000 drones at half a credit each = 2000 cr.
      final s = screened();
      final entrant = npc(credits: 10000);

      final r = SectorScreenEncounter.resolve(
          npc: entrant, sector: s, fromSectorId: 1);

      expect(r.outcome, ScreenEncounterOutcome.paidToll);
      expect(r.entered, isTrue);
      expect(r.tollPaid, 2000);
      expect(r.npc.credits, 8000);
      expect(r.sectorDronesRemaining, 4000,
          reason: 'a paid toll costs no drones on either side');
    });

    test('an entrant who cannot afford it turns back with nothing lost', () {
      final s = screened();
      final entrant = npc(credits: 100);

      final r = SectorScreenEncounter.resolve(
          npc: entrant, sector: s, fromSectorId: 1);

      expect(r.outcome, ScreenEncounterOutcome.turnedAway);
      expect(r.entered, isFalse);
      expect(r.tollPaid, 0);
      expect(r.npc.credits, 100, reason: 'no credit, no fight, no charge');
      expect(r.npc.drones, 5000);
      expect(r.sectorDronesRemaining, 4000);
      expect(r.npc.memory.isScreenBlocked(2), isTrue,
          reason: 'the retreat is remembered, or the goal marches them back '
              'into the same screen next tick');
    });

    test('the log names the price and the way back', () {
      final s = screened();
      final r = SectorScreenEncounter.resolve(
          npc: npc(credits: 100), sector: s, fromSectorId: 7);
      expect(r.logLine, contains('2000 cr toll'));
      expect(r.logLine, contains('Sector 7'));
    });
  });

  group('defensive: fight or turn back', () {
    // The fixture ship is a Duran interceptor: 1.75 odds. 5000 NPC drones at
    // 1.75 = 8750 estimate vs 4000 screen drones at defensive 1.2 = 4800, so
    // this entrant eyeballs a win and fights.

    test('an entrant who eyeballs a win fights', () {
      final s = screened(stance: DroneStance.defensive);

      final r =
          SectorScreenEncounter.resolve(npc: npc(), sector: s, fromSectorId: 1);

      expect(
        r.outcome,
        anyOf([
          ScreenEncounterOutcome.foughtThrough,
          ScreenEncounterOutcome.repelled,
        ]),
        reason: 'they chose to fight; the exchange decides the rest',
      );
      // Either way drones were spent on both sides — a fight happened.
      expect(
          5000 - r.npc.drones + (4000 - r.sectorDronesRemaining) > 0, isTrue);
    });

    test('an outgunned entrant turns back without spending a drone', () {
      final s = screened(drones: 100000, stance: DroneStance.defensive);
      final entrant = npc(drones: 100);

      final r = SectorScreenEncounter.resolve(
          npc: entrant, sector: s, fromSectorId: 1);

      expect(r.outcome, ScreenEncounterOutcome.turnedAway);
      expect(r.entered, isFalse);
      expect(r.npc.drones, 100, reason: 'no fight, no losses');
      expect(r.sectorDronesRemaining, 100000);
      expect(r.npc.memory.isScreenBlocked(2), isTrue);
    });

    test('no drones means no fight, however aggressive', () {
      final s = screened(drones: 10, stance: DroneStance.defensive);
      final entrant = npc(
        drones: 0,
        personality: NpcPersonality.duranWarlord, // aggression 0.95
      );

      final r = SectorScreenEncounter.resolve(
          npc: entrant, sector: s, fromSectorId: 1);

      expect(r.outcome, ScreenEncounterOutcome.turnedAway,
          reason: 'the exchange is drones against drones, and zero drones '
              'commit zero');
    });

    test('a warlord fights a losing battle anyway', () {
      // Aggression >= 0.8 overrides the eyeball. A warlord does not do
      // arithmetic — and the losses that follow are the price of that.
      final s = screened(drones: 100000, stance: DroneStance.defensive);
      final entrant = npc(
        drones: 5000,
        personality: NpcPersonality.duranWarlord,
      );

      final r = SectorScreenEncounter.resolve(
          npc: entrant, sector: s, fromSectorId: 1);

      expect(
        r.outcome,
        anyOf([
          ScreenEncounterOutcome.foughtThrough,
          ScreenEncounterOutcome.repelled,
        ]),
        reason: 'they fought; against 100K drones at 1.2 that means repelled '
            'with losses, which is exactly what warlords are for',
      );
      expect(r.npc.drones, lessThan(5000));
    });
  });

  group('offensive: no choice', () {
    test('the screen opens fire without asking', () {
      final s = screened(stance: DroneStance.offensive);

      final r =
          SectorScreenEncounter.resolve(npc: npc(), sector: s, fromSectorId: 1);

      // 5000 at 1.75 vs 4000 at 1.2: the entrant wins this one.
      expect(r.outcome, ScreenEncounterOutcome.foughtThrough);
      expect(r.entered, isTrue);
      expect(r.sectorDronesRemaining, 0);
      expect(r.sectorOwnerRemaining, isNotNull,
          reason: 'a wiped screen keeps its owner so uncollected toll revenue '
              'stays collectible — hasDroneScreen is false at zero drones '
              'either way, so this changes no display');
      expect(r.npc.drones, lessThan(5000),
          reason: 'breaking a screen costs fighters');
    });

    test('a screen that holds repels, and the pilot remembers', () {
      final s = screened(drones: 100000, stance: DroneStance.offensive);
      final entrant = npc(drones: 5000);

      final r = SectorScreenEncounter.resolve(
          npc: entrant, sector: s, fromSectorId: 1);

      expect(r.outcome, ScreenEncounterOutcome.repelled);
      expect(r.entered, isFalse);
      expect(r.npc.drones, lessThan(5000));
      expect(r.sectorDronesRemaining, lessThan(100000),
          reason: 'the screen paid for holding, in drones — defence is a '
              'stockpile, not a stat');
      expect(r.sectorOwnerRemaining, FactionClass.pirate,
          reason: 'a held screen keeps its owner');
      expect(r.npc.memory.isScreenBlocked(2), isTrue);
    });

    test('an unarmed entrant turns back from an offensive screen', () {
      final s = screened(drones: 10, stance: DroneStance.offensive);
      final r = SectorScreenEncounter.resolve(
          npc: npc(drones: 0), sector: s, fromSectorId: 1);
      expect(r.outcome, ScreenEncounterOutcome.turnedAway);
      expect(r.sectorDronesRemaining, 10);
    });
  });

  group('wouldWinFight', () {
    test('is the eyeball, not the simulation', () {
      // Interceptor 1.75 vs defensive 1.2: 5000*1.75 = 8750 vs 4000*1.2 = 4800.
      expect(
          SectorScreenEncounter.wouldWinFight(
              npc(), screened(stance: DroneStance.defensive)),
          isTrue);
      expect(
          SectorScreenEncounter.wouldWinFight(npc(drones: 100),
              screened(drones: 100000, stance: DroneStance.defensive)),
          isFalse);
      expect(
          SectorScreenEncounter.wouldWinFight(
              npc(drones: 0), screened(stance: DroneStance.defensive)),
          isFalse);
      expect(
          SectorScreenEncounter.wouldWinFight(npc(),
              Sector(id: 2, name: 'Empty', x: 0, y: 0, warpRoutes: const [1])),
          isFalse,
          reason: 'no screen is not a fight anyone can win');
    });
  });

  group('screen block memory', () {
    test('records, cools, and caps like the route cooldown it mirrors', () {
      var memory = const NpcMemory();
      expect(memory.isScreenBlocked(2, nowMs: 1000), isFalse);

      memory = memory.withBlockedScreen(2, nowMs: 1000);
      expect(memory.isScreenBlocked(2, nowMs: 1001), isTrue);
      expect(
          memory.isScreenBlocked(2,
              nowMs: 1000 + NpcMemory.screenBlockCooldown.inMilliseconds),
          isFalse,
          reason: 'a stale block reads as open — a screen that burned a pilot '
              'five minutes ago may be gone, and permanent avoidance would '
              'strand goals behind screens that no longer exist');
      expect(memory.coolingScreens(nowMs: 1001), {2});
    });

    test('round-trips through JSON, dropping garbage', () {
      var memory =
          const NpcMemory().withBlockedScreen(2, nowMs: 1000).withBlockedScreen(
                9,
                nowMs: 2000,
              );
      final reloaded =
          NpcMemory.fromJson(Map<String, dynamic>.from(memory.toJson()));
      expect(reloaded.blockedScreens, {2: 1000, 9: 2000});

      final legacy = NpcMemory.fromJson(const <String, dynamic>{});
      expect(legacy.blockedScreens, isEmpty,
          reason: 'a pre-screen save reads as never turned away');

      final corrupt = NpcMemory.fromJson({
        'blockedScreens': {'abc': 1000, '3': 'not-a-number', '4': 4000},
      });
      expect(corrupt.blockedScreens, {4: 4000},
          reason: 'unparseable keys and values are dropped, not trusted');
    });
  });
}
