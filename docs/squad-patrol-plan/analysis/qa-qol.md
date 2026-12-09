# QA + QoL analysis: squad assignment, patrol, rerun, passive loot, pity

Read-only review of `C:\Projects\infinite-tower` at `b557f30f` (branch `feat/edis-attack-impact`, which includes `eb129e0d` "assigned squads patrol camps"). Nothing was run or edited. All line numbers are from that tree. "Verified" means I read the code path end to end. "Unverified" means I inferred it and it needs a Studio check.

Abbreviations: **CS** = `src/ServerScriptService/Combat/CombatSimulation.server.luau`, **TFS** = `src/ServerScriptService/Core/TowerFloorService.luau`, **SM** = `src/ServerScriptService/Combat/SquadMovement.luau`, **HN** = `src/ServerScriptService/Core/HeroNavigation.luau`, **TER** = `src/ServerScriptService/Combat/TowerEncounterRuntime.luau`.

---

## 0. Facts the plan depends on (verified)

1. **Floors are shared rooms.** `rooms[id]` and `Service.Encounters[id]` are keyed only by floor id (TFS:71-90). Every Master and squad on Floor N shares one room, one camp ledger and **one boss** (`TER:200-207 GetActiveBoss(floorId)`, `TER:224 SpawnBoss` returns the existing boss).
2. **Kill progress is one table per player, not per squad:** `ActivePlayerProgress[killer]` (CS:3831-3836). A new floor id replaces it.
3. **Assignment is session-only.** `TFS:719` sets `states[player]=nil` on `PlayerRemoving`. Nothing is saved, so leaving or rejoining always drops the assignment and its `DispatchEarnings`.
4. **ASSIGN only targets floors the Master has already cleared:** `TowerRequestPolicy.FloorLimit("ASSIGN") = HighestClearedFloor` (`Shared/Util/TowerRequestPolicy.luau:7`, tested in `tower-transport.spec` "A squad can farm through the last clear…"). An unattended squad therefore can never make a first clear. This is the main exploit guard for feature 4. Keep it, and assert it again server-side in the boss-reward branch, because Studio `UnlockAllFloors` and `TowerFloorConfig.UnlockAllFloorsForTesting` bypass it (TFS:499-501).
5. **Today, "Master present" is `Tower.GetState(killer).FloorId == mob.FloorId`** (CS:3797). It gates relic spawn (CS:3823), kill progress and boss summon (CS:3829-3851), and boss rewards (CS:3856-3858). Kill Gold, Gems, Promotion Stones and Pass XP are paid anywhere (CS:3800-3820).
6. **A stationed squad is wipe-immune.** In `knockHeroIntoComa`, `isStationed` (CS:817) arms a 5 s respawn (`TowerHardcoreConfig.AssignedRespawnSeconds = 5`). On a full wipe the `isStationed` branch (CS:863-868) **skips** the wipe loss, the satchel spill (`FumbleRelicOnAoEHit`), `TowerRuns.End` and the recall. This also applies in **hybrid**, when the Master stands on the squad's floor.
7. **No hard unstick exists for any hero.** The leash block (CS:3126-3132) only drops the target and never moves the hero, despite the name `LEASH_VERTICAL_TELEPORT_DISTANCE`, and it is skipped entirely for assigned squads (`maxLeash = 1000`). Recovery is `NavigationRecovery` (REPATH at 1 s, UNREACHABLE at 3 s), plus HN's bury check (HN:354-360) and FALLING descent (HN:440-446).
8. **`.Idled` / anti-AFK:** no handler in `src` (grep). Roblox's 20-minute idle kick ends the session, and with it the assignment (fact 3).
9. **Pure-module coverage gap:** `tests/run.ps1` bundles `SquadMovement`, `TowerRun`, `TowerProgress`, `LootDuel`, `RelicSatchel`, `TowerRequestPolicy`, `GuideLessons` and `BattlePassRules`. It does **not** bundle CS, TFS, HN, `RelicService` or `OnboardingService`. Every bug below that lives in those files can only be unit-tested after its logic is pulled out into a pure module. `tests/phase2-defeat-rules.spec.luau` and parts of `phase2-floor-loop.spec.luau` reimplement the logic inline and never require production code; for example, "Assigned squads engage… within max leash" asserts against a local `105`, while production uses `1000`. Treat these as documentation, not coverage. `afk-facility.spec.luau` is not in `run.ps1` (it has its own `run-afk-tests.ps1`).

---

## 1. Root-cause leads for the bugs (fixes 1–3)

### Fix 1: slot-1 hero floats after a Master jump (cause found by reading; confirm in Studio)
- Jump start: `CS:3087-3094` sets `GroundBaseY = Position.Y`, `JumpStart = now + (slot-1)*0.05`, `JumpDuration = 0.65`, `JumpHeight = 4.8`.
- Arc applied: `CS:3263-3272` (follow) and `CS:3347-3355` (move-to-target) set `Position.Y = GroundBaseY + arc`.
- **Bug:** the frame after `JumpEnd`, the `else` branch runs `GroundBaseY = Position.Y` (the **last elevated sample**) and clears the jump. Nothing puts Y back to the pre-jump base. At 10 Hz the last sample is p≈0.92, about 1.4 studs high, for slot 1 (it starts on the tick boundary). Slots 2–5 end at other phases.
- `HN.Step` only snaps Y back while `JumpStart` is set (HN:350), and `walkSegment` later re-grounds a moving hero. A hero within 0.5 studs of its formation slot gets `HeroNavigation.Pause` instead (CS:3236-3239), so it **stays in the air**. Slot 1 is the nearest slot (`SLOT_SPECS[1] = {-3.2, 2.6}`, SM:48-54), so it is the one most often paused next to a standing Master.
- **Ratchet:** jumping in place again starts a new jump from the elevated `Position.Y` (CS:3093), so the hero climbs about 1.4 studs per jump.
- The `ATTACKING` branch (CS:3356-3366) neither applies nor clears the arc. A hero that comes into range mid-jump freezes at its current height with `JumpStart` still set.
- Client: `EntityRenderer.clampInterpolatedGroundY` (`StarterPlayerScripts/Rendering/EntityRenderer.client.luau:111-133`) only **raises** Y (`math.max`) and only while moving (`flatSpan >= 0.25`), so it never hides a hero floating in place.
- Also: `isPlayerJumping` (CS:576-583) is `FloorMaterial == Air and vel.Y > 2.5`, which is also true for launch pads, knockback and stair-hops. Expect squad hops in those cases too.

### Fix 2: Y-axis changes leave squads stuck (several plausible causes; I could not reproduce statically)
- **Assigned regroup and patrol anchors use `PlaceOnGround(stop.Position)` (SM:1227).** A camp centre under a canopy, arch or set piece can raycast onto the prop top. That goal is unreachable, heroes go UNREACHABLE, and the squad never "arrives".
- **`refPos` (SM:1031-1072) leaves out every hero that is UNREACHABLE, REPATH or has `NoProgressSeconds >= 1`.** If **all** heroes are stuck, `refPos` falls back to `LastEngagementPlatformPosition` or the spawn. The idle-patrol arrival check (SM:1220, flat distance from `refPos`) then never fires, so the tour index never advances. This is a permanent stall with no timeout.
- **Arrival uses flat distance** (SM:1220). A stop on a terrace directly above or below the squad can count as "reached" when it hasn't been. The same mistake was already fixed for nav: `tower-navigation.spec` "Identical horizontal coordinates on different elevations do not count as arrival".
- **`objectiveCost` for unrouted mobs** (SM:924-931) is `10000 + flat + 2.5*dy`, so an unroutable mob on a ledge stays the objective while routable ones exist elsewhere only if it is retained (step 2/3 retention, SM:1084-1132). Retention plus UNREACHABLE: the squad-level rejection only happens when **every** hero has rejected the target (SM:1013-1023), and each rejection lasts 5 s. A squad can oscillate on one unreachable mob.
- **There is no teleport fallback** for assigned or active heroes (fact 7). Recommend: after N seconds of UNREACHABLE with no progress, warp the hero to the nearest walkable graph node or the regroup anchor with a visible poof (see QoL 6).
- Props: `tests/studio-tower-prop-audit.luau` checks floating, orphaned and walkway-blocking props, but **not** "prop within camp radius or over a camp centre". Add that check.

### Fix 3: Send-squad loot tracker vs. Gold actually received (verified mismatch sources)
Tracker: `TFS.RecordSquadEarnings` (TFS:51-63), fed only from the non-boss kill branch (CS:3807). UI: `Hud/Components.luau:1107-1113` and `Hud/Store.luau:57-71`.
1. **Hybrid is excluded:** `if s.FloorId == floorId then return end` (TFS:53). While the Master visits the squad's floor, the squad's kills pay Gold that the receipt never counts. This is the most likely cause of the designer's report.
2. **30 s throttle with a stale snapshot:** `s.SquadReceipt` is only rebuilt when a report fires (TFS:58-62). The receipt always lags by up to 30 s, and the last <30 s before a recall is never shown, because RECALL sets `SquadReceipt = nil` and `DispatchEarnings = nil` (TFS:352-353) with no final flush or summary.
3. **Only kill Gold and Gems are counted.** Boss kills (CS:3856+), Promotion Stones (CS:3811-3816) and hero XP are left out.
4. **Client drop race:** `Store.SetSquadReceipt` ignores a receipt whose `Floor ~= Store.SquadAssignment` (Store.luau:66). The first report (`NextReport = 0`, so it fires on the first kill) can arrive before the Presence update that sets `SquadAssignment`. It is then dropped, and the next one comes 30 s later.
5. **Formatting:** the receipt prints raw integers (`+{receipt.Gold} Gold`, Components:1110). If the currency bar abbreviates (1.2M), the two read as different numbers. Unverified that the bar abbreviates.
6. **A second, different tracker:** while the Master is on any floor with a run, `TowerRuns.AddEarnings` adds the squad's kills to the run's `UnbankedGold` (CS:3808; TowerRunService:43-48). RunState and RunSummary then mix Master and squad income, so the two counters disagree by design.
7. **Testing pitfall:** checking against the currency balance delta also picks up Guard Post online Gold (auto-credited every 60 s, GDD §2.4), playtime rewards and relic banks. QA must compare against a per-source ledger, not the balance.

---

## 2. Regression-risk map

Severity: **H** = likely to break or open an exploit, **M** = plausible, **L** = cosmetic or telemetry.

### Fix 1 (jump float)
| System | Risk | Where |
|---|---|---|
| Hero render height and nameplates, duel line-up placement after a jump | M: re-basing Y wrongly could sink heroes into terrain. HN's bury check only climbs out once a second (HN:354) | CS:3263-3272, 3347-3355; HN:350 |
| Combat maneuvers (`stepCombatManeuver`) that clear the jump on EVADE/HOLD (CS:3299-3302) | L | CS:3285-3303 |
| Ramps and mid-ramp commitment (`TowerTraversal.IsMidRamp`) | M: snapping to the pre-jump Y after the Master jumped onto a ledge leaves the hero at the old height until Step re-grounds | HN:369-404 |
| Hub and Outskirts squads (the jump code is not tower-gated, `not assignedRoom`) | M: also check the hub follow | CS:3087 |

### Fix 2 (Y-axis stuck)
| System | Risk | Where |
|---|---|---|
| Active follow trail (`PlanActiveFollow`), formation slots on ramps | H: changes to `PlaceOnGround` or graph costs affect both modes | SM:541-815, `squad-movement.spec` tests 1-4 |
| Assigned target selection and retention | H | SM:1075-1188 |
| Mob navigation (shares HN) | M: mobs path through the same HN | TER Step, HN |
| Boss fights: warping a hero out of a boss leash triggers `CombatResets.StepBoss` "RESET" after 5 s with no hero engaged | M | `Combat/CombatResets.luau` |
| Sanctuary heal window (8 s after last hit) if the unstick target is the Sanctuary | M: a warp to the Sanctuary must not be a free heal (same exploit `CombatResets` closed) | CombatResets:9-12 |
| Room perf: more frequent repaths, NavigationQueue concurrency | M | `Core/NavigationQueue.luau`, `tests/studio-tower-movement-load.luau` |

### Fix 3 (tracker)
| System | Risk | Where |
|---|---|---|
| HUD ViewSquadBar text and size (compact mode) | L | Components:1093-1130 |
| Presence payload (`SquadReceipt` in `GetPresence`) | L: payload size, every presence publish to every subscriber | TFS:153 |
| Run summary (if the receipt is merged with the run) | M: do not double-count squad kills already in `TowerRun` | TowerRunService:43-48 |

### Feature 4 (patrol route → boss → auto rerun)
| System | Risk | Where |
|---|---|---|
| **Kill progress and boss summon**: one `ActivePlayerProgress` per player. An unattended squad on Floor 7 sharing it with a Master visiting Floor 3 would reset each other's progress | **H** | CS:3831-3836; Rerun handler CS:3569-3571 |
| **Shared boss per floor**: an unattended squad's summon reuses another Master's live boss (and the reverse). An existing bug makes it worse: **an assigned squad can already land the killing blow on another Master's boss, and the boss relic goes only to `p == killer`** (CS:3911). If the killer's owner is not on the floor, **nobody gets the relic**. Today, assigned squads treat a boss as any other eligible mob (CS:552-554) | **H (existing)** | CS:3856-3933, 552-554 |
| **Boss cleanup:** `resetPlayerTowerEncounter` despawns the floor boss when no *other Master* is on the floor (CS:3454-3461). It does not count assigned squads, so a Master leaving Floor N deletes a boss an unattended squad is fighting | **H** | CS:3447-3467 |
| **BossLocked:** an assigned squad that hurt the boss blocks ASSIGN and RECALL (TFS:475-482) while `not IsSquadWiped` (CS:4222-4228). Stationed heroes respawn every 5 s, so an underpowered unattended squad means **recall is blocked indefinitely**. The boss never resets (CombatResets needs 5 s with no engaged hero) | **H** | TFS:475-482; CS:4222-4228, 3025-3062 |
| **Floor unlocks and Floor Selector:** boss rewards set `HighestClearedFloor` and `MaxFloorReached = floor+1` (CS:3891-3892). Safe only while ASSIGN ≤ HighestCleared (fact 4). Studio bypass flags can break that in playtests | M | CS:3891-3892; TowerRequestPolicy:4-10 |
| **Battle Pass XP:** `FloorBoss` 60 and `BiomeBoss` 150 are **never soft-capped** (`BattlePassConfig.luau:47-49`, `CombatSources` excludes them). An unattended auto-rerun loop is an uncapped Pass XP farm | **H** | CS:3895-3897; BattlePassConfig:34-51 |
| **Climb streak:** `TowerRuns.RecordFloorClear` (CS:3901) extends the streak (+10% relic value per clear) of the Master's active run. An unattended rerun must not call it | **H** | TowerRunService:56-62 |
| **Onboarding and funnel:** `ReportProgress(p,"FloorCleared",floor)` (CS:3894) marks Clear (floor 1), Ascend (≥5) and `clearedThisTrip` (OnboardingService:514-521), and `OnboardingFunnel` milestone `ClearedFloor1` (OnboardingFunnel:52). Legacy chain `Onboarding.Report` runs on floor 1. Unattended clears would complete lessons and pollute analytics | **H** | OnboardingService:497-560 |
| `SquadStationed` already fires on every ASSIGN (TFS:363-364). Auto-rerun must not re-fire it (it would mark `DispatchedAgain`) | M | OnboardingService:504-513 |
| **Surge packs:** `CheckSurge` at 50% progress spawns 4 mobs per owner on floors 1–4 (CS:3839-3842). `SpawnSurge` does not check `MaxLiveMobsPerFloor` (TER:540-575, compare with TER:796/808). Six unattended squads on Floor 1 could add 24 mobs over the 48 budget | M | TER:540-575 |
| **Boss reward toasts, portals and news:** "Floor N cleared" toasts, `spawnFloorAscensionPortal` "Portals open" toasts to everyone on the floor (CS:3588-3594), Biome-first news `PostNews` (requires `p == killer`, CS:3926-3930). Every rerun would spam them | M | CS:3940-3960, 3588-3594 |
| **Mercy (`BossMercy`, off):** attempts counted per session. Unattended boss wipes would stack +15% | L/M | `Shared/Util/MercyRules.luau` |
| **Telemetry:** `TowerTelemetry.FloorClear` and `BossFightTracker` summaries skewed by AI-only fights | L | TowerRunService:59; `Combat/BossFightTracker.luau` |
| **Rerun portal handler** revives KO'd heroes, resets progress and kills the owner's surge (CS:3564-3586). An unattended rerun must reuse the progress/surge reset but never `Tower.VisitFloor` the Master | M | CS:3564-3586 |
| **Room retirement:** a room stays pinned while an assigned squad is on it (TFS:743-749). Auto-rerun means rooms never retire. With 6 squads on 6 floors that is 6 rooms × up to 48 mobs at 10 Hz | M (perf) | TFS:741-751; `tests/studio-perf-census.luau` |
| **GDD:** §2.5 item 7 (and §4.5) must be rewritten. §4.5 already has a typo: `$14<TAB>ext{ studs}$` on line 868 (the `\t` of `\text` was eaten) | L | docs/GAME_DESIGN.MD:155, 868 |

### Feature 5 (buff passive loot)
| System | Risk | Where |
|---|---|---|
| **Frontier income model:** if the buff changes `TowerFloorConfig.GetKillRewards`, it moves `FrontierIncome.GoldPerMinute`, which prices the Fortress Tree, Robux Gold packs ("minutes of income"), the Guard Post frontier share and calendar income rewards | **H** | `Shared/Util/FrontierIncome.luau:19-33`; GDD §2.4 item 15, §4.10 |
| **Guard Post / offline:** `OfflineRewardService` uses Guard Post labor only. A strong passive squad makes "leave the game open" beat the designed offline loop, and the Guard Post looks worthless | M | `Core/OfflineRewardService.luau:54-85` |
| **Ordering active ≥ hybrid ≥ passive:** hybrid already has wipe immunity (fact 6), so **hybrid ≥ active today**. A buff keyed on `SquadAssignment ~= nil` instead of `not masterHere` also lands in hybrid | **H** | CS:817-868, 3797 |
| BP soft cap: kill XP for passive is already capped (CombatSources). If the buff converts relic rolls into payouts, do **not** call `AddPassXp("RelicBanked")` or quest metric `Relics` (`d_relic`/`w_relic`) | M | BattlePassConfig:40, 67-87 |
| Market, friend boost and potions all multiply kill Gold (CS:3798-3800). Decide whether the passive bonus compounds with them | M | CS:3798-3805 |
| `tower-run-loop.spec` income targets ("about 2,900 / 6,800 / 12,700 Gems an hour", GDD §5.5) should get a passive counterpart | M | tests/tower-run-loop.spec.luau |
| Economy tuning keys (`EconomyTuning`) and `economy-tuning.spec` | L | |

### Hybrid (6) must keep working
| System | Risk | Where |
|---|---|---|
| Relic drops need `masterHere` (CS:3823). Any refactor of "present" must keep `FloorId == mob.FloorId`, not `SquadFloorId` | H | CS:3797, 3823 |
| **Porter duel immunity (existing exploit):** relic pickup does not require heroes on the floor (`RelicService.server.luau:470-505` only checks `SquadWiped`). Duels need standing heroes `Tower.Same(h, ownerState)` (CS:1546-1555). A Master whose squad is assigned to Floor X can visit Floor Y **alone**, steal relics, and every bounty or carry duel fails with "<name> has no heroes standing on this floor". They can't be punished | **H (existing)** | CS:1546-1555; RelicService:493 |
| `StandingHeroes` (CS:4385-4390) and `squadCount` (CS:3597) count heroes on **any** floor. RivalLesson gates on `StandingHeroes(player) < 1` (RivalLesson.server.luau:233), so the Rival lesson can start for a Master whose squad is elsewhere, and its duel then fails. Possible onboarding soft-lock for a new player who follows the SendSquad lesson and then climbs to floors 2–4 alone | M (unverified in play) | RivalLesson:233; CS:4385 |
| Duel return: after a duel, heroes go to the Master's root if `Tower.Same(h, masterState)` (CS:1973-1977). For an assigned squad in hybrid they end up beside the Master, while SquadMovement's assigned state still points at the old objective. Check that the patrol resumes | M | CS:1962-1983 |
| Stationed wipe sets `SquadWiped` (CS:856), which blocks relic pickup for the 5 s respawn (RelicService:493) and makes the guide's `Wiped` context true on whatever floor the Master stands (OnboardingService:438), so the Regroup lesson can show on another floor | L/M | |
| COMA-on-defeat in hybrid is not the "stays down until floor change" rule from §2.5 item 3, because stationed heroes respawn in 5 s | design | CS:3025-3062 |
| Bounty and contests keyed by `SatchelUserId` are unaffected unless "present" changes | L | LootDuel |

### Pity change (7)
| System | Risk | Where |
|---|---|---|
| Saved counters `HeroPermanentPity` / `HeroLimitedPity` (DataManager:317-322, 566-570, 1114-1136). Removing pity voids progress players already banked; reducing it changes the hard-pity pull | **H** (trust/refunds) | DataManager:1105-1140 |
| Soft pity (`BannerSoftPity`), Wishlist Spark (schema v14) | M | `Shared/Util/BannerFairness.luau`; ProfileMigrations:193-197 |
| UI text: banner card, `HeroOddsModal`, `HeroIndex`, `HeroBannerFx`, God's Blessing panel (`FacilityController`) | M | `StarterPlayerScripts/UI/*` |
| Gems are Robux-purchasable and paid random items are policy-gated (DataManager:125, ShopService:167). Published odds and pity text must change in the same release | H (policy) | |
| Specs: `banner-fairness.spec`, `hero-banner-odds.spec`, `phase4-progression.luau`; GDD §4.1 lines 443, 460, 474, 710, 1131 | M | |

### Cross-cutting: save migrations
- None of features 1–6 needs a schema change **unless** you persist anything: a rerun-limit setting, the last dispatch receipt, the patrol route choice, or assignment across sessions. Then:
  - Settings go through `SettingsConfig.Sanitize` (ProfileMigrations:281). Add the field there with a default; no schema bump is needed if `Sanitize` fills the default.
  - Anything else needs `ProfileMigrations.ToV20` (current `CurrentSchema = 19`, ProfileMigrations:21), added to `Run` (ProfileMigrations:258-276), plus a `profile-persistence.spec` sanitize check.
  - **Do not** persist the live assignment to resume offline without a design pass. It turns the squad into an offline income source that competes with the Guard Post.
- Pity removal: keep the fields; never delete them in a migration (a rollback would then reset everyone's pity).

---

## 3. Existing coverage per area

| Area | Spec | What it asserts |
|---|---|---|
| Squad follow, formation, trail | `squad-movement.spec` 1-4 | trail bounded and resets on teleport; slot compression on ramps; lookahead and graph fallback; combat rejoin |
| Unreachable handling | `squad-movement.spec` 5 | alternative attack position, then a generation-scoped 5 s rejection |
| Assigned patrol | `squad-movement.spec` 6-7 | camp commitment on a diagonal ramp; tour starts nearest the Basin, never the Apex; clears the camp before leaving; skips empty camps; walks on when idle; unrouted mob still hunted |
| Nav recovery | `tower-navigation.spec` | REPATH/UNREACHABLE timing; elevation-aware arrival; mid-ramp exits |
| Combat movement | `hero-combat-movement.spec` | dodges, kiting within leash, ring slots |
| Assign floor limit | `tower-transport.spec` "A squad can farm…" | ASSIGN ≤ HighestCleared, VISIT ≤ MaxFloorReached |
| Request schema, dedupe | `tower-transport.spec` | client can't send Gold/Position; fingerprints; RESYNC identity |
| Recall | `recall-rules.spec` | cooldown 6 s, pacify 2 s, landing behind the Master, Perfect Recall window |
| Kill progress, boss gate | `phase2-floor-loop.spec`, `tower-run-loop.spec` | `TowerProgress` thresholds, surge once at 50%, ≥3% participation rewards |
| Stationed respawn, wipe | `phase2-defeat-rules.spec` | **tautological** (no production require) |
| Run, streak, wipe loss | `tower-run-loop.spec` | streak on consecutive clears; banking; 25% wipe loss; Attunement |
| Satchel, prize | `relic-satchel.spec` | capacity, speed curve, jump lock, `PickPrize`, satchel-keyed contests |
| Carry duels | `carry-steal.spec` | symmetric stakes, guardrails, overlevel rule, shields and cooldowns |
| Travel while carrying | `travel-guard.spec` | confirmation tokens, multi-relic binding |
| Camp waves, budget | `tower-run-loop.spec` "extra Masters scale camps up inside the live-mob budget" | `CampWaves.EffectivePlacements` ≤ 48 |
| Pass XP and quests | `battlepass.spec`, `pass-v3.spec` | XP to levels, claims, quests; the soft cap is covered only indirectly |
| Onboarding | `onboarding-guide.spec` | "Send Squad is an optional homecoming…", Regroup after wipe, Hunt lesson |
| Offline and Guard Post | `welcome-back.spec`, `afk-facility.spec` (not in run.ps1) | frontier share by level |
| Migrations | `profile-persistence.spec`, `battlepass.spec` (v19, v11), `welcome-back.spec` (v15) | |
| Pity | `banner-fairness.spec`, `hero-banner-odds.spec` | soft pity on/off, ramp, odds mirror the server |

**Not covered at all:** the jump arc, `RecordSquadEarnings`, boss kill credit, `resetPlayerTowerEncounter`, BossLocked with stationed squads, RelicService pickup gates, duel hero-presence, `StandingHeroes`, unattended boss rewards.

---

## 4. New spec cases

To make these testable, first pull the logic out of the CS and TFS monoliths into pure modules added to `run.ps1`:
- `Shared/Util/SquadJump.luau`: the arc and its end
- `Shared/Util/DispatchLedger.luau`: the receipt
- `Combat/AssignedRunRules.luau`: per-squad progress, rerun state machine, reward policy
- `Shared/Util/LootPresence.luau`: the active / hybrid / passive classification and multipliers

Pass state in, as `CombatResets` and `RecallRules` already do.

### `squad-jump.spec.luau` (new)
1. `"a jump ends at the pre-jump ground height, not the last arc sample"`: step at 10 Hz from slot 1..5 start offsets, with the hero paused (no Step). After `JumpEnd`, `Position.Y == baseY` (±0.01) for every slot.
2. `"ten jumps in place never raise a paused hero"`: Y after 10 cycles equals baseY.
3. `"a hero that enters ATTACKING mid-jump lands"`: after JumpEnd, Y equals baseY and `JumpStart == nil`.
4. `"a jump that starts on a lower ledge and ends after a Step re-grounds to the walked surface"`: uses a stub ground function. Y equals the ground at the end XZ.
5. `"assigned squads never copy the Master's jump"`: the jump rule returns no arc when `Assigned = true`.

### `squad-movement.spec.luau` (extend)
6. `"idle patrol advances even when every hero is UNREACHABLE"`: all heroes have `NavigationStatus = "UNREACHABLE"` and `NoProgressSeconds = 5`. Within a configured timeout (for example 8 s of `Now`), `PatrolCampId` moves to the next stop or the result flags `Stuck = true` for the unstick handler.
7. `"patrol arrival needs the same level, not just flat distance"`: a stop directly 12 studs above the squad's `refPos` is not "reached".
8. `"patrol stop is placed on walkable ground, not a prop top"`: give a `PlaceOnGround` stub that returns prop-top Y. The resolver must reject a point with no graph `Locate` and fall back to the camp's layout Y or the nearest link endpoint.
9. `"preset route order is used when the layout defines one"` (feature 4 A→B→C): with `layout.SquadRoute = {"C2","C1","C3"}`, `PatrolOrder` returns exactly that order and loops C3→C2. Unknown ids are dropped. Apex is never included. With no preset, the nearest-neighbour order is unchanged (regression).
10. `"after the boss dies the patrol restarts at route[1]"`: simulate `BossDefeated`. The next `SelectAssignedAnchor` returns the first stop.
11. `"assigned squads do not target another Master's boss unless they summoned it or their Master is on the floor"`: `IsMobEligible` policy, given a boss with `SummonedByUserId ~= owner`, returns false.

### `assigned-run.spec.luau` (new, for `AssignedRunRules`)
12. `"squad progress is separate from the Master's progress"`: a Master on Floor 3 and a squad on Floor 7. Recording a squad kill on 7 does not change the Master's Floor 3 progress, and the reverse.
13. `"unattended boss summon only at the squad's own threshold"`: `round(20+1.2*floor)` kill points, Regular +1, Elite +3, Surge `NoKillCredit` ignored.
14. `"unattended clear pays repeat rewards only"`: `firstClear` is always false, even if `HighestClearedFloor < floor` (Studio bypass). No `HighestClearedFloor` or `MaxFloorReached` change. No FirstClear Pass XP.
15. `"unattended clear never reports FloorCleared, never extends the streak, never posts news"`: the returned side effects list contains no `ReportProgress`, no `RecordFloorClear`, no `PostNews`.
16. `"unattended boss Pass XP is capped or zero"`: `FloorBoss` and `BiomeBoss` from an unattended clear go through the combat soft cap (or pay 0, per design). Assert that the daily total stays ≤ `DailyCombatSoftCap + PostCapRate*excess`.
17. `"rerun limit stops the loop"`: after `MaxReruns` (or the daily cap), the state is `IDLE_PATROL` with no summon, and the owner gets one notice.
18. `"failed unattended boss attempt retreats"`: if the boss is not dead after `T` seconds or `K` wipes, the squad disengages, the boss resets (CombatResets) and `BossLocked` releases. Assert that RECALL is allowed afterwards.
19. `"a Master leaving the floor does not delete a boss an assigned squad is fighting"`: the cleanup policy counts assigned squads on the floor.
20. `"boss relic goes to an owner on the floor even when an absent owner's squad lands the kill"`: the relic recipient is chosen among present participants by damage share. It is never dropped when `killer` is absent.

### `dispatch-ledger.spec.luau` (new)
21. `"hybrid kills are counted"`: with the Master on the squad floor, the ledger still adds the kill's Gold and Gems (tagged `Hybrid = true` if the UI splits them).
22. `"the receipt equals the sum of credited kill Gold and Gems at any time"`: 37 kills, check between reports. Throttling only delays the *send*; the snapshot read by Presence is always current.
23. `"recall emits a final receipt"`: the totals in the final message equal the ledger, and the ledger is cleared afterwards.
24. `"boss and stone payouts are itemised"`: the receipt has `Gold`, `Gems`, `Stones` and `Bosses`. The total Gold includes unattended boss Gold.
25. `"client accepts a receipt that arrives before the assignment presence"`: the `Store` buffers it by floor (UI unit if `Store` is bundled; otherwise a Studio check).

### `loot-presence.spec.luau` (new, ordering guard)
26. `"rate(active) >= rate(hybrid) >= rate(passive) on floors 1, 11, 26, 49"`: model expected Gold+Gems per minute with the same kill rate, using relic EV for active and hybrid, the passive buff, and the hybrid wipe-immunity discount. Fails if the passive buff overtakes hybrid.
27. `"passive buff does not change FrontierIncome"`: `FrontierIncome.GoldPerMinute(f)` is identical before and after the buff key flips.
28. `"passive relic conversion never pays RelicBanked Pass XP or quest Relics"`.

### Existing suites to extend
29. `tower-transport.spec`: `"ASSIGN to an uncleared floor is refused even after a squad clear on that floor"` and `"RECALL/ASSIGN spam respects token bucket 4 / 2 per s"` (`Policy` plus the token math, if extracted).
30. `carry-steal.spec` / `relic-satchel.spec`: `"a Master with no standing hero on the floor cannot pick up another Master's relic"` (or: can be duelled with a stand-in), whichever design fixes the porter immunity.
31. `onboarding-guide.spec`: `"Rival lesson does not start while the squad is on another floor"` (`StandingHeroes` must filter by floor).
32. `battlepass.spec`: `"FloorBoss XP from SquadClear source is soft-capped"`, if a new source key is added.
33. `banner-fairness.spec` / `hero-banner-odds.spec` (if pity changes): `"a saved counter above the new MaxPity triggers on the next pull"` and `"odds modal text matches HeroCatalog MaxPity"`.

---

## 5. Studio playtest checklists

Use Studio MCP or `tests/studio-*`. Use `workspace:SetAttribute("UnlockAllFloors", true)` **only** in the scenarios that say so. It bypasses the ASSIGN guard. For the multiplayer cases, use Studio's Test > Clients and Servers with 2 players (P1, P2).

**A. Jump while the squad follows (fix 1)**
1. Hub, then Floor 1 with a 5-hero squad. Stand still and wait for the formation to settle.
2. Jump once. Every hero's root Y returns to within 0.2 studs of the ground within 1 s (`CombatSimulation.DebugEntities()` Y against a raycast).
3. Jump 10 times in place. No hero ends higher than after the first jump.
4. Jump next to a mob so slot 1 is in attack range mid-arc. It lands.
5. Jump up a 2-stud ledge and stand still. The heroes stand on the ledge or below it, never floating.
6. Repeat with a relic carried (jump disabled). The heroes don't hop.
7. Repeat on a stair-heavy floor (Floor 21 Furnace Steps). Running up the stairs should not trigger hops (`isPlayerJumping`).

**B. Heavy terrain and props (fix 2)**
1. Assign to Floor 21 (hub-with-spokes) and then Floor 25 (13 walk heights). Use `UnlockAllFloors` for the assign.
2. Run `tests/studio-tower-assigned-baseline.luau(floorId, 300)`. Record each hero's `NavigationStatus`, `NoProgressSeconds` and `PatrolCampId` per second.
3. Pass: no hero has `NoProgressSeconds > 10`, and every camp in the tour is visited at least once in 5 minutes.
4. Spectate (V) and watch the camps under set pieces (Sorting Shed roof, Ore Crusher gantry). Note any hero standing under a prop or circling.
5. Repeat for one floor per biome (1, 6, 11, 16, 21, 26, 31, 36, 41, 46), including 41–45 VoidCatchY.
6. Run `tests/studio-tower-prop-audit.luau` and the new "prop within camp radius" check.

**C. Loot tracker (fix 3)**
1. Turn off the Guard Post (no Adventurers) and remove potions, so the Gold delta comes only from kills.
2. Assign to Floor 1 and stay at the plot for 3 minutes. Log every `TowerRewards` credit server-side (temporary print) and compare the sum to the HUD receipt after each report and after RECALL.
3. Visit the squad's floor (hybrid) for 60 s, then go home. The receipt must include the hybrid minute (fails today).
4. Recall 10 s after a report. The final total must include those 10 s (fails today).

**D. Patrol route → boss → auto rerun (feature 4), single player**
1. Assign to an already-cleared Floor 2 and stay at the plot. Watch the route A→B→C→A.
2. Kill progress reaches `round(20+1.2*2) = 22`. The boss spawns at the Apex and the squad engages it. The boss dies. The portals spawn **once**. There is no "Floor 2 cleared" toast spam, the streak doesn't change, and no FloorCleared guide event fires.
3. The next loop starts at route[1] with progress 0/22.
4. Check the Pass XP before and after 5 reruns against the soft-cap rule you chose.
5. Run the rerun limit to its cap. The squad keeps patrolling without summoning, and you get one notification.

**E. Recall during boss**
1. In D, press RECALL while the squad is mid-boss. The expected (designed) result is either refused with a clear toast or allowed with a boss reset. Today: `BOSS_LOCKED` with no end while heroes keep respawning.
2. Make the squad underpowered (1 low hero) and assign to a cleared Biome Boss floor. Confirm the boss attempt times out and RECALL becomes possible.

**F. 2-player hybrid and duels**
1. P1 and P2 each have a 3+ hero squad. P1 assigns a squad to Floor 3 and **visits Floor 3**. P2 visits Floor 3 with an active squad.
2. P1 kills mobs. Relics drop and P1 carries them (satchel stack, billboard). P1's squad keeps patrolling.
3. P2 presses `Steal Relic [F]` on P1. The Relic Duel starts, P1's assigned heroes are pulled into the arena, and both sides fight at full HP.
4. After the duel, P1's squad resumes the patrol (not stuck at P1's feet). The prize is moved with `GiveRelicsTo`.
5. P2 steals P1's ground relic. The bounty opens for 3 min. P1 claims it with `F`. The duel runs, the winner takes the top relic plus one random, the loser is locked out, and the thief flag clears.
6. **Porter-immunity case:** P1 assigns the squad to Floor 2 and visits Floor 3 **alone**, then steals P2's relic. P2 tries to claim the bounty. Today the expected failure is "P1 has no heroes standing on this floor". Record the designed outcome.
7. P1's squad (hybrid) wipes on Floor 3. Confirm whether the satchel spills and whether wipe loss applies, then compare with GDD §2.5 item 3. Today it is neither (stationed path).
8. Defeated duel heroes show `COMA` presentation and return at pre-duel HP afterwards.

**G. Two squads, one floor, kill credit**
1. P1 assigns to Floor 4 and stays home. P2 visits Floor 4, reaches the boss threshold, and fights the boss.
2. P1's squad joins in and lands the kill. Today P2 gets the clear rewards but **no boss relic** (CS:3911). After the fix, P2 gets the relic.
3. P2 leaves Floor 4 mid-fight. With feature 4, a boss P1's squad summoned must not be despawned (CS:3454-3461).
4. P1 arrives mid-fight (VISIT) 2 s before the boss dies. Decide and verify: does P1 get full boss rewards from squad damage that happened while away? (CS:3856-3862 counts the whole DamageLedger.)

**H. Leave and rejoin mid-assignment**
1. Assign, wait 60 s, and leave. On rejoin, the squad follows you in the hub, the receipt is gone and nothing was double-paid (Gold balance equals pre-leave plus the Guard Post offline payout).
2. Leave while the squad is mid-boss. Rejoin. Confirm no orphan boss is left in a room that nobody pins (watch the room retire after 60 s, TFS:741-751).

**I. Server shutdown mid-rerun**
1. In D, during the boss fight and with one relic carried in a hybrid run, shut down the server (Studio stop / `BindToClose`, DataManager:2748).
2. On the next join: currencies equal the last credited kill (kills pay immediately), the carried relic is lost (dropped on disconnect, TFS:719), and no rerun counter or setting is corrupted (`profile-persistence` sanitize).

**J. AFK**
1. Assign, go home, and don't touch input for 20 minutes. The Roblox idle kick fires. Confirm the earnings until the kick are saved and that nothing claims offline squad income.
2. Assign/recall spam: 20 assign/recall toggles in 5 s. Expect `RATE_LIMITED` after 4 and no duplicated squads. `RECALL_COOLDOWN` applies.

**K. Floor selector**
1. After 10 unattended reruns of Floor 5, `HighestClearedFloor` and `MaxFloorReached` are unchanged and the selector shows the same unlocks.
2. Try ASSIGN to `HighestClearedFloor+1` from a crafted request (Studio command bar firing the remote). Expect `FLOOR_NOT_CLEARED`.

---

## 6. Edge cases and exploit vectors

1. **Auto-rerun farming loop:** the boss Pass XP is uncapped (60 or 150 per clear), and boss Gold and Promotion Stones roll every clear. Mitigations: route unattended clears through the soft cap or pay 0 XP; add a daily cap on unattended boss clears; repeat boss rewards are already Gold plus a coin-flip relic, so for passive convert the relic at a reduced share.
2. **AFK abuse:** there is no `.Idled` handler, so ordinary AFK ends at 20 minutes. Auto-clickers and anti-AFK scripts beat that. Assume 24/7 farming per open client and size the passive rates for that, or add diminishing returns (for example, full rate for the first hour of a dispatch, then 50%).
3. **Assign to a never-cleared floor:** blocked by `FloorLimit` (TFS:507-510). Studio flags bypass it, so add the server-side `firstClear == false` assert for unattended clears (spec 14).
4. **Recall/assign spam:** a token bucket of 4 with refill 2/s (TFS:368-372), a 6 s recall cooldown, and a ledger idempotency of 64 entries over 60 s. Risk: each ASSIGN resets `DispatchEarnings` (TFS:353), so spam erases the receipt. Each ASSIGN also rebuilds patrol state and pins rooms. Fine for the economy, but check the perf of `EnsureRoom` builds across 50 floors (the 30 s build cap).
5. **Boss kill credit when the Master arrives mid-fight:** rewards use the cumulative `DamageLedger[UserId]` (CS:3858-3859), including damage dealt while the owner was away. With feature 4, "pop in at 1% HP" collects full boss Gold, Stones, a relic roll and Pass XP for an unattended fight. Decide whether only damage dealt while present counts (ledger split by presence).
6. **Two Masters' squads on one floor:** they share camps (no ownership), so the faster squad starves the other. Only Masters present or spectating scale camps (`MastersOnFloor`, TFS:65). Note that **spectating (V) counts as present for scaling** but not for loot, so a passive owner can spectate to get +40% mobs. Unattended squads all share one boss, so an auto-summon by squad A reuses B's boss.
7. **Rerun while another player is mid-fight on the same floor:** an unattended rerun must be **per-owner state only** (progress, surge). Never `ClearFloorBoss` or reset room camps. The Rerun portal is already per-player (CS:3569-3580). Keep it that way.
8. **Porter duel immunity** (section 2, hybrid): solo visitors with a squad elsewhere can steal and can't be duelled.
9. **Kill-steal relic loss** (CS:3911): an existing bug that gets much more frequent once squads summon bosses.
10. **BossLocked deadlock** with respawning stationed heroes (CS:4222-4228): this exists today if an assigned squad touches any boss. It will be routine with feature 4.
11. **Boss cleanup ignores assigned squads** (CS:3454-3461): deletes bosses mid-fight.
12. **Hybrid out-earns active** (wipe immunity, CS:863-868): active > hybrid is already broken today.
13. **Surge packs outside the 48 budget** (TER:540-575) multiply with unattended progress.
14. **Pity:** a player at 119/120 when pity is removed or raised feels robbed. Grandfather the counters or give one-time compensation. Never lower odds without updating the odds UI in the same release.
15. **Onboarding:** an unattended clear firing `FloorCleared` would hand out lesson rewards (Gold/Gems) without play (OnboardingService:556-572).
16. **Rejoin double-dip:** none found. Kills pay immediately and assignment state is session-only. Re-check if a "pending squad rewards paid on recall" design is chosen, because a shutdown would lose those (pay per event instead).

---

## 7. QoL suggestions (value / cost)

1. **Boss-killed / rerun-done toast and HUD chip ("Floor 7 cleared by your squad · run 3/10")**: high value (makes feature 4 visible); low cost (reuse `SendToast` and ViewSquadBar).
2. **One-tap "Visit my squad"** (VISIT `SquadFloorId` from ViewSquadBar, landing at the squad's regroup anchor, not the Sanctuary): high value for hybrid; low-medium cost (spawn point like `ApexArrival`, TFS VisitFloor `spawnAt`).
3. **Rerun limit setting** (Off / 5 / 10 / ∞, in `profile.Settings` via `SettingsConfig.Sanitize`, no schema bump): medium value; low cost. It doubles as an anti-farm knob.
4. **Auto-recall after K unattended wipes or a boss attempt timeout**: high value (fixes the BossLocked deadlock); medium cost. Note there is **no fatigue stamina**: `Stamina` is the skill gauge (GDD line 9), so "auto-recall at low stamina" isn't meaningful. Use HP or wipes instead.
5. **Stuck auto-teleport with a visible poof** (hero UNREACHABLE for 8 s, warp to the nearest graph node or regroup anchor, never a Sanctuary during a boss): high value (fix 2 safety net); medium cost (HN plus a renderer VFX).
6. **Final dispatch receipt on recall and on rejoin** ("While you were away: +X Gold, +Y Gems, 2 bosses"): high value (fixes trust in fix 3); low cost if session-only; medium with persistence (v20 migration).
7. **Route preview in the Floor Selector** (A→B→C markers and boss threshold for the assigned floor): medium value; medium cost.
8. **Receipt shows rate (Gold/min) and passive vs hybrid split**: medium value (teaches active > hybrid > passive); low cost.
9. **"Squad stuck" indicator in ViewSquadBar** (any hero `NoProgressSeconds > 5`): medium value for QA and players; low cost (attribute from SquadStatus).
10. **Confirm dialog when ASSIGN would drop a running receipt** (re-assign resets `DispatchEarnings`): low-medium value; low cost.

---

## 8. Not verified

- The visual repro of fix 1 (the cause comes from reading; it needs a Studio check, plan A).
- Which Y-axis cause in fix 2 dominates on the designer's floor. Ask which floor and props.
- Whether the currency bar abbreviates numbers (fix 3 item 5).
- The Rival-lesson soft-lock with a squad elsewhere (only `StandingHeroes` was read).
- Duel-return behaviour of an assigned squad's patrol state after a hybrid duel.
- The full `PlanActiveFollow` behaviour on ledges (SM:541-815, skimmed only).
- Client `TowerController` and `SquadController` flows for assign and recall (not read).
