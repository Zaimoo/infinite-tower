# Economy Implementation Plan: From the Model to the Game

**Status:** built, 2026-12-03. Steps 0–14 merged in PRs #399–#413; the values to publish are in `LAUNCH_PRESET.md`. Every step's key defaults to live behaviour.

**Source:**

- `ECONOMY_ESTIMATES_PLAN.md` §5 (Economy & Progression, candidates E1–E8) and §6 (store) say what to change and why.
- `ECONOMY_ESTIMATES.md` §6 lists the before and after values the model (`tools/econ-model/`, `proposed` preset) chose.
- `COMBAT_IMPLEMENTATION_PLAN.md` Step 12 (Attunement cap `2.5x`, C9) waits on this plan's Attunement reference change, so it is scheduled here as Step 5.

**Scope:** Phase 2 of the unified plan (E1–E6, plus combat Step 12). Store and compliance (Phase 3), the Gold sinks (E7) and the post-F50 endgame (E8) get their own plans.

---

## 1. Ground rules for every PR

1. **One PR per step, each branched from `main` after the previous one merged.** No stacked PRs. Conventional commits (`feat(economy): ...`).
2. **Every behaviour change ships behind an `EconomyTuning` key (Step 1)** whose default is today's live value, so merging changes nothing until the key is set in ConfigService. Exceptions ship on: signed-off changes (the weapon donor rule) and bug fixes (Alpha XP, the test weapons in new profiles).
3. **Save changes go through `ProfileMigrations`**, with a new schema version and a spec on an old-shape profile. Fields are added even while their key is off, so turning a key on never needs a migration.
4. **The server stays authoritative.** Global keys that shared code reads on both sides (the stat curve, the Attunement cap) are mirrored to `ReplicatedStorage` attributes by the server; the client never sends them.
5. **Each PR includes:** a `tests/*.spec.luau` case registered in `tests/run.ps1`; a model setting that matches it, so `python3 -m tools.econ_model --verify --check-doc` keeps describing the game; the GDD section it changes (§4.2 curve, §4.1 banners, §4.7 Pit, §4.8 rewards, §4.9 Pass, §7 weapons); and a Studio check noted in the PR.

---

## 2. Order and dependencies

| Step | What | Plan ID | Size | Depends on |
| ---: | --- | --- | :---: | --- |
| 0 | Model: boss attempts feed the persona calendar; pacing re-checked | §5.3 | S | – |
| 1 | `EconomyTuning` switchboard (ConfigService, global keys mirrored for the client). Merged in PR #400 (`EconomyTuningService`) | – | S | – |
| 2 | Unified F1–F50 stat curve and an accurate `RecommendedPower` (`UnifiedCurve`). Merged in PR #401 | E1 | M | 1 |
| 3 | Per-hero Attunement reference, extrapolated past F50 (`AttunementPerHero`). Merged in PR #402 | E1 | S | 1 |
| 4 | Banner seed parity (Aaron, Catio, Ignis, Diran) and no test weapons in new profiles. Merged in PR #403 | E1 | S | – |
| 5 | **Combat Step 12:** Attunement cap `<= 2.5x`, shown in the squad UI (`AttunementHeadroom`). Merged in PR #404 | C9 | S | 2, 3 |
| 6 | Weapon donor rule Option A and Batch Auto-Promote (ships on: signed). Merged in PR #405 | E2 | M | – |
| 7 | Combat XP curve, the Alpha XP fix, Boss first-clear XP (`CombatXpCurve`). Merged in PR #406 | E4 | S | 1 |
| 8 | Rested XP pool, shown on the defeat screen (`RestedXpBonus`). Merged in PR #407 | E4 | M | 1, 7 |
| 9 | Gem re-anchoring: kill Gems, relic payouts, first-clear and quest Gems (`GemReanchor`). Merged in PR #408 | E3 | M | 1 |
| 10 | Banner fairness: soft pity, 50/50 on every Exalted+, 300-pull Wishlist Spark (`BannerSoftPity`, `WishlistSpark`). Merged in PR #409 | E3 | M | 1 |
| 11 | Free auto-synthesis of Common/Uncommon fodder (`AutoSynthFodder`). Merged in PR #410 | E3 | S | 1 |
| 12 | Welcome-back loop: Guard Post frontier share, non-resetting calendar, New Master track, income-scaled Gold (new key `IncomeMinuteRewards`; Pass Gold as income minutes moves to Step 13 `PassV3`). Merged in PR #411 | E5 | M | 1 |
| 13 | Quest-weighted Battle Pass (`PassV3`: 2,500 XP levels, capped combat XP, bigger quests, post-30 Bonus Chests, v3 rows). Merged in PR #412 | E6 | S | 1 |
| 14 | Launch preset: the values to publish, re-verified with every key on. `LAUNCH_PRESET.md`, merged in PR #413 | – | S | 2–13 |

Steps 4, 6 and 7 do not depend on each other and touch different files.

---

## 3. Step 0: Attempts factor in the model

- **Why:** pacing assumes every boss falls first try. Under the combat v4 set, Casuals take about `1.5` attempts per boss, Core `1.2` (`ECONOMY_ESTIMATES.md` §2.3). §5.3 of the unified plan says to re-run pacing with this before tuning XP.
- **Change:** `progression.simulate_persona_calendar` charges each boss floor `(attempts - 1)` extra clear times and `25%` of a floor's unbanked loot per failure, using `combat.py`'s per-persona attempts for the `proposed` preset. `live` keeps `1.0` so `--verify` still reproduces Appendix A.
- **Judge:** Core F50 stays in D42–55, Casual stays within 14 days per biome through F35. If not, give XP back (`CombatXpFloorGrowth` or Rested) rather than easing combat, and record the new values.

## 4. Step 1: `EconomyTuning` switchboard

- **New** `Shared/Config/EconomyTuning.luau` (same shape as `CombatTuning`: `Default`, `Min`, `Max`, `Step`, `Note`, plus `Scope = "Global" | "Player"`).
- **Server:** `CombatTuningService` becomes generic over a key registry; `EconomyTuningService` is a second instance. Player-scoped keys enrol a player at join (economy affects every session, unlike combat's first boss). Global keys read the universe config only and are mirrored to `ReplicatedStorage` attributes (`EconomyTuning_<key>`), so shared modules read them the same way on both sides through `EconomyTuning.Read(key)`.
- **Refresh:** global keys that change mob stats (Steps 2, 3, 5) apply at server start only; a published change reaches new servers. Player keys refresh like combat keys.
- **Tests:** sanitising, global mirroring, player enrolment at join, defaults when ConfigService fails.

## 5. Step 2: Unified F1–F50 curve (E1)

- **Key:** `UnifiedCurve` (global, default `false`).
- **Change** (`StatBalance.luau`): with the key on, one anchor list from Floor 1 (the model's `proposed_squads`), role multipliers `2/0.032, 7.5/0.062, 14/0.075, 22/0.085`, `TowerDifficulty` `1.15 / 1.10`, taper from Floor 35, and no Floors 1–9 legacy scale. Off, today's tables. `AnchorAt`, `ExpectedSquadSize`, `GetFloorStats` and `GetTowerFloorStats` pick the active set, so the combat Step 7 boss curve follows automatically.
- **`RecommendedPower`** (`TowerFloorConfig`): with the key on, the on-curve squad power at that floor (what the curve was built from) instead of the apex-mob estimate.
- **Expect:** worst floor step `1.73x` (live F10 `15.10x`), `5.8x–6.3x` squad DPS per biome.
- **Accelerating refit (2026-12):** the unified curve drops the sawtooth (every floor is harder than the one below; only the Biome Boss keeps `x1.30`, `StatBalance.UnifiedBossStep`) and the top three biomes climb faster: `x10.2 / x15.2 / x21.5` squad DPS (`x1.59 / x1.72 / x1.85` a floor) after `5.8x–6.3x` through Floor 35. New Floor 40/45/50 anchors: Floor 50 is two `7★` Mythicals and three `7★` Legendaries on `7★` Mythical weapons (`RecommendedPower` `24T`, was `1.6T`). A maxed free squad (the three Mythicals, two best Legendaries, free tier-7 `7★` weapons) is ~`57T`, ~`75T` with Training Grounds Lv.5. Model pacing: Core F50 `D48 → D57`, Grinder `D20 → D24`, Casual F50 `D129 → D156`; Floors 1–35 unchanged. With headroom `1.13` the Attunement cap stays `1.13x` an on-curve hero two floors ahead, so it reaches `~3.9x` the same floor's hero on Biome 10 (`~2.6x` through Floor 35).
- **Tests:** both curves reproduce the model's per-floor HP and ATK; the step and band checks.
- **As built:** Raids keep today's curve (`GetFloorStats(floor, role, true)`): their bosses follow player power, not the curve. Specs force a key with `EconomyTuning.Override`. In unified mode the permanent-banner squad sits at `1.09x` / `0.95x` of `RecommendedPower` on Floors 10 / 30 (live `1.89x` / `1.77x` short).

## 6. Step 3: Per-hero Attunement reference (E1)

- **Key:** `AttunementPerHero` (global, default `false`).
- **Change:** `TowerFloorConfig.AttunementReferencePower` with the key on returns the on-curve **per-hero** power (`SquadPower / Size`) at `f + 2`; past Floor 50 it extrapolates the F45→F50 growth instead of clamping. `StatFormulas.GetAttunementCap` no longer divides by squad size in that mode, and its cache is keyed by the active settings.
- **Expect** (with Step 2 on): the cap is `1.7x–3.0x` an on-curve hero, against `5.1x–25.3x` live.

## 7. Step 4: Seed parity and clean new profiles (E1)

- **Ships on.** `HeroCatalog` seeds: Aaron `36/450/1.00`, Catio `38/300/0.95`, Ignis `40/450/1.00`, Diran `44/300/0.90` (ATK/HP/interval), so permanent-banner heroes are no longer `0.41x–0.57x` Han.
- **Ships on.** `createDefaultPlayerProfile` keeps only the two starter greataxes its heroes equip; the seven spare forge test weapons are gone. Existing saves keep theirs.
- **As built:** the model's `live` preset now carries the new seeds, so the v2 audit's F10 Attunement overshoot reads `9.21x` (was `14.86x`) and the live permanent-banner squad sits at `1.17x` / `1.06x` of `RecommendedPower` on F10 / F30 (was `1.89x` / `1.77x`).

## 8. Step 5: Attunement cap `<= 2.5x` (combat Step 12, C9)

- **Key:** `AttunementHeadroom` moves from `CombatTuning` (never read) to `EconomyTuning`, global, default `1.25`.
- **Change:** choose the headroom in the model so the cap stays `<= 2.5x` an on-curve hero on every floor with Steps 2 and 3 on, and assert it in `--verify` (the unified plan's "Still to add: Attunement `<= 2.5x`"). The squad UI shows the cap next to squad power ("Attuned to N").
- **Outside the tower:** Raids and the Power Leaderboard stay uncapped.
- **As built:** `StatFormulas.GetAttunementHeadroom()` reads the key, and the cap cache is keyed by curve, reference and headroom. With Steps 2 and 3 on, the live `1.25` peaks at `2.74x` an on-curve hero on F1; **`1.13`** peaks at `2.48x` (F1) and sits at `1.5x–2.4x` elsewhere. The model's `proposed` preset uses `1.13`, and `--verify` asserted the cap stays `<= 2.5x` an on-curve hero (`SquadPower / Size`) on every floor; since the accelerating refit (Step 2) it is `~2.6x` through Floor 35 and up to `~3.9x` on Biome 10, still `1.13x` an on-curve hero two floors ahead. Launch config: `AttunementHeadroom = 1.13` with `UnifiedCurve` and `AttunementPerHero` on. The Squad Deploy badge shows `ATTUNED TO N` (the per-hero cap) and the squad's Tower Power under Squad Power, in gold when the cap trims it.

## 9. Step 6: Weapon donor Option A (E2, signed)

- **Ships on.** `WeaponPromotion.IsDonorFor`: donors are `1★` weapons of the same rarity (any type), still `1..6` of them per star, so `22` copies make a `7★` instead of `5,040`. Existing `2★+` weapons keep their stars.
- **Batch Auto-Promote** at the Forge Smelter: promote a chosen weapon as far as its `1★` same-rarity spares and Gold allow, never touching locked or equipped weapons.
- **Dropped:** the "Gold cost on bulk 10x rerolls" part of E2. The Open Forge reroll is free now (`ForgeRollService`), so there is nothing to price.
- **As built:** `IsDonorFor` requires `donor.Star == 1`. `WeaponPromotion.AutoPromotePlan` (pure, shared with the UI preview) and `AutoPromote` (runs the plan through `Promote`, one atomic star at a time); Forge action `AUTO_PROMOTE` in `ForgeTransactions`; an `AUTO-PROMOTE → N★` button on the Smelter's materials screen with a two-tap confirm. Spares exclude the target and locked, equipped or enchanted weapons, weakest first. `GuideLessons` counts 1★ spares for the upgrade lesson. The model's `live` preset now uses Option A, so the report's live column reads `22` copies to `7★` (was `5,040`) and the live mid/endgame Tower Flow Ratio `80%` (was `22%`). `tests/forge.spec.luau` also pins the new squad DPS after Step 4's Aaron seed (it failed on main since #403).

## 10. Step 7: Combat XP curve (E4)

- **Ships on (bug):** Alphas grant the Elite amount, not the Regular one (`awardParticipationXP` treats every non-Boss, non-Elite as Regular).
- **Key:** `CombatXpCurve` (player, default `false`): XP `7/20/35/65` (Regular/Elite/Alpha/Boss) `x CombatXpFloorGrowth^(floor - 1)` (`1.033`), and `5x` XP the first time a Biome Boss is cleared.
- **As built:** `ServerScriptService/Combat/CombatXpRules.Amount` (pure) gives the amount and the per-grant cap; `awardParticipationXP` reads both keys per Master and the first clear (`floor > HighestClearedFloor`) before the boss reward records it. The `5x` goes to **every floor's boss** on its first clear, as the econ model's `boss_xp_burst` counts it, not only Biome Bosses. With the curve on, the per-grant cap is the amount itself (the live `150` would flatten everything past about F25 and the first-clear burst); `DataManager.GrantCombatXP` and `PitService:GrantCombatXP` take that cap, and the Hero XP Potion scales it too. The model's `live` preset now pays Alphas `65`. `tests/combat-xp-curve.spec.luau`.

## 11. Step 8: Rested XP (E4)

- **Save:** `profile.RestedXp = { Minutes, LastAccrualDay }` (migration).
- **Key:** `RestedXpBonus` (player, default `0`; v3 value `2.0`), with `RestedXpMinutesPerDay` (`30`) and `RestedXpCapMinutes` (`90`). Each UTC day away adds minutes up to the cap; while minutes remain, combat XP gets the bonus and tower time drains the pool.
- **UI:** a Rested chip on the HUD, and the defeat screen says how much Rested XP is waiting (unified plan §6.1: the defeat screen shows free help, never an offer).
- **As built:** `Shared/Util/RestedXpRules` (pure) and `Core/RestedXpService` (1 s tick). The first tick after a profile loads accrues the UTC days since `LastAccrualDay` (it waits up to 15 s for the player's tuning snapshot, so an experiment arm is read, not the universe value); after that, each second on a tower floor (Floors 1–50) drains the pool. With the bonus off nothing accrues or drains and only the date moves on, so switching it on later never pays out a backlog. Combat XP uses `max(Hero XP Potion, 1 + RestedXpBonus)`: they never stack, as in the model. Schema **13** (`ProfileMigrations.ToV13`) adds `RestedXp = { Minutes = 0, LastAccrualDay = today }`, and every load repairs a damaged pool. Attributes `RestedXpMinutes` / `RestedXpBonusPct` drive the `Rested 45m` chip in `BoostStrip` and the defeat line "Rested XP waiting · N min at +P% hero XP". `tests/rested-xp.spec.luau`.

## 12. Step 9: Gem re-anchoring (E3)

- **Key:** `GemReanchor` (global, default `false`).
- **Change:** relic payouts from the model's `proposed_relics` (Gold `149x` total inflation instead of `474x`); first-clear Gems `25 + 5 x floor`, `500` per biome tier at a Biome Boss; `120` Gems for finishing the daily quests.
- **Expect:** `12–52` pulls an hour of active play instead of `96–305` (as first planned; with kill Gems left at today's rates and the per-biome relic Gem scale, the model now gives about `50–111`).
- **As built:** kill Gems were first re-anchored to `0.15/1/5/30` (paid by rolling the fraction) and later put back to today's rates for both settings, because a sent (idle) squad earns them too; `FirstClearGems` / `BiomeBossFirstClearGems` replace the inline `10 + 2 x floor` / `300 x tier`. `RelicConfig` carries `ReanchoredPayout` on every biome relic and `PayoutOf(spec)` picks the table (`RelicService`, `FrontierIncome`). The pedestal prices first followed the re-anchored Urn Gold too; that was later dropped, so `ArtifactCatalog.PedestalCostTables` (and the model's `compute_open_forge_pedestal_costs`) always price from the base Urn Gold, whether `GemReanchor` is on or off. The 120 daily-quest Gems are paid by the claim that finishes the day's dailies (`BattlePassRules.AllDailyClaimed`), so each day pays once without a save field; XP paid automatically at the reset for unclaimed quests does not pay them. The key is global and not `AtStart`, so a change reaches running servers. `tests/gem-reanchor.spec.luau`.
- **Later, outside the switchboard:** every kill pays ×3 Gold and Gems (`TowerFloorConfig.KillGoldMultiplier` / `KillGemMultiplier`, constants, not a key), the same with `GemReanchor` on or off. `FrontierIncome.GoldPerMinute` (the income anchor for the Fortress Tree, the Guard Post and income-minute rewards) still counts kills at the base table, so those prices do not move; the Robux Gold and Gem packs scale with the boosted patrol income instead (`PatrolGoldPerMinute` / `PatrolGemsPerMinute`, GDD §4.10). Fortress Tree node prices and Open Forge pedestal prices were then raised by `FrontierIncome.PatrolGoldRatio` at their gate or target floor (×2.79 at Floor 1 down to ×1.14 at Floor 50), so they cost the same minutes of play as before the boost (GDD §4.3, §7.4). Pedestal prices were then tripled again (`ArtifactCatalog.PedestalPriceMultiplier`, three Urns per weapon) and the Forge's upper-tier odds steepened (Mythical `0.1%` → `0.03%`), so weapons are a main late Gold sink and Roll Luck upgrades matter; Gold becomes the binding gate at Floors 40–50.

## 13. Step 10: Banner fairness (E3)

- **Keys:** `BannerSoftPity` (global, default `false`) and `WishlistSpark` (global, default `0`; v3 `300`).
- **Change:** soft pity from pull `90` (Call of the Rift) and `75` (A Star's Arrival), the model's new rates, and the 50/50 on every Exalted+ hit on A Star's Arrival. The Wishlist Spark: every `300` Call of the Rift pulls the Master picks any Legendary or Mythical from that banner.
- **Save:** a spark counter and the wishlist choice (migration). **UI:** the counter and a picker on the Summoning Altar.
- **Built:** `Shared/Util/BannerFairness` holds the rules (rates, ramp, Wishlist state). Banners carry `FairRates` and `SoftPityStart` in `HeroCatalog`. (The 50/50 on A Star's Arrival, `FairFeatured5050`, was later removed with the guaranteed-Astrea pity.) `DataManager.RollSummons` rolls with them, and every Call of the Rift pull counts towards the Spark. The `ProgressionRemotes.WishlistSpark` remote handles `SET` and `CLAIM`. Schema 14 adds `profile.WishlistSpark`. The altar's Call of the Rift card has the Wishlist row (counter, CHANGE, CLAIM), and the banner teasers, odds window, Hero Index and Blessing panel read the rates in force. Spec: `tests/banner-fairness.spec.luau`. The ramp matches `tools/econ-model/progression.py` `_roll_tier_with_soft_pity`. The model's `live` preset is unchanged, since both keys default off.

## 14. Step 11: Auto-synthesis (E3)

- **Key:** `AutoSynthFodder` (player, default `false`). New Common and Uncommon heroes past the inventory cap feed The Pit automatically (free), into the hero the Master marks, instead of being refused.
- **Built:** the rules are in `Shared/Util/AutoSynthRules`: which heroes are fodder, which targets are valid, weakest-first picking, and the over-cap allowance. The Pit command `AUTO_TARGET` saves `profile.AutoSynthTarget`, an optional field that `SyncProfile` clears when it is stale. `PitService:AutoFeed` applies synthesis EXP for free. `DataManager.RequestSummon` lets a summon past the cap go ahead while the roster is not already over it, and `RollSummons` calls `AutoFeedOverflow`, so Robux packs feed too. The key is a `ClientKey`, and the Pit shows SET AUTO-FEED / AUTO-FEED ✓ on the recipient panel. Spec: `tests/auto-synth.spec.luau`.

## 15. Step 12: Welcome-back loop (E5)

- **Keys:** `GuardPostFrontierShare` (player, default `0` = live flat rate; v3 `10%–18%` of `FrontierIncome` by Guard Post level), `CalendarNoReset` (default `false`), `NewMasterTrack` (default `false`).
- **Change:** Guard Post offline Gold as a share of the frontier income per minute; a missed day no longer resets the 7-day calendar; a one-time 7-day New Master track (`1,800` Gems in all); Calendar, Weekly Chest and Pass Gold paid as income minutes.
- **Save:** the New Master track's progress (migration).

## 16. Step 13: Quest-weighted Battle Pass (E6)

- **Key:** `PassV3` (global, default `false`): `2,500` XP a level; kill XP `1/4/15` and relics `8`, soft-capped at `750` combat XP a day (`20%` after the cap); daily quests `1,200` XP, weekly `6,000`; a repeatable chest every `2,000` XP past Lv.30; the free row from the model. The model's v3 Premium row was taken out (PR after #416): the paid row stays the live one and is set with the store prices.
- **Expect:** Core Lv.30 on D18–22, Casual Lv.22+.
- **Built:** `BattlePassConfig.V3` (rows hit the model totals exactly; quests carry `XpV3`), `BattlePassRules` reads every pass value through `XpPerLevel`/`XpFor`/`QuestXp`/`Rows`. The Bonus Chest (`10` income minutes + `50` Gems) is not in the model yet; calibrate it with the launch preset. Schema v16 adds `ChestXp`, `CombatDay`, `CombatXp`.

## 17. Step 14: Launch preset

Re-run the model with every key at its v3 value, record the result in `ECONOMY_ESTIMATES.md`, and list the ConfigService values to publish in one table (combat and economy). A Studio pass on Floors 1, 5, 10 and 20 with a fresh profile checks the early game. Turning the keys on in live is the team's call, as A/B tests per unified plan §8.

- **Built:** `LAUNCH_PRESET.md` lists every economy and combat key with its live default and the value to publish, the order, and the model's expectations with every key on (the `proposed` preset already runs with all of them). Still open there: the Studio pass on Floors 1/5/10/20, the Bonus Chest size, Casual pacing past F30 and combat calibration.

---

## 18. Not covered here

- Store and compliance (unified plan §6.3, Phase 3), including `GemsPerVault`, `PolicyService` and the paid-overflow fix.
- E7 Gold sinks and E8 the post-F50 endgame (Phase 4).
- Combat Step 11 (a Signature answer for squads without a Healer) is still open in `COMBAT_IMPLEMENTATION_PLAN.md`.
- Launch blockers in unified plan §9 (`UnlockAllFloorsForTesting`, the `ProfilePersistence` Studio fallback).
