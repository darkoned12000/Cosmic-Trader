# Citadel & Planet Levelling — reference and open design brief

This document exists to be handed to a model for **design review**, so it is
split deliberately:

- **Part I is verified ground truth.** Every figure is checkable against the file
  named beside it. Treat it as fact about what the code does today.
- **Part II is one reviewer's opinion**, each claim carrying the evidence it
  rests on. React to it; do not inherit it.
- **Part III is constraints** — derived rules that a proposal must not quietly
  undo. These are not preferences.
- **Part IV is what already exists to build on**, which is the part a reviewer is
  least likely to find unaided.
- **Part V is twelve numbered questions.** Answering by number is more useful
  than more feature ideas.
- **Part VII is the merged synthesis** of two independent reviews, what they got
  right and wrong, and the consolidated direction. **Start there to decide**; read
  the earlier parts for how it got there. Part VIII records the status of each Part
  V question, including the ones now answered.
- **Part IX is a 2026-10-06 audit against the code.** It is the reason several
  parts above carry corrections inline, and it records two defects that were live
  in the *shipped Planet Guide* rather than only in this document.
- **Part X is the open design for NPC invasion and colonisation** — the trigger
  both Combat Computer dials react to, and the item both this document and
  `planets.md` list first. Mechanics are separated from policy, because the first
  is largely built and the second does not exist.

The reason for the hard split: a document that mixes shipped rules with proposals
gets its opinions read as requirements, and that is the specific failure this
project keeps paying for (see §13).

| Section | File the claims come from |
|---|---|
| Tiers, costs, build time, grants | `lib/data/models/planet.dart` |
| Production triangle, class tables | `lib/data/models/planet_classes.dart` |
| Per-tick pass | `lib/services/planet_production_service.dart` |
| World generation | `lib/data/models/universe_generator.dart` |
| Port defence + combat engine | `lib/data/models/port_defense_config.dart`, `lib/services/npc_ai/port_combat_service.dart` |
| Trade jobs (T1–T10b) | `lib/data/models/trade_job.dart`, `lib/services/planet_trade_service.dart` |
| Full design narrative | `planets.md` |

---
---

# Part I — As built

> **AUDITED 2026-10-06 against the code, and this part was wrong in four
> places.** It claimed six tiers; there are **seven**. It also listed two gaps
> that have since been closed and one system that has since been built. All of
> it is corrected below, and the corrections are the reason *Part I needs an
> audit date* — a section labelled "verified ground truth" that is out of date is
> worse than no section, because it is the one a reader is told to trust. See
> **Part IX** for the full audit, including two lies that were live in the
> shipped Planet Guide rather than only in here.

## 1. The seven tiers

Display names only — `Planet.levelTitles`, 0-indexed. **`maxLevel` is derived from
this list's length**, not written as a literal, which is why adding *Zenith* did
not require touching the bound check.

| Level | Title |
|---|---|
| 1 | Outpost |
| 2 | Settlement |
| 3 | Colony |
| 4 | Fortified Colony |
| 5 | Planetary Base |
| 6 | Citadel |
| 7 | **Zenith** |

A world is generated at **level 1** and never starts higher.

*Zenith* was the last decision taken (see *Decisions taken since — superseding
Part VII*). It is not "Citadel Prime": a tier name that is a prefix of another is
unreadable in the guide's table and unmatchable by any finder keyed on the title,
and a guard refused the name before anything shipped.

---

## 2. Cost to reach each tier

`Planet.levelUpCosts`, index 0 = 1→2.

**Colonists are a minimum requirement, not consumed. The three resources are
consumed at build start** — paid up front, not refunded if the build is
interrupted.

| Step | Colonists (min) | Minerals | Organics | Industrial |
|---|---|---|---|---|
| 1→2 | 250 | 250 | 250 | 150 |
| 2→3 | 1,000 | 1,000 | 1,000 | 600 |
| 3→4 | 4,000 | 4,000 | 4,000 | 2,500 |
| 4→5 | 15,000 | 20,000 | 15,000 | 12,000 |
| 5→6 | 50,000 | 80,000 | 50,000 | 30,000 |
| **6→7** | **120,000** | **180,000** | **120,000** | **70,000** |

*(The 6→7 row was **absent** from this table when it was audited — the section
claimed six tiers and so had no row for the step the code actually offers.)*

Gate check is `Planet.canStartConstruction`: not already building, a next tier
exists, population ≥ the colonist minimum, and all three stores sufficient.

**Colonists have negligible growth on ordinary worlds, and capitals now produce
them in bulk.** This was `purchase is the only source`, and it was the mechanism
behind the 23× geography tax (Part VII.6). `RepopulationService.produceColonists`
now adds colonists to a *controlled homeworld* every 240 ticks, scaled by
**Citadel level** rather than by population — so it cannot compound against
itself, and developing your capital is a real reward with no feedback loop
behind it. Purchase from the capital remains, at `15 × hops^1.5` plus one
shipment's energy, and now buys the *transport* of goods that exist rather than
conjuring people at a scarcity price. Colonists are still **not** physical
cargo — see §9.1, which is the remaining half of this mechanic.

---

## 3. Build time

`Planet.levelConstructionTicks`, scaled by `GameSettings.constructionTimeScale`
(Settings → Instant / Fast / Standard / Slow). One game tick is **30 seconds**.

| Step | Ticks | At 30s/tick |
|---|---|---|
| 1→2 | 15 | 7.5 min |
| 2→3 | 30 | 15 min |
| 3→4 | 60 | 30 min |
| 4→5 | 120 | 1 hr |
| 5→6 | 160 | 80 min |
| **6→7** | **220** | **110 min** |

*(The 6→7 row was **absent** here too.)*

A full 1→6 is roughly **four hours of actual play**; a full 1→7 is about six.

**Builds advance only while the game is running.** There is no wall-clock
catch-up — the countdown is decremented by the tick, so a build does not progress
while the app is closed. The time scale is applied once, at the moment the build
starts, and the resulting tick count is persisted.

`Planet.levelUp()` is the instant path (the Instant setting). Both paths share
one grant implementation, so the cost table and the grant table have exactly one
implementation each.

---

## 4. What a tier grants — the complete list

Applied by `Planet._applyLevelGrants()` on build completion. **Nothing else in
the model changes with level.**

| Level | Defence | Shield | Armour (max hull) | Storage × | Population cap × | Development × |
|---|---|---|---|---|---|---|
| 1 | 0 | 0 | 1,000 | 1.00 | 1.00 | 1.00 |
| 2 | 1 | 2,000 | 4,000 | 1.40 | 1.60 | 1.15 |
| 3 | 2 | 5,000 | 10,000 | 2.00 | 2.80 | 1.30 |
| 4 | 3 | 8,000 | 20,000 | 3.00 | 5.00 | 1.50 |
| 5 | 4 | 14,000 | 40,000 | 4.50 | 8.00 | 1.70 |
| 6 | 4 | 22,000 | 70,000 | 6.50 | 12.00 | 2.00 |
| **7** | **4** | **34,000** | **120,000** | **9.00** | **18.00** | **2.15** |

*(The tier-7 row was **absent** from this table — the whole row, added after
this document's last edit.)*

Four things the code is deliberately explicit about:

- **Defence saturates twice.** It runs 0→4 and is **flat between level 5 and
  level 7** — both the Citadel and the Zenith buy shield and armour, not a fifth
  defence level. The stated reason is structural rather than a balance choice:
  `PortDefenseConfig` tops out at level 4, so there is **nowhere above 4 for the
  number to be read**, and pretending otherwise would mean inventing a second
  defence scale that nothing else in the game uses.
- **Development is deliberately shallow** — 2.15× at level 7. The stated reason:
  a steeper curve compounds with type multipliers and population caps into a ~110×
  spread between the best and worst possible colony, which erases planet
  identity. Level is meant to buy **capacity and defence**, not extraction. Tier
  7 adds +15%, the same step as 5→6, for the same reason.
- **Shield is refilled to full** on completion. Hull is clamped up to the new
  armour but is **not healed**.
- **The garrison is carved out of `storedDrones`, not added to it.** See §8.

Storage and the population cap are *derived* from `level` rather than stored, so
they can never contradict the numbers printed beside them.

Base population caps, before the level multiplier (`Planet.colonistMaxByType`):

| Type | Base cap | | Type | Base cap |
|---|---|---|---|---|
| Terran | 2,000,000 | | Mountain | 400,000 |
| Jungle | 1,500,000 | | Ice | 400,000 |
| Ocean | 1,000,000 | | Lava | 200,000 |
| Desert | 600,000 | | Moon | 200,000 |
| Barren | 150,000 | | Toxic | 100,000 |

The multiplier is why every type can now reach every tier. Before it, the cap was
a flat per-type number while the gate demanded up to a million colonists, so seven
of ten types could never reach Citadel and every Duran homeworld was capped below
the 4→5 gate — **the two numbers were mutually unsatisfiable**.

---

## 5. Production — the triangle

This is the heart of what a colony *is*. Three workforce tracks:
`colonistsMinerals`, `colonistsOrganics`, `colonistsIndustrial`.

**Drones are derived, not staffed.** There is no drone track and no drone
stepper; see §5.3.

Per product: `colonistsPerUnit`, `maxColonists`. (Storage caps live in `Planet.baseStorageByType`.)

### 5.1 The formula

```
optimum            = maxColonists / 2                  (always exactly half)
effective          = colonists              if colonists <= optimum
                     maxColonists - colonists  if colonists > optimum
outputPerDay       = effective / colonistsPerUnit
```

**Output rises to a peak at half the track maximum, then falls to zero at the
maximum.** Every colonist past the peak costs exactly as much output as the ones
below it gained. One formula produces production, the caps, and the fighter
ceiling — so they cannot drift apart.

`optimumColonists` is **computed, never a stored field**, precisely so a player
editing the number beside it cannot produce a world that breaks the rule.

`overshootFraction` is exposed so the colony card can say *why* a track is
producing less than it should, rather than just showing a smaller number.

### 5.2 Class tables

`colonistsPerUnit / maxColonists`, and `colonistsPerDrone`; storage caps are per type in `Planet.baseStorageByType`.

| Type | Class | Minerals | Organics | Industrial | Col/drone |
|---|---|---|---|---|---|
| Terran | M — Earth Type | 3 / 30,000 / 100,000 | 7 / 30,000 / 100,000 | 13 / 30,000 / 100,000 | 10 |
| Desert | K — Desert Wasteland | 2 / 40,000 / 200,000 | 100 / 40,000 / 50,000 | 500 / 40,000 / 10,000 | 15 |
| Ocean | O — Oceanic | 20 / 200,000 / 100,000 | **2** / 200,000 / 1,000,000 | 100 / 200,000 / 50,000 | 15 |
| Ice | C — Glacial | 50 / 100,000 / 20,000 | 100 / 100,000 / 50,000 | 500 / 100,000 / 10,000 | 25 |
| Lava | H — Volcanic | **1** / 100,000 / 1,000,000 | impossible | 500 / 100,000 / 100,000 | 50 |
| Mountain | L — Highland | 2 / 40,000 / 200,000 | 5 / 40,000 / 200,000 | 20 / 40,000 / 100,000 | 12 |
| Jungle | M/J — Jungle | 6 / 60,000 / 200,000 | 4 / 60,000 / 400,000 | 30 / 60,000 / 60,000 | 12 |
| Moon | L/M — Moon | 10 / 40,000 / 150,000 | impossible | 60 / 40,000 / 40,000 | 20 |
| Barren | K/B — Barren | 3 / 40,000 / 400,000 | impossible | 100 / 40,000 / 30,000 | 18 |
| Toxic | H/T — Toxic | 2 / 50,000 / 500,000 | impossible | 30 / 50,000 / 80,000 | 15 |

Four classes are taken from the TradeWars source tables (flagged `sourced`); the
other four were derived from the same triangle so that its invariants hold.

**Five of ten types cannot produce organics at all** — Ice, Lava, Moon, Barren,
Toxic. This is a **gap, not a penalty**: the organics workforce stepper is *locked*
and the rate column reads "cannot produce". The designed answer is to haul
organics in, or plant an Ocean world beside it. Earlier builds used small non-zero
values, but those only existed to feed a per-capita upkeep tax the design has
since dropped.

### 5.3 Drones

```
dronesPerDay = (mineralsPerDay + organicsPerDay + industrialPerDay) / colonistsPerDrone
```

Drones are computed from what the three tracks *actually* produce. This is why the
fighter ceiling falls out of the production caps instead of being a separate number
someone has to keep balanced against them. `colonistsPerDrone` is the per-class
constant that converts output into fighters, and it is never set independently of
the triangle.

### 5.4 Per-type flavour table

`Planet.typeMultipliers` — (minerals, organics, industrial, "headline"). It is
**not** the production rule any more; the triangle is. It exists to say what a
world is *known* for and it feeds `canProduce` (which locks a stepper),
`dominantCommodity`, and the Planet Guide's "strongest at" line. Its organics term
is `0.0` on the five harsh types, matching the triangle.

| Type | Multipliers |
|---|---|
| Terran | 1.0, 1.0, 1.2, 1.0 |
| Jungle | 0.6, 1.8, 0.6, 0.8 |
| Desert | 1.4, 0.4, 0.8, 1.2 |
| Ocean | 0.4, 2.0, 0.6, 0.6 |
| Ice | 0.8, **0.0**, 0.6, 0.8 |
| Lava | 2.0, **0.0**, 1.4, 1.4 |
| Moon | 1.0, **0.0**, 0.6, 0.8 |
| Mountain | 1.5, 1.2, 1.0, 1.2 |
| Barren | 1.2, **0.0**, 0.8, 1.0 |
| Toxic | 1.6, **0.0**, 1.0, 1.2 |

Mountain is a flavour row rather than a second copy of the maths: the triangle
gives it a peak of 10,000 minerals, 4,000 organics and 1,000 equipment per day, so
minerals must read as its headline or the guide would contradict the numbers
printed beside it.

---

## 6. Storage

Two-part rule, and both parts are load-bearing:

- **Working store** = `max(typeStorageCap, outputPerTick × 120)`. A store always
  holds **120 ticks — one game hour, not a day — of its own output**. This is what makes "no
  waste" structural rather than a matter of picking good numbers: a fixed
  per-type cap cannot serve both a colony of a hundred and one of two million,
  because the latter out-produced any fixed cap within seconds. A small colony
  keeps its type's character; a very large one is automatically given
  infrastructure proportionate to what it makes.
- **Overflow goes to a shipment pool** (`pendingMinerals` / `Organics` /
  `Industrial` / `Drones`), sized at `pendingCapMultiple = 250` × the working
  store. The pool exists so a colony keeps earning while you are elsewhere, so it
  should only fill on a world ignored for a very long time.
- **Goods are only truly lost if the *pool* overflows.** Overflowing the working
  store is normal operation and is not reported.

The old `Collect` button was retired: the pool is now swept into the store for
free, bounded by room. There is exactly **one** price per commodity — the live
port one. (There is no flat pool payout table, and a structural guard forbids one
reappearing.)

---

## 7. Colony supply bill

This replaced a per-capita organics upkeep with a starvation bleed. **Both halves
of the old design were wrong** for a world that cannot make organics at all: a
harsh type would have bled to death on a mechanic it was designed to be unable to
pay, and the only available answers were "haul organics forever" or "watch your
colonists die" — neither of which is a decision.

The current rule:

- Billed every `supplyInterval = 2,880` ticks (one game day).
- The bill is **8% of the colony's own output** (`supplyShareOfOutput`), so it is
  the same relative size at every scale.
- The commodity is drawn **at random** from the three consumables, salted by
  `population × 31 + drawCount × 17 + name.hashCode` so two identical colonies do
  not draw in lockstep.
- Payment falls through to whatever the world actually has, so a harsh type is
  never punished for being unable to grow the drawn commodity.

**Nothing dies.** An unpaid bill is *reported* — a supply warning chip and a
`storesEmpty` flag — not inflicted.

Production lands **before** upkeep is charged, so a colony that farms its own
food stands still rather than spiralling.

---

## 8. Per-planet fields

| Field | Range | Notes |
|---|---|---|
| `productionEfficiency` | `0.5`–`1.5` uniform, rounded to 1 dp, rolled at generation | **Now displayed**, as a **World yield** row on the colony card, sourced from `Planet.yieldScale` rather than the raw roll so it cannot disagree with the arithmetic the tick runs. Roughly half of all generated worlds start below 1.0, so this was an unfairness rather than a cosmetic gap. |
| `productionRemainder` | per-track fraction | Carries sub-unit output between ticks. Persisted. Without it a track yielding 0.03/tick banks nothing, ever. |
| `supplyTimer` | 0–2,879 | Persisted. |
| `level` | 1–**7** | |
| `garrisonDrones` | 0–`storedDrones` | Carved out of `storedDrones`, not added. Persisted. `activeGarrison` is 0 below tier 2 (`canGarrison`), and `availableDrones` — the loadable count — is `storedDrones - activeGarrison`, so a garrison is **not inert**: it costs the player fighter capacity the moment it is assigned. |
| `constructionTicksRemaining` / `constructionTarget` | — | Both persisted. A countdown nobody persists resets to full every tick and the build never lands. |
| `storedDrones` | — | Derived output, but stored as a normal good. |
| `storedColonists` | — | Does not exist; population is a single scalar. |

**One game clock.** `GameClock.tick` is the only notion of game time: 120
ticks/hour, 2,880/day. Nothing in the colony path may use `DateTime.now()`.

---

## 9. Tunability

`PlanetClassTuning` is a **mutable overlay** on the `const` default table; the
screen and Settings editor resolve through `specFor`, which merges any saved
override over the default.

- A player can edit **values** — ratios, caps, build times.
- The player **cannot** edit the **rules**. The half-maximum optimum is computed,
  not a field, and the fighter ceiling is derived from output. So a customised
  world cannot end up violating the relationship the Planet Guide documents.

`GameSettings` populates the overrides; a null entry means "use the default".

---

## 10. The two-systems warning

**`planet_classes.dart` contains a second citadel system, and the situation has
changed since this section was written.** It used to be entirely dead. It is now
*partly* live, which is a worse state than either extreme, because the half that
is read can be wrong.

**Still dead — nothing in `lib/` reads any of it:**

- `CitadelLevel` — a per-tier record of `hours`, `colonists`, `ore`, `organics`,
  `equipment`.
- Each `PlanetClassSpec.citadels` — a `List<CitadelLevel>` of tiers per class.
- `citadelAbilities` — a `Map<int, String>` of prose describing the classic
  TradeWars tier abilities.

**Now live — `citadelTierAbilities`**, a `Map<int, CitadelTierAbility>` of
name / summary / `implemented`, which the **Planet Guide renders**, printing
`(in game)` or `(not yet built)` per tier.

That `implemented` flag is a **hand-maintained boolean, and it is currently wrong
in one direction**: the Combat Computer is flagged `implemented: false`, so the
guide tells the player a capability is not built when the garrison *and* the
sector presence both are. A boolean next to a table of what exists will drift
from the code unless something derives it — see Part IX.2, which is one of the
two fixes this audit calls for.

The `citadelAbilities` prose text is **sourced and good**, and remains
unimplemented:

| Level | Ability (prose only) |
|---|---|
| 1 | Citadel — defenseless. Treasury, overnight, planet transporter available; fighters will not defend and the world can be taken by anyone who lands. |
| 2 | **Combat computer** — fighters stationed on the planet now defend, at 3:1. Can be set to send fighters into the sector at 2:1. |
| 3 | **Quasar cannon** — fires on anything landing, entering the sector, or both. Burns fuel ore; 1 ore per 1 damage atmospheric, 3 per 1 sector-firing. Bypassable by photon missile unless planetary shielding covers it. |
| 4 | **Planetary transwarp drive** — move this world to any sector where you have dropped a fighter, 400 ore per sector jumped. |
| 5 | **Planetary shielding system** — planetary shields must be destroyed before invasion, 20 damage each. Ten ship shields make one planetary shield. |
| 6 | **Planetary interdictor generator** — makes it difficult for an enemy to retreat from the sector. Similar to a tractor beam. |

The **live** levelling is the completely separate set of tables in `planet.dart`
(Part I §1–§4), which grants storage, population cap, development, defence level,
shield and armour — none of the above abilities. *Seven* tiers of those, now, not
six.

So: two sources of truth, one partly wired. Any design work has to decide which
it is extending, and the prose table remains a ready-made source of six *distinct*
tier identities, which the numeric tables do not have — every level is "bigger
numbers", with the single exception of defence saturating.

---

## 11. Known gaps

> **Re-audited 2026-10-06.** Three of the six items are closed, one is
> **half** closed in a way that matters, and two are new. The numbering is kept
> so earlier references still resolve.

Ordered by cost-to-value, not by importance to the design.

1. ~~**`productionEfficiency` is invisible**~~ — **CLOSED.** The colony card
   carries a **World yield** row sourced from `Planet.yieldScale`, with a
   tap-triggered bubble naming both halves of that number: the fixed generation
   roll, and the level-scaled part — which is the only one a player can move, and
   therefore the only one that justifies levelling. Sourced from the yield rather
   than the stored roll so the label cannot disagree with the arithmetic the tick
   runs.
2. ~~**The 4→5 and 5→6 gates need purchasing**~~ — **CLOSED, and re-aimed.**
   Capitals now produce colonists in bulk (`RepopulationService.produceColonists`,
   every 240 ticks, level-scaled). Purchase remains and the distance premium
   remains, but it now prices the *transport* of people who exist rather than
   conjuring them at a scarcity price, so the 23× spread became a hauling cost
   that batching mitigates. See §2.
3. **Levelling has no effect on freight or trade.** The trade planner reads
   nothing about the world — not its level, its type, or its storage. A level-7
   Zenith and a level-1 Outpost have identical freight capability. **Still
   open, and deliberately so** — gating `freighterHold` behind a tier converts a
   shipped convenience system into a late unlock, which is a progression decision
   nobody has made (Part VII.6.1).
4. **Level 6 and level 7 both buy no additional defence level.** 5→7 is shield
   and armour only, which makes the top two tiers' headline less legible than the
   one below them. The saturation is *structural* — `PortDefenseConfig` tops out
   at 4 — so this is not fixed by adding a number; it needs a different kind of
   headline for the top tiers, which is what Doctrine and the restored abilities
   are for.
5. **Invasion combat is built; NPC invasion is not.** This entry said "the Attack
   action writes to the action log only", which was correct when written and is
   now false. `InvasionService` resolves a real engagement and
   `planet_screen.dart` commits it, including ownership transfer on a breach. The
   garrison **does** fire — `activeGarrison` is read and committed through
   `DroneCombatService`. What does not exist is **an NPC attacking a world**:
   `NpcGoalType` has eleven values and none of them targets a planet. See Part
   IX and §9.2.
6. **Homeworlds are still not citadel-linked.** `RepopulationService` drives ship
   spawn cadence from the homeworld flag, not from citadel level. Colonist
   infusion *does* scale with level now, so this is half-closed: developing your
   capital pays, but the ship yards do not notice.
7. **NEW — an NPC-held world produces nothing.** Track assignment
   (`colonistsMinerals` / `Organics` / `Industrial`) happens in exactly two
   places: the planet screen, which is player-driven, and the generator, which
   only does it for homeworlds. So a world an NPC captures is a colony with a
   population and **nobody on any track** — the same "claimed but unstaffed"
   hole the workforce UI was shipped to close, reopened on the NPC side. This is
   a prerequisite for NPC colonisation, not a detail of it, and it is why the
   feature is more than "add a goal".
8. **NEW — the Planet Guide lies about invasion.** See Part IX.2. A player-facing
   help screen, which is the exact class of defect Part VI was written to
   prevent.

---
---

# Part II — Analysis and proposals

> Everything below is **opinion**, offered so a reviewer has something to react
> to rather than re-deriving it. Each claim names the evidence it rests on.

## A. The biggest reframe: invasion combat is nearly built already

The instinct is that invasion is a large project because nothing can currently
attack a colony. That is true and misleading: **a complete, live, turn-based
defence-combat system already exists — for ports.**

| Existing | Detail |
|---|---|
| `PortDefenseConfig` | Per-level 0–4 table: shield capacity, firepower, and a `PortSpecialAbility` (counter-attack, shield regen, EMP burst, all-abilities) |
| `port_combat_service.dart` | 282 lines of turn-based resolution, loot, surrender |
| `port_combat_screen.dart` | 1,214 lines of working combat UI |
| The integration point | `PortCombatService` reads defender stats through `PortDefenseConfig.defenseStats(int level)` — a pure function of an int |

The decisive detail is the last row: **the defender's stats are already
parameterised by a single integer on a 0–4 scale**, and `Planet.levelDefense` is
already on exactly that scale. A planet already has `defenseLevel`, `shield` and
`hull` — the three things a port defender has.

So invasion is not a project; it is a port. The Attack button exists; what it
needs is a defender built from the planet and handed to an engine that already
runs. That is a fraction of the cost usually budgeted, and it argues for wiring
the Combat Computer ability much earlier than any tier table would suggest —
because every later military ability depends on invasion existing first.

Caveat: this is an argument about the *defender* half. The attacker side — who
invades, on what authority, with what garrison — is still unbuilt, and the NPC AI
has no goal that targets a planet at all (`raidPort` is ports only).

## B. Supply Lines: the best idea here, and the wrong order

The strongest proposal in the previous review is a standing lane between sibling
worlds in a sector, paying off a design promise already written into
`sector.dart` ("the complementarity loop — an Ocean feeding a Lava … only feels
good when the worlds are adjacent"). The code confirms that comment exists, and
nothing implements it.

Two corrections:

**It is not a small lift, and "reuse TradeJob" is half true.** A `TradeJob`
carries a port reservation, an escrow, a price, a run-risk roll, four outcome
classes, an incident ledger, an order record and an insurance premium. A supply
lane needs **none** of those — no port, no price, no risk, no cover. What it
shares with a trade job is a *scheduler* (cadence, hold size, run length), not a
system. Building it by copying `TradeJob` will produce the wrong shape.

**Its economics are uncosted, and they are large.** Free intra-sector lanes mean
goods move without touching a port, so port demand and supply stop mattering
between sector-mates — and the entire trade-job feature (nearest-port planning,
split orders, run risk, freight cover) becomes an edge case for anyone who
develops a sector properly. That may be a *good* design. But it is a paradigm
shift, and it should be sequenced as one rather than as the cheap first win.

Suggested safety valves, if it is built: lanes move **surplus above a
player-set reserve** (reusing the storage-overflow concept), carry a throughput
cap, and carry one commodity each. Without a reserve, a Barren world with an
organics lane is an infinite faucet that trivialises the supply bill entirely.

## C. Tier count versus tier identity

The complaint that tiers have no identities is right. Doubling the table to ten is
one answer and the most expensive one: `levelUpCosts`, every grant table, the
level-up preview, the construction panel and the Planet Guide's *generated* tables
are all currently indexed to six. Four of the ten would be extrapolated numeric
grants nobody has designed — which walks into the exact problem being complained
about.

The cheaper answer is **specialisation rather than more tiers**: keep six tiers
and all six numeric tables, and at tier 4+ let the world choose **one of three**
tier-appropriate abilities. Six rows of numbers, eighteen identities, and the
player *chooses* rather than accumulates.

It also solves the endgame-rarity problem without tiers 7–10. A choice feels
irreversible; a grind eventually completes. "I picked Quasar, so I can never have
Transwarp" is rarer than "I got to tier 9 eventually".

## D. The missing axis is type × level, not more tiers

What the two existing systems do:

- The triangle made **type** matter for *output*.
- Levelling made **level** matter for *capacity*.

Neither made **type matter for identity**. `levelUpCosts`, `levelDefense`,
`levelStorageScale` and every other grant table are keyed on level alone, so a
tier-4 Lava Citadel and a tier-4 Terran Citadel receive identical benefits. All
ten types share one citadel table.

This is where a "ten distinct identities" ambition is already half-spent, with
**zero new tiers** — a modifier on the grant table rather than a second table. An
ore-fed Volcanic quasar burns its own surplus; a Barren world's supply charter is
the reason it exists at all.

It also interacts with Part III: type-flavored abilities *reinforce* planet
identity rather than spending it.

## E. Tier 1 undefended, and the absence of any loss state

The most interesting line in the dead ability table is level 1: *"defenseless …
the world can be taken by anyone who lands."* The previous review kept tier 1 as a
safe no-op.

Right now nothing can land, so that line is inert. The moment invasion exists, it
turns a first colony into a genuinely vulnerable thing — and it gives levelling
teeth, because a taken world can come back at a **lower tier**.

This is the largest playability gap in the whole system and it is not in the
proposal: a six-tier treadmill where you can never lose anything is a progression
chart, not a story. Loss is what would make the defence number mean something,
and the defence number currently means nothing because nothing reads it.

## F. Make the citadel attract, not only repel

Four of the five live-able abilities in the dead table are **reactive** —
prevent theft, prevent invasion, prevent retreat. Only one (transwarp) is
initiative-taking. That is a pattern, and it argues for more identities about what
a world *does* rather than what it prevents.

Related: the gap between "my planet is big" and "my faction is powerful" is real.
The bridge is that a developed world should change the galaxy's *behaviour toward
it* — NPC traders route through sectors with developed worlds, immigrants arrive
where there is demand, faction missions target them. That would also make citadel
level legible **from the galaxy map**, which is currently uniform brown dots, and
is the cheapest high-emotion change available.

## G. What I agree with from the previous review, and would keep

- **Adopt the dead ability table rather than reinvent tier flavour.** It is
  sourced, written, and unused. Re-deriving six identities when six are already on
  disk is waste.
- **New power should come from new *kinds* of leverage, never from juiced
  ratios.** See Part III — this codebase has now paid for that lesson three times.
- **The endgame must be steeper than a linear extension.** Tiers that matter
  should be rare, and rarity should come from choice or cost, not from a longer
  bar.
- **Colonist growth needs fixing before any gate gets much higher.** The geography
  tax worsens with every tier added, and it is a small, independent change — it
  does not need the tier table extended first, and bundling them makes a modest
  change look like a risky one.

## H. Where I think the previous review was wrong

- **Survey Commission (rerolling `productionEfficiency`) fights the stated
  constraint.** Efficiency is a type-relative multiplier on capped figures. A
  Volcanic world going 0.5 → 1.3 is less volcanic. The framing is elegant, but it
  needs a *band*, not the full 0.5–1.5 range, or it spends exactly the identity
  the design is protecting.
- **Sector Influence is three features in one name.** "NPC spawn weighting,
  reputation gain, or pricing nudges" are three separate designs. Reputation gain
  collides with a deed table that already encodes hostility splits; pricing nudges
  collide with a standing-price multiplier that already feeds effective prices.
  It is not a tier ability until it is three tickets.
- **Combat Computer at tier 2** is well-motivated but mis-sequenced *as written*:
  it says invasion becomes cheap, when in truth it makes invasion *possible*.
  Every later military ability depends on the system existing, which argues for
  building it before the tier table, not inside it.

---
---

# Part III — Constraints a proposal must not undo

These are not preferences. Each is a derived rule that exists because a tuned
number could not serve the case, and the failure it fixed has already happened.

1. **The half-maximum production optimum is computed, not a field.** It cannot
   become a stored or tunable value, or a customised world can break production
   entirely.
2. **The storage floor (one game hour / 120 ticks of output) is derived, not tuned.** A flat
   per-type cap cannot serve a colony of a hundred and one of two million.
3. **The population cap is level-scaled, not flat.** A flat cap and a rising colonist
   gate were mutually unsatisfiable — seven of ten types could never reach Citadel.
4. **Per-colonist extraction stays close to flat across levels.** A steeper
   `levelDevelopment` compounds with type multipliers and caps into a ~110× spread
   and erases planet identity. New tier power must therefore be new *kinds* of
   leverage, not larger ratios.
5. **One clock.** `GameClock.tick` is the only game time. A `DateTime.now()` in a
   gameplay path is a bug even when it looks right.
6. **Anything that makes one planet type dominant at high level works against the
   whole design.** Ocean should stay the best food producer and Lava the best
   mineral source however developed either gets.

---

# Part IV — What already exists to build on

The part a reviewer is least likely to find unaided.

### IV.1 Port defence and combat — a complete system, for ports

| Level | Shield capacity | Firepower | Special ability | Shield regen | EMP drain |
|---|---|---|---|---|---|
| 0 | 500 | 30 | none | — | — |
| 1 | 1,000 | 60 | none | — | — |
| 2 | 2,000 | 120 | counter-attack | — | — |
| 3 | 3,500 | 200 | shield regen | 5% | — |
| 4 | 6,000 | 300 | all abilities | 5% | 15% |

Plus a 282-line resolution service and a 1,214-line combat screen. A port defender
is `PortDefenseConfig.defenseStats(defenseLevel)` — see Part II.A.

### IV.2 The trade-job system (T1–T10b, shipped this cycle)

`PlanetTradeService` + `TradeJob` provide: pure planning over a universe,
nearest-first port selection with splitting, a tick-driven run cadence scaled by
hops, port reservations with escrow and proportional release, four outcome
classes (delivered / lost / delayed / seized) with contextual causes, a bounded
per-world incident ledger, per-order history, and per-order freight cover priced
from the order's own risk.

**Relevant to supply lanes:** the scheduler is reusable; the accounting half is
not (see Part II.B). **Relevant to levelling:** the planner currently reads
nothing about the planet (§11.3), so tier-gated freight is a clean addition —
which makes it the natural "second axis" if the planet market is ever meant to be
strategic rather than convenient.

### IV.3 Pathfinding

`PathfindingService.bfsParents` / `distanceInTree` — id-keyed BFS shortest path,
already called by the trade planner. Anything measured in hops (transwarp cost,
convoy reach, influence radius, colonist pricing) has this to build on.

### IV.4 Destruction, and gravity

`Planet.destroy()` clears every subsystem a world owns — stores, population,
orders, incidents, order history, build timers — and removes it from the sector.
Any loss mechanic (§Part II.E) gets its cleanup for free, and gets it *correctly*:
a destroyed world leaves no ghost timers, no owed deliveries and no revenue.

### IV.5 Reputation and its deed table

`ReputationActions` encodes hostility splits, kill-vs-bounty distinctions and
standing caps in one table. Anything that wants "developing a world earns
standing" should be a **row in that table**, not a new multiplier — the split
between "hostile" and "peaceful" is already load-bearing for combat AI decisions.

### IV.6 Homeworlds and repopulation

`RepopulationService` already gates ship production on homeworld control, and
`ColonistSupply` already prices colonists by distance from the faction's own
capital using real engine-aware warp costs. Any "develop your capital" idea
attaches to an existing, correct system rather than inventing one.

### IV.7 What does *not* exist

*(Two of these four were corrected by this audit — see the strikethrough on the
garrison, which **is** built and **does** fight.)*

- **No NPC goal attacks a planet.** `raidPort` targets ports only. Still true.
- ~~**No garrison model.**~~ — **FALSE as of this audit.** `Planet.garrisonDrones`
  exists, is persisted, is clamped to the tier *and* to spare stock, and is
  **read by the invasion path**: `planet_screen.dart` passes
  `planet.activeGarrison` into `InvasionService.plan`, which commits it through
  `DroneCombatService` at `defensiveOdds`. The garrison fires whenever anyone
  invades. What is missing is an *NPC* to do the invading, not a garrison.
- **No workforce assignment on an NPC-held world.** `§11.7` — track counts are
  written by the player screen or the generator's homeworld setup, nowhere else.
- **No natural population growth on ordinary worlds** — capitals produce in bulk
  (§11.2), which is the deliberate re-aiming and not an oversight.
- **No tier-gated freight, planetary demand, or manual port selection** — the
  trade planner has no player-facing port choice at all.

### IV.8 Sector deployed drones — built, and the closest thing to an NPC border that exists

This is new since the brief was written, and it is directly relevant: **NPC
factions now hold sectors, screen them, and react to each other.**

`Sector.sectorDrones` / `sectorDroneOwner` / `droneStance` (toll / defensive /
offensive), a control behind the **Sector Actions** button, three visibility
surfaces, and `SectorScreenDeployment` planning NPC posts at the things a faction
owns that matter — capital, ports, claimed worlds — within two hops of the
capital, at most four, half its spare drones pooled.

**Every NPC warp commits through one hook**, so an NPC entering a screened sector
resolves the same way whatever the owner is: a toll is paid or the pilot turns
back, a defensive screen is fought on the eyeball, an offensive screen opens
fire. That is already the mechanic the *Combat Computer's* second dial describes
— the source tables say both halves in one sentence for tier 2, and this is that
half, working.

**What this means for the citadel programme:** the sector-presence half of the
Combat Computer is not a proposal any more, and **NPC-versus-NPC screen
encounters already work**. The remaining trigger for both stances is that
**nothing invades a world**, which is why `§11.5` sits where it does.

---
---

# Part V — Open questions

> **Several of these are now answered.** A second review was carried out and
> merged; see **Part VII** for the synthesis and **Part VIII** for the status of
> each question below. The questions are left as originally asked, because the
> record of what was open is itself the evidence for what got decided.

Answering by number is worth more than more feature ideas. Each is a real fork.

1. **Tier count.** More tiers, or a specialisation choice at 4+? (Part II.C — and
   note the migration cost of every table currently indexed to six.)
2. **Loss.** Should a colony be losable at all? If a world is taken, does it drop
   a tier, lose its garrison, lose its build progress, or something else? What is
   recoverable? (Part II.E — currently nothing is.)
3. **Type × level.** Should tier grants vary by planet type? If so, how does it
   stay legible in the UI without a 10×6 matrix?
4. **Supply lanes.** What reserve and throughput? Does the port economy survive
   free intra-sector movement, or does a lane need a price? (Part II.B.)
5. **Efficiency reroll.** Band or full range? Does it violate the type-identity
   constraint, and if so is that acceptable at one tier? (Part II.H.)
6. **Sector influence.** Split into three separate designs — reputation, pricing
   and spawn weighting have different risk profiles. Which is worth doing?
7. **Faction-gated capability.** Should the most galaxy-scale abilities (transwarp,
   interdictor) be gated on the world being a **capital**, rather than on the
   world reaching a tier? That makes developing your capital matter at the faction
   level and stops every mature world becoming a strategic weapon.
8. **Attraction vs repulsion.** Should a developed world attract visitors — NPC
   trade routing, immigration, faction missions? Or stay purely defensive?
   (Part II.F.)
9. **The second economy axis.** If not tiers, where does it live: tier-gated
   freight capacity, planetary demand/supply, manual port choice, or cost-based
   routing? (Currently the planet market has exactly one player decision: volume.)
10. **Endgame rarity.** What should the capstone cost, and what is the target
    number of worlds in a galaxy that hold it? A number, not an adjective.
11. **Colonist growth.** What rate, and does natural growth break the supply bill
    or make the store floor's "ignored world" pressure disappear?
12. **Legibility.** What is the smallest change that makes a citadel's tier visible
    **outside** the planet screen — galaxy map, sector view, scan report? A level-6
    world currently looks like a level-1 one from every distance.

---
---

# Part VI — Why this document is split the way it is

Recorded because the pattern keeps recurring and is worth naming.

The most expensive defect in this project's recent history was **signs in
user-facing text**. A detonation line said "your notoriety **rises**" — written
against a one-direction scale, and after that scale was made signed it became the
loudest possible lie on screen, telling a player they were becoming *more popular*
for blowing up a planet. The number was right. The sentence was not.

The same shape appears in code, and this document is an attempt not to repeat it:

- A help screen drifted from its model in eight places, none of which broke
  anything — a documented mechanic, a "scanner module" that does not exist, a
  column count that was off by one so every value was labelled one column to the
  left, and a hand-typed figure that was wrong by a factor of 2,880 while the guard
  covered two of its three numbers.
- A guard described a mechanism the code did not use: a comment credited a
  `continue` with enforcing a promise that the arithmetic already enforced, and
  deleting the line changed nothing.
- A test asserted a marker *appears* while the number it annotated was free to lie,
  because the marker was driven by a different field.

So: **Part I is what the code does. Part II is what one person thinks about it.
Part III is what must not change. Keeping them in separate sections is the whole
point** — a reviewer reading Part I as requirements is reading it correctly, and a
reviewer reading Part II as requirements is being misled by the document rather
than by the design.
---
---

# Part VII — Second review, and the merged position

A second, independent review was carried out against this document. This part
compresses what it proposed, records where the two reviews agree and disagree,
states where it is better than the first review (two concessions are due), and
consolidates a single direction.

**If you are deciding, read this part.** Parts I–VI are the record of how it got
here; Part VIII is the status of each open question.

## VII.1 What the second review proposed

Compressed; the full text is not reproduced.

- **A verb ladder as the organising principle.** Higher levels unlock new
  *verbs*, not larger numbers: Claim → Defend → Project → Move → Fortify →
  Control. `Level 1: I can establish a foothold … Level 6: this planet changes how
  the surrounding sector works.`
- **Restore the six classic abilities** at levels 1–6, in the order they already
  occupy in the dead table — treasury/transporter, Combat Computer, Quasar,
  Transwarp, Shielding, Interdictor.
- **A planetary cannon that consumes ore**, so a Lava world supplies its own
  ammunition. Explicitly framed as the type × level interaction the system is
  missing.
- **A fighter garrison drawn from the derived drone output**, with a player-set
  mode: Planet Defence / Sector Defence / Reserve. No new subsystem — a different
  rule about where existing fighters are committed.
- **Layered defence** — planetary shield → planetary defence → armour → the world
  itself — surfaced on a dedicated defence screen.
- **Integrity % and damage states instead of tier loss.** Healthy / Damaged /
  Besieged / Captured / Ruined, with level left intact and a separate combat
  variable taking the damage.
- **A captured Citadel** transfers ownership plus stores and infrastructure, but
  arrives damaged: shield down, modules disabled, supply routes severed, defences
  reset, and the owner rebuilds.
- **Doctrine chosen at level 4** — Fortress, Logistics, Industrial, Agricultural,
  Commercial — each granting *capabilities* (freight capacity, faster cadence,
  construction efficiency) rather than production percentages.
- **Module slots at level 4+** (1 / 2 / 3 slots) with category limits, so a
  level-6 world might hold one military, one economic and one logistics module.
- **Supply routes gated by level** — 1 at level 4, 2 at 5, 3 at 6 — each with a
  player-set reserve it will not ship below.
- **Legibility**: tier glyphs on the galaxy map, and a north-star acceptance test
  (a player looks at the map and sees "that Ocean Citadel is feeding three
  colonies").
- **Planet Roles** as UI metadata a player assigns.
- **Planetary Services and Citadel permissions** — other players docking,
  trading, refuelling, repairing — plus a **Capital Citadel** distinct from a
  normal one.
- **A five-phase build order**, ending with transwarp last.

## VII.2 Where both reviews independently agree

Five points of convergence, which is stronger evidence than either argument
alone:

1. **Keep six tiers.** Neither review extended the table to 10+. The first
   called ten the most expensive answer to the identity problem; the second
   proposed the same and went further, proposing to *restructure* 4+.
2. **Specialisation over more tiers.** Both reach for a choice at 4+ rather than a
   longer bar. The second also proposes module slots on top of a Doctrine, which
   is a third layer of the same idea.
3. **Adopt the dead ability table rather than reinvent tier flavour.** It is
   sourced, written, and unused.
4. **New power as new kinds of leverage, never as juiced ratios.** Both reviews
   state it as the governing rule, independently, having read the same §III.
5. **The endgame must be rarer than a linear extension**, with rarity coming
   from choice or cost rather than a longer bar.

## VII.3 Where the second review is better — two concessions

**1. Integrity replaces tier loss. The first review's Part II.E is withdrawn on
its specific mechanism.** It proposed that a taken world comes back at a lower
tier. That is worse design and worse engineering: it conflates *progression* with
*condition*, so a bad fight un-does hours of play, and level and combat state can
disagree. Integrity as a separate variable is cleaner, composes far better with
capture (a captured Citadel arrives damaged rather than de-titled), and lets the
tier table stay a permanent achievement.

What survives from II.E is the reason it was proposed: **there is no loss state at
all**, and without one the defence number means nothing because nothing reads it.
Integrity fixes that without the punishment.

**2. The verb ladder is a better organising principle than anything in the first
review.** Part II was a list of gaps; this is a *shape*, and it is the sentence a
player could repeat to a friend. It also answers the identity complaint more
cleanly than the first review's specialisation suggestion, because it is about
what you can *do*.

Also adopted, verbatim, as the design principle at the top of the planet system —
it is sharper than the first review's phrasing:

> **Level buys capability, capacity and strategic leverage — not raw extraction.**

## VII.4 Where the second review is wrong, or contradicts itself

**Multi-stage combat undoes the second review's own best insight.** It proposes
five sequential stages (approach → orbital → shield → citadel → ground), and
pre-empts the objection with "you don't necessarily need five separate combat
engines." That is the wrong instinct and it costs the review its strongest asset.
The reason invasion is cheap is that it is **one** engine with a parameterised
defender (Part II.A). Layers belong *inside* one combat — a shield pool, then
fighters, then ground — not as five encounters with five sets of state.

**Transwarp is scheduled at level 4 and reserved for Capitals.** The tier table
puts Transwarp at level 4; the Capital Citadel section makes "advanced transwarp"
capital-only. Both cannot ship. This is the most consequential unresolved item in
either review, for the reasons in VII.5.

**Planet Roles and Doctrine are the same mechanic twice.** Both are "declare what
this world is for." Two systems with one job, arriving in one document, will
disagree — which is this project's signature failure. Roles should be the
*display* of a Doctrine.

**Scale.** Integrity, damage states, multi-stage combat, Doctrine, module slots,
services, permissions and Capital Citadels is seven interlocking new systems
where any two can produce a bug. This project's documented failure mode is
specifically *interlocking state that disagrees* — the trade write-clobber, the
production remainder, the escrow slice.

**One of those hazards is now closed, and it was the load-bearing one.** Storage
shares a single universe graph for the session, so every system listed here
writes to the *same* `Planet` objects the tick owns: a stale write-back is
unrepresentable rather than merely unlikely, and ~400 lines of reconciliation in
`planet_screen.dart` were deleted rather than maintained. The remaining risk is
narrower and different in kind, and is set out in VII.9: a shared mutable world
means a screen can now observe a tick pass **mid-flight**, where private copies
used to hide it behind the file. Sequencing is still the right instinct, but the
argument is no longer "every one of these writes to a different copy".

## VII.5 Transwarp's real cost, which both reviews understated

Both mention pathfinding and "sector collision stability" in a line. The
concrete items:

- **Sectors cap at three worlds** (`planetsPerSector = 3`, enforced by a
  `worldCap` the tick applies). A transwarping world arriving at a full sector has
  nowhere to land, and gravity's over-stack clock would react to it immediately.
- **Every screen holds its own copy of the universe** and re-reads from disk
  roughly once a second. A world that changes sector mid-build carries
  `constructionTicksRemaining`, live trade jobs and a freight ledger across the
  move.
- **`PathfindingService` BFS is already load-bearing** for trade planning,
  colonist pricing, convoy reach and influence radius. All four shift when a
  planet moves, and every one of them has cached results to invalidate.

This deserves its own design note before it is scheduled, not a line in a phase
list.

## VII.6 Two cross-cutting questions neither review caught

**1. Gating freight behind citadel level turns the shipped trade system into a
late unlock.** `freighterHold` is a flat 5,000 units and is the only thing that
determines how many runs an order takes. Both reviews put "increased freight
capacity" and "faster trade cadence" into a Doctrine or module. The consequence
neither states: a player who has reached level 4 now has a strictly better
planet for a mechanic that was previously universal, and a player who has not
spent hours per planet levelling cannot use the feature at its intended rate.

That is a **progression decision about an existing feature**, not a new one, and
it interacts with the framing the project already settled on: the planet market is
a **time saver** for now, not a strategic system. Adding a citadel gate to it
converts it to the latter without anyone deciding to.

**2. The colonist gate is the precondition for most of the content, and it is the
mechanic both reviews flagged as broken.** Level 5 needs 15,000 colonists and
level 6 needs 50,000; colonists come **only** from purchase, priced at
`15 × hops^1.5` from the faction's own capital. So the gate is a shopping trip
whose difficulty depends on where the capital happens to sit — and the entire
content programme (Doctrine, modules, services, permissions, the transwarp
capstone) lives at 4+, behind that gate.

Both reviews treat natural population growth as a footnote. It is the unlock, it is
a small independent change to `produce()`, and it has to land **before** the
content programme rather than alongside it.

## VII.7 Multiplayer: the answer, and what it changes

**The stated intent:** single-player first as a testbed for all the mechanics, then
the same game becomes a solid single-player experience *and* the base for a
multiplayer build. Settings → Modules already exists as groundwork for the larger
game.

That converts the second review's Services and Permissions sections from premature
to *deferred multiplayer content* — but it does **not** mean build them later,
because "later" is where a permission model goes to be designed against a
different set of assumptions than the one it ships into.

The move that works:

> **Build the multiplayer-shaped structure now, populated with AI principals.**

| Multiplayer feature | Single-player shadow built now | Later |
|---|---|---|
| Other players may dock | Faction vessels and NPC traders may dock, governed by a per-world access list | Swap the principal list from factions to player IDs |
| Planetary Services (repair, refuel, resupply, trade) | NPC traffic is *attracted* by tier, and services are what they come for | Real players become the customers |
| Citadel permissions (dock / trade / refuel / transporter / supply network per-visitor) | The same capability list, evaluated per visiting faction | The list is already tested by AI |
| Capital Citadel | A capital is a faction-level distinction the single-player build can already model | The faction becomes a real group of players |

The permission *structure* is the multiplayer deliverable, and the AI is the test
harness for it — which is the only way to exercise it at all, since real players
are scarce and slow. This is also what makes Settings → Modules pay off: it is
where capability toggles already live, so a per-world access list is the same
shape as something already shipped.

It also delivers something both reviews wanted *anyway*: a developed world
attracting visitors (Part II.F, and the second review's "make a Citadel a
destination"). The attraction mechanic is the single-player half of multiplayer
economics.

## VII.8 The merged position

Six tiers, restored abilities, specialisation layered on 4–6, numeric spine
unchanged underneath.

| Level | Title | Verb | Restored ability | Specialisation |
|---|---|---|---|---|
| 1 | Outpost | **Claim** | Treasury, planet transporter, overnight shelter. **Undefended** — anyone who lands takes it. | — |
| 2 | Settlement | **Defend** | **Combat Computer** — fighter garrison from derived drones, with a Planet / Sector / Reserve mode | — |
| 3 | Colony | **Project** | **Planetary Cannon** — configurable (landing / sector / warning only), **burns ore**, so a Lava world supplies its own ammunition | — |
| 4 | Fortified Colony | **Specialise** | ⚠ **collision — see below** | **Doctrine chosen** (one of five) + 1 module slot |
| 5 | Planetary Base | **Fortify** | **Planetary Shielding** — defence becomes layered (shield → fighters → cannon → ground) | 2 slots; supply routes ×2 |
| 6 | Citadel | **Control** | **Interdictor Field** — a zone of control around the world | 3 slots; supply routes ×3 |

Underneath, unchanged: population cap, storage, shield, armour, development.

**Resolved.** The level-4 collision is decided: **level 4 is Doctrine**, and
**Transwarp is the capstone at level 6**. Level 6's previous occupant,
Interdictor, becomes a **Capital Citadel distinction** rather than a tier ability
— which both reviews wanted for the galaxy-scale items, and which gives a capital
an identity distinct from an ordinary level-6 world so not every mature planet
becomes a strategic weapon.

This also puts the most expensive ability in the codebase (Part VII.5) at the
*top* of the curve rather than the bottom, which is the right way round: Transwarp
touches the sector cap, the private-copy persistence problem, and four dependent
pathfinding consumers, and none of that should be reachable until the specialisation
layer exists.

## VII.9 Recommended order

Not a wishlist — a sequence where each step is small enough to finish and
independent of the ones after it.

1. **Surface `productionEfficiency` on the colony card.** Part I §11.1. One label.
   An invisible roll that halves output on half of all worlds is an unfairness, and
   it should not survive contact with any of the content below.
2. **Homeworld colonist production.** Part I §11.2, Part VII.6, and the decisions
   in Part VIII. Small, independent, and the precondition for the whole 4+ content
   programme — the gates are 15,000 and 50,000 colonists, and today they are bought
   at a price that varies **23×** with where your capital happens to sit.
3. **Legibility.** Tier glyphs on the galaxy map and sector view. Part I §11 and
   Part V question 12. Cheapest high-emotion change available; do it early so the
   rest of the work is visible as it lands.
4. **Invasion combat, adapted from the port engine.** Part II.A. The Attack button
   exists. One engine, one parameterised defender, Integrity as the variable.
   This is the gate for every military ability, and it is a fraction of the
   expected cost.
5. **Restore the four abilities that need nothing new** — Combat Computer, Cannon,
   Shielding, Interdictor — plus tier-1 undefended. All of these are now
   meaningful because step 4 exists.
6. **Doctrine at level 4**, and only after (5) so a Doctrine has something to
   specialise *within*.
7. **Supply routes**, as their own economic system rather than a TradeJob
   variant. Part II.B.
8. **Modules, Roles-as-display, Capital Citadel, Services, Permissions** — in that
   order, and only as far as they are wanted. Roles must not ship before Doctrine
   or they will disagree with it.
9. **Transwarp**, last, after its own design note (Part VII.5) has resolved the
   sector cap, the private-copy persistence problem, and the four dependent
   pathfinding consumers.

---
---

# Part VIII — Status of the Part V questions

Two reviews have now been merged (Part VII). This is the disposition of each
question originally asked in Part V, so a reader can see what was open and what
was decided.

| # | Question | Status |
|---|---|---|
| 1 | Tier count — more tiers, or specialisation? | **Answered, then revised.** Both reviews converged on *keep the tiers, specialise instead of extending*. The tier count then went to **seven** anyway, to seat the restored abilities (VII.9 / Decisions taken since). Current count is **7** — see Part I §1. |
| 2 | Loss — tier loss, garrison, build progress? | **Answered, and reversed.** Integrity % and damage states; level stays a permanent achievement. The first review's tier-loss proposal is withdrawn (VII.3). |
| 3 | Type × level — should grants vary by type? | **Partly answered.** Yes, and the ore-fed cannon is the worked example. The open part is legibility in the UI without a 10 × 6 matrix. |
| 4 | Supply lanes — reserve, throughput, does the port economy survive? | **Open**, and now the largest economic decision in the system (Part II.B). Not blocking anything before step 7. |
| 5 | Efficiency reroll — band or full range? | **Moot.** A tier-granted reroll was dropped in favour of simply *showing* the roll (step 1 of Part VII.9). The identity objection stands if it is ever revived. |
| 6 | Sector influence — split into three designs? | **Open**, and answered in the negative: it was not accepted as a tier ability. Revisit only if attraction (step 3) is insufficient. |
| 7 | Capital-gated capability? | **Answered, then revised.** **Transwarp is the capstone — now at tier 7**, and **Interdictor is capital-gated**, which gives a Capital Citadel an identity no ordinary top-tier world has. (VII.8 said level 6; the seventh tier moved it.) |
| 8 | Attraction vs repulsion? | **Answered: both.** Repulsion is the restored abilities; attraction is the multiplayer shadow (VII.7), which is the single-player half of multiplayer economics. |
| 9 | The second economy axis? | **Deferred — and the hold is explicitly not it.** The 5,000-unit freighter stays ungated and unchanged, and player ship holds are a different system with no effect on it (below). |
| 10 | Endgame rarity — a number, not an adjective? | **Open.** Depends on the Transwarp decision. |
| 11 | Colonist growth — what rate, does it break the supply bill? | **Answered, re-aimed, and BUILT.** Not growth on ordinary worlds: **capitals produce colonists in bulk** (`RepopulationService.produceColonists`, every 240 ticks, scaled by Citadel level rather than by population so it cannot compound against itself). Normal growth stays negligible; the distance premium becomes a transport cost rather than a 23× scarcity multiplier. Does not touch the supply bill, which is drawn from goods and never from colonists. Step 2 of Part VII.9. |
| 12 | Legibility outside the planet screen? | **Answered: tier glyphs on the galaxy map and sector view.** Step 3, deliberately early so the rest of the work is visible as it lands. |

### Decisions taken

**1. Transwarp is the capstone.** Level 4 is Doctrine; level 6 is Transwarp;
Interdictor moves to the Capital Citadel. See VII.8.

**2. The freight hold stays at 5,000, ungated and unchanged.** A Doctrine must not
gate it — and it is worth being precise about why, because there are two hold
systems and only one of them is in play here:

- `PlanetTradeService.freighterHold = 5000` is the **port's** hull. The player's
  hold and engine are deliberately not involved; a job is a credit-and-time cost.
- `Player.maxCargo` comes from `ShipDefinition.maxCargo` and has **no effect on
  planet trade at all**. Upgrading ships or hold capacity cannot move this
  mechanic, in either direction.

The 5,000 figure is already very generous against the TradeWars original, where
holds ran a few hundred. It stays until there is a reason.

**One coupling to remember if it ever changes:** the hold is the **risk dial**. Run
count is `ceil(units / freighterHold)` and order risk is `1 - Π(1-p)` over those
runs, so raising the hold means fewer runs and a quietly *safer* quote. Any change
there has to re-derive the risk percentage at the same time, or the quoted number
changes meaning without anyone deciding it should.

**3. Colonist supply comes from the homeworld, in bulk — not from normal growth.**

The first review proposed a per-tick growth rate for ordinary worlds. That was the
wrong problem: in TradeWars, ordinary worlds never grew colonists into
significance either, and players bought them. What made the genre work was that the
**main planet produced colonists locally**, which collapsed the distance premium to
nothing because the supply was next door.

The geography tax this codebase actually has, measured:

| Distance from capital | Per colonist | 50,000 colonists (the 5→6 gate) |
|---|---|---|
| 1 hop | 15 cr | 750,000 |
| 4 hops (median) | 120 cr | 6,000,000 |
| 8 hops | 340 cr | **17,000,000** |

`ColonistSupply.costFor` is **per colonist**, so two identical colonies differ by
**23×** on capital position alone. That is a lottery, not a difficulty setting.

So, following the source game:

- **Homeworlds produce colonists in bulk, per game day** — scaled to this
  economy's gates (15,000 and 50,000), not TradeWars' 1,000,000. A level-4 colony
  should be supplyable in a draw or two.
- **Normal planets keep negligible growth.** Flavour, as in the genre.
- **Purchase from the capital remains, and so does the distance premium** — but it
  now buys the *transport* of goods that exist, rather than conjuring colonists at
  a scarcity price. The tax survives as a visible hauling cost that batching
  mitigates, rather than as a multiplier on the colony's worth.
- Harsh types stop being penalised twice: a Toxic colony is fed from the capital
  on the same terms as an Ocean one.

It also composes with what already exists — homeworld ship production is already a
`RepopulationService` behaviour, so a colonist infusion is a sibling of a working
system rather than a new one.

### Decisions taken since — superseding Part VII

Everything below was settled after this brief was written and **overrides it**.
Part VII's six-tier table and its placement column should be read as history.

**1. There are seven tiers, not six.**

| tier | grants | |
|---|---|---|
| 1 Outpost | Undefended | built |
| 2 Settlement | Combat Computer | model only |
| 3 Colony | **Power Plant** | design |
| 4 Fortified Colony | Quasar Cannon | design |
| 5 Planetary Base | Doctrine | design |
| 6 Citadel | Shielding | design |
| 7 Zenith | Transwarp | design |

Power Plant has no source-table equivalent. It was added because **shielding is
energy-related**, as ships are, and a shield that costs nothing to hold is a number
rather than a decision. It sits at 3 — two tiers below Shielding — so a world gets
the fuel before it gets something to spend it on.

The top tier is "Zenith", not "Citadel Prime", which a guard refused for being a
prefix of "Citadel".

**2. Shields are powered, not free.** `levelShield` grants the *capability*;
running the plant consumes production to keep it charged. This is the same shape as
the supply bill, so the colony card has somewhere to show it.

**3. The Combat Computer is one mechanic with two dials, not two features.**

This is the correction worth having written down, because the two-dials reading
came first and was wrong.

A world splits its drones:

    storedDrones
    +-- garrison        answers an invasion
    +-- sector presence holds the sector, and engages per your setting
    +-- available       loadable onto your ship

* **Garrison** is passive. It does nothing until someone invades, and that is
  correct — a garrison that fires on its own is a world that has become a threat.
* **Sector presence** is the barrier. Defensive fighters will not let you occupy
  the sector: you retreat out or you fight them. Offensive fighters engage any
  non-ally entering the sector.

The source tables say both halves in one sentence for tier 2 — "fighters on the
planet now defend... this can be set to send fighters from the planet against
anything entering the sector" — so they were always one system.

**Sizing, against what actually exists:** a one-hop warp costs 10 energy and energy
is 1 credit per unit, so 250 drones is a nuisance, ~1,000 is a squadron and a real
screen, 2,500 a full flight. 1,000 as a soft cap at tier 2 rising to ~5,000 at
Zenith — big enough to matter, small enough that levelling is still the answer.

**4. Planets do not become a threat.** Both stances are reactive. Offensive means
"firing on entry", not "hunting the sector". Nothing about levelling should turn
every colony into an aggressor, and the default is defensive.

### Open, and genuinely undesigned

**Sector denial.** "Defensive fighters wouldn't let you occupy the sector" is a
*passage* mechanic, not a combat one — warping does not currently consult anything.
Deciding whether a screen is strong enough to deny passage, and what "retreat out
of the sector" means for a ship mid-jump, is a separate design that nothing here
answers.

**NPC and player aggression toward planets** is the trigger both stances react to,
and it does not exist. It is the natural companion to invasion combat.

### The honest state of tier 2

**Corrected by the 2026-10-06 audit. This said "the garrison is built and cannot
fire — nothing attacks a world", which is half true and wrong in the way that
matters.** The garrison *does* fire: `activeGarrison` is read and committed
through `DroneCombatService` whenever anyone invades. What does not exist is an
**NPC** to do the invading, so in practice the garrison only ever answers the
player. The allocation is not inert either — garrisoned drones cannot be loaded
onto a ship, so the assignment costs fighter capacity immediately.

The sector presence was also called "not built" here, which was true when written
and is now the largest piece of shipped work in this system. See §IV.8.

The sector presence now has a **control, three surfaces, and three stances**, and it
is called **Deployed Drones** on every visible surface — "screen" is gone from the
UI. The state is written to `Sector.sectorDrones` / `sectorDroneOwner` /
`droneStance`, set from the **Sector Actions** button on the sector screen, and the
count sits on that button's face so a rival's garrison is legible without opening
anything.

**`DroneStance` is `toll` / `defensive` / `offensive`** — and the `none` member is
gone. It used to mean both "no drones deployed" and "drones told to hold fire", so
whether anything was deployed and what it did shared one field, and every reader had
to check the drone count to know which was meant. `Sector.hasDroneScreen` already answers the
first question, so the enum now says only the second. Old saves migrate forward:
`none` reads as `toll`, which is a *correct translation* rather than a coercion,
because its second meaning is exactly a toll under a name nobody could say aloud.

**The toll is half a credit per drone** — five credits per ten — as a derived getter
(`Sector.droneTollCredits`), so the figure quoted on the button, in the panel, and by
whatever charges it later cannot drift. It is zero for any other stance and zero when
nothing is deployed: an absent toll is not a free one, and quoting a price for open
space would be inventing one. The button prints `2.5K cr toll` rather than the word
`toll`, because the decision on arrival is pay-or-fight and a stance word does not
let anybody make it.

**Deployed drones are now visible in the sector** on three surfaces, because a
threat nobody can see is not a threat:

- a **Sector Contents entry**, ordered ahead of the hazard, gated on
  `hasDroneScreen`, quoting the count and the toll;
- a **ringed WHITE marker on the tactical map**, with a legend row. White, not
  `factionColor(owner)`: a Vinari screen read as a Hardware Emporium at a glance.
  Whose it is lives in words where there is room (the contents row, the button
  subtitle); the map only says *that* one is here;
- the **neighbouring sector's warp-chip tooltip**, which is the only place a pilot
  learns a sector is held *before* committing to the warp, and the only one of the
  three that costs no layout — the chip is pinned to being a bare number.

**NPCs now meet deployed drones, and deploy their own.** Every NPC warp commits
through a single hook that resolves the destination first: a toll takes its toll
(pay or turn back), a defensive screen is fought when the pilot's eyeball says
win — or when aggression says fight anyway — and otherwise turned back, and an
offensive screen opens fire without asking. Retreats are remembered for five
minutes and bent around like feared sectors, so a turned-back pilot does not march
straight back in next tick. Tolls accrue on the sector for the owner to collect
from the Sector Actions dialog. Same faction passes free; no drones means no fight.

NPC factions field their own, and **the density is what makes it a strategy
rather than a tax** (`SectorScreenDeployment`): a faction screens what it owns
that matters — its capital, its ports, its claimed worlds — within two hops of
that capital, at most four posts, one per sector, and half its spare fighters
pooled and split across them. Stance follows the asset: capitals and claimed
worlds fight, ports toll. A lost capital loses only its own post; the rest of the
border stays, because a claim does not turn neutral the same tick the yards run
cold.

**Sectors 1-*fedSpaceEnd* are a safe zone: no deployed drones, by anyone, for any
reason.** (The brief said 1-10; the setting defaults to **9**, and it is the
game's own Federation border — so this follows the setting rather than restating
it. Changing the default to 10 is one line in `GameSettings.defaults()`, and it
also moves the generated FedSpace topology, which is why it is a decision rather
than a rename.)
Enforced in three places — the deploy handler refuses, the Sector Actions modal
states the rule in prose and offers no deploy control, and the NPC planner skips
the sector — and the capital is deliberately *not* a special case, because
`_assignOneHomeworld` already places capitals outside FedSpace so the rule costs
the design nothing. Recall is not gated: taking your own drones home is not
deploying them.

What is *still not* built: **the player meeting deployed drones.** NPC entries are
resolved in the tick, but a player warping into a screened sector faces no
prompt — no pay-or-fight choice, no retreat, no toll deduction. The decision
table exists (`SectorScreenEncounter.resolve` takes any entrant in principle,
though it is typed for NPCs today); the warp confirmation that would offer it
does not. **Sector denial for players remains undesigned** — see the open items
below — and until it lands, screens tax only NPC traffic.

The remaining gap is not a number. It is that **the entire defensive half of the
citadel spine is currently decorative** — defence level, shield and armour all rise
with the tier and nothing reads them. Invasion combat is what makes three of the
six grants real.

One implementation note worth carrying forward, because it is the same shape as the
sector-presence work and will recur the moment transwarp lands: the control that
sets these numbers lives behind a **modal**, and a modal is not part of the widget
subtree that opened it. It therefore cannot read the screen's state the way a panel
in the tree can — it takes a `Player Function()` getter and re-reads after every
request. A transwarp dialog will need the same, plus considerably more care about
what happens to a **build in progress** when the world changes sector.

### Still outstanding — and the one tuning question is now closed

There was one open item here: the homeworld infusion rate, and whether it should
scale with the homeworld's own population. **Both answered, and built**
(`RepopulationService.produceColonists`).

**Level, not population.** Population-scaling would have compounded against
itself — the infusion raises the population that sets the next infusion, so a
capital runs away exponentially over 2,880 ticks. Citadel level is bounded at six
entries and does not grow from colonists alone, so developing your capital is a
real reward with no feedback loop behind it. That was the more interesting of the
two options on the table and it is the one that survives contact with the
arithmetic; the Capital Citadel identity from decision 1 is still free to add a
*second*, multiplicative source if it wants one.

**Every 240 ticks, not per game day.** A game day is 2,880 ticks, which is **24
hours of actual play** — so "once per day, as TradeWars did" would mean most
pilots never see an infusion at all. 240 ticks is two hours of play, so a session
reliably contains one or two.

**The cap is a guard rail, not a balance lever.** `colonistMaxByType` runs from
2,000,000 (Terran) to 100,000 (Toxic), so filling a level-1 Terran capital takes
on the order of 120,000 ticks and the clamp will not bind in normal play. It binds
only to guarantee no `population > colonistMax` state exists for the colony card
to render as "400% of cap". Worth stating plainly because it is easy to write a
comment claiming that levelling "raises how much your capital can hold" and present
it as a benefit — it is true, and it is irrelevant at these magnitudes.

### One thing worth saying plainly

Nine of twelve questions are now answered and the shape is clear. The remaining
risk is not design — it is **sequencing**. Every item above writes to a world the tick
owns, and this project's documented failures are all interlocking state that
disagrees. Building eight interlocking systems at once would reproduce that at
eight times the scale, whatever order they were designed in.

The obvious reason for that caution — that each screen held a *different* copy of
the same world — **no longer holds**: storage shares one graph, so those systems
now write to the same objects rather than to copies that silently disagree. The
residual risk is the mirror image, and it is smaller but real: a shared mutable
world can be observed **mid-pass**. A citadel upgrade that completes partway
through a tick's production pass, read by a screen that repaints on the write
signal, can show a world whose colonies have produced but whose port has not yet
regenerated. None of the systems above needs atomicity across the whole universe
today; that is the thing to check when one does.

---

# Part IX — Code audit (2026-10-06)

This is the audit that corrected Parts I, IV and VII above. It is recorded here
rather than applied silently because **the corrections are the evidence** —
several of them are the exact defect this document's own Part VI was written to
prevent, which is worth seeing happen in its own subject matter.

Everything below was checked against the code, not inferred.

## IX.1 Part I was stale in four places

| § | Claimed | Actual |
|---|---|---|
| §1 | six tiers | **seven** — `Zenith` is in `levelTitles`, and `maxLevel` derives from its length |
| §2 | no 6→7 row | **120,000 / 180,000 / 120,000 / 70,000** |
| §3 | no 6→7 row | **220 ticks** (110 min) |
| §4 | no tier-7 row | shield 34,000 · armour 120,000 · storage 9.00× · cap 18.00× · dev 2.15× · defence **still 4** |

**The wrong half was first.** Part I is the section a reader is told to trust,
and the *later* section ("Decisions taken since") was the correct one. A document
that contradicts itself with the reliable half wrong sends the next reader to
re-derive the tier count from `planet.dart` — which is what this audit did.

Two smaller corrections in the same tables:

- §11.1 said `productionEfficiency` is "never displayed anywhere". It is displayed,
  as **World yield**.
- §11.2 said colonists have no natural growth. Capitals produce them in bulk.
- §8 said `level` ranges 1–6, and had no row for `garrisonDrones` at all.

## IX.2 Two live lies in the shipped Planet Guide

These are worse than a stale design document, because a player reads them.

1. **`planets_knowledge_base.dart:228`** states: *"Invasion — attacking and
   capturing a defended world — is not implemented yet."* It is implemented. The
   Attack button calls `InvasionService.plan`, commits it, transfers ownership
   on a breach, and applies a reputation charge.
2. **`citadelTierAbilities[2]` is flagged `implemented: false`**, so the guide
   prints `Combat Computer (not yet built)` — while the garrison and the sector
   presence are both shipped. The `implemented` flag is a hand-maintained boolean
   next to a table describing what exists.

**The general rule, and it is the one this document has now broken twice:** a
boolean that says whether a feature exists will drift from the code, because
nothing makes it agree. The fix is to **derive** it — `canGarrison` is already
derived from `level`, and the ability flag should read from the same shape of
truth rather than being typed by hand. A help screen is the artifact, so "it
still renders" is not "it is still true".

## IX.3 Stale claims elsewhere

| Where | Claimed | Actual |
|---|---|---|
| §IV.7 | "No garrison model… nothing consumes it in a combat calculation" | `activeGarrison` → `InvasionService.plan` → `DroneCombatService` |
| §VII.9 steps 1–2 | pending | **both complete** |
| §VII.5 | "every screen holds its own copy of the universe" | **closed** — storage shares one graph; `planet_screen.dart` lost ~400 lines of reconciliation |
| §VII.5 | transwarp needs "the private-copy persistence problem" resolved | that problem is gone; the sector cap and the four pathfinding consumers remain real |
| §10 | `citadelAbilities` is the only ability table | there is a **second, live** one (`citadelTierAbilities`), rendered by the guide |
| §11.5 | invasion is a stub | built |
| "honest state of tier 2" | garrison cannot fire | it does fire, against the player |

## IX.4 What is genuinely left, in the order it should be done

Steps 1–2 of Part VII.9 are done, so this is the remainder of that list with the
audit folded in.

| # | Item | Status | Cost |
|---|---|---|---|
| 0 | **Fix the two Planet Guide lies** (§IX.2) | not started | ~1 hour, each with a guard |
| 1 | **Legibility** — citadel level visible outside the planet screen | not started | **small.** `galaxy_map_painter.dart` draws a 4px circle per world with no level, no glyph, no badge. A Zenith is indistinguishable from an empty rock from orbit. |
| 2 | **Colonists as physical cargo** (`planets.md`) | not started | small–medium, and self-contained |
| 3 | **Port growth on unowned ports** (`planets.md`) | not started | small, pure balance |
| 4 | **NPC invasion** | not started | **the gate for everything military.** Mechanics are ~80% built; the policy is the whole design — and the policy is now *economic*, not territorial (Part X.4). |
| 4b | **NPC planet economy** — sell orders, revenue collection, track staffing | not started | **three small links, not one feature.** Without them a captured world produces nothing and sells nothing, so an NPC colony is worth less than the rock it replaced (Part X.7). **Must not precede 4.** |
| 5 | **NPC colonisation** (`planets.md` #2) | not started | depends on 4, **and on a workforce assigner that does not exist** (§11.7) |
| 6 | Restore the abilities that need nothing new | not started | needs 4 to be meaningful |
| 7 | Doctrine at 5 | not started | first real design item |
| 8 | Supply routes | not started | the large economic question |
| 9 | Transwarp | not started | last, per §VII.5 |

**On the order, and why item 1 is ahead of item 4.** Item 4 is the important one
— it is what makes the defensive half of the citadel spine real. But item 1 is
an afternoon, and doing it first means every subsequent item becomes *visible on
the map as it lands*, which is the argument Part VII.9 step 3 made and it is
still the right one.

---

# Part X — NPC invasion and colonisation

The trigger for both Combat Computer dials, and the top item on both documents'
remaining lists. Mechanics and policy are separated here deliberately, because
they have very different shapes: **the mechanics are largely built and the policy
does not exist at all.**

## X.1 What is already built

| Piece | State |
|---|---|
| `InvasionService.plan` | **pure, and parameterised on the attacker.** Takes any entrant's drones, odds, hull and shields. It has never once been tied to the player. |
| `WorldDefenseStats.forWorld` | reads a levelled citadel as a defender: defence level, shields, hull, firepower, special ability |
| `DroneCombatService` | wave attrition, symmetric permanent loss, sub-unit casualties carried |
| Player committer | `planet_screen.dart::_invadePlanet` — reads `activeGarrison`, charges the attacker **always** (a repelled raid still costs drones), and transfers ownership on a breach |
| Reputation | `_claimPlanet`'s charge already exists and is already correct — keyed on **creator vs owner**, so capturing first cannot launder it |
| Sector border | deployed drones, NPC posts at capital/ports/claimed worlds, and **NPC-versus-NPC encounters already resolving** in `_commitHop` |

**So the honest framing is the same one Part II.A made about ports, now
applied to the *attacker*:** invasion is a committer, not an engine. What is
missing is a goal, a motive, and a set of decisions about what an NPC does to a
world it takes.

## X.2 Two structural constraints, both favourable

**1. The tick may write a world and must never write a player.** This is the rule
that ate colonist recruits twice, and it is why trade jobs credit a *world* and
the screen moves money to the pilot. NPC invasion is the same shape: it captures
a `Planet`, which the tick owns. **No player is involved**, so nothing here
reopens that hazard.

**2. Ownership transfer already cascades into three shipped systems.** Capturing
a world is not one state change:

- `RepopulationService` gates ship production on homeworld control, so a
  captured capital's **yards go cold** — and recapture restores them, so it is
  reversible rather than terminal.
- `SectorScreenDeployment`'s capital post is withdrawn when the capital is lost
  (already built and guarded), so **that sector opens up** — the border visibly
  moves.
- `RepopulationService.produceColonists` stops, so the **colonist supply for that
  faction's whole empire stops**, because every purchase routes through
  `homeworldSectors`.

All three exist. An NPC capture is a single call and a large consequence, which
is a good ratio for a feature to have.

## X.3 The open design questions

**Q1 — Against whom?** Not "any enemy". Three candidate gates, and they are not
equivalent:

- *Hostility only* (`FactionHostility.areHostile`, the rule the AI and the chatter
  already share): predictable, but it makes every permanent enemy a permanent
  war and leaves the peaceable galaxy inert.
- *Opportunism* — take an **undefended** world (tier 1, `canGarrison` false)
  adjacent to territory you hold: gives tier 1 its teeth, which is the most
  interesting line in the source prose, and it is *self-limiting* because there
  are few undefended worlds.
- *Need* — a faction with no controlled capital takes one, which is the
  colonisation story and closes `planets.md` #2 in the same move.

**Recommendation: opportunity + need, not hostility alone.** A faction expands
into empty undefended worlds and, if it has lost its capital, takes one back.
Hostility can later be what lets it take a *defended* one. This avoids inventing
a war economy and it makes the tier-1 undefended rule do work.

**Q2 — Capture, plunder, or destroy?** `InvasionOutcome` has two members and is
explicitly undecided about this: `breached` means the garrison was stripped and
"whether it is captured or destroyed is not decided here". The committer decides,
and the player's committer always captures. For an NPC the answer should probably
be conditional, because it is the difference between a border and a wasteland:

- **Capture** if the faction can staff it — and staffing is `§11.7`, which does
  not exist yet.
- **Plunder** if it cannot: take the stores, leave it a ruin.
- **Destroy** only via the Atomic Detonator / gravity path, which are the only
  other ways into `Planet.destroy()` and should stay the *player's* tools.

**Q3 — What does "no loss state" cost us?** Part VII.3 answered this with
Integrity % and damage states rather than tier loss, and that answer stands
unchanged. It is worth restating that an NPC capture is *also* a loss state —
arguably the first one in the game — and it is the cheapest possible test of
whether Integrity composes, because it arrives from a system that already
transfers ownership.

**Q4 — Can an NPC hold what it takes?** This is `§11.7` and the real cost.
Track assignment exists in exactly two places, both player-side. **An
NPC-captured world is a colony with a population and nobody on any track**, so it
would be strictly worse than the unclaimed rock it was — a captured world that
produces nothing is not a conquest, it is a liability with a flag on it.

Three options, in ascending cost:

1. **Staff on capture**, once, from the faction's existing population — one
   function, no scheduling, and it makes a capture immediately legible on the
   colony card.
2. **Staff from capital production**, the same source `ColonistSupply` uses for
   the player, so an NPC empire grows the way a player one does.
3. **A workforce-rebalance service** in the tick, which is the general answer and
   also fixes an NPC colony that empties its tracks over time.

**Recommendation: option 1 now, option 3 later.** Option 1 is small and makes the
feature honest; option 3 is the one that would make NPCs *manage*, which is a
bigger ambition than this feature.

## X.4 The capture decision is an economic one, and the model already has the numbers

This section supersedes the "opportunism + need" motive proposed above, which was
wrong about *why*. A planet is not worth taking because it is undefended or
because you need a capital — it is worth taking because **a world is a
production asset**, and because of one specific output.

**Measured, fully staffed at each track's optimum, level 1:**

| Type | colonists | goods/day | goods at live port prices | drones/day |
|---|---|---|---|---|
| Ocean | 300,000 | 56,000 u | **~6.2M cr** | **3,733** |
| Lava | 100,000 | 50,100 u | ~2.1M cr | 1,002 |
| Mountain | 60,000 | 15,000 u | ~1.1M cr | 1,250 |
| Jungle | 90,000 | 13,500 u | ~1.3M cr | 1,125 |
| Terran | 45,000 | 8,295 u | ~0.7M cr | 829 |
| Desert | 60,000 | 10,240 u | ~0.45M cr | 682 |
| Barren | 40,000 | 6,866 u | ~0.33M cr | 381 |

Two consequences, and the second is the important one:

**1. The goods are a real fortune.** A single well-run Ocean world is worth
more per day than the *entire galaxy's* combined port treasury was measured at
(455M credits) — over a month of play. So the capture motive is simply "this is
money", and the galaxy cannot have many colonies without the economy breaking.
That is the absorption overshoot in `planets.md` arriving a second time, in a
new place, and it is a balance problem rather than a design one — but it must be
sized **before** NPCs are allowed to accumulate colonies freely.

**2. Drones have no liquid market, which is what actually makes them the
strategic output.** One drone costs **15,000 credits + 100 scrap metal + 5
scrap tech** at the emporium (`droneCostCredits` and friends) — and the
*no-selling-drones* decision holds, so that is the **only** way a drone becomes
credits. So the printed 3,733 drones/day on an Ocean world is **not** 56M
credits/day. It is:

- **a garrison**, which defeats one invasion;
- **an invasion force**, which takes other planets;
- **loadout capacity**, worth 15,000 cr each *only while the player can field
  them*, bounded by `maxDrones`.

Which means the drone output is a **military budget**, and the user's point lands
exactly: **planets are the cheapest drones in the game**, because production is
free and the emporium is not. An NPC that captures a world does not get richer
immediately; it gets *more drones per day*, forever, and drones are the only
thing that takes planets.

**So the capture rule is a rate, not a threshold:** take worlds for *drone
production per day*, which is
`sum(outputPerDayFor(track)) / classSpec.colonistsPerDrone`. Every input is
already on the model and none of it needs new state.

## X.5 The garrison is a drone sink, so "how many drones do I leave" is already answered

**The garrison is carved out of `storedDrones`, and `availableDrones` is
`storedDrones - activeGarrison`.** So drones you garrison are drones you cannot
load onto a ship. That is the answer to the user's question 1, and it is not a
design decision — it is already the arithmetic on screen:

- **Defence** is a claim on the same resource as **offence**, not a free upgrade.
- A garrisoned world is a world you cannot raid with, and the emporium cannot
  replace those drones quickly.
- **Larger garrison = better defence but fewer drones in the hold**, which is
  precisely the trade-off in the user's point 4.

**The one thing missing is a cost to *changing* the answer.** `assignGarrison` is
instant and free, so an NPC facing an incoming invasion can re-strip its garrison
the moment it sees the attacker. Whatever drives NPC garrisons must **commit**,
or the garrison is not a decision. The trade-off above is only real if the
allocation is sticky for a window — which is exactly the kind of field this
project has paid for getting wrong once already (`productionRemainder`, the
gateway keep, the escrow slice). Persisted, defaulted, and tested across a
reload.

## X.6 "Drain it and destroy it" — the model says yes, and says why

This is the user's point 2, and it turns out to be **nearly free**, because of
two things already true:

- **`Planet.destroy()` exists and is correct**: it zeroes population, stores,
  orders, incidents, order history, build timers, zeroes the garrison, and the
  caller removes the world from `sector.planets` (with `destroy()` called
  *first*, so a detached copy cannot keep producing into a world that no longer
  exists). Everything in §IV.4 is already true.
- **Capture leaves the faucet running.** A breach strips the garrison and
  transfers ownership, and production is untouched — the world's three tracks are
  still staffed by colonists the invader did not remove. So **capturing is not
  denial**: the new owner keeps the output and starts collecting it.

Which means the AI's choice is exactly the user's:

- **Capture and grow** when the world's output justifies the garrison — which
  is the whole population of worlds worth taking, since output scales with
  colonists and colonists are what a grown colony has.
- **Drain and destroy** when it does not. An undefended level-1 world with **no
  colonists on any track** produces literally nothing — that is the fixture the
  whole "unstaffed colony produces zero" property implies — so taking it gains
  nothing and garrisoning it costs drones. **Plunder the stores, then destroy.**
- This is not a special case to code; it is the same arithmetic as X.4 with the
  population term left in.

**The obvious third option, and it is the spite case (the user's point 3).**
Destroying a developed world purely to deny it. The player already has exactly
this item — the Atomic Detonator — and it is already priced:
`ReputationActions.destroyWorld = -128`, a quarter of the way to the mid ranks,
charged against **`creatorFaction ?? owner`**, which is deliberately not
launderable by capturing the world first. **If NPCs may destroy freely, that
price is the only thing standing between them and a griefing vector against the
player**, so it needs an answer (see X.7).

## X.7 What the NPC economic loop needs, and it is three links, not one

The user's framing — *take a world, grow it, sell what it makes* — is **not
implemented for NPCs, and the gap is wider than "add a goal"**. Checked:

| Link | State |
|---|---|
| NPC places a sell order | **Missing.** `PlanetTradeService.createOrder` has exactly **one caller in `lib/`**: `planet_screen.dart`. No NPC ever sells anything a world produced. |
| NPC collects the revenue | **Missing, and asymmetric.** `Planet.accumulatedRevenue` is read and zeroed only by `planet_screen.dart`. Ports have an NPC collector (`npc_goal_executor.dart` collects `port.accumulatedRevenue`); **planets have none**. |
| NPC staffs the tracks | **Missing.** `§11.7`. Track counts are written by the player screen or the generator's homeworld setup, nowhere else. |

**So an NPC-captured world is a colony with a population, nobody on any track, no
sell orders, and nobody to collect the money** — it produces zero and is worth
less than the rock it replaced. Three small links, and they are the actual
difference between "NPCs take planets" and "NPCs benefit from taking planets".

The port precedent is the pattern for each: an NPC revenue collector already
exists at `npc_goal_executor.dart:462`, so the planet one is a sibling of a
working system rather than a new idea.

## X.8 Two open questions this framing raises

**Does an NPC selling planet goods need the full `TradeJob` machinery?** Selling
at live port prices is the shipped, correct answer (one price per commodity, no
invented tables), so reusing `PlanetTradeService` is right — but an NPC does not
need *freight cover* priced per order, or an *incident ledger* to read. The
cheapest honest shape is a **shared planner with a different committer**: NPC
sales place a single-share order, the tick advances it, and the revenue lands on
the world as it already does for the player. Which means the same "what the
player promises" discipline applies: the NPC must not get a *better* deal than the
player for the same route.

**Is destroying the player's colony something NPCs ever do?** This is the honest
edge of the design, and it should be decided before it is built rather than
discovered in play:

- **Against another faction's NPC colony** — cheap, safe, and it makes the galaxy
  feel contested. No player consequence needed.
- **Against a player's world** — the griefing vector. It needs either a
  reputation charge that lands somewhere (which means NPCs need a standing or
  notoriety-for-*reputation* axis — `NpcShip.notoriety` is explicitly the
  *other* stat, the AI's threat scalar, and must not be overloaded) or a
  structural limit (they only ever raid what they can profitably hold, which
  excludes spite by construction).

**Recommendation: gate destruction on profitability, and leave spite to the
player.** A profit rule gives drain-and-destroy as the *low-value* branch and
spite as nothing at all, without inventing an NPC reputation system this feature
does not otherwise need. If spite is wanted later it should arrive as its own
decision with its own cost, not as a side effect of an invasion rule.

**Q5 — Does a player ever lose a world?** Nothing invades a player, and the
brief's open item — sector denial, i.e. a *passage* mechanic rather than a combat
one — is genuinely undesigned. **Recommendation: ship NPC→NPC first.** It is the
entire feature as described, it needs no answer to "what does a player do when
attacked", and it leaves the player-facing half for when that question has a
design rather than a guess.

---

# Part XI — NPC colonisation, built (2026-10-06)

Three of the four links in `Part X.7` now exist, driven from the tick. **The
fourth — NPC capture itself — is deliberately not built, and §XI.5 says why it
cannot be yet.**

## XI.1 What shipped

| Link | Where | What it does |
|---|---|---|
| **Stewardship policy** | `lib/services/npc_ai/planet_colony_ai.dart` | Which worlds an NPC tends, the workforce to put on them, the colony cap, and the seeding figure |
| **Conquest valuation** | `lib/services/npc_ai/planet_invasion_ai.dart` | `droneRatePerDay` (the valuation), `isWorthTaking`, `canBeat`, `findTarget`, `hasTarget` |
| **The tick pass** | `lib/services/npc_colony_service.dart` | One pass that staffs, sells and banks — run from `GameTickService` as `tick_npc_colonies` |
| **Garrison commitment** | `Planet.commitGarrison` + `garrisonLockedUntil` | The garrison is a posting, not a dial |

Both new AI files are **pure** — no clock, no storage, no RNG — so the decisions
are testable without the tick. `NpcColonyService` is deliberately deterministic
(§XI.4).

### Two new model fields, both persisted

| Field | On | Why it is on the model |
|---|---|---|
| `colonySellTimer` | `Planet` | A sell cadence the save does not carry is a colony that exports once per restart. `productionRemainder`'s lesson, and the guard for it **decodes the stored JSON** rather than calling `loadUniverse()` — which now hands back the live graph and would prove nothing |
| `garrisonLockedUntil` | `Planet` | A lock that resets on reload is worse than no lock: the one case the lock exists for is quitting mid-invasion |

## XI.2 The garrison commitment

`assignGarrison` was instant and free, so a pilot facing an invasion could
re-strip the garrison the moment it saw the attacker, hold nothing, and lose
nothing. `commitGarrison(count, tick)` now sets the garrison and locks it for
`Planet.garrisonCommitTicks` (120 ticks, one hour of play at 30s/tick).

**Why a cooldown and not a credit cost.** A cost needs an NPC economy to price
against and makes the garrison a *purchase* rather than a posting. A cooldown
needs no economy and makes the garrison legible on the colony card as "you can
change this in 40s" — which is the information a player needs to decide at all.

**`assignGarrison` deliberately remains**, for the cases where a lock is wrong: a
breach stripping a garrison it has already lost, `destroy()` zeroing a world, and
a legacy save with no stamp. **A garrison taken by force is not a posting you
chose**, so it does not start a commitment clock. That distinction is the entire
reason there are two methods rather than a flag.

## XI.3 Two defects this work found, both in shipped code

**1. The tick reached into the player's own colony.** `NpcColonyService` seeded
"empty" colonies, and its first definition of empty also accepted *"has people,
but nobody on a track"* — which is exactly what a world looks like **mid-colonist-
recruitment**, and what a player's own freshly claimed world looks like.
`colonist_transit_tick_test.dart` recruited 1,000 colonists, ran a real tick, and
found **630,010** on disk.

Two independent guards now, and the reason there are two is the point:

- **`isUnstaffedColony` requires `population <= 0`.** An AI must not act on an
  ambiguous case.
- **The tick passes `excludedFaction`** — the player's faction — exactly as
  `PlanetProductionService.process` already does for reputation. **The tick
  cannot pass a player, so it passes the player's *faction* and everything keyed
  to a principal is scoped by it.**

**A rule whose guard is optional is not a guard**, and that is the
"a rule with no caller is not a rule" shape pointed the other way: the first
guard was opt-in, the caller that omitted it got destructive behaviour with no
error, and only an unrelated test noticed.

**2. The world's guns fired once for the whole invasion.** `InvasionService.plan`
applied `world.firepower` a *single* time, before the garrison fight, so a
world's entire defensive half was one number regardless of how long the invasion
ran. **Measured: a level-7 Zenith (34,000 shields, 120,000 armour) was breached by
6,000 drones — the same cost as a defenseless level-1 rock.** `levelShield` rises
34,000-fold from tier 1 to tier 7 and changed nothing.

It now fires **once per garrison wave**, which is what a battery does, and is
derived from the waves the engine already produced so the firepower and the
garrison's attrition stay in step by construction. `garrisonFought` is derived
from *which volley* killed the attacker, so a world that wins outright still
"commits nothing" — the property `invasion_service_test.dart` pins.

## XI.4 Selling, and the rule it follows

NPC colonies sell through the **same shipped planner** as the player:
`PlanetTradeService.createOrder`, same live port prices, same reservation
accounting, same `plan()`. The differences are about *who* is selling, not what
it pays:

- **No freight cover**, and the premium is *reported* rather than silently
  dropped. The indemnity is a tally `GameShell` drains by player id; an NPC order
  uses a faction-scoped id, so cover would bank money under a key nothing drains.
  The guard pins the **premium**, not the pot — asserting the pot alone could not
  fail, because indemnity only accrues on a *failed* run and the fixture's run
  succeeds.
- **A reserve of 60 ticks of the world's own output**, so this service cannot
  *cause* the supply warning it would be blamed for. Expressed in ticks rather
  than units for the reason every other derived figure in this model is.
- **Harsh types keep the organics they were shipped.** A gap is not a rate: Lava
  produces no organics, so a reserve computed as a multiple of its own output
  would be zero and it would sell the food it depends on.
- **One commodity, one order, one sale per faction per pass.** The shipped planner
  already splits an order across ports, so splitting here too would be two
  systems doing one job — and the per-commodity loop would let one colony drain
  four ports' demand in a single pass.
- **Deterministic.** No RNG anywhere in the service: the planner picks
  nearest-first, the surplus rule picks the largest, the reserve is arithmetic.
  A coin flip would buy nothing and make "why did that colony sell ore this pass"
  unanswerable.

**Nothing writes a player.** Money accrues on the *world* and is banked there.
A faction's treasury is not a ship's treasury — `NpcShip.credits` is per-pilot and
a faction has many pilots — so paying one from a shared pot needs an account that
does not exist. Ports solved the identical problem with
`npc_goal_executor.dart:462`, and this is its sibling.

## XI.5 Why NPC capture is *not* built yet — the blocker

**The conquest valuation, target selection and dry run are all built and
tested** (`PlanetInvasionAi`). What is missing is the goal that uses them, and it
is blocked on a real defect:

> **Nothing in an invasion spends a world's shield pool or armour.**
> `InvasionService.plan` *reads* `world.shields` and `world.hull` and never writes
> them. So the world's structural durability is a displayed number, and
> **`canBeat` cannot distinguish a defended world from an undefended one** —
> every world above tier 1 costs the same to take.
>
> Shipping NPC capture on top of that would have every faction in the galaxy
> strip player Citadels for 6,000 drones, which is the opposite of making the
> citadel spine real.

**The fix needs a number that has no source.** The source tables price a world's
*output* in ore ("1 ore per 1 damage") but say nothing about what a drone does to
a citadel's structure. So this is a design decision, not a defect this codebase
can close by itself. Three candidates, none chosen:

| Option | Shape | Cost / risk |
|---|---|---|
| **A. Surviving drones chew the structure** | After a breach the invader's remaining drones assault shields then armour at some rate | One constant. Makes garrison size and fleet size matter. Needs the rate chosen |
| **B. Shields scale the garrison** | A world's shield pool multiplies the garrison wave it commits | Smallest change, and it makes `levelShield` matter. But armour stays decorative |
| **C. Port siege rate, reused** | `PortCombatService` already prices structural damage as `attackerFirepower` per round; a world takes the same rate | No new number at all, and the two spines stay one spine. Needs drones mapped to weapons, which they are not |

**Recommendation: C, then B.** C invents nothing and is the only option where the
citadel and the port are honestly the same system — which is the claim
`WorldDefenseStats`' own doc comment already makes. B is the fallback if C's
drone-to-weapon mapping turns out to be a stretch.

The moment either lands, the goal is: a new `NpcGoalType`, a `_createInvadeWorld`
alongside `_createRaidPortGoal`, and an executor that commits the plan and
transfers ownership. The valuation, the gate and the dry run are already written
and guarded.

## XI.6 What this changes about the economy, and it is not small

With staffing and selling live, **every NPC colony is now a real faucet**, and
the measurements in §X.4 apply:

- One fully-staffed level-1 **Ocean** world turns out **~6.2M credits/day** of
  goods — more than the *entire galaxy's* combined port treasury (455M, measured)
  in a single day.
- `maxColoniesPerFaction = 4` bounds how fast a faction compounds, and
  `seedFractionOfMax = 0.15` bounds how big any one colony starts. Both are
  blunt and legible on purpose.
- **But a cap on holdings is not a cap on throughput.** Four mature colonies
  exporting every 240 ticks is 24.8M credits/day per faction, and the galaxy's
  measured absorption is ~22.97M units/day of *goods* across 260 ports. **NPC
  colonies will out-produce the market.**

That is the absorption overshoot from `planets.md` arriving in a new place, and
it is a balance task, not a bug: the sink (port demand, `port_growth_on_unowned`
in §Part IX step 3) has to be sized before NPC colonisation is switched on in a
galaxy the player will meet. **The defaults here are deliberately conservative and
are expected to be tuned down, not up.**
