# Launch Preset: ConfigService Values to Publish

**Status:** 2026-12-03. Economy Step 14 of `ECONOMY_IMPLEMENTATION_PLAN.md`. Every key below is in the game with its live value as the default, so the game today plays as before. This page lists the value each key should be published at, and in what order.

**Source of the values:**

- Economy: the econ model's `proposed` preset (`tools/econ-model/inputs.py`), which runs with every economy key at its v3 value. Its results are `ECONOMY_ESTIMATES.md`, and `python3 -m tools.econ_model --verify --check-doc` keeps that page in step with the model.
- Combat: the simulator v4 targets in `COMBAT_IMPLEMENTATION_PLAN.md` §4.

Publishing is the team's call. Unified plan §8 says how: keys that change how a fight feels run as `ConfigService` experiments first.

---

## 1. Economy keys (`EconomyTuning`)

Global keys apply to every player. "At start" keys are read when a server starts, so a published change reaches new servers only. Player keys can run as per-player experiments.

| Key | Scope | Live (default) | Publish | Step | Notes |
| --- | --- | --- | --- | ---: | --- |
| `UnifiedCurve` | Global, at start | `false` | `true` | 2 | Publish together with the next two keys. |
| `AttunementPerHero` | Global, at start | `false` | `true` | 3 | |
| `AttunementHeadroom` | Global, at start | `1.25` | `1.13` | 5 | Keeps the cap `<= 2.5x` an on-curve hero (peak `2.48x` on F1). Only valid with Steps 2 and 3 on. |
| `CombatXpCurve` | Player | `false` | `true` | 7 | |
| `CombatXpFloorGrowth` | Player | `1.033` | `1.033` | 7 | Already at the v3 value. |
| `RestedXpBonus` | Player | `0` | `2` | 8 | `+200%` combat XP while Rested. |
| `RestedXpMinutesPerDay` | Player | `30` | `30` | 8 | Already at the v3 value. |
| `RestedXpCapMinutes` | Player | `90` | `90` | 8 | Already at the v3 value. |
| `GemReanchor` | Global | `false` | `true` | 9 | |
| `ReanchorGemScale` | Global | `1` | `1` | 9 | Multiplier on the per-biome relic Gem scale (×3.5 to ×1.51). Raise or lower it to tune Gem income live; `0` turns the scale off. |
| `BannerSoftPity` | Global | `false` | `true` | 10 | Updates the odds window too (`FairRates`). |
| `WishlistSpark` | Global | `0` | `300` | 10 | |
| `AutoSynthFodder` | Player | `false` | `true` | 11 | |
| `GuardPostFrontierShare` | Player | `0` | `0.10` | 12 | 10% at Lv.1, +2 points a level (18% at Lv.5). |
| `CalendarNoReset` | Player | `false` | `true` | 12 | |
| `NewMasterTrack` | Player | `false` | `true` | 12 | |
| `IncomeMinuteRewards` | Player | `false` | `true` | 12 | |
| `PassV3` | Global | `false` | `true` | 13 | Publish at a season rollover: XP already earned is re-read at the new level size. Changes the free row only; the Premium row is set with the store prices. |

The weapon donor rule (Option A, Step 6), the Alpha XP fix and the clean new profiles (Step 4) shipped on and have no key.

## 2. Combat keys (`CombatTuning`)

| Key | Live (default) | Publish | Step | Notes |
| --- | --- | --- | ---: | --- |
| `BossResetHeal` | `true` | `true` | 2 | Shipped on. |
| `RecallCooldown` | `6` | `15` | 3 | Experiment first: control `6`, variants `12` and `15`, then `15` against `18`. |
| `RecallPacify` | `2` | `1` | 3 | |
| `RecallLandingOffset` | `0` | `8` | 3 | |
| `PerfectRecallGauge` | `0` | `20` | 3 | |
| `TelegraphLockLead` | `0` | `0.8` | 5 | |
| `TelegraphWindupScale` | `false` | `true` | 6 | |
| `SignatureDamageScale` | `0` | **`0.5` at most** | 7 | The v4 target is `1`, but it must stay `<= 0.5` until combat Step 11 (a Signature answer for squads without a Healer) ships. Ramp `0.25`, then `0.5`. |
| `BossFightSeconds` | `0` | `50` | 7 | Ramp only with Steps 2, 3 and 9 live. |
| `BossBasicShare` | `0` | `0.125` | 7 | Same rule as `BossFightSeconds`. |
| `BossPhase2` | `false` | `true` | 8 | |
| `BossGapCloser` | `false` | `true` | 9 | |
| `BossEnrageSeconds` | `0` | `120` | 9 | |
| `BossMercy` | `false` | `true` | 10 | |

## 3. Order

1. **Progression set, together, at a server restart:** `UnifiedCurve`, `AttunementPerHero`, `AttunementHeadroom = 1.13`. They change mob stats and the Attunement cap, which only make sense as a set.
2. **Economy keys with no combat effect:** Steps 7–13. They can go one by one as experiments. `PassV3` waits for a season rollover.
3. **Combat set:** Steps 2 and 3 first, then 5, 6, 8, 9 and 10, then 7 (`SignatureDamageScale` capped at `0.5`).

Guardrails for every experiment (unified plan §8): D1, session length and revenue per DAU, plus churn within 48 h of a failed boss attempt.

## 4. What the model expects with every key on

From `ECONOMY_ESTIMATES.md` (§1.3, §4.3, §4.4):

| Measure | Live | Launch preset | Target |
| --- | --- | --- | --- |
| Core reaches F50 | Day 103 | **Day 48** | D42–55 |
| Casual reaches F20 | Day 17 | **Day 11** | D10–14 |
| Casual reaches F30 / F40 / F50 | D50 / D119 / > D400 | **D36 / D71 / D129** | D25–30 / D45–55 / D50–60 (late) |
| Grinder reaches F50 | – | **Day 20** | needs a post-F50 loop (E8) |
| Core Battle Pass Lv.30 | Day 2 | **Day 19** | D18–22 |
| Casual Battle Pass on Day 28 | Lv.30 on Day 8 | **Lv.26** | Lv.22+ |
| Boss attempts per first clear, mean (Casual / Core) | – | **1.54 / 1.19** | about 1.5 |

## 5. Still open before publishing

- **Studio pass with a fresh profile on Floors 1, 5, 10 and 20 with every key on:** not done yet. Set the keys with `ConfigService:SetTestingValue` in a Studio session, clear each floor, and check the boss attempts and rewards against §4.
- **Bonus Chest size (`BattlePassConfig.V3.Chest`):** not in the model. At `10` income minutes and `50` Gems, the model's Core player opens about 20 chests a season (`1,000` Gems) and a Grinder about 44 (`2,200`). That is up to 80% of the free row's `2,700` Gems. Calibrate it or cut the Gems before publishing `PassV3`.
- **Casual pacing past F30** stays late (§4). Rested XP is the main lever; the model says closing the gap needs about 2x more Casual XP.
- **Combat calibration:** the Studio bench with a 5-hero on-curve profile (combat plan §16) has not been run, so the combat values are still the simulator's.
- **Launch blockers outside this page** (unified plan §9): `UnlockAllFloorsForTesting` and the `ProfilePersistence` Studio fallback.
