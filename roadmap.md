# Tradewars 2050 Roadmap

> Living roadmap for Tradewars 2050. This document consolidates `README.md`, `AGENTS.md`, `planets.md`, and active design goals into one trackable plan.

**Last updated:** 2026-12-24  
**Last reviewed against codebase:** 2026-12-24 (`cosmic-trader` repo; status notes below reflect code present, not full playtest sign-off)  
**Status:** Active development — core loop playable, many systems in place, major depth systems planned.

---

## How to Use This Document

- **Update this file as work lands.** When a feature ships, move/mark it `[x]` and add a short note if needed.
- **Keep tasks small.** Prefer checkboxes that can be completed in one focused session/PR.
- **Tag the source** so we remember why a feature exists:
  - **[TW]** — Classic TradeWars 2002 core gameplay.
  - **[SWATH]** — SWATH/helper-style quality-of-life, automation, intel, or mapping feature (built clean-room in-game, not copied).
  - **[2050]** — Tradewars 2050 original/modern design.
- **Status legend:**
  - `[x]` Done / shipped in current codebase
  - `[~]` Partial / scaffolded / needs completion
  - `[ ]` Planned
  - `[!]` Blocked / needs design decision
  - `[?]` Dream / experimental / evaluate feasibility

When adding a new feature, include: **goal**, **player value**, **dependencies**, **acceptance criteria**, and **source tag**.

---

## Vision

Build a standalone TradeWars-inspired space game that captures the classic exploration/trade/combat loop, while baking in the best parts of helper tools (mapping, intel, automation, route planning) as first-class in-game systems. The game should reward exploration, planning, empire-building, and smart risk-taking — not just grinding.

### Design Pillars

- **Exploration first.** The universe should feel unknown, dangerous, and worth mapping. **[TW][SWATH][2050]**
- **Player agency through information.** Scanning, bookmarks, intel, and route planning should make players feel clever. **[SWATH][2050]**
- **Meaningful economy.** Trading, production, ownership, and logistics should create real strategic choices. **[TW][2050]**
- **Danger with personality.** NPCs, factions, hazards, and events should react, communicate, and create stories. **[TW][2050]**
- **Power progression.** Ships, skills, planets, citadels, and faction standing should make growth visible and earned. **[TW][2050]**
- **Clean-room implementation.** SWATH is inspiration for UX/capabilities, not source to copy. No decompiled/proprietary code/assets. **[2050]**

---

## Feature Origin Map (TW2002 vs SWATH vs 2050)

This table clarifies where ideas come from so we don't lose track.

| Area | Classic TradeWars 2002 [TW] | SWATH / Helper Tools [SWATH] | Tradewars 2050 Direction [2050] |
|---|---|---|---|
| Navigation | Sectors, warps, turns, FedSpace, ports, planets, hazards | Fast warp tools, mapped routes, visual map, sector finders | Interactive galaxy/tactical maps, long-range warp, future energy/route tools |
| Exploration intel | Computer/CIM info, sector displays, discovered universe knowledge | Zero-turn mapping, sector DB, port/bubble finders, notes/bookmarks | Sector knowledge, bookmarks, notes, stale intel, auto-explore logs |
| Trading | Buy/sell commodities at ports, pair trading, port classes | Pair-trade/SSM/SST helpers, profit calculators, route automation | Data-driven commodities, guaranteed spreads, player route planner, auto-trade with guardrails |
| Combat | Ship combat, mines/fighters, port attacks, planet attacks | Combat macros/scripts, targeting assistance | Turn-based combat screens, port combat, future planet/fleet combat, tactical choices |
| Planets/citadels | Genesis, colonists, production, Citadel levels, planetary defenses | Planet management helpers/macros | Planet system redesign, citadel progression, colonization, production chains, NPC homeworlds |
| Stealth | Cloaking devices (cloak limits actions) | Cloak-aware scripts/macros | Cloak mode with explicit action restrictions and counterplay |
| Ships/equipment | Ship classes, holds, fighters, shields, hardware | Loadout helpers/scripts | Equipment catalog, shipyard, builds/loadouts, modules, progression |
| NPCs/factions | Alien/NPC threats, faction-like dynamics in some TW ecosystems | Scripted opponents/automation | Personality-driven NPC AI, faction standings, diplomacy, NPC chat/mail/quests |
| Communication | Subspace/mail/chat in BBS/TW ecosystems | Chat windows, message automation | In-game comms, NPC mail/chat, quests, optional local AI dialogue/voice experiments |
| Automation | Limited in base game; scripts external | Major SWATH value: macros, scripts, triggers, auto actions | In-game macro/automation with safety limits, audit log, opt-in automation |

---

## Current State Snapshot

### Implemented / Solid Foundation [x]

- [x] **Core loop** — Login/register, universe generation, warp navigation, trading, banking, ship status. **[TW]**
- [x] **Procedural universe** — 8-phase generation, FedSpace, warps, ports, planets, NPCs, anomalies, aliens. **[TW][2050]**
- [x] **Data-driven economy** — Commodity registry, dynamic port type strings, non-overlapping buy/sell spread. **[TW][2050]**
- [x] **Galaxy + tactical maps** — Interactive galaxy map, tactical sector map, NPC dots, search, move-to-sector. **[TW][SWATH][2050]**
- [x] **NPC AI foundation** — 12 personality archetypes (4 factions × 3), goal state machine, BFS pathfinding, trade/eval, banking, patrol, raid, distress, death cries. **[2050]**
- [x] **Combat foundation** — Player-vs-NPC, NPC-vs-NPC, player-vs-port combat; shields/hull/loot/flee. **[TW][2050]**
- [x] **Port systems** — Ownership, haggling, defense levels, management screen, mini-games, hardware emporium. **[TW][2050]**
- [x] **Intel/comms scaffolding** — Action log, communications panel, sector knowledge model, exploration storage, port report, faction rankings. **[SWATH][2050]**
- [x] **Energy-based action economy** — Ship energy/maxEnergy, refuel, solar array recharge, engine-aware warp/scan costs; legacy `turns` saves migrated. **[2050]**
- [x] **Explore autopilot and trade automation** — Explore console with policies, guardrails, plan preview, auto-refuel, Stop/Retreat/Relocate and run report; trade-while-exploring; two-port route planner/executor with guardrails, speed control, Trade Run Report, and Trade Finder route saving; shared `AutoTradeService`/`TradeRouteService` maths. **[SWATH][2050]**
- [x] **Settings/audio/video/font/dev tools** — Theme presets, audio, video, font settings, profiler/resource overlay. **[2050]**

### Partial / Scaffolded [~]

- [~] **Sector knowledge / bookmarks / notes** — Models/storage exist; UI/workflows incomplete. **[SWATH][2050]**
- [~] **Port management** — Screen exists; full upgrade/pricing/revenue balance and ownership depth pending. **[TW][2050]**
- [~] **Hardware purchasing/equipment flow** — All 7 emporium tabs transact (credits + scrap), install/replace/refund flows exist; deeper slot validation, damage persistence, module effects, ammo/consumables, and shipyard/loadouts still pending. **[TW][2050]**
- [~] **Communications** — Panel exists; real chat/mail/quest systems not fully implemented. **[TW][2050]**
- [~] **Planet system** — Planet model/screen, colonization, production, citadel leveling, timed construction, player/NPC invasion and citadel repair are present; player colony automation, a dedicated battle screen, and some design phases remain. **[TW][2050]**
- [~] **Faction standing** — Model exists; reputation changes/UI/consequences incomplete. **[TW][2050]**
- [~] **Testing/quality** — Good unit/widget coverage exists (1,783 tests across 163 test files), including shell-level autopilot, trade-route executor and planet-invasion coverage, and CI runs format, analyze and test (`tool/check.sh`), but coverage is uneven across UI/simulation systems. **[2050]**

---

## Roadmap Phases

## Phase 0 — Roadmap, Tracking, and Technical Hygiene

**Goal:** Make development predictable and reduce regressions while adding big systems.

- [x] Create consolidated `roadmap.md`. **[2050]**
- [ ] Add a lightweight "Current Sprint / Next Up" section at top of this file during active development. **[2050]**
- [ ] Create issue labels/conventions: `phase:*`, `system:*`, `tw`, `swath`, `2050`, `bug`, `balance`, `tech-debt`. **[2050]**
- [ ] Add a simple changelog (`CHANGELOG.md`) or "Shipped" section update process. **[2050]**
- [x] Add CI checks: `flutter analyze`, `dart format --set-exit-if-changed`, `flutter test`. **[2050]** `.github/workflows/ci.yml` runs `tool/check.sh`; `flutter analyze --no-fatal-infos` allows only the SDK deprecation infos while still failing errors and warnings.
- [ ] Establish minimum test targets for new systems (model/unit tests + one widget/smoke test). **[2050]**
- [ ] Track technical debt items as checkboxes, not mental notes. **[2050]**

### Technical Debt Backlog

- [ ] Remove or repurpose unused `lib/core/theme.dart` (`TWTheme`). **[2050]**
- [~] Extract repeated UI patterns into shared widgets/components (cards, stat bars, pills, section headers). **[2050]** Shared widget library exists (`PanelCard`, `StatBar`, `HudPill`, `DataTableShell`); adoption is ongoing across remaining screens.
- [~] Reconcile README/AGENTS/roadmap drift (port management status, feature counts, etc.). **[2050]** 2026-12-24 update refreshed the automation, trading, fog-of-war and test-count sections; a full sweep of remaining sections is still worthwhile.
- [ ] Add save migration/versioning strategy for JSON models (`schemaVersion`, migration helpers). **[2050]**
- [ ] Audit persistence boundaries (when to save player/universe/npcs/settings; avoid stale overwrites). **[2050]**
- [ ] Add deterministic test fixtures for universe generation/combat/trade. **[2050]**
- [ ] Review performance hotspots (galaxy map, tick service, large universe sizes). **[2050]**

### Recent Work (2026-12-24)

- [x] **Planet invasion and living-universe planet work** — `InvasionService` now spends the citadel's shield and armour pools (shields first, then armour; `structureDamagePerDrone = 10`), always fires at least one opening volley from a garrisonless citadel, and distinguishes `repelled`, `structureHeld` and `breached`. `PlanetScreen._invadePlanet` previews and confirms, commits both sides' losses, transfers ownership on breach, and reports citadel damage; unclaimed worlds offer Claim rather than a pointless Attack. The new `PlanetInvasionPreviewDialog` explains stored-vs-garrison drones and the `PlanetInvasionResultDialog` animates drones, garrison, shields, armour and waves; `PlanetDefenseCard` warns about ungarrisoned drones, offers `Garrison all`, and provides a credit-priced citadel repair. NPCs got an `invadePlanet` goal driven by `PlanetInvasionAi`, seeded ship drones and a `NpcFleetService` that loads faction-world drones onto co-located ships, plus `NpcExpansionService` to claim unclaimed worlds on a cadence (claimed worlds then enter `NpcColonyService`). Tests cover structure damage, player commit/capture, NPC conquest and refusal, fleet loading, expansion and the animated preview/result dialogs. **[TW][2050]**
- [x] **Explore autopilot (Phase 1.4) completed** — dedicated Explore tab and console; policies (Coverage/Safest/Profit/Avoid hazards); guardrails (energy reserve, hull/shield floors, hostile stop, cargo, credits target, step quota, typed/Danger/homeworld avoid list); simulated plan preview; auto-refuel at charted Hardware Emporiums with service-refusal check; Stop/Retreat/Relocate engagement handling (including starting in a hostile sector and missing-fallback messages); run report; in-run trading fallback when the frontier is exhausted. The run lives in `GameShell` so switching tabs does not stop it, and the Sector screen carries a red Stop Auto-Explore while running. **[SWATH][2050]**
- [x] **Fog of war toggle** — persisted `GameSettings.fogOfWar` (default true) driving the Galaxy Map and its detail panels, with a switch on the Explore console. It is display-only and never rewrites the pilot log; other knowledge-gated surfaces keep their own rules. **[2050]**
- [x] **Trade route planner and executor (Phase 1.5)** — `TradeRouteService.legs`/`preview` quote per-port standing, nullable stock (`null` unknown / `0` sold out), risk level and intel warnings; `TradeRouteService.guardrail` is the pure between-cycle stop rule (hull, shield, hostile, runtime, live-price min profit); `TradeRouteWidget` renders the preview and guardrail controls; the executor shares `AutoTradeService`, honours `TradeSpeed` pacing, and ends with a per-cycle Trade Run Report. The Trade Finder can save a pair as a saved route. **[SWATH][2050]**
- [x] **One trade rule for automation** — `AutoTradeService` is used by both the trade-route executor and the explore autopilot: `commodities` filter and `holdsCap` on both `plan` and `apply`; exact line-cost rounding via the shared affordability helper; per-port standing via `Player.standingAt`; owner-fee parity (owner exempt, fees on buys and sells) shared with `PortTradeView`; sell-side port-purse clamp; service refusal at `Port.hostileServiceThreshold` in `plan`, `apply` and `_autoRefuel`. `_tradeAtPort` and `_clearCargoForRoute` no longer carry private trade loops. **[2050]**
- [x] **Trade Finder / intel fixes** — `PortPairFinderService` accepts an optional `Player` and prices each live/no-snapshot quote per port with `player.standingAt(port)`; stored intel prices captured at neutral standing are re-priced with current standing; `visitedNoSnapshot` quotes live stock with `stockKnown: true`; `TradeLeg` uses `null` for unknown stock and `0` for known empty. **[SWATH][2050]**
- [x] **Shell test coverage and seams** — `pumpExploreShell` helper, `SettingsStorage.forTesting`/`instanceForTest`, and shell tests for auto-refuel (success, no-credits, service refusal), hostile stop at target/start, Retreat/Relocate/no-fallback/no-previous-sector, guardrail stop, mid-run min-profit guardrail, Trade Run Report P&L/cycles, executor trade path, pre-run cargo handling and fog settings round-trip. **[2050]**
- [x] **Lint/format cleanup** — cleared all non-deprecation `flutter analyze` infos in the touched code (including the `return`-in-`finally` in the explore run) and formatted touched files. **[2050]**
- [x] **Trade consistency pass** — manual `PortTradeView` refusal card and disabled trade controls when `Port.deniesServiceTo`; `SectorIntelSummary` re-prices stored intel with current standing to match the Trade Finder; planet guide help text corrected for the shipped player invasion system; CI workflow and `tool/check.sh` added. **[2050]**

### Recent Fixes / Polish (2026-12-03)

- [x] Fix Computer -> Ports Guide back navigation popping game shell (`onBack` callback; standalone still pops). **[2050]**
- [x] Fix SectorView tablet layout crash on small/unbounded height (`RenderFlex non-zero flex but incoming height constraints are unbounded`) by using fixed-height panels in tablet layout. **[2050]**
- [x] Port Pair Finder clarity: explicit `Sector #ID: Port Name` labels; display cap reported as `Showing X of Y pairs`. **[SWATH][2050]**
- [x] Port Pair Finder + Trade Route MVP ported into `cosmic-trader` (energy-based execution, shared universe cache, pre-flight energy warning, explicit mid-route insufficient-energy reason, cargo forfeiture acknowledgment). **[SWATH][2050]**

---

## Phase 1 — Exploration, Intel, and SWATH-Style Helper Tools

**Goal:** Make exploration rewarding and give players powerful in-game intel/automation tools.  
**Primary source:** **[SWATH]**, adapted clean-room into **[2050]**.

### 1.1 Sector Knowledge & Bookmarks

- [x] Persist visited sectors per player (`PlayerExplorationStorage`) — now a per-player knowledge store (schema v3), surfaced in Galaxy Map, Sector View, Port Report and Navigation Computer. **[SWATH][2050]**
- [x] `SectorKnowledge` model exists — final fields (discovery/visit/scan stamps, tags, notes, intel snapshot) and total JSON migration from the legacy exploration formats. **[SWATH][2050]**
- [x] Mark sectors as **discovered / visited / scanned / stale** with timestamps. **[SWATH]**
- [x] Bookmark/favorite sectors from Sector View, Galaxy Map, and Port Report. **[SWATH]**
- [x] Add sector notes/tags (e.g., "good pair", "danger", "home", "mission target"). **[SWATH]**
- [x] Add mission/quest markers on galaxy/tactical map. **[SWATH][2050]**
- [x] Add "last seen" intel (port prices, defenses, owner, NPC presence, hazard). **[SWATH]**
- [x] Add intel freshness indicator (fresh/recent/stale/unknown). **[SWATH][2050]**
- [x] Add filters on Galaxy Map: bookmarked, unexplored, ports, hazards, owned ports, quest targets. **[SWATH]**

**Acceptance criteria:** Player can explore, mark sectors, leave notes, and later find those sectors quickly without external tools.

### 1.2 Navigation Computer / Intel Hub

- [x] Create/expand a **Navigation Computer** tool in Computer screen. **[SWATH][2050]**
- [x] Show discovered vs total sectors, explored %, and recent discoveries. **[SWATH]**
- [x] Sector search by ID, name, notes, tags, port type, owner, hazard. **[SWATH]**
- [x] "Nearest known..." queries: port, hardware emporium, unvisited sector, owned port, safe sector. **[SWATH]**
- [x] Path preview before warping (turn/energy cost, known hazards, hostile intel). **[SWATH][2050]**
- [x] Route history / recent jumps log. **[SWATH]**

### 1.3 Port/Trade Finders

- [x] Port pair finder (best known buy/sell pair by commodity, profit/unit, profit/turn). **[SWATH]**
  - [x] Computer tool: 2-way/1-way pair detection, hops apart/from current, per-leg buy/sell/profit, round-trip estimates, cargo-aware profit.
  - [x] Filters/sort: min hops, 2-way only, sort by round-trip/hops/profit-per-hop.
  - [x] Display clarity: explicit `Sector #ID: Port Name` labels; shows `Showing X of Y pairs` (display capped at 50).
  - [x] Known-intel-only toggle (currently uses loaded universe data).
  - [x] Stock depletion awareness in estimates (supply/demand limits).
  - [x] Tap actions: bookmark, navigate/set destination, show path, open port report.
- [x] Bubble/dead-end finder (1-way traps, low-connectivity clusters, profitable bubbles). **[SWATH]** Its own Computer page, earned by exploration: a bubble is charted only once you have visited its gate or a sector inside it, and the card names the gate and the chain of sectors behind it.
- [x] Port filter improvements: by commodity, buy/sell, defense level, owner, distance, freshness. **[SWATH]**
- [x] "Best trade from here" panel using known intel + cargo/credits constraints. **[SWATH][2050]**
- [x] Distinguish **known intel** vs **live/current sector data** clearly in UI. **[2050]**

### 1.4 Auto-Explore / ZTM-Like Exploration

- [x] Define exploration automation as in-game "Autopilot" with strict guardrails. **[SWATH][2050]**
- [x] Auto-explore mode: visit unknown adjacent sectors, record intel, stop on rules. **[SWATH]**
- [x] Stop conditions: low energy, low hull/shields, hostile detected, cargo full, credits threshold, manual cancel. **[SWATH][2050]** With an auto-refuel break-off to a charted hardware emporium, and a Stop/Retreat/Relocate response when engaged.
- [x] Exploration policies: safest, fastest map coverage, profit-aware, avoid hazards. **[2050]**
- [x] Auto-explore summary report: sectors scanned, ports found, hazards found, profit, damage. **[SWATH]**
- [x] Visual path/queue preview before starting automation. **[2050]**
- [x] Add "fog of war" option: unexplored sectors hidden/unknown until visited/scanned. **[2050]**
  - [x] Galaxy map tracks visited sectors and shows an unknown-sector detail panel for unvisited sectors.
  - [x] Add a user-facing fog-of-war toggle/setting and apply consistently across galaxy/tactical views. The toggle lives on the Explore console and persists in settings. It is a **display option for the Galaxy Map and its detail panels only**: it never rewrites the pilot log. Knowledge-gated surfaces elsewhere (Navigation Computer, Port Report, Trade Finder, Bubble Finder) already read the pilot log and keep their own fog rules, so turning the map fog off does not reveal intel to them. The tactical view is a one-sector local display of adjacency, which is public knowledge either way.

### 1.5 Auto-Trade & Trade-While-Exploring

- [~] Trade route planner: select A/B ports, commodity, max cargo, expected profit. **[SWATH]**
  - [x] Port UI `TRADE ROUTE` section (between Trade/Extras): lookup destination by sector #, commodity selection, 2-way preview with supply/demand amounts and profit/unit.
  - [x] Save/remove route on player (`PortTradeRoute` model, persisted in player JSON); visible when docked at either route end.
  - [~] Select A/B from Port Pair Finder / Port Report / Galaxy Map (not just manual sector #). The Trade Finder saves a pair as a route; Port Report and Galaxy Map selection are still to come.
  - [x] Route risk/profit-per-turn preview and stale-intel warnings. Live per-port standing, stock-capped profit, sold-out warnings, and the pure `TradeRouteService.guardrail` live-price stop rule are in place.
- [~] Auto-trade executor with guardrails (max runs, min profit, stop on hostile/damage/price change). **[SWATH][2050]**
  - [x] MVP execution from Port screen: configurable holds, iterations or run-until-can't-trade, cancel-after-cycle.
  - [x] Real game-step loop: dock/undock tab changes, hop-by-hop warp with energy consumption, buy/sell at ports, return to start, completion/stop summary.
  - [x] Pre-run cargo handling: sell sellable cargo, donate unsellable cargo to port (with explicit forfeiture acknowledgment).
  - [x] Safety UX: pre-flight energy warning under iterations; explicit mid-route insufficient-energy/solar-array failure reasons.
  - [x] Guardrails: min profit, stop on hostile/damage/low hull/shields, price change, stock threshold, max runtime. The Explore autopilot has its own guardrail set (energy reserve, hull/shield floors, hostile, cargo, step quota) and shares `AutoTradeService` with this executor. The route executor now enforces min profit (against live prices), hull/shield floors, hostile detection and a runtime cap.
  - [ ] Strict hold/leg enforcement (all-or-nothing per leg option; currently partial fills allowed).
  - [ ] True UI-driven execution (drive actual trade UI/actions) vs current direct state mutation with visible pacing.
  - [x] Execution speed setting (Fast/Normal/Visible) and better ETA/cycle telemetry. Speed scales the executor's pacing; the report carries per-cycle P&L.
- [x] "Trade while exploring" mode: opportunistic buy/sell when profitable known ports encountered. **[2050]**
- [x] Route risk scoring (hostiles, hazards, port defenses, stale intel). **[2050]**
- [~] Profit/energy and profit/risk metrics in route UI. **[SWATH][2050]** Profit/energy and the risk level are shown; there is no single combined profit/risk number.
- [~] Audit log for automated actions (what was bought/sold/moved and why). **[2050]**
  - [x] Basic Action Log entries for auto-trade buy/sell/warp/completion.
  - [x] Dedicated trade-run audit report (per cycle/leg totals, P&L, stops, errors).

---

## Phase 2 — Economy, Trading Depth, and Logistics

**Goal:** Make trade and ownership strategic, dynamic, and player-influenced.  
**Primary source:** **[TW][2050]**.

### 2.1 Trading & Market Dynamics

- [x] Data-driven commodity registry and non-overlapping price spread. **[2050]**
- [x] Port trade UI max buy/sell actions (single batched update, respects supply/demand/cargo/credits/fees). **[2050]**
- [~] Verify player trading affects port supply/demand persistently and predictably. **[TW][2050]**
  - [x] Manual buy/sell updates port supply/demand in-memory and schedules save.
  - [x] Auto-trade executor updates supply/demand and saves sectors.
  - [x] Trade-route executor re-reads fresh cached sectors before trade/clear/save-port to reduce stale-snapshot risk (residual same-sector concurrent-write clobber risk remains).
  - [x] PortScreen periodic refresh (2s) flushes dirty local changes then reloads from storage for accurate concurrent NPC/player numbers.
  - [ ] End-to-end verification: NPC trades, regen/tick behavior, multi-player/concurrent save conflicts, and edge cases (zero supply/demand, regen).
- [~] Dynamic commodity price fluctuations (supply/demand drift, events, faction influence). **[TW][2050]**
  - [~] Ports have persisted pricing layers (drift/regional/anomaly) and standing multipliers; no full dynamic event-driven market simulation yet.
- [x] Port resource regeneration over time/ticks. **[TW][2050]** Tick-driven via `Port.regenTick(...)` in game tick service (no wall-clock refill).
- [ ] Local anomaly economic effects (nebula/asteroid/gravity well modifiers). **[2050]**
- [ ] Black market goods/contraband with risk, seizures, and high margins. **[2050]**
- [ ] Trade route history and profitability analytics. **[SWATH][2050]**

### 2.2 Port Ownership & Management

- [~] Port buying/haggling and management screen exist. **[TW][2050]**
- [ ] Complete port upgrade tree: defenses, storage, pricing influence, revenue, services. **[TW][2050]**
- [~] Port revenue collection UX (clear accrual, collect, logs). **[2050]** Basic revenue collection exists in port management; accrual/ledger/log clarity can improve.
- [ ] Port operating costs/upkeep to balance passive income. **[2050]**
- [ ] Port specialization options (trade hub, military, black market, refinery). **[2050]**
- [ ] NPC reactions to player-owned ports (trade, raid, siege, negotiate). **[2050]**

### 2.3 Banking, Insurance, and Risk

- [x] Basic banking deposit/withdraw/interest. **[TW][2050]**
- [ ] Insurance system for ship loss/cargo loss (premiums, deductibles, claim limits). **[2050]**
- [ ] Loans/credit for port purchases or ship upgrades (optional, risky). **[2050]**
- [ ] Transaction ledger for credits (trade, combat loot, repairs, taxes, insurance). **[SWATH][2050]**

---

## Phase 3 — Ships, Equipment, Loadouts, and Progression

**Goal:** Let players build distinct ship builds and grow over time.  
**Primary source:** **[TW][2050]**.

### 3.1 Ship Classes & Shipyard

- [~] Ship templates/equipment types exist in data/models. **[2050]**
- [ ] Shipyard screen: buy/switch ship classes (scout, trader, warship, capital, specialized). **[TW][2050]**
- [ ] Ship class tradeoffs: cargo, hull, shields, weapon slots, module slots, warp efficiency. **[TW]**
- [ ] Ship comparison UI and "try loadout" preview. **[2050]**
- [ ] Additional ship classes and faction-flavored variants. **[2050]**

### 3.2 Equipment, Components, and Builds

- [~] Hardware catalog and emporium transactions are implemented; full equipment lifecycle still incomplete. **[2050]**
  - [x] Hardware emporium purchases transact across tabs (credits + scrap where applicable), with install/replace/refund flows.
  - [x] Repair/service flows exist at hardware emporium.
  - [ ] Full equipment slot/loadout validation (weapon/hull/shield/engine/module constraints).
  - [ ] Complete ship damage persistence/critical-damage model (beyond current repair/service flows).
  - [ ] Full module effects coverage: scanners, cargo expanders, cloaks, hacking boosters, drones, etc.
  - [ ] Ammo/consumables where appropriate (torpedoes, mines, probes).
  - [ ] Build presets/loadouts (save, name, apply at shipyard). **[SWATH][2050]**

### 3.3 Cloaking Mechanics

- [~] Add cloaking module/item and cloak state on player/NPC ships. **[TW]**
  - [~] Cloak-related hardware/module data exists; no runtime cloak state, decloak rules, or AI/counterplay yet.
- [ ] **Rule:** Cloaked ships cannot perform actions without decloaking (attack, trade, dock actions as defined, scan ping exceptions if designed). **[TW]**
- [ ] Decloak triggers: firing, trading, hostile scan success, entering restricted zone, manual toggle. **[TW][2050]**
- [ ] Cloak detection counterplay: scanners, patrols, sector defenses, probe sweeps. **[2050]**
- [ ] AI cloak behavior: ambush, escape, scout; not constant invisibility spam. **[2050]**

### 3.4 Player Skills / Traits / Progression

- [ ] Define skill/trait system (e.g., Trading, Piloting, Combat, Engineering, Diplomacy, Exploration). **[2050]**
- [ ] XP gain from relevant actions (trade profit, scans, kills, repairs, quests, diplomacy). **[2050]**
- [ ] Skill benefits are meaningful but bounded (no runaway god mode). **[2050]**
- [ ] Trait/perk choices at milestones (build identity). **[2050]**
- [ ] Respec option with cost/cooldown. **[2050]**
- [ ] UI: skill sheet, progress bars, recent XP gains, build summary. **[2050]**

---

## Phase 4 — Combat, Hazards, and Tactical Depth

**Goal:** Expand combat from basic encounters to a tactical system across ships, ports, and planets.  
**Primary source:** **[TW][2050]**.

### 4.1 Combat Core Improvements

- [x] Player-vs-NPC and NPC-vs-NPC combat. **[TW][2050]**
- [x] Player-vs-port combat. **[TW][2050]**
- [ ] Ship-to-ship combat polish: clearer logs, weapon feedback, status effects, retreat rules. **[TW][2050]**
- [ ] Ship-to-port combat depth: defense tiers, bombardment, blockade, surrender/tribute outcomes. **[TW][2050]**
- [~] Ship-to-planet combat/invasion (see Phase 5). **[TW]** The deterministic invasion exchange (garrison waves, citadel fire, shield/armour structure damage) is shipped for both the player and NPCs, with preview/result dialogs; a dedicated battle screen is still open.
- [ ] Planet-to-planet combat/raids (new) — abstracted or tactical, depending on scope. **[2050]**
- [ ] Damage persistence, repair costs, disabled systems, emergency warp. **[TW][2050]**

### 4.2 Combat AI & Behavior

- [~] NPC combat exists; needs smarter decisions. **[2050]**
- [ ] Damage-based fleeing based on hull/shields/caution/personality. **[2050]**
- [ ] Low-aggression NPCs avoid/flee when outmatched. **[2050]**
- [ ] NPC role tactics: interceptor harass, freighter flee/call help, battleship pressure. **[2050]**
- [ ] NPCs assess player power, nearby allies, and escape routes before attacking. **[2050]**
- [ ] Friendly/neutral NPC assistance based on faction standing and context. **[2050]**

### 4.3 Space Hazards & Surprises

- [~] NavHaz/anomaly generation exists; gameplay effects limited. **[TW][2050]**
- [ ] Hazard gameplay effects: damage, movement cost, scan interference, cloak interference, commodity effects. **[2050]**
- [ ] Surprise encounters: derelicts, distress beacons, pirate ambushes, anomalies, ancient caches. **[2050]**
- [ ] Environmental events in sectors (ion storms, gravity surges, debris fields). **[2050]**
- [ ] Risk/reward choices: investigate, avoid, salvage, scan deeper. **[2050]**
- [ ] Hazard intel appears in sector knowledge and route planning. **[SWATH][2050]**

---

## Phase 5 — Planets, Colonization, Citadels, and Empire Building

**Goal:** Make planets a major strategic system with real progression and power.  
**Primary source:** **[TW][2050]**, detailed in `planets.md`.

### 5.1 Planet Model & Generation

- [x] Basic planet model implemented per `planets.md`. **[TW][2050]** Ten world types (six sourced TW2002 classes + four derived types), atmospheres, production triangle, storage, Citadel levels 1–7, defenses and image pools live in `lib/data/models/planet.dart` and `planet_classes.dart`.
- [x] Implement Phase A: enhanced planet model, type config, production multipliers, atmosphere. **[2050]** `Planet.planetAtmospheres`, `Planet.typeMultipliers` (flavour/UI; live production comes from `PlanetClassSpec`), `PlanetClassSpec`, and `Planet.baseStorageByType`. Guarded by `test/planet_class_test.dart`, `test/planet_test.dart` and `test/planets_knowledge_base_test.dart`.
- [x] Implement Phase B: universe generator homeworld placement and planet pools. **[2050]** Primary + backup homeworlds per major faction and two pirate outposts are assigned by `_assignHomeworlds` / `_assignOneHomeworld` / `_assignOutposts`; sectors get 1..`planetsPerSector` worlds at `planetDensity` in `_fillSector`; images come from `Planet.randomImageFor`. `test/universe_generation_test.dart` pins one primary per major faction, unique homeworld names, 3 backups and 2 pirate outposts.
- [x] Add planet image pool mapping and case-safe asset loading. **[2050]** `Planet.imagePool`, `Planet.imageFolder` and `Planet.randomImageFor` are one path rule shared by the universe generator and `WorldForging`; `test/planet_image_assets_test.dart` is a filesystem guard over every pool entry, every type, and 50 launch seeds. Note: the `Ice` pool uses `Ice_world_3.gif` (lowercase `world`), matching the file on disk; `Barren` intentionally reuses `Moon_*.gif`.
- [x] Add planet naming pool and uniqueness rules. **[2050]** The pool has 99 names; `Planet.generateVariantName` and `WorldForging.suggestName` avoid names already in the sector, with a `Sector <id>-<n>` fallback (now also checked against the sector's names). The universe generator reserves the fixed homeworld names and enforces unique names within a sector and across the galaxy via `_uniquePlanetName` / `_planetNamesInUse` (deterministic retry offsets keep the RNG sequence unchanged; final fallback is `"<base> <sector>-<n>"`). `test/universe_generation_test.dart` pins global uniqueness and unique homeworld names. The comment claiming 100 entries was corrected.

### 5.2 Discovery, Claiming, and Colonization

- [~] Implement Phase C: scan-before-landing, manual scan turn cost, scanner auto-scan. **[TW][2050]**
  - [x] Manual planet scan exists and costs energy: `ScanService.scanPlanet` spends `EnergyService.scanCost` (1), sets `planet.scanned`, grants +1 standing with the owner faction, persists and logs; the Sector panel and Planet screen share the one verb.
  - [ ] Scanner module auto-scan on sector entry — there is no Scanner `ModuleType` in the catalogue (`hardware_data.dart` ships warpCoreBooster, targetingComputer, cargoExpansion, solarArray, autoRepair, shieldCapacitor, cloakGenerator, afterburner, cargoShield).
- [x] Implement Phase D: colonist transport from Terra, load/unload, cargo rules. **[TW]** Abstract shipment: buying colonists dispatches from the pilot's own faction homeworld (Terra fallback if no capital), priced at `15 × hops^1.5` with a per-shipment engine cost via `ColonistSupply` / `Planet.dispatchColonists`, landing after `Planet.colonistTransitDelayTicks` (2) through `PlanetProductionService`. Physical transport: `Load` moves only **reserve** colonists off an owned world into `player.cargo['colonists']`, bounded by `reserveColonists` and free `maxCargo`; `Unload` lands them into `population`, bounded by `colonistMax - population - colonistsInTransit`. `cargo['colonists']` counts toward `cargoUsed`, shows in the Ship cargo card, and is excluded from NPC commodity trading and from the pre-trade-route cargo donation. Covered by `test/planet_cargo_transfer_test.dart`.
- [x] Claim unowned planets; ownership tracked on player/faction. **[TW][2050]** `PlanetScreen._claimPlanet` sets `Planet.owner` to the player's faction, applies alignment and persists; NPCs claim worlds through `NpcExpansionService`.
- [x] Planet management UI: overview, population, production, storage, defense, construction. **[TW][2050]** `PlanetScreen` plus `lib/widgets/planet/*`: header/world selector, resources, defense (garrison/repair/warnings), colony/workforce, construction panel, level preview, transfers, market/treasury. Covered by `test/planet_panel_layout_test.dart`, `test/planet_defense_garrison_ui_test.dart`, `test/planet_colony_ui_test.dart` and `test/planet_invasion_ui_test.dart`.
- [x] Colonist assignment tracks: minerals, organics, industrial, fighters. **[TW]** Implemented as three workforce tracks (`_adjustWorkforce`) plus a reserve; drones/fighters are derived from the three tracks' output (`Planet.droneOutput`) rather than being a fourth manual track, by design.

### 5.3 Production & Citadel Progression

- [~] Implement Phase E: tick-based production, upkeep, storage caps, fighter production. **[TW][2050]** `PlanetProductionService` handles tick production/upkeep/storage; fighter/drone output is derived.
- [~] Implement Phase F: Citadel levels 1-7 with real unlocks and resource deposits. **[TW]** Leveling/costs/build timers/defense bonuses exist; verify all intended unlocks and balance. See §5.6 for the full table and the `constructionTotalTicks`/ability/tier-audit findings.
- [~] Level-up benefits must feel powerful: storage, defenses, production cap, perks, intel. **[2050]** Some benefits exist; production cap is currently clamped to the class ceiling and higher-tier abilities are not surfaced in the planet view — see §5.6.
- [ ] Planet-to-port supply chains / logistics options. **[2050]**
- [ ] Planet specialization: mining, farming, industry, military, research. **[2050]**

### 5.4 Planet Defense & Invasion

- [~] Implement Phase H: planet combat screen based on port combat pattern. **[TW][2050]** `InvasionService` plans the deterministic exchange with garrison waves, per-wave citadel fire, and surviving-drone damage to shields then armour; `PlanetScreen._invadePlanet` (with preview/confirmation and result dialog) and the NPC `invadePlanet` goal both commit it. A dedicated animated battle screen is still open.
- [~] Defense layers: fighters/drones, shields, hull, turrets/quasars, special abilities by level. **[TW][2050]** Garrison drones fight in waves, citadel firepower fires per wave, and shields/armour are spent. Special-ability effects beyond the shared firepower table are not yet wired into invasion.
- [~] Outcomes: capture, plunder, blockade, destroy, retreat. **[TW][2050]** Capture, repelled, and citadel-held (`structureHeld`) outcomes are implemented; plunder, blockade, destroy and retreat are not.
- [ ] Planet-to-planet attack/raid option (new): launched from owned citadels/fleets. **[2050]**
- [~] Invasion consequences: faction standing, retaliation, event log entries. **[2050]** Player captures charge faction standing and log action/world news; NPC-captured-world retaliation and further faction consequences are still open.

### 5.5 Homeworlds & NPC Repopulation

- [ ] Implement Phase I: faction homeworlds spawn NPCs over time. **[2050]**
- [ ] Destroying/claiming homeworld stops normal faction spawning. **[2050]**
- [ ] Backup homeworld mechanic for surviving NPC factions. **[2050]**
- [ ] Faction extinction safeguards and balancing (no dead universe, no infinite spam). **[2050]**

### 5.6 Planet Production & Citadel Audit (2026-12-24)

This captures the full comparison against stock TradeWars 2002 (TW2002) and every issue found in the live code. Cosmic Trader deliberately differs from stock TW2002: it has **10 world types** (the six sourced TW2002 classes below plus four derived types), it removed Class U / Gas Giant, and it layers ports, trade jobs, NPC automation and a second economy on top. Sources for the stock figures: [The Planet Handbook](https://www.thestardock.com/files/Site%20Caps/TWCabal/planets.html), the [Break Into Chat TW2002 page](https://breakintochat.com/wiki/TradeWars_2002), and `planets.md`.

#### A. Stock TW2002 classes vs shipped Cosmic Trader tables

`maxOutputPerDay = optimumColonists ~/ colonistsPerUnit`; `optimumColonists = maxColonists ~/ 2`; `maxDronesPerDay = (sum of max daily outputs) ~/ colonistsPerDrone`.

| Class | Cosmic Trader type | Ore / Org / Equ ratios | Max colonists/track | Optimum/track | Max daily Ore / Org / Equ | Max drones/day | Base storage Ore / Org / Ind |
|---|---|---|---:|---:|---|---:|---|
| M | Terran | 3 / 7 / 13 | 30,000 | 15,000 | 5,000 / 2,142 / 1,153 (**8,295**) | 829 | 100k / 100k / 100k |
| K | Desert | 2 / 100 / 500 | 40,000 | 20,000 | 10,000 / 200 / 40 (**10,240**) | 682 | 200k / 50k / 10k |
| O | Ocean | 20 / 2 / 100 | 200,000 | 100,000 | 5,000 / 50,000 / 1,000 (**56,000**) | 3,733 | 100k / 1M / 50k |
| L | Mountain | 2 / 5 / 20 | 40,000 | 20,000 | 10,000 / 4,000 / 1,000 (**15,000**) | 1,250 | 200k / 200k / 100k |
| C | Ice | 50 / 100 / 500 | 100,000 | 50,000 | 1,000 / 500 / 100 (**1,600**) | 64 | 20k / 50k / 10k |
| H | Lava | 1 / — / 500 | 100,000 | 50,000 | 50,000 / 0 / 100 (**50,100**) | 1,002 | 1M / 10k / 100k |
| U | *(not in game — Gas Giant removed)* | — | 3,000 | 1,500 | 0 / 0 / 0 | 0 | 10k / 10k / 10k |

Class L equipment storage is **100,000** in `Planet.baseStorageByType['Mountain']` (matching the corrected TW2002 figure, not the 200,000 typo in older notes). `Planet.baseStorageByType` is now the single storage table; the unused `ProductSpec.storageCap` was removed.

The four derived types (`sourced: false`) in Cosmic Trader:

| Type | Max daily Ore / Org / Equ | Max drones/day | Base storage Ore / Org / Ind |
|---|---:|---:|---|
| Jungle | 5,000 / 7,500 / 1,000 (**13,500**) | 1,125 | 80k / 600k / 60k |
| Moon | 2,000 / 0 / 333 (**2,333**) | 116 | 30k / 15k / 25k |
| Barren | 6,666 / 0 / 200 (**6,866**) | 381 | 250k / 12k / 40k |
| Toxic | 12,500 / 0 / 833 (**13,333**) | 888 | 300k / 10k / 60k |

Key notes:
- `Planet.typeMultipliers` (e.g. Terran industrial 1.2) is **flavour only** today. It drives `canProduce`, `dominantCommodity` and the Planet Guide, not production. Production is driven by `PlanetClassSpec` in `lib/data/models/planet_classes.dart`.
- **Terran expected 3–4x higher output?** Stock TW2002's Class M genuinely produces only **8,295 goods/day + 829 drones/day** at its optimum, so the shipped table is faithful to the source. Terran is also *not* the top total producer — Ocean (56,000/day) and Lava (50,100/day) are far higher. If you remembered bigger numbers, the likely causes are an earlier build before the class caps (the old linear formula was ~29× richer, recorded in `planets.md`) or expecting Citadel levels to multiply maximum output (they currently cannot, see below).
- **Universal fighter cap:** stock TW2002 lets every planet hold up to **1,000,000 fighters**. Cosmic Trader instead derives `Planet.maxDrones = (maxMinerals * 0.25).round()` — e.g. Terran 25,000 at level 1 and 225,000 at level 7; Lava 250,000 at level 1 and 2,250,000 at level 7. This is a deliberate-but-undocumented divergence worth deciding on.

#### B. Storage (already capped for Terran)

Terran base storage is 100,000 per commodity at level 1 and scales with `Planet.levelStorageScale`; `Planet.maxDrones` is 25% of the mineral store; the overflow shipment pool is `pendingCapMultiple = 250` × the working store:

| Level | Storage scale | Terran working store each | Terran drone store | Overflow pool each |
|---:|---:|---:|---:|---:|
| 1 | 1.00 | 100k | 25k | 25M |
| 2 | 1.40 | 140k | 35k | 35M |
| 3 | 2.00 | 200k | 50k | 50M |
| 4 | 3.00 | 300k | 75k | 75M |
| 5 | 4.50 | 450k | 112.5k | 112.5M |
| 6 | 6.50 | 650k | 162.5k | 162.5M |
| 7 | 9.00 | 900k | 225k | 225M |

So “Terran should have a maximum storage capacity” is already true: the working store shown as `stored / cap` is hard-capped, and only the overflow **shipment pool** (250×) extends it. `Planet.baseStorageByType` is the single storage table; the previously duplicated `ProductSpec.storageCap` was removed (it had disagreed for the four derived types: Jungle, Moon, Barren, Toxic). `Planet.minimumTicksOfOutput = 120` means 120 ticks = **1 hour** at 30s/tick, not “~2 hours” or “one game day”; the Planet Guide and the design docs now say 1 hour.

#### C. Citadel levels as implemented

Live tables are in `lib/data/models/planet.dart`:

| Level | Title | Defence | Shield | Armour | Storage × | Pop cap × | Development × |
|---:|---|---:|---:|---:|---:|---:|---:|
| 1 | Outpost | 0 | 0 | 1,000 | 1.00 | 1.00 | 1.00 |
| 2 | Settlement | 1 | 2,000 | 4,000 | 1.40 | 1.60 | 1.15 |
| 3 | Colony | 2 | 5,000 | 10,000 | 2.00 | 2.80 | 1.30 |
| 4 | Fortified Colony | 3 | 8,000 | 20,000 | 3.00 | 5.00 | 1.50 |
| 5 | Planetary Base | 4 | 14,000 | 40,000 | 4.50 | 8.00 | 1.70 |
| 6 | Citadel | 4 | 22,000 | 70,000 | 6.50 | 12.00 | 2.00 |
| 7 | Zenith | 4 | 34,000 | 120,000 | 9.00 | 18.00 | 2.30 |

| Transition | Colonists gate | Minerals | Organics | Industrial | Build ticks | Time at 30s/tick |
|---|---:|---:|---:|---:|---:|---:|
| 1→2 | 250 | 250 | 150 | 100 | 15 | 7.5 min |
| 2→3 | 1,000 | 1,000 | 600 | 400 | 30 | 15 min |
| 3→4 | 4,000 | 4,000 | 2,500 | 1,500 | 60 | 30 min |
| 4→5 | 15,000 | 20,000 | 12,000 | 7,000 | 120 | 1 hr |
| 5→6 | 50,000 | 80,000 | 50,000 | 30,000 | 160 | 80 min |
| 6→7 | 120,000 | 180,000 | 120,000 | 70,000 | 220 | 110 min |

- Total 1→7 build time: **605 ticks = 5.04 hours** of play at 30s/tick. `levelConstructionTicks` in `planet.dart` is the live table; `constructionTimeScale` in `GameSettings` is a local preference (Instant 0, Fast 0.5, Standard 1.0, Slow 2.0) applied when a build starts.
- The TW2002 per-class Citadel day table (Class M 4/4/5/10/5/15 = 43 days total, Class H Volcanic 52, Class K/O 36, Class L 37, Class C 34) was present in the dead `PlanetClassSpec.citadels`/`CitadelLevel` data. That dead data was removed in the refactor; the figures remain here as the reference for a future persistent-day preset.
- `citadelTierAbilities` (`planet_classes.dart`) designs 7 capabilities and now uses `CitadelAbilityStatus`: L1 Undefended and L2 Combat Computer are `implemented`; L4 Quasar Cannon and L6 Shielding are `partial`; L3 Power Plant, L5 Doctrine and L7 Transwarp are `planned`. The Planet Guide and planet view render the same status.

#### D. Concrete bugs and stale surfaces found

- [x] **Progress bar ignored build speed.** `Planet.constructionTotalTicks` (`planet.dart:1991`) used `constructionLengthFor(level)` at the default scale 1.0 while `startConstruction(timeScale: ...)` stored only `constructionTicksRemaining`. Fixed by persisting `constructionTicksTotal` at start and using it for `constructionTotalTicks`, `constructionProgress` and `PlanetConstructionPanel`, with a legacy fallback for old saves.
- [x] **Settings → Planet Construction omitted 6→7.** `lib/screens/settings_screen.dart` looped `[1, 2, 3, 4, 5]`. Now iterates `Planet.levelTransitions` (1→2 through 6→7).
- [x] **Tier-ability data was stale and duplicated.** `citadelTierAbilities` now carries `CitadelAbilityStatus` (implemented / partial / planned) with honest values; `planets_knowledge_base.dart` derives its intro counts and per-tier markers from that status, no longer claims “Only the first is built”, no longer lists Invasion under “Designed, Not Yet Available”, and its production formula, sample and storage-hour note are generated from the model. `_showLevelPreview` now shows the target tier's system and status, and `PlanetDefenseCard` shows the current tier's system and status.
- [ ] **Development cannot raise maximum output.** `Planet.outputPerDayFor` clamps `base * yieldScale` to the class ceiling, so levels 2–7 only help low-`productionEfficiency` worlds reach the ceiling. At optimum, a level-1 and level-7 Terran both max at 8,295 goods/day. The Planet Guide now states the cap; the balance decision is still open.
- [x] **Dead/contradictory Citadel data removed.** The unused per-class `CitadelLevel`/`PlanetClassSpec.citadels` table, the `citadelAbilities` prose map, and the uncalled `PlanetClassTuning` overlay were deleted. `classSpecFor(type)` resolves the single `planetClasses` table with a neutral fallback.
- [~] **Production multiplier decision.** The single-rule framework is in place (`GameSettings.planetProductionMultiplier`, 1.0×–4.0× presets, applied through `PlanetEconomy`), so the player can get the faster feel without editing sourced tables. Still undecided: whether `levelDevelopment` should be allowed to raise the class ceiling (currently 2.30× at Zenith, clamped so level 1 and 7 have the same maximum output).
- [ ] **Long-term / multiplayer Citadel pacing.** `GameTickService`'s timer and `GameSettings.worldTick` are local client state; `constructionTimeScale` is a player preference. For a persistent online server, the server must own the clock and rules, store an absolute completion tick (not only a remaining count), and choose a persistent-duration preset (stock TW2002 is 34–52 days total; Class M 43). Keep Instant/Fast/Standard as single-player/host presets. Port upgrades have no timer at all today (instant credit purchases).
- [x] **Derived-type storage tables reconciled.** `ProductSpec.storageCap` removed; `Planet.baseStorageByType` is the single storage source and `test/mountain_class_test.dart` pins the live Mountain row.
- [x] **Production multiplier framework.** `GameSettings.planetProductionMultiplier` (1.0× Classic / 2.0× Fast / 3.0× Rich / 4.0× Abundant) feeds `PlanetEconomy.productionMultiplier`, applied once in `outputPerDayFor` and `maxDailyOutputFor`; `GameShell` applies it from loaded/changed settings. A future multiplayer server can supply the same value.
- [x] **Persistent-world Citadel timing.** `GameSettings.persistentWorldMode` switches `Planet.constructionLengthFor` to `persistentLevelConstructionTicks` (stock TW2002 Class M 4/4/5/10/5/15 days = 43 days total) and ignores local construction speed presets. The true server-authoritative clock and absolute completion tick remain a multiplayer architecture task.
- [x] **Invasion preview consistency, drone slider and animation.** `InvasionService` now:
  - loses all committed drones when the Citadel kills the ship before the garrison engages (`shipDestroyed`);
  - fires one opening volley from a garrison-less Citadel;
  - exposes `worldVolleys`.
  The preview is now a stateful dialog with a drone-commitment slider, quick presets (100 / 1K / Half / Max), animated projected bars and an animated outcome banner; the result dialog animates drones, garrison, shields, armour and waves. Zero drones cannot be sent.
- [ ] **Invasion weapons framing.** The emporium sells 12 `WeaponType`s including `ruptureTorpedo`, `torpedoPod` and `swarmMissile`, but `InvasionService` does not read ship weapons yet (only drones/hull/shields). Future work: an optional invasion-support input derived from equipped weapons/torpedoes, with its own balance pass.

#### E. Recommended order of work

1. ~~Fix `constructionTotalTicks` persistence + add Fast/Slow progress tests.~~ — done.
2. ~~Fix the Settings 6→7 row and reconcile `citadelTierAbilities` / Planet Guide text / level preview.~~ — done.
3. ~~Remove dead Citadel data (`CitadelLevel`, `citadelAbilities`, `PlanetClassTuning`).~~ — done.
4. Decide drone cap (derived vs TW2002’s 1M) and any further production-ceiling changes.
5. ~~Resolve the derived-type `ProductSpec.storageCap` vs `baseStorageByType` duplication.~~ — done.
6. Before online multiplayer: move `GameClock`/tick authority and construction rules server-side; `persistentWorldMode` is the local preset waiting for that server.

#### F. Multiplier framework & remaining decisions

- **Production multiplier — implemented as one rule with two authorities, not two arithmetic paths.**
  - `PlanetEconomy` carries `productionMultiplier` (default 1.0) and `persistentWorldMode`.
  - Single-player reads it from local `GameSettings` (presets Classic 1.0× / Fast 2.0× / Rich 3.0× / Abundant 4.0×).
  - Multiplayer's server/universe config will supply the same object; client settings must not override it.
  - Applied once in `Planet.outputPerDayFor` and `maxDailyOutputFor` so the cap and display agree. `droneOutput` and `supplyDraw` derive from output and follow automatically; NPC colony valuation (`PlanetInvasionAi.droneRatePerDay`) and economy caps will need a review when the multiplier is not 1.0.
- **Level development clamp:** keep the clamp as the default to preserve stock class identities and published fighter figures. Development continues to recover low `productionEfficiency` up to the class ceiling. Raising the ceiling remains a balance option, not a bug fix.
- **Derived-type storage mismatch — resolved:** `ProductSpec.storageCap` was removed and `Planet.baseStorageByType` is the single storage source (it already models imported goods, including tracks a world cannot produce). The former disagreements were Jungle 80k/600k/60k vs 200k/400k/60k; Moon 30k/15k/25k vs 150k/40k; Barren 250k/12k/40k vs 400k/30k; Toxic 300k/10k/60k vs 500k/80k.
- **Server-authoritative clock / persistent-day preset:** `GameClock` is already the single clock and should remain tick-based, but the tick driver and `worldTick` persistence must move to the server for multiplayer. Persist an absolute completion tick (or started-at + total) so a reload cannot lose or invent progress, and add a server-side Citadel pace preset with stock TW2002 day values (Class M 43 days total; Class H 52; K/O 36; L 37; C 34) alongside the current sandbox pace (605 ticks ≈ 5 hours).
- **Planet view artwork:** enlarged the header planet GIF from 100 to 150 logical pixels (50% larger) while keeping `BoxFit.contain` so its aspect ratio is preserved; the fallback box matches at 150.
- **Physical colonist transport and generator name uniqueness:** `Load`/`Unload` on the colonist row now move reserve colonists through `player.cargo['colonists']` and `cargoUsed`, alongside the abstract `Recruit` shipment; generated worlds are named uniquely within a sector and across the galaxy. See §5.1 and §5.2.
- **Production and Citadel settings:** `game_settings.dart` now has `planetProductionMultiplier` and `persistentWorldMode`, surfaced in Settings → Planet Construction; `PlanetEconomy` is the runtime rule set. `ProductSpec.storageCap` was deleted in favour of `Planet.baseStorageByType`.
- **Invasion preview fixes:** a zero-garrison Citadel with firepower fires one opening volley; when that volley kills the attacker, all committed drones are counted as lost and the preview explains the ship destruction instead of reporting 0 drones lost. Players can choose how many drones to send with a slider or quick presets.

---

## Phase 6 — NPC Intelligence, Diplomacy, Comms, and Quests

**Goal:** Make NPCs feel alive: they trade, talk, remember, ally, threaten, and give objectives.  
**Primary source:** **[2050]**, with classic TW flavor **[TW]**.

### 6.1 Smarter NPC AI

- [~] NPC goal engine, pathfinding, trade/combat/banking exist. **[2050]**
- [ ] NPC repopulation / faction sustainability. **[2050]**
- [ ] NPC-to-NPC interactions: trade, escort, attack, avoid, share intel (limited). **[2050]**
- [ ] Fleet coordination: group raids, patrols, defense responses, homeworld defense. **[2050]**
- [ ] NPC memory improvements: grudges, trade partners, dangerous sectors, player behavior. **[2050]**
- [ ] Difficulty/balance knobs per personality/faction/region. **[2050]**

### 6.2 Faction Mechanics & Reputation

- [~] Faction model/standing model exists. **[2050]**
- [~] Track player faction standing changes from combat, trade, missions, port/planet actions. **[TW][2050]**
  - [x] Standing/alignment hooks exist for combat, port hacks/sabotage, port ownership/trades, and planet scans/claims (coverage should be audited as new systems land).
  - [ ] Mission/quest-driven reputation changes.
- [~] Player-facing faction reputation UI with thresholds and consequences. **[2050]**
  - [~] Ship view displays the alignment rank and faction standing meters; no full thresholds/consequence/policy UI yet.
- [ ] Faction policies: tariffs, embargoes, bounties, escorts, safe passage. **[2050]**
- [ ] Faction territory/influence visualization on galaxy map. **[2050]**
- [ ] Dynamic faction relationships/economy effects. **[2050]**

### 6.3 Chat, Mail, and NPC Conversations

- [~] Communications panel scaffold exists. **[2050]**
- [ ] Player/NPC mail system (persistent, thread-like, quest hooks). **[TW][2050]**
- [ ] NPC chat/dialogue system with intent-based responses (trade, threat, rumor, mission, lore). **[2050]**
- [ ] Dialogue guardrails: game-related, lore-safe, no hallucinated state changes. **[2050]**
- [ ] AI conversation provider abstraction (scripted first, optional local LLM later). **[2050]**
- [ ] "Small local AI" experiment: constrained prompt/context, game-state grounding, offline/local-only option. **[?][2050]**

### 6.4 Voice Chat with AI (Experimental)

- [ ] Evaluate feasibility: local STT + local LLM + local TTS pipeline on Linux/desktop. **[?][2050]**
- [ ] Define strict scope: short voice commands/questions, no uncontrolled AI actions. **[?]**
- [ ] Prototype text-first conversational NPCs before voice. **[2050]**
- [ ] Add opt-in voice mode with push-to-talk, captions, and mute. **[?]**
- [ ] Performance/privacy budget: fully local, no required cloud service, graceful fallback. **[?]**

### 6.5 Quests & Missions

- [ ] Quest/mission data model: objectives, rewards, deadlines, reputation impact, state. **[2050]**
- [ ] Player quest log UI (active/completed/failed, tracked on map). **[2050]**
- [ ] NPC-generated missions (delivery, escort, bounty, scan, salvage, raid, colonize). **[2050]**
- [ ] Faction missions tied to standing and galaxy state. **[2050]**
- [ ] Scripted story missions/tutorial arcs. **[2050]**
- [ ] Quest rewards: credits, items, reputation, intel, unique modules/ships. **[2050]**

---

## Phase 7 — Universe Simulation, Events, and Endgame

**Goal:** Make the galaxy evolve over time and give players long-term goals.  
**Primary source:** **[2050]**.

- [ ] Galaxy event log / chronicle (wars, market crashes, discoveries, planet captures). **[2050]**
- [ ] Dynamic universe events: pirate surges, faction wars, anomalies, trade booms, plagues. **[2050]**
- [ ] Sector/system state evolution over ticks (ownership, danger, economy, population). **[2050]**
- [ ] Endgame paths: economic empire, military dominance, exploration mastery, faction leadership. **[2050]**
- [ ] Achievements/milestones and statistics. **[2050]**
- [ ] New Game+ / universe reset carryover options (optional). **[2050]**

---

## Phase 8 — Polish, Balance, Accessibility, and Release Quality

**Goal:** Make the game stable, understandable, and fun over long sessions.

- [ ] Combat balance pass (weapons, hull/shields, NPC difficulty, rewards). **[2050]**
- [ ] Economy balance pass (profits, inflation, port income, upkeep, sinks). **[2050]**
- [ ] Progression balance pass (skills, ship tiers, citadel power curve). **[2050]**
- [ ] UI/UX polish pass: consistent components, spacing, typography, motion, empty states. **[2050]**
- [ ] Tutorial/onboarding: first trade, first warp, first combat, first planet, first automation. **[2050]**
- [ ] Accessibility: font scaling, contrast, colorblind-safe map markers, key/controller support where possible. **[2050]**
- [ ] Performance pass: large universes, map rendering, tick batching, save/load. **[2050]**
- [ ] Sound design pass: UI, combat, ambience, alerts, optional voice. **[2050]**
- [ ] Test coverage: models, generators, combat, trade, storage migrations, key widgets. **[2050]**

---

## Suggested Near-Term Priorities (Practical Sequence)

If the goal is "SWATH-like usefulness inside my own game", this order gives high value early:

1. **Sector intel/bookmarks/notes** — makes exploration stick. **[SWATH]**
2. **Port pair finder + nearest-known finder** — immediate player value. **[SWATH]**
3. **Route planner with risk/profit preview** — bridges intel to action. **[SWATH][2050]**
4. **Auto-explore with guardrails** — ZTM-inspired, but safer and in-game. **[SWATH]**
5. **Auto-trade / trade-while-exploring** — credit generation with logs and limits. **[SWATH][2050]**
6. **Equipment purchasing + ship repair** — completes ship progression loop. **[TW]**
7. **Faction standing UI + consequences** — makes NPC world reactive. **[2050]**
8. **Planet/citadel MVP** — long-term empire gameplay. **[TW]**

---

## Feature Backlog (Unsorted / Capture List)

Use this section to capture ideas before they are phased.

- [ ] Sector bookmarking/favorites/notes/mission markers on Galaxy Map. **[SWATH][2050]**
- [ ] Expand galaxy map sector limit (zoom/pan/chunking/perf strategy). **[2050]**
- [x] Convert "turns" to "energy" for modern pacing (optional mode or full migration). **[2050]** Energy is the active action economy; legacy turn values are migrated on load.
- [ ] Fleet/NPC coordination for invasion/attack/defense. **[2050]**
- [ ] NPC-to-NPC interactions and trade. **[2050]**
- [~] Verify player trading affects port supply/demand. **[2050]** (see 2.1)
- [ ] Probe/scanner drones for remote intel. **[TW][SWATH]**
- [ ] Mine laying/sweeping and sector defenses. **[TW]**
- [ ] Tow/escape pod/ship destruction recovery rules. **[TW]**
- [ ] Player-built sector beacons/messages. **[TW][2050]**
- [ ] In-game scripting/macro sandbox (safe, audited, rate-limited). **[SWATH][2050]**
- [ ] Replay/log export for trade runs and combat. **[SWATH][2050]**
- [ ] Trade route executor speed modes: Fast/Normal/Visible (balance telnet-speed vs. visible game-step feedback). **[SWATH][2050]**
- [ ] Strict trade-route execution mode: all-or-nothing per leg/commodity, or configurable partial-fill behavior. **[2050]**
- [ ] UI-driven auto-trade execution: drive real port buy/sell/warp UI actions or shared trade controller, not direct state mutation. **[2050]**
- [ ] Multiple named trade routes per player, with quick-select at port and route management screen. **[SWATH][2050]**
- [ ] Trade route P&L audit report: per cycle/leg totals, credits delta, cargo moved, stop reason, time/turns spent. **[SWATH][2050]**
- [ ] Port Pair Finder: known-intel-only mode, stock depletion awareness, tap-to-navigate/bookmark/show-path actions. **[SWATH][2050]**
- [ ] Live port data refresh strategy: configurable polling vs event-driven refresh; avoid unnecessary full-universe reloads on large maps. **[2050]**

---

## Notes on SWATH Inspiration (Legal/Clean-Room)

- SWATH is useful as a **feature reference**: what helper users valued (mapping, intel, route finding, automation, scripts).
- Tradewars-2050 should implement these as **original systems** using its own models/state/UI.
- Do **not** copy SWATH code, decompiled output, assets, text, or proprietary protocols/implementations.
- Avoid naming internal APIs to mimic SWATH's proprietary scripting surface unless there is a clean, independent reason.
- When in doubt, document behavior as "inspired by classic helper workflows" and implement from scratch.

---

## Definition of Done for Major Features

A feature is "done" when:

- [ ] Data model/storage changes are implemented and migrated safely.
- [ ] Core logic has unit tests for happy path + edge cases.
- [ ] UI is usable on desktop and mobile layouts.
- [ ] Action log / player feedback communicates what happened.
- [ ] Balance knobs exist in settings or constants (where appropriate).
- [ ] Performance is acceptable at current target universe sizes.
- [ ] README/AGENTS/roadmap are updated if behavior or architecture changed.
