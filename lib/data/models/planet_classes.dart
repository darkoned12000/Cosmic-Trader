/// Planet class data: production rules, lore, and the fighter economy.
///
/// ## The one rule
///
/// Every production figure in this game comes from a single triangle. For each
/// product a world can make, it has:
///
/// - **[PlanetClassProduct.colonistsPerUnit]** — colonists needed per unit.
/// - **[PlanetClassProduct.maxColonists]** — the most colonists that track can
///   ever hold.
/// - **[ProductSpec.optimumColonists]** — **half** of that. The optimum is
///   always half the maximum.
///
/// Output rises to a peak at the optimum and then **falls**, reaching zero at the
/// maximum:
///
/// ```
///   output/day = c <= optimum ?  c / ratio
///                            :  (max - c) / ratio
/// ```
///
/// So 50,000 colonists on a Volcanic ore track makes 50,000/day, and 55,000 makes
/// 45,000/day. Staffing past the optimum does not merely stop helping — it
/// destroys output you already had. That is the whole decision surface: the peak
/// is a thing to find, and then a thing to accidentally overshoot.
///
/// ## Fighters are not a workforce track
///
/// Drones are **derived**, not staffed. There is no drone track to assign
/// colonists to, and no drone stepper in the colony card:
///
/// ```
///   fighters/day = (ore + organics + equipment output per day) / colonistsPerDrone
/// ```
///
/// The consequence is the important part: the fighter ceiling is not a separate
/// constant that has to be kept in sync with anything. Volcanic's famous 1,002
/// fighters/day is simply (50,000 ore + 100 equipment) / 50. One rule produces
/// both the production caps and the cap on fleets, so a player cannot build an
/// invincible planet by ignoring production — and overstaffing every track past
/// its optimum drives total output, and therefore fighters, toward zero.
///
/// ## Where these numbers come from
///
/// Seven classes are taken from the TradeWars 2002 planet tables and are marked
/// `sourced`. Four of this game's ten world types have no TW equivalent — Jungle,
/// Moon, Barren and Toxic — and their figures are **derived** from the
/// multipliers already in `Planet.typeMultipliers` so they stay consistent with
/// the rest of the game. `test/planet_class_test.dart` asserts that every sourced
/// class reproduces its published fighter figure exactly, which is what keeps the
/// derived four honest: a change to a sourced number fails loudly rather than
/// quietly changing the balance.
library;

/// One product a world can be made to produce.
///
/// A product with `colonistsPerUnit == 0` **cannot be produced at all** — the
/// organics track of a Glacial or Volcanic world. That is a gap in the world's
/// capability, not a penalty applied to it: the answer is to haul organics in or
/// plant a neighbour that makes them, never to pay a tax for existing.
class ProductSpec {
  /// Colonists needed to produce one unit per day. Zero means impossible.
  final int colonistsPerUnit;

  /// The most colonists this track can hold. Zero means impossible.
  ///
  /// Not a soft cap: a colony can be given more than this, and the surplus is
  /// what makes output fall. Clamping here instead would hide the whole mechanic.
  final int maxColonists;

  const ProductSpec({
    required this.colonistsPerUnit,
    required this.maxColonists,
  });

  /// A product this world cannot make.
  static const ProductSpec impossible =
      ProductSpec(colonistsPerUnit: 0, maxColonists: 0);

  /// Whether this world can produce this product at all.
  bool get isPossible => colonistsPerUnit > 0 && maxColonists > 0;

  /// **Half** the maximum. Always. This is the stated rule of the source tables
  /// and it holds for every product of every sourced class, so it is a computed
  /// value rather than a per-product number that could drift out of step.
  int get optimumColonists => maxColonists ~/ 2;

  /// The most of this product this world can produce in a day.
  int get maxOutputPerDay =>
      isPossible ? optimumColonists ~/ colonistsPerUnit : 0;

  /// Units of this product produced per day by [colonists] colonists.
  ///
  /// The triangle. Below the optimum it is the plain ratio; above it, every
  /// colonist past the peak costs as much output as the ones below it gained.
  int outputPerDay(int colonists) {
    if (!isPossible) return 0;
    if (colonists <= 0) return 0;
    final peak = optimumColonists;
    final effective = colonists < peak ? colonists : maxColonists - colonists;
    if (effective <= 0) return 0;
    return effective ~/ colonistsPerUnit;
  }

  /// How far past the optimum [colonists] is, as a fraction of the optimum.
  ///
  /// 0.0 at the peak, 1.0 at the maximum. Exposed so the colony card can say
  /// *why* a track is producing less than it should rather than just showing a
  /// smaller number.
  double overshootFraction(int colonists) {
    if (!isPossible || optimumColonists == 0) return 0;
    if (colonists <= optimumColonists) return 0;
    return (colonists - optimumColonists) / optimumColonists;
  }
}

/// A world type's whole production and lore identity.
class PlanetClassSpec {
  /// This game's type key, as it appears in `Planet.typeMultipliers`.
  final String key;

  /// The star-system designation, e.g. `M`.
  final String designation;

  /// Human-readable class name, e.g. `Class M - Earth Type`.
  final String className;

  /// The full description, shown in the Planet Guide.
  final String lore;

  final ProductSpec ore;
  final ProductSpec organics;
  final ProductSpec equipment;

  /// Colonists-worth of total output needed to yield one drone per day.
  ///
  /// Per class, and the reason a Volcanic world (50) tops out so much higher
  /// than a Glacial one (25) for a comparable population. Not a tuning knob that
  /// can be set independently of anything else — it is the single number that
  /// turns the production triangle into the fighter economy.
  final int colonistsPerDrone;

  /// Whether these figures come from a TradeWars table rather than being chosen.
  final bool sourced;

  const PlanetClassSpec({
    required this.key,
    required this.designation,
    required this.className,
    required this.lore,
    required this.ore,
    required this.organics,
    required this.equipment,
    required this.colonistsPerDrone,
    this.sourced = false,
  });

  /// The product spec for one of this game's track names.
  ProductSpec productFor(String track) => switch (track) {
        'minerals' => ore,
        'organics' => organics,
        'industrial' => equipment,
        _ => ProductSpec.impossible,
      };

  /// Every production track, in the order the colony card shows them.
  static const List<String> tracks = ['minerals', 'organics', 'industrial'];

  /// The most drones per day this world can produce, which is what it produces
  /// when every track sits exactly at its optimum.
  int get maxDroneOutputPerDay {
    if (colonistsPerDrone <= 0) return 0;
    return (ore.maxOutputPerDay +
            organics.maxOutputPerDay +
            equipment.maxOutputPerDay) ~/
        colonistsPerDrone;
  }

  /// Drones per day from actual per-day production totals.
  ///
  /// Takes the tracks' *achieved* output rather than their colonists, so the
  /// triangle is what drives it: overstaff one track and its contribution falls,
  /// which lowers the total and therefore the fleet.
  int droneOutputPerDay({
    required int orePerDay,
    required int organicsPerDay,
    required int equipmentPerDay,
  }) {
    if (colonistsPerDrone <= 0) return 0;
    return (orePerDay + organicsPerDay + equipmentPerDay) ~/ colonistsPerDrone;
  }
}

/// The class table, keyed by this game's type names.
const Map<String, PlanetClassSpec> planetClasses = {
  // ── Sourced from the TradeWars 2002 planet tables ─────────────────────────
  'Terran': PlanetClassSpec(
    key: 'Terran',
    designation: 'M',
    className: 'Class M - Earth Type',
    sourced: true,
    colonistsPerDrone: 10,
    lore:
        'Thick oxygen/nitrogen atmosphere. Specific gravity within 0.7 to 1.3 '
        'Earth normal. Random, but mostly manageable weather patterns, with '
        'temperatures ranging from 0 to 40 degrees Celsius. Fertile soil, '
        'excellent for organic production. Mineral deposits very good for '
        'equipment production; chemical elements good for fuel ore. Class M '
        'planets are excellent for human colonisation and promote an excellent '
        'population growth curve as well as a very good population harmony '
        'quotient. They have an above average "habitability band". Drawbacks '
        'include overpopulation problems, political unrest, and human-induced '
        'destruction of the biosphere.',
    ore: ProductSpec(colonistsPerUnit: 3, maxColonists: 30000),
    organics: ProductSpec(colonistsPerUnit: 7, maxColonists: 30000),
    equipment: ProductSpec(colonistsPerUnit: 13, maxColonists: 30000),
  ),
  'Desert': PlanetClassSpec(
    key: 'Desert',
    designation: 'K',
    className: 'Class K - Desert Wasteland',
    sourced: true,
    colonistsPerDrone: 15,
    lore: 'Thin oxygen/nitrogen atmosphere. Specific gravity within 0.5 to 1.5 '
        'Earth normal. Weather patterns are mostly dry and hot with temperatures '
        'ranging from 40 to 140 degrees Celsius. Little area of fertile soil, '
        'very bad for organics. Very little precious metal, making it bad for '
        'equipment production. Common chemical traces make it great for fuel '
        'ore. Class K worlds are average for humanoid colonisation, but an arid '
        'and hot climate requires specialised colonists. Narrow habitability '
        'band but a generally stable political environment, as the population '
        'must depend on each other to survive. Higher fatality rate than Class M '
        'worlds.',
    ore: ProductSpec(colonistsPerUnit: 2, maxColonists: 40000),
    organics: ProductSpec(colonistsPerUnit: 100, maxColonists: 40000),
    equipment: ProductSpec(colonistsPerUnit: 500, maxColonists: 40000),
  ),
  'Ocean': PlanetClassSpec(
    key: 'Ocean',
    designation: 'O',
    className: 'Class O - Oceanic',
    sourced: true,
    colonistsPerDrone: 15,
    lore:
        'Dense oxygen/nitrogen atmosphere. Specific gravity within 1.1 to 1.8 '
        'Earth normal. Random and occasional violent weather current patterns, '
        'with temperatures ranging from 20 to 50 degrees Celsius. No land mass '
        'to speak of, making mining for ore more difficult. Organics production '
        'quite good, one of the best, but a poor environment for building '
        'equipment. Class O planets are more challenging to habituate but are '
        'almost as safe as Class M. Good population growth curve and decent '
        'population harmony. Their entire surface is habitable with proper gear, '
        'the only drawbacks being the costs to settle and build citadels.',
    ore: ProductSpec(colonistsPerUnit: 20, maxColonists: 200000),
    organics: ProductSpec(colonistsPerUnit: 2, maxColonists: 200000),
    equipment: ProductSpec(colonistsPerUnit: 100, maxColonists: 200000),
  ),
  'Ice': PlanetClassSpec(
    key: 'Ice',
    designation: 'C',
    className: 'Class C - Glacial',
    sourced: true,
    colonistsPerDrone: 25,
    lore:
        'Extremely thin oxygen-nitrogen atmospheres. Specific gravity from 0.5 '
        'to 1.7 Earth normal. Meteorologically unstable, causing violent '
        'conditions. Temperatures range from -10 to -190 degrees Celsius. Full '
        'life support necessary for colonies and death rates are high. No '
        'workable soil base, so hydroponic organics are limited. Modest mineral '
        'and chemical deposits, so production of ore and equipment will be below '
        'average to none. Class C planets are not recommended for colonisation: '
        'their violent conditions make it extremely hazardous. Some have been '
        'adopted by the Federation and used as prison colonies with very '
        'effective results.',
    ore: ProductSpec(colonistsPerUnit: 50, maxColonists: 100000),
    organics: ProductSpec(colonistsPerUnit: 100, maxColonists: 100000),
    equipment: ProductSpec(colonistsPerUnit: 500, maxColonists: 100000),
  ),
  'Lava': PlanetClassSpec(
    key: 'Lava',
    designation: 'H',
    className: 'Class H - Volcanic',
    sourced: true,
    colonistsPerDrone: 50,
    lore:
        'Extremely thin oxygen/nitrogen atmospheres. Specific gravities within '
        '0.8 to 2.6 Earth normal. Climate patterns are violent with temperatures '
        'from 45 to 400 degrees Celsius. Full life support required for '
        'colonisation. Zero workable soil, and harsh conditions make organics '
        'production impossible. Good trace elements for equipment, but conditions '
        'make production a gamble at best. Excellent ore production possibilities '
        'as material is often ejected by volcanic activity and found on the '
        'surface. Very dangerous for colony growth, as unstable planetary crusts '
        'often lead to the complete loss of a colony. The Federation has been '
        'known to use Class H planets for the defence of key sectors due to their '
        'large ore base.',
    ore: ProductSpec(colonistsPerUnit: 1, maxColonists: 100000),
    organics: ProductSpec.impossible,
    equipment: ProductSpec(colonistsPerUnit: 500, maxColonists: 100000),
  ),
  // Class U is deliberately **absent**, and it is the one removal here that is a
  // design decision rather than an omission. Its ratios are N-A on every product,
  // so the world it described produced nothing at all — not at the optimum, not
  // overstaffed, not at Citadel 6 — while still charging real resources for every
  // build and occupying one of three worlds in a sector. It held 1 of 20 slots in
  // the generator's type table, so roughly one generated world in twenty was
  // inert, and a Genesis Torpedo rolled one in 11. **A dead world is a worse
  // outcome than a bad one**: a player can look at a bad world and detonate it,
  // and there is nothing to look at in a dead one.
  //
  // The two tables also disagreed about it, which is the part worth keeping.
  // `TypeMultipliers` gave it 0.6 organics, so a test asserted it grew food, while
  // this spec gave it N-A everywhere, so a different test asserted it produced
  // nothing at all — one type, two answers, both suites green. The class spec is
  // the live rule. `test/planet_class_test.dart` now holds two guards so the shape
  // cannot come back: no class may be a total dead end, and no class may be
  // missing from one of the tables the screens read.
  //
  // Class L — Highland. Sourced, and it completes the set: the six TradeWars
  // classes (M/K/O/L/C/H) are all implemented, so the claim that every one
  // reproduces its published fighter figure is true of six. L was previously
  // authored into `planets.md`'s Production Triangle table with no corresponding
  // spec, which is how a document can be right about a thing the code does not
  // have.
  //
  // The triangle figures are the doc's, and they check out against each other
  // the way the sourced classes do — peaks at the optimum (half of maxColonists)
  // are 10,000 ore + 4,000 organics + 1,000 equipment = 15,000, and 15,000 / 12
  // = **1,250 drones/day**, which is the published figure. That derivation is
  // asserted in `test/planet_class_test.dart` rather than left as a comment.
  //
  // The *citadel costs below are authored, not sourced.* TW2002 gave no Class L
  // table to transcribe, so these are modelled on Class K — same maxColonists,
  // same ore ratio — with organics and equipment pulled down, because Mountain
  // grows them an order of magnitude more efficiently (5 and 20 colonists per
  // unit against K's 100 and 500) and a build should not demand imports the
  // world can make for itself. `sourced: true` is accurate for the triangle
  // and deliberately not claimed for these six rows.
  'Mountain': PlanetClassSpec(
    key: 'Mountain',
    designation: 'L',
    className: 'Class L - Highland',
    sourced: true,
    colonistsPerDrone: 12,
    lore: 'Thin atmosphere over high broken country. Common chemical traces '
        'make the exposed rock rich in fuel ore, and the sheltered valleys are '
        'cold but genuinely farmable, which is what separates a highland world '
        'from a wasteland: it is productive everywhere rather than excellent at '
        'one thing. Equipment output is respectable rather than exceptional. '
        'Class L worlds are poor for large-scale agriculture but excellent for '
        'fuel and heavy industry, and the narrow valleys mean settlements are '
        'scattered and mutually dependent rather than concentrated.',
    ore: ProductSpec(colonistsPerUnit: 2, maxColonists: 40000),
    organics: ProductSpec(colonistsPerUnit: 5, maxColonists: 40000),
    equipment: ProductSpec(colonistsPerUnit: 20, maxColonists: 40000),
  ),

  // ── Derived: no TradeWars equivalent ──────────────────────────────────────
  // Chosen to sit consistently with `Planet.typeMultipliers` for these four, so
  // a world reads the same way in the colony card as it does in the guide. Their
  // fighter ceilings land between Glacial's 64 and Ocean's 3,733, which is the
  // band the multipliers imply.
  'Jungle': PlanetClassSpec(
    key: 'Jungle',
    designation: 'M/J',
    className: 'Class M/J - Jungle',
    colonistsPerDrone: 12,
    lore:
        'A wet, overgrown world of closed canopy and standing water. Deep soil '
        'and near-constant moisture make it the best organics world outside an '
        'ocean type, and its mineral wealth is unremarkable. Clearing it for '
        'industry is slow work, and the biosphere fights back.',
    ore: ProductSpec(colonistsPerUnit: 6, maxColonists: 60000),
    organics: ProductSpec(colonistsPerUnit: 4, maxColonists: 60000),
    equipment: ProductSpec(colonistsPerUnit: 30, maxColonists: 60000),
  ),
  'Moon': PlanetClassSpec(
    key: 'Moon',
    designation: 'L/M',
    className: 'Class L/M - Moon',
    colonistsPerDrone: 20,
    lore:
        'A small airless body, all rock and regolith and no atmosphere to speak '
        'of. Ore is plentiful on the surface where it has been left exposed by '
        'millions of years of impacts, and there is workable soil nowhere. A '
        'colony here lives entirely inside its own life support.',
    ore: ProductSpec(colonistsPerUnit: 10, maxColonists: 40000),
    organics: ProductSpec.impossible,
    equipment: ProductSpec(colonistsPerUnit: 60, maxColonists: 40000),
  ),
  'Barren': PlanetClassSpec(
    key: 'Barren',
    designation: 'K/B',
    className: 'Class K/B - Barren',
    colonistsPerDrone: 18,
    lore:
        'Stripped of everything but rock. What was here is gone — atmosphere, '
        'water, and any soil worth the name — and what remains is an exposed '
        'mineral wealth that other worlds would envy. It is a refinery world, '
        'not a home.',
    ore: ProductSpec(colonistsPerUnit: 3, maxColonists: 40000),
    organics: ProductSpec.impossible,
    equipment: ProductSpec(colonistsPerUnit: 100, maxColonists: 40000),
  ),
  'Toxic': PlanetClassSpec(
    key: 'Toxic',
    designation: 'H/T',
    className: 'Class H/T - Toxic',
    colonistsPerDrone: 15,
    lore: 'A thick corrosive atmosphere and a surface that eats unprotected '
        'equipment in weeks. What it offers in exchange is ore and heavy industry '
        'in quantities that survive the corrosion — nobody stays, which is exactly '
        'why so much of it is worked. Sealed colony domes are mandatory.',
    ore: ProductSpec(colonistsPerUnit: 2, maxColonists: 50000),
    organics: ProductSpec.impossible,
    equipment: ProductSpec(colonistsPerUnit: 30, maxColonists: 50000),
  ),
};

/// The game clock.
///
/// One unit of game time is one **tick**, and a tick is the 30-second game loop.
/// So a game day is 2,880 ticks and a game hour is 120. Nothing in the economy
/// invents its own notion of a day: a per-day figure from the source tables is
/// divided by [ticksPerDay] to get a per-tick figure, and that is the whole
/// conversion.
///
/// This is deliberately *not* a compressed clock. An earlier draft proposed
/// shortening the day so that build times felt brisk; it was wrong, and the
/// error was instructive — a compressed day would have desynchronised the planet
/// economy from the port market, which already refills on a real 24 hours. With
/// a game day being a real day, the two agree by construction and there is
/// nothing to keep in step.
///
/// The switch to real time for a persistent multiplayer game is a change to this
/// class alone, because everything that needs to know how long a day is reads it
/// from here.
class PlanetClock {
  PlanetClock._();

  /// Ticks in one game hour.
  static const int ticksPerHour = 120;

  /// Ticks in one game day.
  static const int ticksPerDay = ticksPerHour * 24;

  /// Converts a per-day figure into a per-tick one.
  ///
  /// Doubles, deliberately. A Volcanic ore track peaks at 50,000/day, which is
  /// 17.361 per tick — and the colony's stores accumulate in whole units, so
  /// truncating each tick would lose a fraction of everything produced. The
  /// remainder is carried rather than dropped.
  static double perDayToPerTick(double perDay) => perDay / ticksPerDay;
}

/// The effective production spec for [type].
///
/// Falls back to a neutral spec rather than throwing for an unknown type, so a
/// world generated from a stale universe produces nothing rather than crashing
/// the tick. `test/planet_class_test.dart` asserts every real type resolves.
PlanetClassSpec classSpecFor(String type) =>
    planetClasses[type] ?? _unknownPlanetClassSpec;

/// Stand-in for a world type with no entry. Produces nothing at all, which is
/// the honest answer for "we have no rules for this" and matches the Class U
/// case: a world nobody can plan for should not silently produce at the
/// default.
const PlanetClassSpec _unknownPlanetClassSpec = PlanetClassSpec(
  key: 'Unknown',
  designation: '?',
  className: 'Unclassified',
  lore: 'No production data is available for this world.',
  ore: ProductSpec.impossible,
  organics: ProductSpec.impossible,
  equipment: ProductSpec.impossible,
  colonistsPerDrone: 1,
);

/// How much of a designed Citadel capability is actually in the game.
enum CitadelAbilityStatus {
  planned('(not yet built)'),
  partial('(partial)'),
  implemented('(in game)');

  const CitadelAbilityStatus(this.label);

  /// The marker the Planet Guide prints beside the ability name.
  final String label;
}

/// One thing a Citadel tier grants that is **not** a number.
class CitadelTierAbility {
  const CitadelTierAbility({
    required this.name,
    required this.summary,
    required this.status,
  });

  /// The ability's name, as the source tables call it.
  final String name;

  /// One line on what it would do for a player.
  final String summary;

  /// Whether it is built, partially built, or designed only.
  ///
  /// This is kept deliberately explicit rather than assumed: a reference screen
  /// that listed a designed capability as though it worked would be the same lie
  /// as a control that claims an action it does not perform.
  final CitadelAbilityStatus status;

  bool get implemented => status == CitadelAbilityStatus.implemented;
  bool get partial => status == CitadelAbilityStatus.partial;
}

/// The capability each Citadel tier is **designed** to grant.
///
/// | tier | tradewars source | this design |
/// |---|---|---|
/// | 2 | Combat computer | Combat Computer |
/// | 3 | Quasar cannon | **Power Plant** |
/// | 4 | Planetary transwarp drive | Quasar cannon |
/// | 5 | Planetary shielding system | **Doctrine** |
/// | 6 | Planetary interdictor generator | Shielding |
/// | 7 | -- | **Transwarp** (the capstone) |
///
/// Three deliberate departures from the source:
///
/// - **Power Plant at 3**, which has no source-table equivalent at all. It was
///   added so that shielding could be *powered* rather than free -- a shield that
///   costs nothing to hold is a number rather than a decision -- and tier 3 is
///   where it belongs because the thing it feeds, Shielding, is two tiers above.
///   You get the fuel before you get something to spend it on.
/// - **Transwarp at 7.** It is the most expensive ability in the codebase and
///   belongs at the *top* of the curve, not the bottom.
/// - **Doctrine at 5**, occupying the tier Transwarp vacated, so the
///   specialisation layer has somewhere to live.
///
/// Interdictor is capital-gated rather than a tier grant.
/// See `citadel-info.md` Parts VII and VIII.
const Map<int, CitadelTierAbility> citadelTierAbilities = {
  1: CitadelTierAbility(
    name: 'Undefended',
    summary: 'Fighters left on the world will not defend it. Anyone who '
        'lands can take it.',
    status: CitadelAbilityStatus.implemented,
  ),
  2: CitadelTierAbility(
    name: 'Combat Computer',
    summary:
        'Split your drones between the world and the sector. Those left on '
        'the world answer an invasion; those sent to the sector hold it, and '
        'engage on your terms -- retaliating only, or firing on anything that '
        'enters that is not an ally.',
    status: CitadelAbilityStatus.implemented,
  ),
  3: CitadelTierAbility(
    name: 'Power Plant',
    summary: 'Burns the world\'s own resources to generate energy. That '
        'energy feeds the planetary shields, and a faction can refuel ships '
        'from its capital.',
    status: CitadelAbilityStatus.planned,
  ),
  4: CitadelTierAbility(
    name: 'Quasar Cannon',
    summary: 'Fires on ships entering the sector, on anything trying to '
        'land, or both. Burns fuel ore.',
    status: CitadelAbilityStatus.partial,
  ),
  5: CitadelTierAbility(
    name: 'Doctrine',
    summary: 'Choose what this world is specialised for, and it gains that '
        'trade instead of only yielding more of everything.',
    status: CitadelAbilityStatus.planned,
  ),
  6: CitadelTierAbility(
    name: 'Shielding',
    summary: 'Planetary shields must be destroyed before anyone can invade, '
        'and they shield anyone standing on the world.',
    status: CitadelAbilityStatus.partial,
  ),
  7: CitadelTierAbility(
    name: 'Transwarp',
    summary: 'Move the world to another sector you hold, for fuel ore per '
        'sector jumped.',
    status: CitadelAbilityStatus.planned,
  ),
};
