import 'package:cosmic_trader/data/models/faction.dart';
import 'package:cosmic_trader/data/models/npc_ship.dart';
import 'package:cosmic_trader/data/models/sector.dart';
import 'package:cosmic_trader/data/models/ship_templates.dart';
import 'package:cosmic_trader/services/npc_ai/npc_ai_service.dart';
import 'package:cosmic_trader/services/npc_ai/npc_goal.dart';
import 'package:cosmic_trader/services/npc_ai/npc_memory.dart';
import 'package:flutter_test/flutter_test.dart';

/// NPCs actually meeting screens while moving.
///
/// The encounter service decides; this file proves the decision is **reached** —
/// that a travelling NPC's hop routes through the screen check rather than
/// around it. Every test drives the public `processTurn` with a flee goal
/// (travelling, uninterruptible, no execution side effects en route), so the
/// only thing that can change the sector is the movement step.
///
/// Layout for every test: 1 ↔ 2 ↔ 3, with the screen on 2 and the pilot
/// starting in 1 aiming at 3. One `processTurn` is one hop.
void main() {
  NpcShip mkPilot({
    FactionClass faction = FactionClass.trader,
    int drones = 5000,
    int credits = 10000,
    int energy = 1000,
  }) {
    final ship = NpcShip.create(
      faction: faction,
      shipDef: ShipDefinition.allShips.first,
      currentSectorId: 1,
      startingCredits: credits,
      seed: 42,
    );
    return ship.copyWith(
      drones: drones,
      energy: energy,
      maxEnergy: 1000,
      currentSectorId: 1,
      currentGoal: NpcGoal(
        type: NpcGoalType.flee,
        status: NpcGoalStatus.travelling,
        createdAt: DateTime(2026),
        params: {'targetSectorId': 3},
      ),
    );
  }

  List<Sector> galaxy({
    int screenDrones = 4000,
    FactionClass? owner = FactionClass.pirate,
    DroneStance stance = DroneStance.toll,
  }) =>
      [
        Sector(id: 1, name: 'One', x: 0, y: 0, warpRoutes: const [2]),
        Sector(
          id: 2,
          name: 'Two',
          x: 100,
          y: 0,
          warpRoutes: const [1, 3],
          sectorDrones: screenDrones,
          sectorDroneOwner: owner,
          droneStance: stance,
        ),
        Sector(id: 3, name: 'Three', x: 200, y: 0, warpRoutes: const [2]),
      ];

  Sector sectorBy(List<Sector> sectors, int id) =>
      sectors.firstWhere((s) => s.id == id);

  test('a toll screen takes its toll and lets the pilot through', () {
    // 4000 drones at half a credit = 2000 cr.
    final sectors = galaxy();
    final pilot = mkPilot(credits: 10000);

    final after = NpcAiService.processTurn(pilot, sectors, const [], [pilot]);

    expect(after.currentSectorId, 2, reason: 'paid, so entered');
    expect(after.credits, 8000);
    expect(sectorBy(sectors, 2).tollRevenue, 2000,
        reason: 'the toll accrues on the sector for the owner to collect — '
            'the tick never saves players, so crediting the owner directly '
            'would be discarded with the pass snapshot');
    expect(sectorBy(sectors, 2).sectorDrones, 4000,
        reason: 'a paid toll costs no drones on either side');
  });

  test('a pilot who cannot pay stays put and remembers', () {
    final sectors = galaxy();
    final pilot = mkPilot(credits: 100);

    final after = NpcAiService.processTurn(pilot, sectors, const [], [pilot]);

    expect(after.currentSectorId, 1,
        reason: 'retreat is not entering — they never left');
    expect(after.credits, 100);
    expect(after.memory.coolingScreens().contains(2), isTrue,
        reason: 'without the memory the goal marches them back into the same '
            'screen next tick, and the tick after that, forever');
    expect(sectorBy(sectors, 2).tollRevenue, 0);
  });

  test('a blocked pilot bends around instead of retrying', () {
    final sectors = galaxy();
    // Freshly burned, heading at 3 through the screened 2.
    final pilot = mkPilot(credits: 100).copyWith(
      memory: const NpcMemory().withBlockedScreen(2),
    );

    final after = NpcAiService.processTurn(pilot, sectors, const [], [pilot]);

    // 1's only warp is 2, and 2 is both blocked and unavoidable transit — the
    // avoidance bends around only when there is something to bend *to*. With
    // nowhere else to go the pilot still probes, still retreats, and refreshes
    // the memory. The assertion is that they do not *enter*.
    expect(after.currentSectorId, 1);
  });

  test('an offensive screen opens fire on the way through', () {
    final sectors = galaxy(stance: DroneStance.offensive);
    final pilot = mkPilot();

    final after = NpcAiService.processTurn(pilot, sectors, const [], [pilot]);

    // 5000 interceptor drones at 1.75 vs 4000 at 1.2: breaks it.
    expect(after.currentSectorId, 2, reason: 'fought through, so entered');
    expect(after.drones, lessThan(5000),
        reason: 'breaking a screen costs fighters');
    expect(sectorBy(sectors, 2).sectorDrones, 0);
    expect(sectorBy(sectors, 2).hasDroneScreen, isFalse);
    expect(sectorBy(sectors, 2).sectorDroneOwner, FactionClass.pirate,
        reason: 'a wiped screen keeps its owner so revenue stays collectible');
  });

  test('a screen that holds sends the pilot home lighter', () {
    final sectors = galaxy(screenDrones: 100000, stance: DroneStance.offensive);
    final pilot = mkPilot();

    final after = NpcAiService.processTurn(pilot, sectors, const [], [pilot]);

    expect(after.currentSectorId, 1, reason: 'repelled, so never entered');
    expect(after.drones, lessThan(5000));
    expect(sectorBy(sectors, 2).sectorDrones, lessThan(100000),
        reason: 'defence is a stockpile: holding costs the screen drones too');
    expect(after.memory.coolingScreens().contains(2), isTrue);
  });

  test('allies sail through a screen without a decision', () {
    final sectors = galaxy(owner: FactionClass.trader);
    final pilot = mkPilot(faction: FactionClass.trader, credits: 0, drones: 0);

    final after = NpcAiService.processTurn(pilot, sectors, const [], [pilot]);

    expect(after.currentSectorId, 2);
    expect(sectorBy(sectors, 2).sectorDrones, 4000);
  });

  test('an empty screen is just a warp', () {
    final sectors = galaxy(screenDrones: 0, owner: null);
    final pilot = mkPilot();

    final after = NpcAiService.processTurn(pilot, sectors, const [], [pilot]);

    expect(after.currentSectorId, 2);
  });

  test('retreating still burns the warp', () {
    final sectors = galaxy();
    final pilot = mkPilot(credits: 100, energy: 1000);

    final after = NpcAiService.processTurn(pilot, sectors, const [], [pilot]);

    expect(after.currentSectorId, 1);
    expect(after.energy, lessThan(1000),
        reason: 'probing a screen is not free reconnaissance — and it bounds '
            'the retry loop even without the memory: a pilot that keeps '
            'testing a screen runs dry and goes to refuel instead');
  });
}
