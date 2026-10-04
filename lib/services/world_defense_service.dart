import 'package:cosmic_trader/data/models/planet.dart';
import 'package:cosmic_trader/data/models/port.dart';
import 'package:cosmic_trader/data/models/port_defense_config.dart';

/// A world, expressed as something a defender in the shared siege core can read.
///
/// **The finding this exists to record:** a levelled citadel is *nearly* a port
/// defender, and the two spines agree on more than expected — but **not** on
/// everything, and the disagreements are the whole design of the invasion work.
///
/// `_applyLevelGrants` (via `levelUp`) writes exactly the numbers a port defender
/// is made of:
///
/// | port defender | world, after `levelUp` |
/// |---|---|
/// | `defenseLevel` | `levelDefense[level]` |
/// | shield pool | `levelShield[level]` — **a different table, see below** |
/// | firepower | `PortDefenseConfig.defenseStats(level).firepower` |
/// | special ability | `PortDefenseConfig.defenseStats(level).specialAbility` |
///
/// So invasion does not need a second combat system or a rebalance. It needs a
/// world to be *addressable* by the one that exists — and it needs to be explicit
/// about the two places the spines genuinely differ.
///
/// ## The two places they differ
///
/// **1. Level 0 fires for a port and must not for a world.**
/// `PortDefenseConfig.defenseStats(0)` grants 30 firepower and 500 shields: an
/// undefended *port* still has a token garrison. Level 1 is explicitly the
/// opposite for a world — the source table calls it "defenseless … fighters left
/// on the planet will not defend and can be taken by anyone who lands". Reading
/// the port table blindly would give every level-1 world a 30-power gun, so a
/// tier whose entire identity is being walkable-into would be defended. Hence
/// [forWorld]'s zeroing, which is a **design decision and not a default**.
///
/// **2. The shield pools are different tables, and the world's is larger.**
/// A port's shields come from `defenseStats(level).shieldCapacity` — 6,000 at
/// defence 4. A level-6 world's come from `levelShield[6]` — 22,000. Roughly 3.7x.
/// So a world is a *tougher* defender than a port of the same defense level,
/// which is right for the fiction (a citadel is a fortress; a port is a shop with
/// a fence) and wrong for anything that assumes the two are interchangeable.
///
/// ## What is genuinely shared
///
/// The 0–4 defense scale, and `PortDefenseConfig.defenseStats` for firepower and
/// special ability — both pure functions of the level. Those are delegated rather
/// than reimplemented, because a second stat table would drift invisibly: defense
/// 3 firing at port-defense-3 power would look deliberate right up until somebody
/// compared the two. `test/world_defense_test.dart` asserts the identity.
class WorldDefenseStats {
  const WorldDefenseStats({
    required this.defenseLevel,
    required this.shields,
    required this.maxShields,
    required this.hull,
    required this.maxHull,
    required this.firepower,
    required this.specialAbility,
  });

  /// The shared 0–4 scale a port defender also uses.
  final int defenseLevel;

  /// Shields remaining. A world reads `shield`; a port reads `currentShields`.
  final int shields;
  final int maxShields;
  final int hull;
  final int maxHull;

  /// From the **shared** table, so a world and a port at the same defense level
  /// fire identically.
  final int firepower;

  /// Whatever the shared table grants — EMP burst, counter-attack, and the rest.
  final PortSpecialAbility specialAbility;

  /// The surrender threshold, using the port's own formula.
  ///
  /// Reusing it rather than inventing a second one is the point: the siege core
  /// compares against `captureThreshold`, and a world with a different threshold
  /// would surrender on a rule nobody chose.
  int get captureThreshold => (maxShields * 0.05).round();

  /// Whether the world can still be attacked, or is already taken.
  bool get canDefend => shields > captureThreshold && hull > 0;

  /// The world's defence, with the two divergences from a port made explicit.
  ///
  /// The level-0 zeroing is the load-bearing line. `PortDefenseConfig
  /// .defenseStats(0)` grants 30 firepower, which is right for an undefended
  /// port and wrong for a level-1 citadel: the source table is explicit that a
  /// level-1 world "will not defend and can be taken by anyone who lands", so a
  /// tier whose whole identity is being walkable-into must not carry a gun.
  static WorldDefenseStats forWorld(Planet planet) {
    final shared = PortDefenseConfig.defenseStats(planet.defenseLevel);
    final defenseless = planet.defenseLevel <= 0;
    return WorldDefenseStats(
      defenseLevel: planet.defenseLevel,
      shields: planet.shield.round(),
      maxShields: planet.maxShield.round(),
      hull: planet.hull.round(),
      maxHull: planet.maxHull.round(),
      firepower: defenseless ? 0 : shared.firepower,
      specialAbility:
          defenseless ? PortSpecialAbility.none : shared.specialAbility,
    );
  }

  /// The same reading of a port, so a caller holding either can be compared
  /// without branching on type.
  static WorldDefenseStats forPort(Port port) {
    final shared = PortDefenseConfig.defenseStats(port.defenseLevel);
    return WorldDefenseStats(
      defenseLevel: port.defenseLevel,
      shields: port.currentShields,
      maxShields: port.maxShields,
      hull: 0,
      maxHull: 0,
      firepower: shared.firepower,
      specialAbility: shared.specialAbility,
    );
  }
}
