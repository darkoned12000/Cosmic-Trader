import 'package:cosmic_trader/data/models/planet.dart';
import 'package:cosmic_trader/data/models/planet_classes.dart';

/// **Stewardship of a world an NPC faction holds.** The other half of
/// `PlanetInvasionAi`, and the reason a conquest is worth taking.
///
/// ## Why this file exists
///
/// Capturing a world produces, on its own, a colony that is **strictly worse
/// than the rock it replaced**. Track assignment (`colonistsMinerals` /
/// `colonistsOrganics` / `colonistsIndustrial`) is written in exactly two places
/// in `lib/`: the planet screen, which is player-driven, and the generator's
/// homeworld setup. Nothing else. So an NPC-held world arrives with a
/// population and **nobody on any track**, and the production triangle returns
/// zero for every track — the same "claimed but unstaffed" hole the workforce UI
/// was shipped to close, reopened on the NPC side.
///
/// That is why colonisation is three links and not one: **this** file (staff the
/// tracks), an order-placing path, and a revenue collector. Missing any one of
/// them and a captured world earns nothing.
///
/// ## The policy is "every track to its optimum", and that is a choice
///
/// The triangle peaks at half the track maximum, so this maximises output. It is
/// also the reason NPC colonisation has to be **rate-limited** rather than
/// free: a fully-staffed level-1 Ocean world turns out 56,000 goods/day worth
/// ~6.2M credits at live port prices, and 3,733 drones/day, which is more than
/// the entire galaxy's combined port treasury measured in a single day. An NPC
/// that acquires colonies without a cap does not become powerful, it breaks the
/// economy — which is the absorption overshoot from `planets.md` arriving in a
/// new place.
///
/// So the caps live in [maxColoniesPerFaction] and [maxStaffedColonistsPerWorld],
/// not in this file's arithmetic, and they are deliberately blunt: a hard cap is
/// legible and cannot compound, which is the same reason the homeworld colonist
/// infusion scales by Citadel level rather than by population.
class PlanetColonyAi {
  const PlanetColonyAi._();

  /// Colonies one faction may hold at once.
  ///
  /// **A blunt cap, and deliberately so.** Every colony produces the better part
  /// of a fully-staffed world's output, so an uncapped faction converts captured
  /// rock into credits faster than the galaxy can absorb them. Four is chosen so
  /// an NPC empire is a visible power rather than an economic event, and it sits
  /// beside the same number of drone posts in `SectorScreenDeployment` so a
  /// faction's military and colonial footprint scale together.
  static const int maxColoniesPerFaction = 4;

  /// The most colonists this file will ever staff onto one world.
  ///
  /// **Not `colonistMax`.** A world *can* hold two million, and staffing it to
  /// the optimum at that population is what produced the figures above. This is
  /// the seeding figure, chosen to be a real outpost rather than a mature one, so
  /// a colony is something a faction grows into rather than something it owns on
  /// the tick it captures the rock.
  ///
  /// It is expressed as a fraction of the class ceiling rather than a flat
  /// number, because a flat number cannot serve a Terran and a Toxic — the same
  /// trap `colonistMax` and the storage floor each met, and for the same reason.
  static const double seedFractionOfMax = 0.15;

  /// The smallest population worth seeding. Below this a colony cannot be
  /// staffed to even one track's optimum on the low-cap types, so it would be a
  /// population with no output — a population the UI can render and the tick
  /// cannot use.
  static const int minimumSeedPopulation = 500;

  /// The population an NPC colony starts with on acquisition.
  ///
  /// **Derived, not tuned.** A seed at the class ceiling's 15% is a world with
  /// real production that is obviously unfinished, and deriving it means the ten
  /// types get proportionate colonies from one number rather than ten
  /// hand-written ones that would drift against `colonistMaxByType`.
  static int seedPopulationFor(Planet planet) {
    final ceiling = planet.colonistMax;
    if (ceiling <= 0) return 0;
    final seeded = (ceiling * seedFractionOfMax).round();
    return seeded < minimumSeedPopulation ? minimumSeedPopulation : seeded;
  }

  /// Whether a faction may take one more colony.
  ///
  /// Counted from the **universe**, not from a tally, so the cap cannot
  /// disagree with what is actually there: a counter that lives on the AI and
  /// is incremented on capture is a counter that can be wrong after a world is
  /// destroyed, and a faction over its cap is an economy bug rather than a
  /// display one.
  static bool mayTakeAnotherColony({
    required Iterable<Planet> worlds,
    required String? factionName,
  }) {
    if (factionName == null) return false;
    var held = 0;
    for (final w in worlds) {
      if (w.isDestroyed) continue;
      if (w.owner?.name != factionName) continue;
      if (w.isHomeworld) continue; // capitals are not colonies
      held++;
      if (held >= maxColoniesPerFaction) return false;
    }
    return true;
  }

  /// The track counts that maximise this world's output.
  ///
  /// **Every track to its optimum, and the optimum is read from the class table
  /// rather than halved here.** `ProductSpec.optimumColonists` is the single
  /// definition of the peak, so an NPC cannot end up staffing by a different rule
  /// than the colony card displays — which is the whole reason the optimum is a
  /// computed value rather than a field.
  ///
  /// Tracks the world cannot make are **skipped rather than zeroed**, so a harsh
  /// type never holds colonists who will never work. That is the same rule the
  /// player's stepper enforces, read from the same source.
  static ({int minerals, int organics, int industrial}) workforceFor(
      Planet planet) {
    final spec = planet.classSpec;
    var minerals = 0;
    var organics = 0;
    var industrial = 0;
    for (final track in PlanetClassSpec.tracks) {
      final product = spec.productFor(track);
      if (!product.isPossible) continue;
      final assigned = product.optimumColonists;
      switch (track) {
        case 'minerals':
          minerals = assigned;
        case 'organics':
          organics = assigned;
        case 'industrial':
          industrial = assigned;
      }
    }
    // Never staff more than the world has people, in any distribution: the sum
    // is the only invariant the colony card enforces, and a world whose tracks
    // sum past its population renders as over 100% assigned.
    final total = minerals + organics + industrial;
    if (total <= planet.population) {
      return (minerals: minerals, organics: organics, industrial: industrial);
    }
    // Scale down proportionally rather than trimming one track, so a truncated
    // colony is still staffed *across* its tracks and keeps producing drones —
    // drones are derived from all three, so a colony with only one track working
    // reports a fleet a fraction of what it should.
    final ratio = planet.population / total;
    return (
      minerals: (minerals * ratio).floor(),
      organics: (organics * ratio).floor(),
      industrial: (industrial * ratio).floor(),
    );
  }

  /// Puts [planet]'s tracks on the optimal assignment.
  ///
  /// Returns whether anything changed, so a caller can skip a persist — which
  /// matters because this is called from the tick over every NPC world, and the
  /// tick already writes the universe once per pass.
  static bool assignWorkforce(Planet planet) {
    final target = workforceFor(planet);
    if (planet.colonistsMinerals == target.minerals &&
        planet.colonistsOrganics == target.organics &&
        planet.colonistsIndustrial == target.industrial) {
      return false;
    }
    planet.colonistsMinerals = target.minerals;
    planet.colonistsOrganics = target.organics;
    planet.colonistsIndustrial = target.industrial;
    return true;
  }

  /// Whether this world is one the AI should be tending at all.
  ///
  /// **Held by a faction, alive, and not a capital.** Capitals are excluded
  /// because the generator already staffs them and `RepopulationService` already
  /// manages their population; running this over a capital would fight the
  /// generator's split for no benefit.
  static bool isTendedColony(Planet planet) =>
      !planet.isDestroyed && !planet.isHomeworld && planet.owner != null;

  /// Whether [planet] is a freshly-captured rock: held, alive, and **empty**.
  ///
  /// **Empty means `population <= 0`, and deliberately nothing weaker.** The
  /// first version also accepted "has people, but nobody on a track", which is
  /// ambiguous rather than merely unusual — and an AI must not act on an
  /// ambiguous case. `colonist_transit_tick_test.dart` recruited 1,000 colonists
  /// onto a world, ran a real tick, and found **630,010** on disk afterwards,
  /// because a world mid-recruit looked exactly like a captured rock. It might
  /// equally have been a *player's* world the tick had no way to recognise.
  ///
  /// So the population is the test, and the caller *additionally* scopes by
  /// faction. **Two independent guards, because the first was opt-in and a
  /// caller who forgot it got destructive behaviour with no error at all** —
  /// which is the "a rule with no caller is not a rule" shape pointed the other
  /// way: a rule whose guard is optional is not a guard.
  static bool isUnstaffedColony(Planet planet) =>
      isTendedColony(planet) && planet.population <= 0;
}
