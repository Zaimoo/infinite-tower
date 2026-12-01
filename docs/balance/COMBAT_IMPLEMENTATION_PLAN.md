# Combat Implementation Plan: From the Fight Simulator to the Game

**Status:** draft, 2026-12-01. Nothing here is in the game yet.

**Source:**

- `ECONOMY_ESTIMATES_PLAN.md` §4 (v4.1) says what to change and why.
- `ECONOMY_ESTIMATES.md` §2.3 is the fight simulator's output.

**Scope:** boss and Alpha combat only. Economy, pacing and store changes stay in `ECONOMY_ESTIMATES_PLAN.md` §5–6.

This document turns the simulator's v4 candidate set into game work. It covers which files change, in what order, behind which switches, and how each step is tested and judged.

---

## 1. What the player will notice

| Today | After this plan |
| --- | --- |
| AFK squads clear on-curve bosses (`100%` in the simulator) | AFK clears about `40%`, an average player about `70%`, a skilled player `100%` |
| Sprinting out of every circle (or standing off and shooting) clears bosses with no risk | Circles follow their target until `0.8 s` before impact. Bosses leap onto a squad that stays out of reach, and enrage at `120 s` |
| Recall every `6 s` answers every Signature | Recall every `~15 s`; one per two Signatures, so it is a choice. Timing it well ("Perfect Recall") pays off |
| Signatures hit `1.2–1.4x` a basic | Signatures take about half a typical hero's HP. One never downs a full-HP hero |
| Phase 2 does nothing | From `55%` HP, Signatures come faster, and from Biome 3 they chain |
| Pulling the squad into the arrival sanctuary heals it mid-fight; the boss keeps its damage | Sanctuary healing pauses in fights, and a boss that loses you heals back to full |
| Being stronger means faster fights | Unchanged. Boss stats stay fixed per floor, so stronger squads still take smaller hits and kill faster, up to a `2.5x` Attunement cap |

---

## 2. Ground rules for every PR

1. **One PR per step, each branched from `main` after the previous one merged.** No stacked PRs. Conventional commits (`feat(combat): ...`).
2. **Every behaviour change ships behind a `CombatTuning` key (Section 4).** Its default is today's live value, so merging changes nothing until the key is turned on. The one exception is the exploit fix (Step 2), which ships on.
3. **The server stays authoritative.** Clients only draw. New client-visible data (telegraph lock, enrage timer) goes out on existing remotes, and the server validates nothing new from clients.
4. **GDD in the same PR:**
   - §2.3 and §5 / §5.3 for boss behaviour;
   - §4.4 for skills;
   - §4.5 for Recall, sprint and Overdrive;
   - §8.1 for any message change.
5. **Each PR includes:**
   - a `tests/*.spec.luau` case, added to `tests/run.ps1`;
   - a Studio bench run (`tests/studio-boss-bench.luau`), noted in the PR description;
   - a fight-simulator setting that matches it (`tools/econ-model/combat.py`), so `--verify` keeps describing the game.
6. **Telemetry first.** Each step says which `tower_boss_fight*` numbers should move. A key is not raised past a test group until they do.

---

## 3. Order and dependencies

| Step | What | Simulator ID | Size | Depends on |
| ---: | --- | --- | :---: | --- |
| 0 | Measurement: telemetry, fight simulator, Studio bench (branch `feat/balance-phase0-combat-model`) | – | done | – |
| 1 | `CombatTuning` switchboard (ConfigService plus Studio overrides). Built in PR #383 (`feat/combat-tuning`). After both PRs merge, `BossFightTracker` calls `Reached(player)` and supplies `CanRefresh` | – | S | 0 |
| 2 | Exploit fixes: sanctuary and leash resets. Merged in PR #387 (`CombatResets`) | C6 | S | 1 |
| 3 | Recall rework: cooldown, shorter pause, landing spot, Perfect Recall. Merged in PR #388 (`RecallRules`) | C1, C1b, C1c, C2 | M | 1 |
| 4 | Per-action timings in `AttackTimeline` (refactor, no behaviour change). Merged in PR #389 | – | S | 1 |
| 5 | Telegraph lock: circles track until `0.8 s` before impact. Built on `feat/combat-telegraph-lock` (`AttackTimeline.LockAt`/`Track`) | C12 | M | 4 |
| 6 | Wind-ups shorten with depth. Built on `feat/combat-windup-ladder` (`WindupLadder`) | C4 | S | 4 |
| 7 | Boss damage and HP curve: heavy Signatures, fixed fight length. Built on `feat/combat-boss-curve` (`BossCurveRules`, `StatBalance.BossCurveStats`) | C3, C3b, C3c | M | 1; ramp the key only with 2, 3 and 9 live |
| 8 | Real Phase 2. Merged in PR #390 (`BossPhaseRules`) | C5 | S | 1 |
| 9 | Anti-kite: gap-closer leap and enrage. Built on `feat/combat-anti-kite` (`AntiKiteRules`) | C14, C15 | M | 4, 5 |
| 10 | Mercy buff after 3 failed attempts. Version 1 built on `feat/combat-mercy-buff` (`MercyRules`) | C10 | S | 0 (attempt counter) |
| 11 | Signature answer for every archetype (no-Healer lock). Built on `feat/combat-signature-answer` (Rally, `NoHealerRally`) | new | M | design first, then 7 |
| 12 | Attunement cap `2.5x` | C9 | S | the economy v3 Attunement reference change |
| later | Biome mechanic ladder; Master pressure experiment; no-sprint fallback | C8, C11, C13 | L | 5–9 |

Steps 2, 3, 4, 8 and 10 do not touch the same code and can be worked in parallel, each as its own PR off `main`.

---

## 4. Step 1: `CombatTuning` switchboard

**New module** `src/ReplicatedStorage/Shared/Config/CombatTuning.luau` (`--!strict`, tabs). It is one table of keys with today's values as defaults:

| Key | Default (live) | Target (simulator v4) | Used by |
| --- | --- | --- | --- |
| `RecallCooldown` | `6` | `15` (experiment: control `6`, variants `12` and `15`; then `15` vs `18`) | Step 3 |
| `RecallPacify` | `2` | `1` | Step 3 |
| `RecallLandingOffset` | `0` | `8` | Step 3 |
| `PerfectRecallGauge` | `0` | `20` | Step 3 |
| `TelegraphLockLead` | `0` (off) | `0.8` | Step 5 |
| `TelegraphWindupScale` | `false` | `true` | Step 6 |
| `SignatureDamageScale` | `0` | `1` (blends the live multipliers into the v4 ones) | Step 7 |
| `BossFightSeconds` | `0` (off) | `50` | Step 7 |
| `BossBasicShare` | `0` (off) | `0.125` | Step 7 |
| `BossPhase2` | `false` | `true` | Step 8 |
| `BossGapCloser` | `false` | `true` | Step 9 |
| `BossEnrageSeconds` | `0` (off) | `120` | Step 9 |
| `BossMercy` | `false` | `true` | Step 10 |
| `NoHealerRally` | `0` (off) | `0.10` | Step 11 |
| `BossResetHeal` | `true` (ships on) | `true` | Step 2 |
| `AttunementHeadroom` | live | tuned so the cap is `<= 2.5x` | Step 12 |

**Server reader** `src/ServerScriptService/Combat/CombatTuningService.luau`:

- **Values.**
  - On boot it reads `ConfigService:GetConfigAsync()` inside `pcall` for universe-wide values. It connects `UpdateAvailable` and calls `Refresh()` between fights, never during one.
  - For A/B keys it takes one `GetConfigForPlayerAsync(player)` snapshot per player, the same pattern as `OnboardingService.luau:137`. It calls `GetValue` only when the player first reaches a boss or Alpha fight, because the first `GetValue` enrolls the player and earlier calls would dilute the experiment.
  - `GetValue` can return `nil`, so every key falls back to its default.
  - In Studio the bench sets values with `ConfigService:SetTestingValue(key, value)` (it lasts for the play session), so features switch without the Creator Hub.
- **API.** `CombatTuning.Get(key, player?)`.
  - Boss-side rules use the boss's floor. When several Masters share a floor, they use the floor owner's arm, or the most conservative value.
  - Player-side rules (Recall, mercy) use the player's arm.
- **Client values.** Values the client needs (`TelegraphLockLead`, `BossEnrageSeconds`) are copied to player attributes and read by the renderer and HUD.

**Telemetry:** add the player's arm for each A/B key as a field, at most one per event, on `tower_boss_fight`.

**Test:** `tests/combat-tuning.spec.luau` covers defaults, overrides and the error fallback.

---

## 5. Step 2: Exploit fixes (C6), ships on

**Why:** confirmed in Studio. Pulling the squad into the Arrival sanctuary mid-fight healed it from `73%` to `100%` while the boss kept every point of damage. Pulling it past the leash gives a free break.

**Changes:**

1. **A boss that gives up heals.**
   - Where: `TowerEncounterRuntime.luau`, the `RESET` branch (around `:1156`).
   - When a boss or Alpha has had no target for `5 s`, reset it: `CurrentHP = MaxHP`, clear `Cooldowns`, `Phase = 1`, and broadcast so the HUD bar refills.
   - Track the clock as `m.OutOfCombatSince`.
2. **Sanctuary healing pauses in fights.**
   - Where: `CombatSimulation.server.luau`, the sanctuary heal (around `:3680`).
   - Skip healing for `8 s` after a hero took damage: stamp `LastDamagedAt` in `Damage` (around `:3339`).
   - Also skip it while the Master has an open boss fight (`BossFights.Fights[player]`).
3. **Recall cannot land in a safe zone mid-fight.**
   - Where: the Recall handler (around `:2034`).
   - If the Master stands in a `CombatSafe` zone and has an open boss fight, refuse with a toast ("Can't recall into the sanctuary during a boss fight").

**Tests:**

- A spec on the runtime reset (HP back to full after `5 s` with no target).
- A spec on the heal pause.
- The bench's `sanctuary` and `leash` probes must report `Exploit = false` and the boss's HP restored.

**Telemetry to watch:** `tower_boss_fight_detail` `sanctuary_seconds` falls to about 0. A boss reset now ends the fight with `tower_boss_fight` result `reset`, and the boss is back to full.

**GDD:** §2.5 (sanctuary) and §5.3.

---

## 6. Step 3: Recall rework (C1, C1b, C1c, C2)

Where: `CombatSimulation.server.luau`.

1. **Constants.** Replace `RECALL_COOLDOWN` and `RECALL_PACIFY_DURATION` (`:139-140`) with `CombatTuning.Get("RecallCooldown", player)` and `Get("RecallPacify", player)`. Today's cooldown is checked on `os.clock()`; keep it that way.
2. **Landing spot (C1c).**
   - Use the nearest live boss or Alpha the squad is fighting: the open `BossFights` entry's mob.
   - Land heroes at `masterPos + awayFromBoss * RecallLandingOffset` plus the usual `getFormationOffset(slot)`, through `HeroNavigation.PlaceNear` (it already handles walls).
3. **Perfect Recall (C2).** On Recall, before moving heroes:
   - For each living hero, check every tower mob action in `WINDUP` whose impact is within `0.5 s`.
   - If `AttackTimeline.Contains(action, mob, hero, definition)` is true at the hero's current position, the hero would have been hit. That hero gains `PerfectRecallGauge` stamina (capped at 100).
   - Send one "Perfect!" toast and VFX per Recall.
   - Expose a small helper on the encounter runtime, `Encounters:PendingImpactsOn(hero, within)`, so the sim does not reach into action internals.
4. **HUD.** The Recall button shows its new cooldown. The existing whistle cooldown UI reads the value from a player attribute.

**Tests:** a spec for the cooldown and pause values from `CombatTuning`, the landing offset direction, and the Perfect Recall window (`0.49 s` counts, `0.51 s` does not).

**Telemetry:** add a `perfect_recall` kind to `tower_boss_fight_detail`. Watch `dodge_recall` per fight. The simulator expects average players to Recall about `2–3` times a fight.

**GDD:** §4.5.

**As built:**

- The rules live in `ServerScriptService/Combat/RecallRules.luau` (pure), with `TowerEncounterRuntime:PendingImpactsOn(hero, within)`. Only Specials and Signatures count toward Perfect Recall, not basic attacks or ally casts, as in the simulator. A hit also needs line of sight, as an impact does.
- The tower's "Recall squad" action (`CanRecall`) uses the same cooldown.
- If the landing spot is in a sanctuary during a fight, the squad lands on the Master instead.
- The gauge goes to the skill gauge (`Stamina`), and the client gets a gold `WHISTLE_E_PERFECT` pulse plus a toast.
- `RecallPacify` is also a client key, so the squad panel's "Recalled" chip lasts as long as the pause.

---

## 7. Step 4: Per-action timings in `AttackTimeline` (refactor)

**Why:** Steps 5, 6 and 9 need a wind-up, aim or impact time that differs per cast. Today `AttackTimeline.Step` reads `definition.ImpactOffsetSeconds` and `definition.Range` / `Radius` from the shared kit.

**Change:**

- `AttackTimeline.Start` already copies `WindupSeconds`, `ImpactOffsetSeconds`, `Aim`, `Yaw`, `Range` and `Radius` onto the action. Make `Step` and `Contains` read those action fields instead of `definition`.
- Allow `Start` to take an optional `overrides` table (wind-up scale, lock lead).
- Keep the public message (`PublicAction`) the same.

**Tests:** extend `tests/tower-combat.spec.luau`. The same inputs must give the same results as before. Add a case where an action with a scaled wind-up impacts at the scaled time.


**As built:**

- `Start(actor, target, definition, now, overrides?)` copies `MaxLatenessSeconds` and `HalfArcCos` onto the action too. `Step` and `Contains` read the shape, range, radius, arc, impact time, recovery and lateness from the action. Only `DamageMultiplier` still comes from the kit.
- `overrides` takes `WindupSeconds` (absolute) and `WindupScale`. The impact moves with the wind-up, and the travel time is kept. The lock lead is left to Step 5, which adds `LockAt`.
- `TowerEncounterRuntime:Threats()` reports the action's `HalfArcCos`.
- `PublicAction` is unchanged: it already sends the action's `WindupSeconds` and `ImpactOffsetSeconds`.
- No `CombatTuning` key, because no caller passes overrides yet. The simulator needs no new setting: `combat.py` already times each cast on its own (`windup_ladder`, `aim_lock_lead`).

---

## 8. Step 5: Telegraph lock (C12)

**Why:** this turns dodging into timing. Today circles lock at the start, so any movement escapes, and sprinting escapes everything.

**Server:**

- `AttackTimeline.Start` stores `action.LockAt = StartServerTime + ImpactOffsetSeconds - lead` for `TARGET_DISC` and `ARC` shapes.
- **Before `LockAt`**, `Step` re-aims:
  - `TARGET_DISC`: `Aim` = the target's position.
  - `ARC`: `Yaw` faces the target.
- **At `LockAt`**, it freezes, and the runtime sends one `TowerAction` message of kind `LOCK` carrying the final `Aim` and `Yaw`.
- If the target dies or becomes safe, the action cancels, as today.

**Client:** `EnemyAnimationController.luau` (around `:146-240`).

- While `now < LockAt`, move the disc or arc to follow the target's rendered position. The target's `NetId` is in `message.Target`.
- On `LOCK`, snap to the server's aim and play a flash and a sound (add a `TelegraphLock` sound to `SoundCatalog`).
- `EntityRenderer.applyAction` passes `LOCK` through. Older clients ignore unknown kinds.

**Auto-evade:** `TowerEncounterRuntime:Threats()` already reports the live `Aim`, so heroes re-plan as the circle moves. The targeted hero will usually fail to escape a tracking circle, which is intended for bosses.

**Tests:**

- An `AttackTimeline` spec: the aim follows until `LockAt`, then stays.
- A hit at impact uses the locked aim.
- A `LOCK` message is sent once.

**Studio:**

- Bench `kite` policy, before and after.
- A phone check in Device Simulator: the lock flash must read clearly at `0.8 s`.

**GDD:** §5.3 and §8.1 (new `LOCK` action kind).

**As built:**

- `AttackTimeline.Start` takes `overrides.LockLeadSeconds` and stores `LockAt` (nil for other shapes, no lead, or a lead as long as the cast). `Step` calls `Track` until `LockAt`: a disc's `Aim` moves to the target, and an arc's `Yaw` (and the caster's) turns to face it. The step that crosses `LockAt` sets `Locked` and returns `"LOCK"` once, unless the impact lands in the same step. The server steps at 10 Hz, so the lock is at most `0.1 s` late.
- Scope: Biome Bosses and Alphas only (the boss-fight roles), not ordinary mobs or raid bosses. The plan did not name the scope. This matches the simulator, which only plays boss and Alpha fights, and the plan's "intended for bosses". `TowerEncounterRuntime:LockLead` reads `TelegraphLockLead` for the Master who summoned the boss, else the targeted hero's Master.
- `PublicAction` adds `LockAt` and `Locked`. The runtime sends the `LOCK` as an ordinary action message and counts it in `Metrics.Locks`. `BossFightTracker:ActionResolved` ignores it.
- Client: `EnemyAnimationController` pivots a tracking warning about its centre (disc) or its caster (arc) each frame, towards the target's rendered `RootPart` (`SetTargetResolver`, set by `EntityRenderer`). It follows until `LOCK` arrives, at most `0.5 s` past `LockAt`. `Lock` snaps to the server's aim, flashes every part white for `0.3 s`, adds an expanding ring and plays `TelegraphLock` (the sword-unsheath clip, pitched up). `EntityRenderer.applyAction` handles `LOCK` before the action-state machine, so a `LOCK` never ends the action.
- The simulator already models C12 (`aim_lock_lead`, `0.8` in the v4 set), so it needs no new setting.
- Not done: the Device Simulator phone check. Studio's viewport was not rendering during the bench, so the flash was checked headless (the controller driven by hand), not by eye.

---

## 9. Step 6: Wind-ups shorten with depth (C4)

- With Step 4 in place, `TowerEncounterRuntime` scales the wind-up when it starts a boss Signature or an Elite or Alpha Special.
- Biome index `b = (FloorId - 1) // 5 + 1`, and `t = clamp((b - 2) / 8, 0, 1)`:
  - Signature 1: `1.8 -> 1.2 s`.
  - Signature 2: `2.2 -> 1.4 s`.
  - Specials: `1.4 -> 1.0 s`.
  - Never below `1.0 s`.
- Pass it through Start's `overrides`.
- The client already animates from `WindupSeconds` in the message.

**Tests:** a spec that F10 keeps the live wind-ups and F50 uses the short ones.

**GDD:** §5.

**As built:**

- `ServerScriptService/Combat/WindupLadder.luau` (pure) holds the ladder, with the simulator's formulas (`combat.py` `build_kit`). Signatures move linearly to `1.2 s` / `1.4 s`. A Special is multiplied by `1 - t * 0.4/1.4`, so the Elite Special goes `1.4 -> 1.0 s` and the Alpha quake (also a Special, `1.6 s`) to about `1.14 s`. The floor is `1.0 s`, and no wind-up gets longer than the kit's.
- `TowerEncounterRuntime:CastOverrides` builds `Start`'s overrides for every hostile cast: the Step 5 lock lead (bosses and Alphas) plus `WindupSeconds` when `TelegraphWindupScale` is on. The key is read for the same Master as the lock (`TuningPlayer`). Raid bosses and raid adds keep their kits. The lock counts back from the shortened impact.
- No client change: `EnemyAnimator` and the telegraph warning already time themselves from the message's `WindupSeconds` and `ImpactOffsetSeconds`.
- The simulator already has `windup_ladder`, so it needs no new setting.

---

## 10. Step 7: Boss damage and HP curve (C3, C3b, C3c)

**Data only.** Boss stats stay **fixed numbers per floor**, never percentages of the player's HP.

1. **Signature multipliers.**
   - `FirstBiomeCombat.luau:113-131`: boss Signature 1 `1.2 -> 3.25`, Signature 2 `1.4 -> 3.9`.
   - Alpha Specials `1.3 / 1.2 -> 2.25 / 2.0`.
   - The same in the fallback kit at `TowerEncounterRuntime.luau:203`.
   - Blend with `SignatureDamageScale`: `live + (v4 - live) * scale`, so the key can ramp `0.25 -> 0.5 -> 1`.
2. **Boss HP and ATK.** In `StatBalance.GetTowerFloorStats`, only for `BOSS`:
   - `MaxHP = squadDPS x 0.75 x BossFightSeconds`. The anchor squad's DPS at 75% uptime is the same value the simulator uses.
   - `ATK = anchorHP (geometric mean) x BossBasicShare`.
   - With both keys `0`, today's `RoleMultipliers.BOSS` path is unchanged.
   - Raids read `GetFloorStats` and stay unaffected.
3. **Guard.** Add an assert in `tests/tower-combat.spec.luau` (or a new `boss-budget.spec.luau`): on every boss floor, `ATK x 3.9` stays under the floor's weakest `ExpectedSquads` hero's HP. The simulator's worst case is `91%` at F50.
4. **Rollout rule.** Do not raise `SignatureDamageScale` past `0.5` until Steps 2, 3 and 11 are live. Heavy Signatures without the Recall choice, the exploit fix and an answer for Healer-less squads make the game harder without making it better.

**Telemetry:** `tower_boss_fight_sig_hits`, downs and the clear rate by power band should move toward the simulator's `R = 1.0` row: AFK about `40%`, average about `70%`.

**GDD:** §2.3 and §5 (boss damage).

**As built:**

- The kit data is unchanged. The multipliers are blended per cast instead: when a boss or Alpha (a boss-fight role, not raids) starts a cast, `BossCurveRules.Multiplier` blends it with `SignatureDamageScale`, read for the summoning Master (else the target's Master). The result is stored on the action (`action.DamageMultiplier`), and the hit reads it. So the fallback kit in `SpawnBoss` is covered too, and the key can change between casts without touching the kit. Alpha Specials pick their v4 value by shape (`TARGET_DISC` 2.25, `SELF_DISC` 2.0). The Leap (Step 9) and camp Elites are left alone.
- `StatBalance.AnchorAt(floor)` exposes the interpolated on-curve squad (DPS, geometric-mean HP and, new, the weakest hero's HP). `GetFloorStats` now reads it, with the same numbers as before. `BossCurveStats(floor, live, fightSeconds, basicShare)` applies the curve. `SpawnBoss` reads `BossFightSeconds` and `BossBasicShare` for the summoning Master. `GetEnemyStats` and `RecommendedPower` are unchanged, so the UI's recommended power still describes today's boss.
- **Deviation, the guard:** on today's `ExpectedSquads`, the geometric-mean hero has `1.6x–3.9x` the weakest hero's HP. A `0.125` share alone would let a full Signature 2 deal `191%` of the weakest on-curve hero on Floor 10, and over `100%` on F15, F30 and F40. The simulator's `91%` worst case comes from the economy v3 squads, which have not landed (see Step 12). So `BossCurveStats` also caps ATK at `0.91 x weakest HP / 3.9`. Today the cap trims boss ATK on 5 of 10 boss floors, and the worst case becomes exactly `91%` (F40). `tests/boss-curve.spec.luau` asserts the guard on every boss floor. Live already deals `103%` of F10's weakest hero with Signature 2 (ATK x 1.4).
- The boss-HP line uses the anchor squad's DPS x `0.75`. The simulator sums its Balanced squad's per-archetype DPS x `0.75`, which is close but not identical.
- Fixed in passing: `tests/tower-run-loop.spec.luau` still expected three Alpha moves. The Step 9 Leap made it four.

---

## 11. Step 8: Real Phase 2 (C5)

Where: `TowerEncounterRuntime.luau:1050`.

- Phase 2 starts at `55%` HP, matching the GDD (today `50%`, and cosmetic).
- In Phase 2:
  - Signature cooldowns are multiplied by `0.75` when set (`m.Cooldowns[id] = now + cooldown * 0.75`).
  - From Biome 3, a Signature 1 impact makes Signature 2 ready at once (the combo).
- `BossPresentation` already sends `Phase`. The HUD shows an "Enraged" banner and the boss gets a VFX tint.

**Tests:** a spec on the threshold, the cooldown cut and the combo trigger.

**GDD:** §2.3 and §5.3.


**As built:**

- The rules live in `ServerScriptService/Combat/BossPhaseRules.luau` (pure). `TowerEncounterRuntime:Step` reads `BossPhase2` for the Master who summoned the boss (`SummonedByUserId`); a bench boss with no summoner reads the global value.
- Raid bosses and adds never use it; their Phase 2 stays with `RaidService`.
- Phase 2 holds until the boss is back at full HP, so a heal does not undo it and a reset (Step 2) does. The simulator latches it for the whole fight, which is the same thing, because it has no resets.
- The cooldown cut multiplies the `AffixRules` cooldown multiplier.
- `BossPresentation` reaches the client only with a floor bootstrap. On a phase change, the runtime calls `api.Changed(floorId)` (the existing bootstrap queue), so the boss bar's `ENRAGED` caption and the new `Phase2Rules` flag are current.
- `EntityRenderer` adds a red `Phase2Tint` Highlight to the boss while `Phase2Rules` and `Phase >= 2` hold. With the key off, the look is unchanged: the caption at 50%, and no tint.
- The simulator setting already exists (`phase2` in `combat.py`).

---

## 12. Step 9: Anti-kite: gap-closer and enrage (C14, C15)

**Why:** in the simulator, holding the squad out of reach and sprinting out of every circle clears `96%` of live boss fights with no hero downed. A gap-closer alone does not fix it, because a sprint dodges the leap too. Gap-closer plus enrage does: kiting falls to `18%`. It does this without banning sprint, which is how average players dodge (banning it dropped them from `72%` to `54%`).

**Gap-closer (C14):**

- **Data.** Add a `Leap` move to every boss and Alpha kit in `FirstBiomeCombat.luau`: `TARGET_DISC`, wind-up `1.0 s`, recovery `0.8 s`, range `45`, radius `8`, multiplier `2.0`, cooldown `8 s`.
- **Rule.** Today, in `Step`, a boss with no move in reach just walks (`m.State = "CHASE"`, `:1199-1206`). Track `m.OutOfReachSince`. Use `Leap` only when no hero has been in basic range for `1 s`.
- **Impact.** Move the boss to the locked aim with `api.Navigation.Displace(m, aim)` (it stops at walls) and broadcast its new position. The leap tracks like any `TARGET_DISC` (Step 5).
- **Animation.** Reuse the `Awakening` slot until per-boss leap clips exist (follow-up in `EnemyClips`).

**Enrage (C15):**

- **Clock.** `m.FightStartedAt` is set on the first boss or Alpha action. The Step 2 reset clears it.
- **Pulse.** After `BossEnrageSeconds`, every encounter tick, each hero on the floor takes `m.ATK x dt` through `api.Damage`. That is a flat amount from the boss's ATK, so stronger squads hold out longer.
- **HUD.** `BossPresentation` adds `EnrageAt`. The HUD shows a timer from `90 s` and a red edge pulse after.

**Tests:**

- The leap is only chosen after `1 s` out of reach.
- The boss lands at the locked aim.
- The enrage starts at `120 s`, scales with ATK, and resets with the boss.

**Studio:** bench `kite` policy (expect a big drop), and a normal fight never reaching `90 s` at on-curve power.

**Telemetry:** `chase_seconds` per fight drops, and the share of fights lasting `> 120 s` is about `0`. Add `leap` and `enraged` kinds to `tower_boss_fight_detail`.

**GDD:** §5.3.

**As built:**

- `AntiKiteRules` (pure) holds the leap numbers, which match `combat.py` `GAP_CLOSER`, plus the leap rule, the enrage clock and the pulse. `FirstBiomeCombat` appends one `Leap = true` move to every boss and Alpha kit. Normal move selection skips it, so the live game never casts it with the key off.
- Leap rule: when the boss has nothing castable, `ShouldLeap` starts `m.OutOfReachSince` and leaps once 1 s has passed, the target is past basic reach and within 45, and the leap is off cooldown. Casting a kit move clears the clock. This mirrors the simulator, which starts the clock when nothing is castable rather than when no hero is in basic range: the two differ only while a basic is on cooldown. On `IMPACT`, `Navigation.Displace(m, action.Aim)` lands the boss at the locked aim. The entity snapshot carries the new position, so no extra broadcast is needed.
- Animation: bosses use the `Awakening` slot, as planned. Alphas have no `Awakening` clip, so they use `Special`. The clip builder keys moves by `<slot>:<shape>`, so the boss leap plays the rig's `TARGET_DISC` style (the same as Signature 2), and the spawn roar is untouched.
- Enrage: `StartFight` sets `FightStartedAt` on the first boss or Alpha action and reads `BossEnrageSeconds` once for the fight. `Tick` runs `StepEnrage` for every fighting boss, including mid-cast (`Tick` only steps mobs with no action). A Step 2 reset, or the `IDLE` grace with `BossResetHeal` off, ends the fight (`EndFight`). The pulse keeps fractional damage, so a second deals exactly one ATK.
- HUD: the timed enrage reads **BERSERK**, because Phase 2 already reads ENRAGED. `BossPresentation` sends `EnrageAt` and `Enraged`, and the runtime calls `Changed` at fight start, at the enrage and at the reset, so the floor bootstrap carries them.
- Telemetry: the summary adds `Leaps` and `Enraged`, sent as the `leap` and `enraged` detail kinds.
- The simulator already models both (`gap_closer`, `enrage_seconds`), so it needs no new setting.

---

## 13. Step 10: Mercy buff (C10)

- **Attempts.**
  - Version 1 counts attempts per floor per session, reusing `BossFightTracker.Attempts`, which already resets on a clear.
  - Version 2 persists them as `profile.Tower.BossAttempts[floor]`. That needs a lazy migration in `DataManager.SyncProfile`: default `{}`.
- **Buff.**
  - From the 4th attempt on a boss floor, heroes get `+5%` ATK and HP per further attempt, up to `+15%`.
  - Apply it where effective stats are refreshed (`STAT_REFRESH_SECONDS` path in `CombatSimulation`).
  - Show a HUD chip ("Mercy +10%"); it is removed on the clear.
- **Telemetry:** add mercy level to `tower_boss_fight` as a field.

**Tests:** a spec on the buff levels and removal on clear.

**GDD:** §2.5 or §5.3.


**As built (version 1):**

- `ReplicatedStorage/Shared/Util/MercyRules.luau` holds the rules (pure, shared so the HUD can read `MercyPercent`). The level is `clamp(failed - 2, 0, 3)`, so the 4th attempt gets `+5%` and the 6th on `+15%`, as `expected_attempts` in `combat.py` models it.
- `BossFightTracker:FailedAttempts(player, floorId)` counts the floor's attempts this session, minus a fight still open there. Wipes, resets and abandons all count; a clear forgets the floor.
- `CombatSimulation.attunedMultiplier` multiplies ATK and HP by the mercy for the squad's floor (`SquadFloorId` when assigned), so every stat path picks it up.
  - The 1 s stat refresh scales current HP with the change, so `+5%` max HP is not a `5%` wound.
  - It sets the `MercyPercent` player attribute; the HUD chip is in `BoostStrip`.
- **Telemetry:** `tower_boss_fight` already uses its three custom fields, so the level goes to `tower_boss_fight_detail` as kind `mercy`, with value = level. The level is the one the fight opened with (`Summary.Mercy`).
- **Not built: version 2** (saving `profile.Tower.BossAttempts` with a `SyncProfile` migration). Until then, leaving the game resets the count.

---

## 14. Step 11: A Signature answer for every archetype (new, design first)

**Why:** the simulator shows squads without a Healer clear `14%` with average play under v4 damage, against `70%` with one. For a gacha game that is a roster lock: a player who has not pulled a Healer is stuck.

**Options (simulate before choosing):**

- **(a)** Every hero's Skill grants a personal barrier of `20%` max HP for `4 s`.
- **(b)** The Vanguard taunt and barrier also cover adjacent allies.
- **(c)** Recall's Perfect window also heals `10%`.

Add the chosen one to `combat.py` and to `ArchetypeCombatSkills.luau` (or `HeroSkillEffects`). Ship it before `SignatureDamageScale` goes past `0.5`.

**Simulated (v4 rules, `R = 1.0`, 10 boss floors, 40 fights per cell; average-play clear rate, AFK in brackets):**

| Option | Balanced | No Healer | No Vanguard |
| --- | --- | --- | --- |
| none | 70% (38%) | 15% (0%) | 60% (12%) |
| (a) Skill barrier, 20% for 4 s, every hero | 80% (70%) | 23% (2%) | 75% (43%) |
| (b) Vanguard barrier also covers allies within 12 studs | 72% (54%) | 19% (0%) | 60% (12%) |
| (c) Perfect Recall also heals 10% | 71% (38%) | 14% (0%) | 60% (12%) |
| **Rally**: no Healer fielded, each Skill heals the squad 10% | 70% (38%) | **75% (36%)** | 60% (12%) |

None of the planned options fixes the lock. A squad without a Healer dies to attrition from basics, not to one Signature, so it needs sustain, not a barrier. Option (a) also breaks the AFK target for Balanced squads (38% -> 70%). Rally only acts when the squad fields no Healer, so Balanced squads are untouched. At `R = 0.8` and `1.3` it tracks Balanced too: 13% vs 17% average at `0.8`, and 99%/98% vs 100%/97% (AFK/average) at `1.3`. 8% left squads short (62% average) and 12% overshot (77%, AFK 55%).

**As built (chosen without a separate approval round, at the user's request to approve directly):**

- **Rally:** `CombatTuning.NoHealerRally` (default `0`, v4 `0.10`, max `0.3`). In `HeroSkillEffects.Resolve`, a Skill's first tick calls `Rally`. If the attacker's deployed squad has no Healer (fielded, downed or not), every standing squad hero heals that share of max HP (broadcast `HEAL_SPARK`). Duels pass no `Rally`, so they are unaffected. `CombatSimulation` reads the key for the hero's Master.
- It applies in every non-duel fight, not only boss fights, because the Skill context does not know whether a boss is engaged. With `0.10` per Skill (one Skill per about 15 attacks per hero), that is modest sustain on ordinary floors too.
- **Simulator:** `CombatSettings.no_healer_rally` (`V4_RULES = 0.10`). `--verify` passes. `ECONOMY_ESTIMATES.md` was regenerated: No Healer v4 goes `0% / 14%` -> `34% / 75%` (AFK / average), and finding 5 now describes Rally (`run.py` writes the old text only when Rally is off).
- Not added to `ArchetypeCombatSkills` data: Rally is a squad rule, not a per-hero kit change.

---

## 15. Step 12: Attunement cap at `2.5x` (C9)

- **Prerequisite:** the economy v3 change to the Attunement reference (per-hero, two floors ahead; `ECONOMY_ESTIMATES_PLAN.md` §5).
- **Change:** tune `AttunementHeadroom` so the cap stays `<= 2.5x` an on-curve hero on every floor (`StatFormulas.luau:191-235`, `TowerFloorConfig.luau:179-190`). Show the cap in the squad UI.
- **What players feel** (simulator, average player):
  - At `1.3x`, fights take `42 s` instead of `56 s` and clear `97%`.
  - At `2x`, they take `27 s` with nobody downed.
- **Outside the tower:** power above the cap still shows in raids and the Power Leaderboard.

---

## 16. Rollout and judging

1. **Calibrate first.** Run the Studio bench with a 5-hero on-curve test profile on Floors 5/10/20/30/45 and the F12 Alpha, at `R = 0.8 / 1.0 / 1.3`, with the `none`, `recall` and `kite` policies. Fit the simulator to it, mainly `UPTIME`, archetype weights and reaction times. Record the results in `ECONOMY_ESTIMATES.md`.
2. **Per step, Studio:** run the bench with the step's key on against the baseline, and paste the clear rate, downs and dodge split in the PR.
3. **Live A/B:**
   - Steps 3, 5, 7, 8, 9 and 10 run as `ConfigService` experiments, 14–60 days each.
   - Each experiment varies one key, with a control and at most two variants. Exposure starts at `10%` and rises to `50%`. Completing an experiment publishes the winner.
   - Experiments need the place published with the reading code first, and only one experiment can run per key. The repository allows at most 100 keys.
   - Early Harm Detection guardrails: D1, session length and revenue per DAU.
   - Also watch churn within 48 h of a failed boss attempt.
4. **Targets** (from the simulator's `R = 1.0` row):

   | Measure | Target |
   | --- | --- |
   | AFK clear rate | `<= 40%` |
   | Average clear rate | `>= 70–75%` |
   | Attempts per first clear (Casual) | about `1.5` |
   | Players stuck on one boss for more than 3 days | `< 10%` |
   | Boss fights over `120 s` | about `0` |

   Telemetry replaces the simulator wherever they disagree.

---

## 17. Not covered yet

- Biome-specific boss mechanics (C8). They ship with each biome's floor redesign (`biome-floor-redesign`), after Steps 5–9.
- Master pressure (C11, an experiment) and the no-sprint fallback (C13, only if C14 + C15 fail in tests).
- Pacing: the economy plan still assumes every boss falls on the first try. Feed the simulator's attempts per boss into `progression.py` before tuning XP (`ECONOMY_ESTIMATES_PLAN.md` §5.3).
