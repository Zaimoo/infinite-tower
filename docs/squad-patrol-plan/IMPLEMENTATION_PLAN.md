# Squad Patrol, Pathing & Loot: Implementation Plan

Audience: an implementation agent. The human summary is `README.md` in this folder. The evidence (file:line findings, rationale, math) is in `analysis/`:

| File | Owner area |
| --- | --- |
| `analysis/backend-pathing.md` | jump float, Y-axis pathing, camp finding, patrol state machine, unattended rules |
| `analysis/frontend-ux.md` | loot tracker root cause, patrol/hybrid UI spec, payloads |
| `analysis/qa-qol.md` | regression map, 33 spec cases, Studio checklists A–K, exploits, QoL |
| `analysis/economy-fun.md` | pity math, streak, passive/hybrid/active ratios, fun ideas |

The analysis files are the analysts' original proposals. Where they disagree with §1 (Supplies decay, streak power-ratio, rerun decay and Gem share, hybrid death rules, Porter's Due, the 35%/15% cache), **§1 wins**.

Line numbers come from branch `feat/edis-attack-impact` at `eb3a6885` (0 behind `origin/main` on 2026-12-09). Re-check them before editing. Every finding came from reading code, not Studio, so each PR has a Studio verification step.

## 0. Rules for every PR

- Branch off `main`, one PR per numbered item, conventional commits (`fix(squad): …`, `feat(squad): …`).
- Follow `CLAUDE.md` and `AGENTS.md`. Load the matching `roblox-*` skill first (`roblox-npc-ai` and `roblox-physics` for movement, `roblox-networking` for payloads, `roblox-ui` for UI, `roblox-security` for remote validation).
- New logic goes in pure `--!strict` modules with a `tests/*.spec.luau` suite added to `tests/run.ps1`. `CombatSimulation.server.luau` and `TowerFloorService.luau` can't be loaded by the runner, so pass state in and keep the monolith changes thin, as `CombatResets` and `RecallRules` do.
- Update `docs/GAME_DESIGN.MD` in the same PR whenever behaviour changes. Known stale spots: line 127 (§2.3), line 155 (§2.5 item 7), line 868 (§4.5, also fix the `\t`→tab typo in `\text`), and `docs/TOWER_NAVIGATION.md` §3 and §5.
- New `EconomyTuning` keys use `Scope = "Player"` and are read through `EconomyTuningService:Get(key, player)`. Unless this plan gives a new value, defaults equal live behaviour.
- Assignment, patrol and ledger state stay session-only, so no save migration is needed. If anything gets persisted (a setting or a daily counter), add a `DataManager.SyncProfile` / `ProfileMigrations` step.
- Run `pwsh tests/run.ps1` before each PR. Then run the PR's Studio checklist (QA letters refer to `analysis/qa-qol.md` §5).

## 1. Locked design decisions

These are decided. Don't reopen them.

| # | Decision |
| --- | --- |
| D1 | **Pity stays.** No code change to pity. The Hour-1 power spike is handled by the economy preset rollout (§PR-9), not by pity. Reserve option (do not build now): a pity pull that is Legendary-only. |
| D2 | **Streak = +5% per floor.** `TowerHardcoreConfig.StreakBonusPerFloor` 0.10 → **0.05**. Cap stays `StreakBonusCap = 1.0`, so max needs 20 consecutive floors. **No new conditionals**: no power-ratio gate, no rerun decay, no separate Gem share. Rerun keeps holding the streak as today. |
| D3 | **Hybrid is kept as-is.** Master visits the squad's floor, relics drop, the Master carries them (Relic Satchel), contested-loot duels unchanged. Hybrid keeps today's stationed-squad rules (5 s respawn, no wipe loss). Don't add active death rules to hybrid. |
| D4 | **Passive (unattended) = 50% Gold / 35% Gems of active**, measured against an active player's base rate on the same floor (kill + relic EV, no streak). |
| D5 | **No decay** on passive income. No "Supplies" timer and no time-based falloff. |
| D6 | Unattended squads **can** summon and kill the floor boss (Alpha and Biome Boss) and auto-rerun, but **only on floors the Master already cleared**. Unattended clears never unlock floors, never fire `FloorCleared`, never touch the streak, and never post news. |
| D7 | The server jump imitation is removed. The squad's hop becomes a client cosmetic. |

## 2. PR order and dependencies

```
PR-1 jump float ──┐
                  ├─> PR-2 Y-axis pathing ──> PR-4 preset tour ──> PR-5 unattended boss + rerun ──> PR-6 passive buff
PR-3 loot ledger ─┘                                                                         └──────> PR-7 patrol UI
PR-8 pre-existing loot/duel bugs (independent)        PR-9 streak + economy preset (independent, config-heavy)
```

PR-1, PR-3, PR-8 and PR-9 can run in parallel; they touch different files. PR-1 and PR-2 both edit `HeroNavigation.luau`, so land PR-1 first. PR-7 needs the payloads from PR-3 and PR-5.

---

## PR-1 `fix(squad): heroes land after the Master jumps`

**Root cause (high confidence):** `CombatSimulation.server.luau:3086-3095` starts a 4.8-stud arc per hero, and `:3263-3272` / `:3346-3355` write it into the authoritative `simHero.Position`. When the arc ends, the `else` branch sets `GroundBaseY = Position.Y`, which is still the last airborne sample. A paused hero (in its formation slot, `:3236-3239`) never re-grounds. Slot 1 has no stagger and is usually standing still, so it floats, and every further jump stacks about 1.4 studs. The attack branch (`:3356-3367`) never clears `JumpStart`. The client (`EntityRenderer.client.luau:111-133`) only raises Y, so it can't hide the float. A secondary cause: while the Master is airborne, `Support` (`HeroNavigation:151`) resolves the follow point onto prop tops.

**Do:**
1. Delete the server jump imitation: `CombatSimulation:3086-3095`, `:3263-3272`, `:3346-3355`, the `JumpStart` handling in `HeroNavigation:350/354`, and the `GroundBaseY` writes that exist only for it.
2. Add a client cosmetic hop in `EntityRenderer`. For heroes whose `meta.OwnerUserId == LocalPlayer.UserId`, listen to the local Humanoid `StateChanged → Jumping` and add a visual Y offset (arc 0.65 s, 4.8 studs, 0.05 s per-slot stagger) on top of `renderPos` (around `:1338`). Skip it while the Master carries a relic (jump disabled) and for COMA heroes. No protocol change. (If others should see the hop later, use hero flag bit 8; `TowerProtocol.MaxFlags = 63`.)
3. Ground settle in `HeroNavigation.Pause` (every hero that stops goes through it): if `Nav.Ground(pos, .2, 3.5)` hits more than 0.05 below the feet, snap down. One ray per stopped hero per tick, and it only ever lowers a hero.
4. *(Moved to PR-2, step 6: it needs PR-2's walkable-ground whitelist to tell a prop top from real ground.)*

**Tests:** new pure `Shared/Util/SquadHop.luau` plus `tests/squad-hop.spec.luau` (the arc, slot order, no stacking). The ground settle lives in `HeroNavigation.Pause`, which the CLI runner can't load, so it is checked in Studio. Studio: QA checklist **A**.

---

## PR-2 `fix(nav): squads cross bumps, props and height changes`

**Root causes, ranked** (`analysis/backend-pathing.md` §2):
- H2a: the hero walker is stricter than the Master and PathfindingService. Ground `Normal.Y >= .65`, a single ray that returns nil on a steep first hit (`HeroNavigation:55-60`), four shoulder rays and a body Blockcast (`:81-107`). Paths get planned and then refused, BLOCKED → REPATH → UNREACHABLE, and follow mode ignores UNREACHABLE.
- H2b: every CanCollide prop counts as ground (`Nav:30-31,50`).
- H2c: nothing unsticks a following hero.
- H2d: `TowerNavigationGraph:118-162` height tolerances (.25 / 2) flip the location key, and `Nav.Step` resets the path on every flip (`:409-417`).
- H2f: inconsistent height limits (`SM:686,703` 3.5; `SM:635` 4.5; `CombatSimulation:180` 45 only drops the target).

**Do, in order:**
1. **Walkable whitelist.** During the room build, tag walkable geometry (terraces, decks, ramps, stairs, landings, bridge decks, hidden walking proxies) with CollectionService `NavWalkable`. `Nav.Ground` and `Support` raycast with an Include filter of `{workspace.Terrain, NavWalkable parts}`. Props stay obstacles for the body Blockcast only. Audit `TowerRoomBuilder` and `TowerSetPieces/*` so walkable set pieces get tagged. Follow the existing Include pattern in `TowerFloorService.commit` and `TowerEncounterRuntime.findGrounded`.
2. **Forgiving probe.** Spherecast (r ≈ 0.7) from feet + step-up. Accept `Normal.Y >= 0.5` on Terrain hits; on a steep first hit, continue below it once. The shoulder test passes with 3 of 4 rays. Step-up is 3.0 on Terrain only; stairs stay at 1.
3. **Stuck watchdog** (shared by follow and patrol), as a pure module `Combat/StuckWatchdog.luau`:
   - Trigger: `NoProgressSeconds >= 3 and RouteLag > 6`, or status UNREACHABLE.
   - Ladder: (a) clear nav and use the lateral escape; (b) `PlaceNear` on the last walkable trail sample (follow) or the next tour waypoint (patrol), with a blink VFX on the client.
   - At most once per 6 s per hero. Never during that hero's telegraph or within 2 s of a boss/Alpha wind-up (no free dodge). Log it via `TowerTelemetry`.
   - Also implement the documented vertical recovery when the gap is over 45 studs.
4. **Locate tolerance.** On `DirectTerrain` floors, flat nodes ≤ 2.5 and connectors ≤ 3.5. Add RouteKey hysteresis: don't reset the path when the key flips between adjacent nodes and the goal is unchanged.
5. **Trail samples.** Mark a sample `WalkableFromPrev=false` when it is more than 2.2 studs above the previous one, so heroes use the graph instead of chasing prop tops.
6. **Reachable follow anchor** (from PR-1). While the Master is airborne or on a surface heroes can't reach (`CanShortcut(lastWalkableSample, supported)` fails, or dy > 2.2 to the previous sample), anchor the formation on the **last walkable trail sample** instead of `Support` (`HeroNavigation:151` picks the highest hit near the Master, which can be a crate or railing). In `ResolveSlotGoal`, reject candidates whose Y differs from the reachable base by more than the step-up height.

**Perf guard:** `RouteCost` runs a full route search per candidate mob per hero per tick (up to 48 × 5 × 10 Hz × 6 squads). Precompute node-to-node costs per floor when the room is built.

**Tests:** spec the watchdog ladder and rate limit; extend `squad-movement.spec` with QA cases 6–8. Studio: QA checklist **B** on floors 1, 6, 11, 16, 21, 25, 26, 31, 36, 41, 46 with `tests/studio-tower-assigned-baseline.luau`. Pass: no hero has `NoProgressSeconds > 10`, and every camp is visited in 5 minutes.

---

## PR-3 `fix(squad): loot tracker shows what was actually credited`

**Root cause (display only; payouts are correct, `PayoutClaims` prevents double pay):** `TowerFloorService.RecordSquadEarnings` (`:51-63`):
- It is throttled to one send per 30 s, sent only when a later kill lands, and never flushed. Recall/reassign throws away the unsent tail (`:352-353`).
- It skips every kill while the Master is on the squad's floor (`s.FloorId == floorId`), so hybrid is invisible.
- It tracks Gold and Gems only, not Hero XP, Promotion Stones (`CombatSimulation:3811-3816`), Pass XP (`:3810`) or boss Gold.
- Squad kill Gold also goes into the Master's own run when they are on another floor (`CombatSimulation:3808`, `TowerRunService:45`), so it shows twice.
- The client drops a receipt that arrives before the assignment update (`Store.luau:66`) and clears it on any assignment change (`:60`).

**Do:**
1. New pure `Shared/Util/DispatchLedger.luau`: `New(assignmentId, floor, now)`, `Add(ledger, kind, amount)`, `Snapshot`, `Final(reason)`, plus revision handling. Kinds: `Gold, Gems, HeroXp, Stones, PassXp, Kills, Bosses, Reruns, Wipes, RelicsBanked, RelicGold, RelicGems`. Track `Totals`, `Run` (the current rerun), `LastRun`.
2. Server: create the ledger on ASSIGN (`TowerFloorService:353`), keyed by assignment, not by location. Record at the **exact credit points, after all multipliers, wherever the Master is**: kill Gold/Gems (`CombatSimulation:3805-3807`), Stones (`:3814`), Pass XP (the amount `AddPassXp` actually granted), Hero XP (the amount `GrantCombatXP` granted; verify the return field), boss payouts, and hybrid relic banks (`RelicService.server.luau:833`).
3. Push a reliable `SquadLedger` remote, coalesced to at most 1 Hz when dirty, carrying `Revision`. Always send a final ledger with `Ended = reason` before clearing on RECALL, reassign, empty roster, raid entry or wipe-recall.
4. Call `TowerRuns.AddEarnings` for squad kills **only when `masterHere`**, so the run toast and the ledger never overlap.
5. Client: `Store.SquadLedger`, accepted by `AssignmentId`/`Revision` and buffered if it arrives before the assignment. Keep the last final ledger for the summary. The current `ViewSquadBar` second line reads from it (the full UI is in PR-7).

**Tests:** `tests/dispatch-ledger.spec.luau`, QA cases 21–25. Studio: QA checklist **C** (Guard Post off, no potions, ledger delta = profile delta over 3 minutes, including a hybrid minute and a recall 10 s after a report).

---

## PR-4 `feat(squad): squads walk a preset camp route per floor`

**Why today's tour fails** (`analysis/backend-pathing.md` §3): eb129e0d only changed target choice, and movement still goes through PR-2's broken walker. The tour also has its own faults:
- One unreachable mob pins the squad, because a mob is dropped only after **every** hero rejects it (`SM:992-1026`, `:1141`).
- The tour index jumps back to the camp of any chosen mob (`SM:1199-1203`), so the squad ping-pongs.
- Committed heroes ignore attackers on the way (`HeroTargeting:219-221`, `:283`).
- Camps are ordered by flat distance (`SM:893-922`).
- The walk branch only runs when nothing on the floor is alive (`SM:1227-1241`).
- `refPos` goes stale when everyone is stuck (`SM:1033-1070`).

**Data (`TowerLayout`):**
```lua
-- AUTHORED[n].SquadTour = { "BASIN_WEST", "WEST_GALLERY", ... }   -- camp ids in order; never the Apex
-- AUTHORED[n].SquadTourVia = { ["A>B"] = { platformIds } }          -- optional leg override
export type TourStop = { CampId: string, Platform: string, X: number, Y: number, Z: number, Radius: number }
export type SquadTour = { Stops: {TourStop}, Legs: {{Vector3}}, ApexLegs: {{Vector3}}, Apex: Vector3 }
function Layout.SquadTour(index: number, floorId: number?): SquadTour
```
- Build legs like `Layout.PatrolRoutes` (`TowerLayout.luau:5291-5399`) or from `TowerNavigationGraph.Route`, so each waypoint is a connector endpoint or platform centre.
- Floors without `SquadTour` use a generated order: nearest-neighbour plus 2-opt on **graph route cost**, starting at the camp nearest the Basin arrival, loop closed, deterministic.
- Optionally author `SquadTour` for already-redesigned floors in the same PR.

**Movement: a "virtual Master".** A server anchor walks `Legs[i]` at hero base speed, using a looping `PatrolPath` walker. Heroes follow it with the existing `PlanActiveFollow` trail and formation code. The anchor waits while the squad's median `RouteLag > 12`. A hero 40+ route-studs behind is handed to the watchdog (PR-2).

**State machine:** new pure `Combat/SquadPatrol.luau`.
```
TOUR(i)    anchor walks Legs[i]; at Stops[i+1]: alive members -> ENGAGE else TOUR(i+1)
ENGAGE     targets = this camp's members; exit when none alive, or 30 s with no damage dealt (skip camp this lap)
INTERRUPT  a mob targeting a squad hero within 40 studs of the anchor: fight it, then resume the same leg
LOOP       after the last stop: Lap += 1, TOUR(1)
```
Remove the `SM:1199-1203` index rewrite. The tour index only advances through the state machine.

**Tests:** extend `tests/tower-layout-variants.spec.luau`. On all 50 floors: every non-Apex camp appears exactly once, ids are valid, consecutive waypoints share a platform or connector (`Graph.Locate`), and every ApexLeg reaches the Apex. New `squad-patrol.spec.luau` covers transitions, the no-ping-pong rule, interrupt/resume and stall skip, plus QA case 9. Studio: QA **B** steps 2–3 and **D** step 1.

---

## PR-5 `feat(squad): unattended squads kill the boss and rerun the floor`

Extends the PR-4 machine:
```
TO_BOSS    squadProgress.Kills >= Required and now >= NextBossTryAt: walk ApexLegs[stop]; summon -> BOSS
BOSS       focus the boss; ignore camps.
           boss dies  -> RERUN
           wipe/reset -> Attempts += 1; NextBossTryAt = now + 30 s * Attempts; TOUR(nearest stop)
           3 failures -> HOLD_BOSS: farm camps only, footer "Boss too strong · visit to fight"
RERUN      squadProgress = TowerProgress.CreateProgress(floor); clear this owner's surge entries;
           revive downed heroes; resume TOUR from the stop nearest the Apex.
           Do NOT rebuild the room, call ResetCamps or EnsureRoom, or teleport.
```
The state machine is the same whether or not the Master is present. Presence switches only three things:

| | Master on floor (hybrid) | Master absent (unattended) |
| --- | --- | --- |
| Kill progress store | the Master's `ActivePlayerProgress` (today) | new `SquadProgress[player]` keyed by floor (one table per player today, `CombatSimulation:3831`, so the Master's progress elsewhere must not be overwritten) |
| Relics | drop as today | none (PR-6 pays the share) |
| Boss reward branch | today's loop (`:3856-3953`) | new unattended branch (below) |

**Unattended boss payout** (owners with `SquadAssignment == mob.FloorId`, `FloorId ~= mob.FloorId`, and squad damage ≥ 3%):
- Gold: repeat-kill boss Gold × `UnattendedBossGoldShare` (new key, **0.5**).
- Gems: the D4 rule (35% of active boss Gems EV) via PR-6's helper.
- Relic: none (it goes into the PR-6 share).
- Promotion Stones: 50% of the repeat chance.
- Pass XP: routed through the existing daily combat soft cap (boss Pass XP of 60 / 150 is uncapped today, `BattlePassConfig:47-49`).
- Defensive assert `mob.FloorId <= profile.HighestClearedFloor`, else no payout and a log line. The Studio `UnlockAllFloors` flag bypasses `TowerRequestPolicy:7`.
- Never call `ReportProgress("FloorCleared")`, `RecordFloorClear`, `RecordBiomeBossClear`, first-clear rewards or news posts.

**Fix along the way (these become routine with this feature):**
- `resetPlayerTowerEncounter` / boss cleanup (`CombatSimulation:3446-3467`, `:3454-3461`) despawns a boss that an assigned squad is fighting when the last Master leaves. Count assigned squads as occupants. When the Master leaves hybrid, hand their progress to `SquadProgress` instead of dropping it.
- Recall can lock forever (`TowerFloorService:475-482`, `CombatSimulation:4222-4228`): squad heroes keep respawning, so the boss never dies. Allow RECALL during an unattended boss fight; `CombatResets` heals the boss.
- `summonFloorBoss` (`:3425-3444`) toasts "Defeat it to open Floor N" wherever the Master is. Send a squad-scoped message instead.
- Kill credit on late arrival: in hybrid, boss rewards use the cumulative `DamageLedger` (`:3856-3862`), so popping in at 1% HP collects full rewards for an unattended fight. Split the ledger by presence and count only damage dealt while the Master was present for the active branch.
- Surge packs ignore the 48-mob budget (`TowerEncounterRuntime:540-575`). Unattended squads get no surge packs.

**Payload:** reliable `SquadPatrolState`, at most 1 Hz plus every phase change, carrying `Revision`. Fields are in `analysis/frontend-ux.md` §2.2: `Phase, Route[{Letter, Name, X, Z, Elite}], CampIndex, CampsClearedThisLap, Lap, Kills, RequiredKills, BossName?, BossHpPermille?, BossResets, Rerun, NextRerunAt?, RespawnAt?, MasterPresent, RelicsEnabled`. `Route` is sent once per assignment.

**Tests:** new pure `Combat/AssignedRunRules.luau` plus `assigned-run.spec.luau`, QA cases 10–20. Studio: QA **D, E, G, H, I, K**.

---

## PR-6 `feat(economy): passive squads earn 50% Gold / 35% Gems of active`

**Rule (D4, D5):** per unattended kill (Regular, Elite and boss alike):
```
activeGoldEV = killGold + RelicGoldEV(floor, role)        -- base rates, no streak, same multipliers (Market, potions, friend boost)
activeGemsEV = killGems + RelicGemsEV(floor, role)
passiveGold  = max(killGold, PassiveGoldShare * activeGoldEV)
passiveGems  = max(killGems, PassiveGemShare  * activeGemsEV)
```
- New keys: `PassiveGoldShare` and `PassiveGemShare`. Ship the code with **default 0** so it lands behind keys, then set **0.50** and **0.35** in the same release config (PR-9 rollout).
- `max(...)` means passive never earns less than today. On low floors, where relic EV is small, kill rewards may already exceed the share, so the buff matters most from mid floors up.
- There is no time decay and no AFK falloff (D5).
- Add `TowerFloorConfig.RelicGoldEV` / `RelicGemsEV(floorId, role)`, pure and specced: `RelicChance × Σ P(tier) × biome payout × RelicFloorMultipliers(floor)`, using the same Gem scale rule as live relics (`RelicConfig.luau:287-293`).
- Apply it after the existing `killGold` computation (`CombatSimulation:3805`) in the `not masterHere` branch only. Hybrid and active are untouched (D3).
- Don't change the kill reward tables. `FrontierIncome` prices the Fortress Tree, Gold packs and the Guard Post share from them.
- No Hero XP change (XP is the pacing gate).

**Expected at F20** (model: 30 Regular + 3 Elite kills/min, 1 relic/min, squad kill rate about 85% of commanded; see `analysis/economy-fun.md` §4): active base ≈ 19.7k Gold / 217 Gems per min. Passive today ≈ 7.1k / 47 (≈ 36% / 22% of base). Passive new ≈ 8.4k / 64 (50% / 35% × 85% kill rate). Hybrid is unchanged at about active × kill rate. Order stays active > hybrid > passive because hybrid gets 100% of relic EV plus the streak.

**Tests:** `tests/loot-presence.spec.luau`, QA cases 26–28, rewritten for this rule:
- `passiveGold == max(killGold, 0.5 × activeGoldEV)` on floors 1..50 × REGULAR/ELITE/BOSS.
- passive ≤ hybrid ≤ active.
- `FrontierIncome` is unchanged when the keys flip.
- No `RelicBanked` Pass XP or quest progress from the passive share.

---

## PR-7 `feat(ui): squad patrol bar, route, ledger and hybrid relic chip`

Full spec: `analysis/frontend-ux.md` §2. Keep the gothic HUD rails and the Grimoire look (standing decision). Reuse `Hud/Components`, `Kit.Bar`, `CurrencyChip`, `Kit.Notify`, `Kit.Confirm`, `Kit.Tooltip` and `GrimoireIcons`.
1. **Patrol bar:** rebuild `Components.ViewSquadBar` (`Hud/Components.luau:1091-1113`) as a Grimoire `HudCard`. Collapsed: `F12 · CAMP C · 3/6`, boss bar (progress → boss HP → rerun countdown), Gold/h chip, `VIEW (V)`, `VISIT`, expand. State strings are in table §2.3, including `STALLED` with the "Boss too strong" callout.
2. **Expanded sheet:** route strip of camp chips A…F (done / current / upcoming, Elite pip, crimson boss diamond), boss row, run row (`RUN 5 · 3m 12s`, avg/best), ledger (since assigned + per hour, this run, last run, kills/bosses/reruns/wipes, plus a hybrid relic row), and `VISIT SQUAD` / `VIEW` / `RECALL`. RECALL becomes a Travel button with a Soft confirm.
3. **Hybrid relic chip** (always visible): `RELICS OFF` (slate, away) / `RELICS ON` (gold) / `SATCHEL 2/4` / `SATCHEL FULL · BANK AT SANCTUARY`. In the Floor Selector, `GO TO FLOOR 12` reads `JOIN SQUAD · F12` on the squad's floor.
4. **Toasts:** `Boss soon|Floor 12 · Visit for its relic` at 80% progress while away (once per run, VISIT pulses). `Squad recalled` receipt toast on assignment end (final ledger). `Floor 12 cleared by your squad · run 3`. Don't show "relic missed" toasts (punitive).
5. **In-world route** in squad view `[V]` or while on the floor: client Beams between camp anchors plus letter BillboardGuis, culled beyond about 250 studs and hidden while a window is open.
6. **Phones and console:** a collapsed chip with a bottom sheet and 44 px targets. Check whether D-pad Up is free for squad view.
7. **Returning players:** a one-time "While you were away" auto-expand when the patrol bar is shown again after 10 or more minutes away.

Verify in Studio on desktop plus the phone and console device emulators. Update GDD §4.6 / §4.6.1.

---

## PR-8 `fix(loot): pre-existing contested-loot and onboarding bugs`

These are independent of the features, but the features make them common:
1. **Lost boss relic** (`CombatSimulation:3911`): when the killer's owner is absent, give the boss relic to the present participant with the highest damage share. Never drop it.
2. **Duel-proof thief:** a Master whose squad is on another floor can pick up and steal relics (`RelicService:493`), but every duel fails with "no heroes standing on this floor" (`CombatSimulation:1546-1555`). Fix: a Master can't pick up *another Master's* relic without at least one standing hero on that floor (`carry-steal` / `relic-satchel` spec, QA case 30).
3. **Onboarding:** `StandingHeroes` (`CombatSimulation:4385`) counts heroes on any floor, so the Rival lesson can start and then fail. Filter by floor (`onboarding-guide.spec`, QA case 31).
4. **Test hygiene:** add `afk-facility.spec` to `run.ps1`. `phase2-defeat-rules.spec` and parts of `phase2-floor-loop.spec` re-implement logic inline, and the leash test asserts 105 while production uses 1000. Point them at production modules.
5. **Stale docs:** `StatBalance.luau:226-227` and GDD §2.5 item 2 still mention the removed first ten-pull Superior guarantee (`OnboardingService.luau:63-66`).

Studio: QA **F** (2-player hybrid and duels, including the porter-immunity case).

---

## PR-9 `feat(economy): 5% streak and launch economy preset`

1. `TowerHardcoreConfig.StreakBonusPerFloor = 0.05` (D2). Update the comment at `TowerRun.luau:80` and the GDD §2.5 streak text. The portal hint (`TowerRun.PortalHint`) reads the config, so check that its copy still makes sense.
2. **Economy preset rollout (config, D1).** The 1-hour floor-20 run comes from the live Gem faucet (about 10–14k Gems / 115–160 pulls in hour 1), steep rarity multipliers, and a loose Rift Attunement cap, not from pity. Enable, in `docs/balance/LAUNCH_PRESET.md` order: `GemReanchor` (+ `ReanchorGemScale 1`), `UnifiedCurve`, `AttunementPerHero`, `AttunementHeadroom 1.13`. **Only then** `BannerSoftPity` + `WishlistSpark 300`. Never enable `BannerSoftPity` without `GemReanchor`.
3. Set `PassiveGoldShare 0.50`, `PassiveGemShare 0.35` and `UnattendedBossGoldShare 0.5` (after PR-5 and PR-6 land).
4. **Verify:** repeat the designer's 1-hour fresh-account run with all keys on. Target: pity (120 pulls) is not reachable in hour 1 (expected about 70–80 pulls), and F20 takes 3 hours or more. If F20 still falls in under about 3 hours, raise the reserve pity option to the designer. Don't build it unasked.

---

## 3. Stretch: fun factor (only after PR-1…PR-7; each is its own PR)

| Idea | Est. |
| --- | --- |
| **Dispatch Ledger** with a wax seal, one line per hero in their own voice, on recall | ~2 d |
| **Raven** from the tower when the squad kills a boss while you're away | 1–2 d |
| **Streak heraldry**: a banner unfurls over the Sanctuary at streak 5/10/20, and `TowerStreakHud` turns crimson at cap | ~2 d |
| **Pennants** on the hub tower marking the floor your squad holds | 2–3 d |

Dropped by decision: Porter's Due chain bonus (hybrid kept as-is), Supplies decay / resupply prompt (no decay).

## 4. Open questions that don't block PR-1…PR-4

- The jump float and the dominant Y-axis cause still need a Studio repro on the designer's floor. Ask which floor and props.
- PR-6 numbers come from a model (30 kills/min, 1 relic/min, 85% squad kill rate). Measure after PR-4/PR-5 and retune the two keys if needed.
- `Hero XP` granted-amount field name from `GrantCombatXP` (PR-3).
- Persisting the last ledger across rejoin is out of scope. Say so in the GDD.
