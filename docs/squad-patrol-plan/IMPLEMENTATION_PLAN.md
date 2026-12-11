# Squad Pathing & Loot: Implementation Plan

Audience: an implementation agent. The human summary is `README.md` in this folder. The evidence (file:line findings, rationale, math) is in `analysis/`:

| File | Owner area |
| --- | --- |
| `analysis/backend-pathing.md` | jump float, Y-axis pathing, camp finding, patrol state machine, unattended rules |
| `analysis/frontend-ux.md` | loot tracker root cause, patrol/hybrid UI spec, payloads |
| `analysis/qa-qol.md` | regression map, 33 spec cases, Studio checklists A–K, exploits, QoL |
| `analysis/economy-fun.md` | pity math, streak, passive/hybrid/active ratios, fun ideas |

The analysis files are the analysts' original proposals. Where they disagree with §1 (Supplies decay, streak power-ratio, rerun decay and Gem share, hybrid death rules, Porter's Due, the 35%/15% cache), **§1 wins**.

**Scope change (2026-12-09):** the squad patrol and preset camp route (old PR-4), unattended boss kills and reruns (old PR-5) and the passive buff (old PR-6) are out of this plan. Squad patrol is being built separately with a different approach, so the route parts of PR-7 are gone too. The PR numbers are kept so earlier references stay valid.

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
| D4 | *Out of this plan (old PR-6 removed).* **Passive (unattended) = 50% Gold / 35% Gems of active**, measured against an active player's base rate on the same floor (kill + relic EV, no streak). |
| D5 | *Out of this plan (old PR-6 removed).* **No decay** on passive income. No "Supplies" timer and no time-based falloff. |
| D6 | *Out of this plan (old PR-5 removed; squad patrol is built separately).* Unattended squads **can** summon and kill the floor boss (Alpha and Biome Boss) and auto-rerun, but **only on floors the Master already cleared**. Unattended clears never unlock floors, never fire `FloorCleared`, never touch the streak, and never post news. |
| D7 | The server jump imitation is removed. The squad's hop becomes a client cosmetic. |

## 2. PR order and dependencies

```
PR-1 jump float ──> PR-2 Y-axis pathing
PR-3 loot ledger ──> PR-7 squad bar, ledger and relic chip
PR-8 pre-existing loot/duel bugs (independent)        PR-9 streak + economy preset (independent, config-heavy)
```

PR-1, PR-3, PR-8 and PR-9 can run in parallel; they touch different files. PR-1 and PR-2 both edit `HeroNavigation.luau`, so land PR-1 first. PR-7 needs the ledger payload from PR-3; its squad status (camp, boss, rerun) comes from the separate squad patrol work.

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
3. **Stuck watchdog**, as a pure module `Combat/StuckWatchdog.luau`:
   - Trigger: `NoProgressSeconds >= 3 and RouteLag > 6`, or status UNREACHABLE.
   - Ladder: (a) clear nav and use the lateral escape; (b) `PlaceNear` on the last walkable trail sample, with a blink VFX on the client.
   - At most once per 6 s per hero. Never during that hero's telegraph or within 2 s of a boss/Alpha wind-up (no free dodge). Log it via `TowerTelemetry`.
   - Also implement the documented vertical recovery when the gap is over 45 studs.
4. **Locate tolerance.** On `DirectTerrain` floors, flat nodes ≤ 2.5 and connectors ≤ 3.5. Add RouteKey hysteresis: don't reset the path when the key flips between adjacent nodes and the goal is unchanged.
5. **Trail samples.** Mark a sample `WalkableFromPrev=false` when it is more than 2.2 studs above the previous one, so heroes use the graph instead of chasing prop tops.
6. **Reachable follow anchor** (from PR-1). While the Master is airborne or on a surface heroes can't reach (`CanShortcut(lastWalkableSample, supported)` fails, or dy > 2.2 to the previous sample), anchor the formation on the **last walkable trail sample** instead of `Support` (`HeroNavigation:151` picks the highest hit near the Master, which can be a crate or railing). In `ResolveSlotGoal`, reject candidates whose Y differs from the reachable base by more than the step-up height.

**Perf guard:** `RouteCost` runs a full route search per candidate mob per hero per tick (up to 48 × 5 × 10 Hz × 6 squads). Precompute node-to-node costs per floor when the room is built.

**Tests:** spec the watchdog ladder and rate limit; extend `squad-movement.spec` with QA cases 6–8. Studio: QA checklist **B** on floors 1, 6, 11, 16, 21, 25, 26, 31, 36, 41, 46 with `tests/studio-tower-assigned-baseline.luau`. Pass: no hero has `NoProgressSeconds > 10`.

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

## PR-7 `feat(ui): squad bar, ledger and hybrid relic chip`

Full spec: `analysis/frontend-ux.md` §2, minus its route parts (camp chips, camp letters, in-world route). Squad status (current camp, boss, rerun) is read from whatever the separate squad patrol work exposes; this PR doesn't add a patrol payload. Keep the gothic HUD rails and the Grimoire look (standing decision). Reuse `Hud/Components`, `Kit.Bar`, `CurrencyChip`, `Kit.Notify`, `Kit.Confirm`, `Kit.Tooltip` and `GrimoireIcons`.
1. **Squad bar:** rebuild `Components.ViewSquadBar` (`Hud/Components.luau:1091-1113`) as a Grimoire `HudCard`. Collapsed: `F12`, boss bar (progress → boss HP → rerun countdown), Gold/h chip, `VIEW (V)`, `VISIT`, expand. State strings are in table §2.3, including `STALLED` with the "Boss too strong" callout.
2. **Expanded sheet:** boss row, run row (`RUN 5 · 3m 12s`, avg/best), ledger (since assigned + per hour, this run, last run, kills/bosses/reruns/wipes, plus a hybrid relic row), and `VISIT SQUAD` / `VIEW` / `RECALL`. RECALL becomes a Travel button with a Soft confirm.
3. **Hybrid relic chip** (always visible): `RELICS OFF` (slate, away) / `RELICS ON` (gold) / `SATCHEL 2/4` / `SATCHEL FULL · BANK AT SANCTUARY`. In the Floor Selector, `GO TO FLOOR 12` reads `JOIN SQUAD · F12` on the squad's floor.
4. **Toasts:** `Boss soon|Floor 12 · Visit for its relic` at 80% progress while away (once per run, VISIT pulses). `Squad recalled` receipt toast on assignment end (final ledger). `Floor 12 cleared by your squad · run 3`. Don't show "relic missed" toasts (punitive).
5. **Phones and console:** a collapsed chip with a bottom sheet and 44 px targets. Check whether D-pad Up is free for squad view.
6. **Returning players:** a one-time "While you were away" auto-expand when the squad bar is shown again after 10 or more minutes away.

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

**Status (2026-12-11):** step 1 ships alone. Steps 2–3 are on hold: after this plan was written, `main` tripled kill Gold and Gems (`TowerFloorConfig.KillGemMultiplier = 3`), and `GemReanchor` leaves kill Gems alone because sent squads earn them too. With every preset key on, the econ model (`ECONOMY_ESTIMATES.md` §3.1) still gives about 116 pulls/hr on F1 and 163/hr on F20 (live: 156 and 230), so the 70–80 hour-1 pulls target is out of reach without a designer call on kill Gems. The model's `--verify` also fails on `main` (F10 survival), so rerun it after the combat rework is folded in.

1. `TowerHardcoreConfig.StreakBonusPerFloor = 0.05` (D2). Update the comment at `TowerRun.luau:80` and the GDD §2.5 streak text. The portal hint (`TowerRun.PortalHint`) reads the config, so check that its copy still makes sense.
2. **Economy preset rollout (config, D1).** The 1-hour floor-20 run comes from the live Gem faucet (about 10–14k Gems / 115–160 pulls in hour 1), steep rarity multipliers, and a loose Rift Attunement cap, not from pity. Enable, in `docs/balance/LAUNCH_PRESET.md` order: `GemReanchor` (+ `ReanchorGemScale 1`), `UnifiedCurve`, `AttunementPerHero`, `AttunementHeadroom 1.13`. **Only then** `BannerSoftPity` + `WishlistSpark 300`. Never enable `BannerSoftPity` without `GemReanchor`.
3. **Verify:** repeat the designer's 1-hour fresh-account run with all keys on. Target: pity (120 pulls) is not reachable in hour 1 (expected about 70–80 pulls), and F20 takes 3 hours or more. If F20 still falls in under about 3 hours, raise the reserve pity option to the designer. Don't build it unasked.

---

## 3. Stretch: fun factor (only after PR-1, PR-2, PR-3 and PR-7; each is its own PR)

| Idea | Est. |
| --- | --- |
| **Dispatch Ledger** with a wax seal, one line per hero in their own voice, on recall | ~2 d |
| **Raven** from the tower when the squad kills a boss while you're away | 1–2 d |
| **Streak heraldry**: a banner unfurls over the Sanctuary at streak 5/10/20, and `TowerStreakHud` turns crimson at cap | ~2 d |
| **Pennants** on the hub tower marking the floor your squad holds | 2–3 d |

Dropped by decision: Porter's Due chain bonus (hybrid kept as-is), Supplies decay / resupply prompt (no decay).

## 4. Open questions that don't block PR-1…PR-3

- The jump float and the dominant Y-axis cause still need a Studio repro on the designer's floor. Ask which floor and props.
- PR-7: which squad status fields (current camp, boss HP, rerun countdown, stalled) the separate squad patrol work exposes, so the bar can read them.
- `Hero XP` granted-amount field name from `GrantCombatXP` (PR-3).
- Persisting the last ledger across rejoin is out of scope. Say so in the GDD.
