import 'package:cosmic_trader/data/models/faction.dart';
import 'package:cosmic_trader/data/models/planet.dart';
import 'package:cosmic_trader/data/models/port.dart';
import 'package:cosmic_trader/data/models/port_defense_config.dart';
import 'package:cosmic_trader/services/world_defense_service.dart';
import 'package:flutter_test/flutter_test.dart';

/// A levelled citadel is **already** a complete port defender, and nothing had
/// noticed.
///
/// The spine was built that way — `levelUp` writes `defenseLevel`,
/// `maxHull`/`hull` and `maxShield`/`shield` — but nothing asserted it, while the
/// ability table beside it (`citadelAbilities`) has no readers at all. So the
/// premise of the invasion work, "reuse the port engine", was an inherited claim
/// rather than a checked fact. These are the checks.
void main() {
  /// A world levelled through the **public** path a player takes.
  ///
  /// Not by reaching `_applyLevelGrants` directly: it is private to the model,
  /// and a fixture that cannot reach it would either fail to compile or tempt
  /// adding a test-only seam. `levelUp()` is public and instant, and using it
  /// means these guards assert the route the game actually runs — a world that
  /// can be reached but not defended is the exact failure worth catching.
  Planet levelledTo(int target) {
    // Sized above the largest gate in the table (5->6 needs 50,000 colonists and
    // 80,000 organics) so every level below it is reachable in one step.
    final p = Planet(
      id: 'w1',
      name: 'Xandor',
      planetType: 'Jungle',
      owner: FactionClass.trader,
      scanned: true,
      // Level 1 is the floor: `levelUpCost` indexes `levelUpCosts[level - 1]`, so
      // a fixture starting at 0 asks for the cost of a transition that does not
      // exist. Level 1 is therefore built directly rather than levelled into.
      level: target == 1 ? 1 : target - 1,
      population: 90000,
      colonistsMinerals: 30000,
      colonistsOrganics: 30000,
      colonistsIndustrial: 30000,
      storedMinerals: 1000000,
      storedOrganics: 1000000,
      storedIndustrial: 1000000,
      hull: 1000,
      maxHull: 1000,
    );
    if (target == 1) return p;
    expect(p.levelUp(), isTrue,
        reason: 'fixture: level ${target - 1} -> $target must be reachable');
    expect(p.level, target);
    return p;
  }

  test('levelling writes exactly the four numbers a port defender is made of',
      () {
    // Spelled out against the model tables rather than through
    // `WorldDefenseStats`, because the point is that the *world* carries them. A
    // wrapper that computed them would make this pass while the world itself
    // stayed undefended.
    for (var level = 1; level <= 6; level++) {
      final p = levelledTo(level);
      // `!` rather than a default: a missing table entry would otherwise be
      // compared against zero and read as "this tier confers no defence", which
      // is a plausible-looking pass for a broken table.
      expect(Planet.levelDefense[level], isNotNull, reason: 'table entry');
      expect(Planet.levelArmour[level], isNotNull, reason: 'table entry');
      expect(Planet.levelShield[level], isNotNull, reason: 'table entry');

      expect(p.defenseLevel, Planet.levelDefense[level]!,
          reason: 'level $level defence');
      expect(p.maxHull, Planet.levelArmour[level]!.toDouble(),
          reason: 'level $level armour');
      expect(p.maxShield, Planet.levelShield[level]!.toDouble(),
          reason: 'level $level shield');
    }
  });

  test('a world and a port at the same defense level read the same', () {
    // The reuse claim, asserted rather than restated. A second stat table for
    // worlds would drift invisibly -- defense 3 firing at port-defense-3 power
    // would look deliberate right up until somebody compared the two.
    for (var level = 1; level <= 6; level++) {
      final p = levelledTo(level);
      final shared = PortDefenseConfig.defenseStats(p.defenseLevel);

      final world = WorldDefenseStats.forWorld(p);
      final port = WorldDefenseStats.forPort(Port(
        name: 'Vionis',
        portClass: PortClass.federal,
        buyPrices: const {},
        sellPrices: const {},
        defenseLevel: p.defenseLevel,
        currentShields: shared.shieldCapacity,
      ));

      expect(world.specialAbility, port.specialAbility,
          reason: 'level $level: abilities are delegated, so they must match');

      // Firepower is delegated **except at level 0**, and the exception is the
      // point rather than a wrinkle: a port at defence 0 keeps a token garrison
      // (30), while a level-1 citadel is explicitly "defenseless … can be taken by
      // anyone who lands". Asserting plain identity here is what the first
      // version of this file did, and it is the assertion that had to be deleted
      // when the divergence was found.
      if (world.defenseLevel <= 0) {
        expect(world.firepower, 0,
            reason: 'a level-1 world must not inherit the port token garrison');
        expect(shared.firepower, greaterThan(0),
            reason: 'precondition: the port table really does grant fire here');
      } else {
        expect(world.firepower, shared.firepower);
      }
    }
  });

  test('a level 1 world is genuinely defenseless', () {
    // Level 1 is in the ability table deliberately — "a world with a citadel and
    // no defences is a real state a player can walk into". If this ever reports
    // a defence level above zero, the undefended tier has quietly become a
    // garrisoned one and the table is lying.
    final p = levelledTo(1);
    expect(p.defenseLevel, 0,
        reason: 'level 1 confers no defensive capability');
    final stats = WorldDefenseStats.forWorld(p);
    expect(stats.firepower, 0);
    expect(stats.canDefend, isFalse);
  });

  test('levelling is what makes a world defensible, and it is monotonic', () {
    // The property invasion actually depends on: a world cannot be *less*
    // defended than it was, and each tier is strictly better than the last.
    var previous = -1;
    for (var level = 1; level <= 6; level++) {
      final stats = WorldDefenseStats.forWorld(levelledTo(level));
      expect(stats.shields, greaterThan(previous),
          reason: 'level $level should out-weigh level ${level - 1}');
      previous = stats.shields;
    }
  });

  test('a world is a TOUGHER defender than a port of the same level', () {
    // Written because the first version of this file asserted the opposite and
    // it was wrong. The two spines share the defense *level* and the firepower
    // table, but **not** the shield pool: a port's shields come from
    // `defenseStats(level).shieldCapacity` (6,000 at defence 4), while a level-6
    // world's come from `levelShield[6]` (22,000) — about 3.7x.
    //
    // That is right for the fiction (a citadel is a fortress, a port is a shop
    // with a fence) and it is exactly the kind of difference that gets assumed
    // away. Invasion has to read the world's own shield pool; copying the port's
    // numbers wholesale would quietly weaken every citadel by two thirds.
    final world = levelledTo(6);
    final shared = PortDefenseConfig.defenseStats(world.defenseLevel);
    final portStats = WorldDefenseStats.forPort(Port(
      name: 'Vionis',
      portClass: PortClass.federal,
      buyPrices: const {},
      sellPrices: const {},
      defenseLevel: world.defenseLevel,
      currentShields: shared.shieldCapacity,
    ));

    expect(world.maxShield.round(), greaterThan(portStats.maxShields),
        reason: 'precondition: a citadel out-armours a port');
    expect(WorldDefenseStats.forWorld(world).captureThreshold,
        greaterThan(portStats.captureThreshold),
        reason: 'so the surrender threshold scales with the bigger pool');
  });

  test('the capture threshold uses the port *formula* on the world pool', () {
    // The formula, not the number: the siege core compares against
    // `captureThreshold`, so the world is judged by the same 5% rule. A second
    // threshold would surrender on a rule nobody chose.
    final p = levelledTo(6);
    expect(WorldDefenseStats.forWorld(p).captureThreshold,
        (p.maxShield.round() * 0.05).round());
  });

  test('shields and hull are read, not recomputed from the level', () {
    // The wrapper must report the world's *current* state. A world mid-battle has
    // less shield than its cap, and a defender that reported the cap would be
    // invulnerable — the same shape as a per-tick getter that reports the cap
    // instead of the banked figure.
    final p = levelledTo(6);
    final before = WorldDefenseStats.forWorld(p);
    expect(before.shields, before.maxShields, reason: 'precondition: full');

    // Above the threshold, which for a level-6 world is 5% of 22,000 = 1,100 —
    // so "a few shields" is not a fighting state. Picked from the real threshold
    // rather than a round number: the first version used 40, asserted the world
    // could still defend, and was wrong for exactly this reason.
    final threshold = before.captureThreshold;
    p.shield = (threshold + 10).toDouble();
    final after = WorldDefenseStats.forWorld(p);
    expect(after.shields, threshold + 10);
    expect(after.maxShields, before.maxShields,
        reason: 'the cap does not move');
    expect(after.canDefend, isTrue, reason: 'just above the threshold');

    // And at it, the world is capturable — which is the state the siege core keys
    // its surrender branch on, so it is worth pinning from both sides.
    p.shield = threshold.toDouble();
    expect(WorldDefenseStats.forWorld(p).canDefend, isFalse);
  });

  test('a broken or surrendered world can no longer defend', () {
    final p = levelledTo(6);
    p.shield = 0;
    expect(WorldDefenseStats.forWorld(p).canDefend, isFalse);

    final q = levelledTo(6);
    q.hull = 0;
    expect(WorldDefenseStats.forWorld(q).canDefend, isFalse);
  });
}
