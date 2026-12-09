# Frontend + UI/UX report: squad loot tracker, patrol/hybrid UI, hero float rendering

Analyst: frontend/UI-UX agent. Read-only pass on `C:\Projects\infinite-tower` (branch `feat/edis-attack-impact`, 2026-12-09).
Nothing was run in Studio. Every claim below is from reading the code, and anything I could not verify is marked **(unverified)**.

Standing decision honoured: the HUD rails keep their chunky Gilded Grimoire style. Everything else in the HUD is gothic ("Brighter Grimoire", `docs/ui/UI_OVERHAUL_PLAN.md` decisions 1–2). The current `ViewSquadBar` still uses the retired Clear Glass tokens (`G.Base`, `G.Hairline`; `Hud/Components.luau:1127-1136`), so any work there should move it onto `Kit.Tokens`.

---

## 1. BUG: "Loot tracker for send squad doesn't reflect actual loot received"

### 1.1 What the tracker is, end to end

| Step | Where | What happens |
| --- | --- | --- |
| Kill credited | `ServerScriptService/Combat/CombatSimulation.server.luau:3791-3808` (`Reward`) | Kill Gold = `reward.Gold × Market × FriendBoost × GoldPotion × affix × event` (3795-3802). Gems get the Gem potion and fractional rounding (3803-3804). Both go **straight onto the profile** (3805-3806), and then `Tower.RecordSquadEarnings(killer, floor, killGold, killGems)` runs (3807). The multipliers are applied **before** the tracker sees the number, so the multipliers are *not* the bug. |
| Server receipt | `ServerScriptService/Core/TowerFloorService.luau:51-63` | Adds to `s.DispatchEarnings`, but fires `SquadEarnings` **at most once every 30 s, and only when a kill arrives after that window** (`NextReport = now + 30`, 58-62). It skips kills while the Master stands on the squad's floor (53). |
| Lifecycle | `TowerFloorService.luau:350-354` | Any squad move (ASSIGN to a new floor, RECALL, VISIT with recall) sets `s.SquadReceipt = nil` and resets `DispatchEarnings`. No final receipt is sent. Re-assigning the same floor short-circuits (521) and keeps it. Session-only: lost on rejoin or a server hop. |
| Presence | `TowerFloorService.luau:153` | Presence pushes the *same stale* `s.SquadReceipt`. |
| Client store | `StarterPlayerScripts/UI/Hud/Store.luau:57-71` | `SetSquadReceipt` drops receipts whose `Floor ~= Store.SquadAssignment` (66). `SetTowerState` clears the receipt whenever the assignment changes (60). |
| Client wiring | `UI/TowerController.client.luau:1640-1652`, `:1720` | Fed from Presence and `SquadEarnings`. The Context handler calls `SetTowerState(c.MasterFloorId, selfState.SquadAssignment)` with whatever `selfState` it last saw. |
| Render | `UI/Hud/Components.luau:1091-1113` (`ViewSquadBar`), mounted in `Hud/HudApp.luau:1067-1077` | Shows `SQUAD FIGHTING · FLOOR N` with `\n+{Gold} Gold · +{Gems} Gems` underneath. Gold and Gems only, unabbreviated, and Gems hidden at 0. |
| Promise | `TowerController.client.luau:1233` | The Assign selector says "earn Gold, Gems and XP while you play". The tracker never shows XP. |

### 1.2 Ranked root-cause hypotheses

1. **(Most likely) The tracker is a throttled snapshot with no final flush.** `TowerFloorService.luau:58-62`
   - The first kill reports at once. After that the number only updates when a kill lands 30 s or more after the last report.
   - The currency bar updates on every kill (`dm.SyncLight`, `CombatSimulation:3817`), so the two always disagree by up to 30 s of income, and more on sparse floors between waves.
   - On recall or reassign (`:352`), the last unreported chunk is thrown away and the bar disappears. The player never sees the final total.
   - A designer comparing the bar with the currency change will see "tracker < received" every time.
2. **Hybrid visits freeze the tracker.** `TowerFloorService.luau:53` returns when `s.FloorId == floorId`.
   - When the Master visits the squad's floor (VISIT keeps the assignment, because `movingSquad` is false at `:265`), the squad's kills are still paid to the profile (`CombatSimulation:3805`) but are left out of the receipt.
   - Relic payouts banked from that floor are never in the receipt either.
   - So the tracker shows less than the player received, exactly in the hybrid mode the team is planning.
3. **The tracker counts only kill Gold and Gems. Other squad income is invisible:**
   - Hero combat XP: `awardParticipationXP`, `CombatSimulation:1290-1337`, through `DataManager.GrantCombatXP` (`DataManager.server.luau:1452-1458`, which applies the HeroXP potion or the Rested multiplier and a per-grant cap).
   - Promotion Stones: `CombatSimulation:3811-3816`. These are only toasted, one toast per drop.
   - Battle Pass XP: `:3810`.
   - The copy promises XP (`TowerController:1233`), so "doesn't reflect actual loot" is literally true for XP and stones.
4. **The same squad Gold is also reported by a second UI.**
   - `TowerRuns.AddEarnings(killer, killGold, killGems, masterHere and 1 or 0)` (`CombatSimulation:3808`) adds the stationed squad's kill Gold to the **Master's own tower run** while the Master is on any other floor (`TowerRunService.luau:45-50`).
   - The "Run ended · +X Gold" toast (`HUDController.client.luau:601`) and the run's `UnbankedGold` therefore include squad income, which the squad bar also shows (or doesn't, given hypothesis 1).
   - Two numbers for overlapping money, neither matching the balance delta. It also makes squad Gold look "at risk" in the run's unbanked total. A wipe of a stationed squad does not apply the loss (`CombatSimulation:817`, `:863-869`), but the GDD says wipe loss applies to Gold "earned since the last bank", so the semantics are muddy.
5. **Client-side drops and resets (lower likelihood).**
   - `Store.SetSquadReceipt` rejects a receipt when `Store.SquadAssignment` hasn't caught up yet (`Store.luau:66`).
   - `SetTowerState` wipes the receipt on any assignment change (`:60`). It is called from the Context handler with a possibly stale `selfState` (`TowerController:1720`).
   - Recovery waits for the next Presence push or the next 30-s receipt. **(Unverified: needs a race in Studio.)**
6. **The tracker is per-assignment and session-only, and some exits do not clear it the same way.** `RecallWipedSquad` (`TowerFloorService:597-609`), `RosterChanged(0)` (`:589-596`) and `EnterRaidArena` (`:581-588`) clear `SquadAssignment` but not `DispatchEarnings`/`SquadReceipt`. That is harmless today, because the next ASSIGN resets them, but it shows there is no single owner for the ledger lifecycle.
7. **Perceived shortfall, not a tracker bug:** on a shared floor the kill goes to the last hitter's Master (`Reward(mob, killer)` from `TowerEncounterRuntime.luau:450`). A squad that did most of the damage can earn nothing for that mob. Worth one line in the GDD so playtesters stop reporting it.

I found no double-crediting of the profile itself. Each kill pays once, guarded by `PayoutClaims` at `TowerEncounterRuntime.luau:441-442`. The mismatch is display-only.

### 1.3 Fix: drive the tracker from an authoritative per-assignment ledger

Server (backend implements; the frontend contract is below):
- Create `ledger = { AssignmentId = GUID, Floor, Since = os.time(), Revision = 0, Totals = {...}, Run = {...}, LastRun = {...} }` on ASSIGN, in the same place as `TowerFloorService.luau:353`, keyed to the assignment and not to the Master's location.
- Record at the **exact credit points**, after every multiplier, regardless of where the Master is (delete the `s.FloorId == floorId` exclusion):
  - kill Gold and Gems (`CombatSimulation:3805-3807`)
  - Promotion Stones (`:3814`)
  - Pass XP (`:3810`, using the amount `AddPassXp` actually grants after the daily soft cap)
  - hero XP: the amount `GrantCombatXP` actually granted, after potion, rested and cap. Its second return value presumably carries it **(unverified field name)**.
  - relic payouts from that floor in hybrid mode (`RelicService.server.luau:833`, next to `TowerRuns.AddRelicPayout`)
  - kills, boss kills and reruns.
- Push `SquadLedger` (reliable) **coalesced at most once per second when dirty**, not on the 30-s throttle. Always flush a **final** ledger with `Ended = reason` before clearing on RECALL, reassign, roster-empty, raid entry or wipe-recall. Include `Revision` so the client drops anything stale.
- Decide whether squad kill income belongs in the Master's run. Recommendation: call `TowerRuns.AddEarnings` only when `masterHere`. Then the run toast and the squad ledger never overlap, and squad income is never at wipe risk. Update GDD §2.5.3/§2.5.7 in the same change.
- If assignments become persistent (offline farming), the ledger needs a save-schema field and a `DataManager.SyncProfile` migration (CLAUDE.md rule).

Client:
- Add `Store.SquadLedger` and drop it by `AssignmentId`/`Revision`, not by `Floor == SquadAssignment`. Keep the final ledger after the assignment ends, for the end-of-assignment summary (§2.6).
- Render only server numbers, using `Components.Abbreviate` with the exact figure in a `Kit.Tooltip`. Per-hour rates are derived from server totals and `Since` with `workspace:GetServerTimeNow()`, or better from a server-side rolling 10-minute bucket so the rate reacts to upgrades.
- Tests: `tests/tower-*.spec.luau` has nothing on `SquadEarnings`. Add a pure `SquadLedgerRules` module (merge, coalesce, final flush, revision) with a spec. Also check in Studio that the ledger delta equals the profile delta over 5 minutes, including during a hybrid visit, with a Gold potion, a Market level and a friend boost.

---

## 2. New UI: patrol status, route, hybrid "Visit squad", ledger, returning summary

### 2.1 Facts the design depends on

- Today's assigned squads already patrol camps in a nearest-neighbour tour (`SquadMovement.PatrolOrder`, `SquadMovement.luau:893-922`; state `state.Patrol.Index`, `:1128-1137`). The tower footer reads `Patrolling Floor N camps` (`TowerController:1190`).
- Today boss summons, kill progress, relics and unlocks need the Master on the floor (`CombatSimulation:3794`, `:3820`, `:3826`, `:3855`; GDD §2.5.7). The planned feature (the squad waits for and kills the boss, then the floor reruns) changes this, so the GDD needs updating with it.
- Camp geometry is server-only (`ServerScriptService/Core/TowerLayout.luau:5084-5105`; IDs like `BASIN_WEST`, `WEST_GALLERY`, `UPPER_EAST`; authored floors may differ). **The client cannot draw a route without a server payload.**
- `FloorProgress` (kill bar) only fires to a Master standing on the floor (`CombatSimulation:3826-3847`), so a remote squad has no progress feed today.
- There is **no minimap** anywhere in `src` (grep found only a hub-polish review doc). The bird's-eye `[V]` squad view exists (`SquadCommandCamera.luau`, `TowerController:1530-1545`) and is keyboard-only: there is no gamepad binding for V.

### 2.2 Proposed server→client payload (for the backend agent to agree)

`SquadPatrolState` (reliable, coalesced to at most 1 Hz, plus on every phase change; `Revision`-tagged):

```
{ Revision, AssignmentId, Floor, Since,
  Phase = "PATROL" | "CLEARING" | "BETWEEN_WAVES" | "BOSS_SUMMONED" | "BOSS_FIGHT" | "BOSS_DOWN" | "RERUN_COUNTDOWN" | "RESPAWNING" | "STALLED",
  Route = { { Letter = "A", Name = "West Gallery", X, Z, Elite = true } , ... },  -- tour order, origin-relative; sent once per assignment/rerun
  CampIndex, CampsClearedThisLap, Lap,
  Kills, RequiredKills,            -- boss summon progress (round(20 + 1.2 × floor))
  BossName?, BossHpPermille?, BossResets,
  Rerun, NextRerunAt?, RespawnAt?,
  MasterPresent, RelicsEnabled }   -- RelicsEnabled == MasterPresent today
```

`SquadLedger` is described in §1.3: `Totals`, `Run` (the current rerun), `LastRun`, and `Runs` (the last 5, for the breakdown). Bandwidth is negligible next to the 5 Hz snapshot.

### 2.3 Squad Patrol bar (evolve `Components.ViewSquadBar`)

Placement stays top centre under the travel row (the `viewSquadTop` logic in HudApp). The bar is a Grimoire `HudCard` (Tower domain = azure header tint, ink outline, gold rail), not glass.

**Collapsed (default, 44 px tall):**

```
[squad icon] F12 · CAMP C · 3/6    [===boss 64%===]   +18.2K/h   [VIEW (V)] [VISIT] [v]
```
- Left: `F{n} · CAMP {Letter} · {cleared}/{total}` (Cinzel Heavy 14).
- Middle: a 120 px `Kit.Bar`. Tone Arcane, label `BOSS 64%` while kills build. It switches to Crimson with `BOSS 41%` (HP left) during the fight, and to Gold with `RERUN 0:05` on the countdown.
- Right: the Gold rate chip (`CurrencyChip`, Bronze), then the buttons. `VIEW` uses the Secondary intent. `VISIT` uses Travel (azure). The chevron expands the bar.
- RECALL moves into the expanded sheet. It should be a `Travel` button per UI_OVERHAUL_PLAN line 110, not today's crimson button, and should go through `Kit.Confirm` Soft tier ("Recall squad? Ends this assignment · +412K Gold so far"), because the ledger summary ends with it.

**State strings (headline in the bar; no emoji):**

| Phase | Bar text | Bar visual |
| --- | --- | --- |
| PATROL | `F12 · TO CAMP C` | Arcane boss-progress bar |
| CLEARING | `F12 · CLEARING C · 3/6` | Same, with a small crimson pip if it is an Elite camp |
| BETWEEN_WAVES | `F12 · WAVES RETURNING` | Same |
| BOSS_SUMMONED | `F12 · BOSS SUMMONED` | Bar fills to 100% gold with a one-time `Kit.Motion.Attention` |
| BOSS_FIGHT | `F12 · {BOSS NAME}` | Crimson HP bar |
| BOSS_DOWN / RERUN_COUNTDOWN | `F12 · CLEARED · RERUN 0:05` | Gold bar counting down |
| RESPAWNING | `F12 · SQUAD DOWN · 0:05` | Slate bar (respawn is 5 s, `TowerHardcoreConfig.AssignedRespawnSeconds`) |
| STALLED (`BossResets >= 3`, or no kill for 90 s) | `F12 · STALLED` | Warn Callout under the bar: "Boss too strong · Squad power 41K / 58K recommended", fix-it link **Upgrade squad** (opens the Squad window) |
| Master present | `F12 · YOU'RE HERE` | Relic chip goes gold (§2.5) |

**Expanded sheet (drops below the bar, max 420 px wide; on phones a bottom sheet, see §2.8):**
1. **Route strip:** one chip per stop, `A · Basin West` … with a connecting line. Done this lap = jade check. Current = gold ring with pulse (off under Reduce Motion). Upcoming = slate. Elite = crimson pip. The Apex/boss is a crimson diamond at the end. The tooltip on each chip gives the camp name and mobs alive (`3 alive`) **if the server sends it**.
2. **Boss row:** `BOSS · {name}` with the progress or HP bar, `Resets 0`.
3. **Run row:** `RUN 5 · 3m 12s` and `Avg 3m 40s · Best 2m 58s`.
4. **Ledger** (§2.6).
5. **Buttons:** `VISIT SQUAD` (Travel), `VIEW (V)` (Secondary), `RECALL` (Travel, Soft confirm).

### 2.4 Route preview on the floor

No minimap exists, so a full minimap is out of scope for a first pass. Recommended order:

1. **Schematic route strip** (above). It works everywhere, including the Floor Selector detail pane and phones.
2. **In-world route while in squad view (`[V]`) or while the Master is on the squad's floor:**
   - client-drawn `Beam`s between camp anchors, built from `Route` (X/Z plus a ground raycast on the client)
   - a `BillboardGui` letter marker per camp (A–F, Cinzel, ink outline), with the current camp gold and pulsing, cleared camps dimmed, and the Apex a crimson diamond
   - all of it client-only, built once per assignment, culled past ~250 studs, and hidden while any window is open (matching the nameplate rule from UI_OVERHAUL_PLAN §5.13).
3. **Later: floor schematic in the Floor Selector detail pane.** Draw a top-down sketch from the same `Route` X/Z (normalised into a 200×140 frame), with the squad dot from `CampIndex`. It needs no world geometry, so it doubles as a "minimap lite".

### 2.5 Hybrid: "Visit squad" and the relic-presence rule

- **Affordance:**
  - `VISIT` on the patrol bar and `VISIT SQUAD` in the sheet call the existing VISIT request for `SquadAssignment` (the same path as `TowerController`'s Visit; keep its under-powered confirm).
  - In the Floor Selector, when the selected floor is the squad's floor, rename `GO TO FLOOR 12` to `JOIN SQUAD · F12`.
  - When the Master is already there the button becomes `SQUAD VIEW`. Don't show a dead button.
- **Relic indicator (always visible on the bar):** a satchel-icon chip.
  - Away: slate, text `RELICS OFF`. Tooltip: "Relics only drop while you are on Floor 12. Visit to collect them and carry them in your Relic Satchel."
  - Present: gold, text `RELICS ON`. Once carrying, it shows `SATCHEL 2/4` (from `FortressTreeConfig.MaxRelicSatchel`/the player's satchel level) and turns warn-amber at full: `SATCHEL FULL · BANK AT SANCTUARY`.
- **Nudges (toasts, `Kit.Notify`, "Headline|detail"):**
  - At 80% boss progress while away, once per run: `Boss soon|Floor 12 · Visit for its relic`. Calamity Hearts only drop from Alphas and Biome Bosses, so this is the best reason to show up. The VISIT button pulses (`Kit.Motion.Attention`) until the boss dies.
  - Boss killed while away: `Boss down|Floor 12 · Relic missed`. Show it once per session, then only in the ledger as `Relics missed: 3`, if the server counts them. **This is a design call; flag to design.**
  - On arrival: `Relics on|Stay on Floor 12 to collect`.
- **Porter clarity:** while present, the existing carried-loot pill and Relic Satchel UI already apply. No new UI is needed beyond the chip.

### 2.6 Per-assignment loot ledger

The ledger sits in the expanded sheet, in the Floor Selector detail pane for the squad's floor, and in the end-of-assignment summary.

```
SINCE ASSIGNED · 1h 12m                    PER HOUR
  Gold        412.6K                         343.8K
  Gems         1,204                          1,003
  Hero XP     86.1K                          71.7K
  Promotion Stones  7                          5.8
  Kills 1,880 · Bosses 14 · Reruns 14 · Wipes 1
THIS RUN (5) · 3m 12s     +29.4K Gold · +86 Gems · +6.1K XP
LAST RUN (4) · 3m 40s     +31.0K Gold · +90 Gems · +6.4K XP
```
- Hybrid adds a row: `Relics banked 4 · +120K Gold · +3,400 Gems`.
- Currency rows use `CurrencyChip` icons (Bronze Gold, Teal Gems). Changes count up with green floaters (`Kit.Motion.NumberTick`).
- Abbreviated numbers, exact in a tooltip. Show `PER HOUR` only after 2 minutes; before that show `Calculating…`.
- Hero XP expands into per-hero `Aria Lv 23 → 25` rows. That needs per-hero data in the ledger **(backend: optional)**.
- The docked Assign button (`HudApp:1059-1066`, label `Fighting · F12`) can carry `+343K/h` as a second line on wide screens.

### 2.7 End-of-assignment and returning-player summary

- **On recall, reassign or wipe-recall:** show the final ledger as a `Kit.Notify` receipt toast (the same structured layout as `Notify.RelicReceipt`): title `Squad recalled`, lines `Floor 12 · 1h 12m · 14 reruns`, `+412.6K Gold · +1,204 Gems`, `+86.1K Hero XP · 7 Stones`. Hold 6 s. Today this data is thrown away (`TowerFloorService:352`).
- **Returning to the squad's view:** if the Master has been away from the squad view and the floor for 10 minutes or more (hub, plot, windows), the first time the patrol bar is shown again it auto-expands once with a gold `WHILE YOU WERE AWAY` header showing the delta since they last looked. This is client-side, using the ledger Totals delta stored in `Store`.
- **Rejoin:**
  - If assignments stay session-only (today), the summary of the *last* assignment is lost on rejoin. Either persist `LastSquadLedger` (save-schema change plus migration) or say so in the GDD.
  - If offline squad farming is added, extend `OfflineRewardModal.client.luau` (the "WELCOME BACK!" popup, wired through `WindowManager`) with a second section `SQUAD · FLOOR 12` (reruns, Gold, Gems, XP, Stones, `Relics: none while away`) under the Guard Post Gold. One modal, one CONTINUE.

### 2.8 Mobile and console

- **Phones (`Compact`):**
  - The top centre already competes with the travel row, floor banner and boss bar. Collapse the bar to a single 36 px chip: `F12 · C 3/6 · 64%`, plus the relic chip as an icon only.
  - Tapping the chip opens the expanded sheet as a **bottom sheet** above the Squad drawer (follow the squad-alert lift rule in GDD §4.6.1), with 44 px touch targets and the buttons in one row.
  - The route strip scrolls horizontally.
- **Console:**
  - Make every button `Selectable` and put the bar in the HUD's gamepad selection group.
  - Add a gamepad binding for the squad view and sheet. V has none today (`TowerController:1530-1545`). Bumpers are the whistles and `Y` is the drawer. DPad-Up looks free in the HUD, but `ActionPrompt` maps DPad keys as prompt key caps **(verify no conflict)**.
  - Show the key cap on the button (`VIEW (DPad-Up)`), as is already done with `showKey`.
- **Reduce Motion:** no pulses, no beam animation, and instant sheet open (`UIFeel.WindowIn` is already instant then).
- **Text:** 13 px minimum (Tokens type scale). Toasts follow `Headline|detail` with two or three words in the headline and no sentences.

### 2.9 Components to reuse

| Need | Reuse |
| --- | --- |
| Bar shell | `Hud/Components.ViewSquadBar` (extend), `Components.Panel`, `HeavyLabel`, `Abbreviate`, `IconAt`; `Kit.Tokens.Paint` (no UIListLayout directly in a painted frame) |
| Progress / HP / countdown | `Kit.Bar` / `Kit.React.Bar` (Tone Arcane / Crimson / Gold) |
| Currency rows | `Kit.CurrencyChip` / `Kit.React.CurrencyChip`, `Kit.DeltaStat` for run-vs-last-run |
| Warnings (stalled, satchel full) | `Kit.Callout` / `Kit.React.Callout` with a fix-it action |
| Toasts / receipts | `Kit.Notify.Push(kind, "Head|detail", {Lines, Hold})`, the `Notify.RelicReceipt` layout pattern |
| Recall confirm | `Kit.Confirm` Soft tier |
| Tooltips | `Kit.Tooltip.Bind` |
| Buttons | `Kit.Button` intents: Travel (Visit, Recall), Secondary (View) |
| Icons | `Shared/Util/GrimoireIcons` (Squad, Spark, currencies). A satchel drawing may need adding to `GrimoireIcons.Drawings` |
| Returning summary | `OfflineRewardModal.client.luau` + `WindowManager` |
| State | `Hud/Store.luau` (`SquadLedger`, `SquadPatrol`, revision-guarded) |

---

## 3. Jump/float and stuck-on-bump: client rendering findings

### 3.1 The client renders the server's Y as-is (no ground snap)

- Hero and rig nodes interpolate linearly from the current position to each 5 Hz snapshot (`Rendering/EntityRenderer.client.luau:1137-1145`, `:1299-1302`) and pivot to `renderPos + (0, bodyH, 0)` (`:1337-1338`, `:1361`).
- `clampInterpolatedGroundY` (`:111-133`) only acts when a segment changes height by 0.35 studs or more, and it can **only raise** Y (`math.max(pos.Y, hit.Position.Y)`, `:129`), so heroes don't clip through stairs and ramps mid-lerp. It never lowers a hero who is floating.
- Non-rig nodes lerp with `alpha = dt*12` and have no ground clamp at all (`:1304`).
- Moves over 85 studs snap (`TELEPORT_SNAP_DISTANCE`, `:102`, `:1295-1298`).
- **Conclusion:** the client does **not** copy the Master's airborne Y onto heroes, and it does not ground-snap either. Whatever Y the server sends is drawn, so a floating hero on screen means the server's `simHero.Position.Y` is airborne. Wire precision is 0.1 stud (`TowerProtocol.luau:62-67`), so encoding is not the cause.

### 3.2 Likely server cause of float (for the backend agent; read, not run)

The jump imitation (`CombatSimulation.server.luau:3086-3094`, applied at `:3263-3272` and `:3346-3355`) writes `Position.Y = GroundBaseY + arc`:
- At 10 Hz with a 0.65 s jump, the last airborne sample is at p ≈ 0.92, so the arc is about 1.4 studs. On the next tick the `else` branch sets `GroundBaseY = Position.Y`, which is still **raised**, and clears the jump.
- `HeroNavigation.Step` only snaps back to `GroundBaseY` while `JumpStart` is set (`HeroNavigation.luau:350`). `HeroNavigation.Pause` (`:232-238`) never re-grounds.
- So a hero idle in its formation slot (`distToGoal <= .5` leads to `Pause`, `CombatSimulation:3255-3261`) **stays about 1.4 studs up after the Master jumps, and repeated jumps can ratchet it higher**. Walking re-grounds it.
- This matches "float" reports after jumping in place. **(Unverified in Studio.)**

Also: for slot 2 and higher, `JumpStart = now + (slot-1)*0.05` is in the future on the arming tick. The apply block's `else` therefore clears it on that same tick (`:3264-3272`), so it looks like only slot 1 ever performs the jump arc **(unverified)**.

Master ground reference: `getMasterGroundPosition` (`:507-515`) uses `HeroNavigation.Support` (a 50-stud probe), so the follow anchor is grounded unless the Master is more than ~46 studs above any floor, where it falls back to the airborne `feet`.

Suggested fix (server, backend owns it): when the jump ends, set `Position.Y = GroundBaseY` (or `HeroNavigation.Ground`) before clearing it, and re-ground in `Pause`.

Optional client safety net, only if the server fix lands late: when not in a blink or jump window and the gap is under 0.05, raycast down and ease Y to the ground if the hero floats 0.3–2.5 studs. This hides server truth, so I don't recommend it as the fix.

### 3.3 Stuck-on-bump: client side

- Nothing on the client can cause it, since positions are purely server-driven.
- The only visible client contribution is walk/idle hysteresis: a hero whose server position jitters by more than 0.05 studs per frame keeps the Move animation (`MOVE_KEEP_GAP`, `:99-101`, `:1389-1398`). That makes a stuck hero look like it is "walking in place" rather than idling.
- `clampInterpolatedGroundY` excludes `VisualFolder`, the hero model and only the **local** character (`:119-123`). Over a short window it could lift a lerping hero onto another player's collidable parts or a physical relic, but the 2.2-stud window makes this unlikely **(low confidence)**.

---

## 4. Not verified / open questions

- None of this was run in Studio. Hypotheses 1–2 are the cheapest to confirm: assign a squad, watch the bar against the Gold chip for 60 s, then visit the floor.
- The `GrantCombatXP` return shape (the granted amount) and `AddPassXp`'s soft-capped grant.
- Whether rerun or boss auto-kill will keep `TowerRuns`, the streak and wipe-loss semantics for the Master. That decision changes the ledger text.
- A free gamepad binding for the squad view.
- Whether "Relic missed" messaging is desired (it could feel punitive).
- The GDD needs updates with the feature: §2.5.7 (assigned squads: boss and rerun, ledger), §4.6 (patrol bar, ledger), and §4.6.1 (new toasts).
