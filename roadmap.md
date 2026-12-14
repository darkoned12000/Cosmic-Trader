# Tradewars 2050 Roadmap

> Living roadmap for Tradewars 2050. This document consolidates `README.md`, `AGENTS.md`, `planets.md`, and active design goals into one trackable plan.

**Last updated:** 2026-12-03  
**Last reviewed against codebase:** 2026-12-03 (`cosmic-trader` repo; status notes below reflect code present, not full playtest sign-off)  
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
- [x] **Settings/audio/video/font/dev tools** — Theme presets, audio, video, font settings, profiler/resource overlay. **[2050]**

### Partial / Scaffolded [~]

- [~] **Sector knowledge / bookmarks / notes** — Models/storage exist; UI/workflows incomplete. **[SWATH][2050]**
- [~] **Port management** — Screen exists; full upgrade/pricing/revenue balance and ownership depth pending. **[TW][2050]**
- [~] **Hardware purchasing/equipment flow** — All 7 emporium tabs transact (credits + scrap), install/replace/refund flows exist; deeper slot validation, damage persistence, module effects, ammo/consumables, and shipyard/loadouts still pending. **[TW][2050]**
- [~] **Communications** — Panel exists; real chat/mail/quest systems not fully implemented. **[TW][2050]**
- [~] **Planet system** — Planet model/screen, colonization, production, citadel leveling, and timed construction are present; invasion combat/automation and some design phases remain. **[TW][2050]**
- [~] **Faction standing** — Model exists; reputation changes/UI/consequences incomplete. **[TW][2050]**
- [~] **Testing/quality** — Good unit/widget coverage exists (1400+ tests), but no CI pipeline and coverage is uneven across UI/simulation systems. **[2050]**

---

## Roadmap Phases

## Phase 0 — Roadmap, Tracking, and Technical Hygiene

**Goal:** Make development predictable and reduce regressions while adding big systems.

- [x] Create consolidated `roadmap.md`. **[2050]**
- [ ] Add a lightweight "Current Sprint / Next Up" section at top of this file during active development. **[2050]**
- [ ] Create issue labels/conventions: `phase:*`, `system:*`, `tw`, `swath`, `2050`, `bug`, `balance`, `tech-debt`. **[2050]**
- [ ] Add a simple changelog (`CHANGELOG.md`) or "Shipped" section update process. **[2050]**
- [ ] Add CI checks: `flutter analyze`, `dart format --set-exit-if-changed`, `flutter test`. **[2050]**
- [ ] Establish minimum test targets for new systems (model/unit tests + one widget/smoke test). **[2050]**
- [ ] Track technical debt items as checkboxes, not mental notes. **[2050]**

### Technical Debt Backlog

- [ ] Remove or repurpose unused `lib/core/theme.dart` (`TWTheme`). **[2050]**
- [~] Extract repeated UI patterns into shared widgets/components (cards, stat bars, pills, section headers). **[2050]** Shared widget library exists (`PanelCard`, `StatBar`, `HudPill`, `DataTableShell`); adoption is ongoing across remaining screens.
- [ ] Reconcile README/AGENTS/roadmap drift (port management status, feature counts, etc.). **[2050]**
- [ ] Add save migration/versioning strategy for JSON models (`schemaVersion`, migration helpers). **[2050]**
- [ ] Audit persistence boundaries (when to save player/universe/npcs/settings; avoid stale overwrites). **[2050]**
- [ ] Add deterministic test fixtures for universe generation/combat/trade. **[2050]**
- [ ] Review performance hotspots (galaxy map, tick service, large universe sizes). **[2050]**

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

- [ ] Define exploration automation as in-game "Autopilot" with strict guardrails. **[SWATH][2050]**
- [ ] Auto-explore mode: visit unknown adjacent sectors, record intel, stop on rules. **[SWATH]**
- [ ] Stop conditions: low energy, low hull/shields, hostile detected, cargo full, credits threshold, manual cancel. **[SWATH][2050]**
- [ ] Exploration policies: safest, fastest map coverage, profit-aware, avoid hazards. **[2050]**
- [ ] Auto-explore summary report: sectors scanned, ports found, hazards found, profit, damage. **[SWATH]**
- [ ] Visual path/queue preview before starting automation. **[2050]**
- [~] Add "fog of war" option: unexplored sectors hidden/unknown until visited/scanned. **[2050]**
  - [~] Galaxy map tracks visited sectors and shows an unknown-sector detail panel for unvisited sectors.
  - [ ] Add a user-facing fog-of-war toggle/setting and apply consistently across galaxy/tactical views.

### 1.5 Auto-Trade & Trade-While-Exploring

- [~] Trade route planner: select A/B ports, commodity, max cargo, expected profit. **[SWATH]**
  - [x] Port UI `TRADE ROUTE` section (between Trade/Extras): lookup destination by sector #, commodity selection, 2-way preview with supply/demand amounts and profit/unit.
  - [x] Save/remove route on player (`PortTradeRoute` model, persisted in player JSON); visible when docked at either route end.
  - [ ] Select A/B from Port Pair Finder / Port Report / Galaxy Map (not just manual sector #).
  - [ ] Route risk/profit-per-turn preview and stale-intel warnings.
- [~] Auto-trade executor with guardrails (max runs, min profit, stop on hostile/damage/price change). **[SWATH][2050]**
  - [x] MVP execution from Port screen: configurable holds, iterations or run-until-can't-trade, cancel-after-cycle.
  - [x] Real game-step loop: dock/undock tab changes, hop-by-hop warp with energy consumption, buy/sell at ports, return to start, completion/stop summary.
  - [x] Pre-run cargo handling: sell sellable cargo, donate unsellable cargo to port (with explicit forfeiture acknowledgment).
  - [x] Safety UX: pre-flight energy warning under iterations; explicit mid-route insufficient-energy/solar-array failure reasons.
  - [ ] Guardrails: min profit, stop on hostile/damage/low hull/shields, price change, stock threshold, max runtime.
  - [ ] Strict hold/leg enforcement (all-or-nothing per leg option; currently partial fills allowed).
  - [ ] True UI-driven execution (drive actual trade UI/actions) vs current direct state mutation with visible pacing.
  - [ ] Execution speed setting (Fast/Normal/Visible) and better ETA/cycle telemetry.
- [ ] "Trade while exploring" mode: opportunistic buy/sell when profitable known ports encountered. **[2050]**
- [ ] Route risk scoring (hostiles, hazards, port defenses, stale intel). **[2050]**
- [ ] Profit/energy and profit/risk metrics in route UI. **[SWATH][2050]**
- [~] Audit log for automated actions (what was bought/sold/moved and why). **[2050]**
  - [x] Basic Action Log entries for auto-trade buy/sell/warp/completion.
  - [ ] Dedicated trade-run audit report (per cycle/leg totals, P&L, stops, errors).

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
- [ ] Ship-to-planet combat/invasion (see Phase 5). **[TW]**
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

- [~] Basic planet model exists; redesign required per `planets.md`. **[TW][2050]**
- [~] Implement Phase A: enhanced planet model, type config, production multipliers, atmosphere. **[2050]** Core model/config largely present; verify against final `planets.md` spec.
- [~] Implement Phase B: universe generator homeworld placement and planet pools. **[2050]** Homeworld placement and planet generation exist; validate uniqueness/pool rules.
- [~] Add planet image pool mapping and case-safe asset loading. **[2050]** Image pools exist; case-safe loading should be verified across platforms.
- [~] Add planet naming pool and uniqueness rules. **[2050]** Naming/generation exists; uniqueness rules need confirmation.

### 5.2 Discovery, Claiming, and Colonization

- [~] Implement Phase C: scan-before-landing, manual scan turn cost, scanner auto-scan. **[TW][2050]**
  - [x] Manual planet scan exists and costs energy (`ScanService` / planet screen).
  - [ ] Scanner module auto-scan on sector entry.
- [~] Implement Phase D: colonist transport from Terra, load/unload, cargo rules. **[TW]** Colonist transfer/transport mechanics exist; verify full Terra-source/cargo-rule parity with design.
- [x] Claim unowned planets; ownership tracked on player/faction. **[TW][2050]**
- [~] Planet management UI: overview, population, production, storage, defense, construction. **[TW][2050]** Core management UI exists; continue polishing depth/clarity.
- [~] Colonist assignment tracks: minerals, organics, industrial, fighters. **[TW]** Workforce tracks exist; drones/fighters are derived from production, not a manual track.

### 5.3 Production & Citadel Progression

- [~] Implement Phase E: tick-based production, upkeep, storage caps, fighter production. **[TW][2050]** `PlanetProductionService` handles tick production/upkeep/storage; fighter/drone output is derived.
- [~] Implement Phase F: Citadel levels 1-6 with real unlocks and resource deposits. **[TW]** Leveling/costs/build timers/defense bonuses exist; verify all intended unlocks and balance.
- [~] Level-up benefits must feel powerful: storage, defenses, production cap, perks, intel. **[2050]** Some benefits exist; balance/pass still needed.
- [ ] Planet-to-port supply chains / logistics options. **[2050]**
- [ ] Planet specialization: mining, farming, industry, military, research. **[2050]**

### 5.4 Planet Defense & Invasion

- [~] Implement Phase H: planet combat screen based on port combat pattern. **[TW][2050]** `InvasionService`/planet attack flow exists in parts; full invasion combat loop, NPC aggression, and defense consumption remain incomplete.
- [ ] Defense layers: fighters/drones, shields, hull, turrets/quasars, special abilities by level. **[TW][2050]**
- [ ] Outcomes: capture, plunder, blockade, destroy, retreat. **[TW][2050]**
- [ ] Planet-to-planet attack/raid option (new): launched from owned citadels/fleets. **[2050]**
- [ ] Invasion consequences: faction standing, retaliation, event log entries. **[2050]**

### 5.5 Homeworlds & NPC Repopulation

- [ ] Implement Phase I: faction homeworlds spawn NPCs over time. **[2050]**
- [ ] Destroying/claiming homeworld stops normal faction spawning. **[2050]**
- [ ] Backup homeworld mechanic for surviving NPC factions. **[2050]**
- [ ] Faction extinction safeguards and balancing (no dead universe, no infinite spam). **[2050]**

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
  - [x] Standing/notoriety hooks exist for combat, port hacks/sabotage, port ownership/trades, and planet scans/claims (coverage should be audited as new systems land).
  - [ ] Mission/quest-driven reputation changes.
- [~] Player-facing faction reputation UI with thresholds and consequences. **[2050]**
  - [~] Ship view displays notoriety and faction standing meters; no full thresholds/consequence/policy UI yet.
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
