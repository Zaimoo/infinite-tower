# Economy + Fun Factor report: passive loot, pity, streak, auto-rerun

Read-only analysis of `C:\Projects\infinite-tower` (branch `feat/edis-attack-impact`). All numbers are live defaults unless marked. Every `EconomyTuning` key is assumed at its default (live) value, since the playtest build did not say otherwise. **Unverified assumptions are marked [UNVERIFIED].**

---

## 0. TL;DR

1. **Pity is not the root cause. It is the last domino.** In live, a fresh account earns about **10–14k Gems in hour 1, which is 115–160 Call of the Rift pulls**, so the 120-pull hard pity lands at about 45–60 min. The real drivers are:
   - **(a)** the live Gem faucet. The model gives 96–142 pulls/hr at F1–F20, and the climb streak doubles relic Gems on top.
   - **(b)** the rarity multiplier. A 1★ Legendary is 8.2× a 1★ Rare, and an Exalted is 33×.
   - **(c)** the loose live Rift Attunement cap, which reaches 5–25× an on-curve hero.

   The designer's 2★ Edis alone is about 72% of the squad's power, and that squad is about **4.4× the F20 anchor**.
2. **Recommendation: keep pity.** Ship the economy keys that are already built (`GemReanchor`, `AttunementPerHero` + `UnifiedCurve` + `AttunementHeadroom 1.13`, and `BannerSoftPity` only together with `GemReanchor`). Also make the **streak multiply Gold fully and Gems at half**. Hold one optional nerf in reserve: the hard-pity pull rolls Legendary only. With those keys on, hour 1 buys about 70–80 pulls (pity is not reached), and even a lucky Exalted is trimmed to about 2.5× an on-curve hero, two floors ahead.
3. **"Streak 10 then farm" is a degenerate dominant strategy.** Reruns *hold* the +100% streak forever (`TowerRun.luau:63-65`, and the "Rerun · Keeps +N%" hint at `:90-91`). Fixes:
   - Trivial floors hold the streak but don't build it (Power Ratio > 2).
   - Reruns decay the streak after one free hold.
   - Streak applies to Gems at 50%.
4. **Passive buff:** add an **Expedition Cache**. The relics an unattended squad *would* have dropped pay **35% Gold / 15% Gems** of base value, with no streak and no physical relic. Then add **Supplies** decay, which keeps full efficiency for 45 min after the Master's last visit and falls to 50% by 120 min. Target ratios against active (streak at +50% average):
   - Passive is about **41% Gold / 23% Gems**.
   - Hybrid is about **65%**.
   - The Guard Post is about **18% Gold**, but it works offline.
5. **Auto-rerun rules:**
   - First-clear rewards are unchanged.
   - Repeat bosses pay Gold and a relic roll as today, plus a daily cap on repeat-boss Gems and Stones.
   - An unattended squad never summons Biome Bosses, gets 50% kill-progress credit, and is paid 50% of the boss reward through the cache.

---

## 1. Hour-1 Gem income, pulls and pity (live defaults)

### 1.1 Fixed Gems a fresh account can collect in hour 1 (reaching F20)

| Source | Gems | Where |
| --- | ---: | --- |
| Starter Gems | 900 | `TowerHardcoreConfig.luau:17` |
| Guide lessons (Summon 200, Limited 200, Duel 100, Equip/Bank 200, Synthesis 250, Upgrade 100, Promotion 100, Hunt 100) | ~1,250 | `GuideConfig.luau:35-74, 101-104` [UNVERIFIED: which lessons the default arm shows in hour 1] |
| Promo codes WELCOME + MASTER | 450 | `ServerScriptService/Core/RewardCodes.luau:18-20` |
| Playtime tiers (10 / 20 / 60 min) | 165 | `RewardsConfig.luau:64-69` |
| Weekly chest | 500 | `RewardsConfig.luau:32` [UNVERIFIED: claimable on day 0] |
| Daily calendar, day 1 | 0 (Gold only) | `RewardsConfig.luau:22` |
| First clears F1–F20: Σ(10 + 2f) | 620 | `TowerFloorConfig.luau:344-345` |
| Biome Boss first clears: 300 × (1+2+3+4) | 3,000 | `TowerFloorConfig.luau:347-348` |
| Boss/Alpha kill Gems (16 Alphas × ~11, 4 bosses × ~55) | ~400 | `TowerFloorConfig.luau:326-327` |
| Battle Pass free row (about Lv.3 in hour 1) | ~30 | `BattlePassConfig.luau:97` |
| **Subtotal** | **~7,300** | |
| Group Chest (group members only, one time) | +2,000 | `RewardsConfig.luau:83` [UNVERIFIED: whether the tester is a member] |

### 1.2 Variable Gems (kills + relics)

The econ model gives live Gems/min at 100% efficiency (`docs/balance/ECONOMY_ESTIMATES.md:252-256`):

| Floor | Gems/min | Pulls/hr |
| --- | ---: | ---: |
| F1 | 144 | 96 |
| F10 | 167 | 111 |
| F20 | 213 | 142 |

About two thirds of this comes from relics: a biome 1–4 Geode pays 94–125 Gems and an Urn 139–190 (`RelicConfig.luau:191-195`). Kill Gems are round(1 × (1 + 0.02(f−1))), which stays at 1 per Regular until F26.

A first hour spends maybe 30–40 min actually fighting, at 50–70% of the model's 30 kills/min and 1 relic/min (`FrontierIncome.luau:13-14`, a model value, not a measurement [UNVERIFIED]). That gives **2,600–4,200 Gems**. The streak raises relic value by up to +100% (`TowerHardcoreConfig.luau:14-15`, applied to Gems at `RelicService.server.luau:809,822`). At an average streak of about +50% on the relic share, that adds **+30%**, so kills and relics give **about 3,400–5,500 Gems**.

### 1.3 Total and pulls

| | Gems | Pulls at 90 Gems each (10x) |
| --- | ---: | ---: |
| Without the Group Chest | ~10,300–12,400 | ~115–140 |
| With the Group Chest | ~12,300–14,400 | ~135–160 |

Hard pity on Call of the Rift is **120 pulls, or 10,800 Gems in 10x pulls** (`HeroCatalog.luau:45-48`). **A fresh account reaches it in about 45–60 min.** That matches the designer's "spam banner 1 until pity".

### 1.4 What hard pity guarantees

- One **Legendary+** hero (`PityMinTier = 5`), split by the luck-boosted Legendary/Exalted/Mythical rates: **about 65% Ignis/Diran, 29% Edis/Vane, 6% Han** (GDD §4.1; roll at `DataManager.server.luau:1126-1143`).
- Any natural Legendary+ resets the counter.
- At 0.51% Legendary+ per pull, P(at least one natural Legendary+ in 140 pulls) = 1 − 0.9949^140 ≈ **51%**. The expected number of Legendary+ heroes in hour 1 is therefore about **1.3–1.6**.
- The designer's roster fits about 150–200 pulls: Diran (Legendary) + Edis (Exalted), and 3 Aeli at 1.65% Superior, where about 2.5 would be expected.
- On the limited banner, pity costs 100 × 180 = 18,000 Gems, so banner 1 is the rational pity target.

### 1.5 Does pity get a player to F20 in an hour? Is that too fast?

These figures replicate `StatBalance.buildAnchors` in Python, using the generic 40 ATK / 300 HP seed with no Training Grounds or QualityScalar. They are a relative comparison, not exact in-game Power [UNVERIFIED against `RecommendedPower` in Studio].

| | Squad power |
| --- | ---: |
| F10 anchor (2★ Rare-led 4-hero squad, `StatBalance.luau:105`) | 0.73M |
| F20 anchor | 17.1M |
| F25 anchor | 53.7M |
| F30 anchor (about 3★ Legendaries) | 387M |
| **Designer: 2★ Edis, 2★ Diran, 2★ Aeli ×2, 1★ Aeli** | **75.5M** (≈ **4.4× F20**, 1.4× F25) |

A replica with Superior 1★ to 2★ weapons and Lv 5–10 gives 39–89M. In every case, **2★ Edis is about 72% of the squad's power.** Without Edis, the remaining pity Legendary (Diran) and the Aelis still sum to about **23M, which is 1.35× the F20 anchor**.

**Why one pull is a whole squad:** `HeroRarityCombat(t) = c_t × 4.05^(t−1)` (`StatBalance.luau:21-26`):

| Rarity | Combat multiplier |
| --- | ---: |
| Rare | 16.4 |
| Superior | 33.2 |
| Legendary | 134.5 |
| Exalted | 545 |
| Mythical | 2,206 |

A 1★ Lv10 Legendary (3.1M on a Superior 1★ weapon) is already about the power of an on-curve F20 *hero* (17.1M / 5 = 3.4M).

**The live Attunement doesn't stop it.** The reference is a floor's mob power × 0.28 (`TowerFloorConfig.luau:249-258`), which GDD §2.5.5 says lets the cap reach 5–25× an on-curve hero.

**Intended pace:**
- Model, live Core: F20 on D4 (about 10.9 h active); live Casual: F20 on D17 (`ECONOMY_ESTIMATES.md:299-304`, `LAUNCH_PRESET.md:76-79`).
- Launch preset target: Casual F20 on D10–14.
- **The designer did it in 1 hour, about 10× faster than the slowest gate the model assumes.** It is too fast.
- The model misses it because it gates on squad-wide Hero XP and on-curve rosters, not on one over-cap carry [UNVERIFIED: model internals].

**Same hour with the launch preset** (`GemReanchor`, `NewMasterTrack`, `IncomeMinuteRewards`, `AttunementPerHero`, `UnifiedCurve`, headroom 1.13):
- First-clear Gems become 25 + 5f and 500 × tier. By F10 that is about 5,750 fixed Gems plus about 20 Gems/min from kills and relics (`ECONOMY_ESTIMATES.md:252-254`), so **about 6,500 Gems ≈ 72 pulls**. Pity is not reached, and P(natural Legendary+) ≈ 35%.
- The per-hero Attunement cap at max floor 10 is 1.13 × the unified on-curve hero at F12 ≈ **0.5M**. A 2★ Edis (8–28M raw) would be trimmed about 20–50×.
- **The fix already exists, behind keys.**

> **Caution:** `BannerSoftPity` alone *speeds up* Legendary+ (mean pulls about 89 → 74, GDD §4.1). Never publish it without `GemReanchor`.

**Doc drift to fix:**
- `StatBalance.luau:226-227` and GDD §2.5.2 still say floors 1–9 were made harder "once the first ten-pull guaranteed a Superior".
- That guarantee was removed (`OnboardingService.luau:63-66`, GDD §4.1).
- So F1–9 are tuned against a Superior that new players no longer get. Revisit this when `UnifiedCurve` ships, since it drops the legacy scale.

---

## 2. Pity: options and recommendation

| Option | Change | New-player retention | Pacing | Policy and optics |
| --- | --- | --- | --- | --- |
| **A. Keep pity, fix the faucet and the caps (RECOMMENDED)** | Publish `GemReanchor` (+ `ReanchorGemScale` 1), the progression set (`UnifiedCurve`, `AttunementPerHero`, `AttunementHeadroom` 1.13), then `BannerSoftPity` + `WishlistSpark 300` (`LAUNCH_PRESET.md` order). Add **`StreakGemShare = 0.5`** (§3). | Best. Unlucky players still get a Legendary within 120 pulls, about 2–4 h of play. A lucky pull is felt (up to the cap) but can't skip a biome. | Hour-1 pulls drop to about 70–80, and the first Legendary+ median moves to hour 2–4. F20 is gated by Attunement, not luck. | No change to the disclosed pity rule. Nothing to grandfather. |
| B. Nerf pity | Pick one: (1) hard pity 120 → 150, soft pity from 110; (2) the hard-pity pull rolls **Legendary only** (drop the 29% Exalted / 6% Mythical share); (3) on the limited banner, pity resets at rotation (non-carry). | Medium. (1) and (3) hurt mostly unlucky and returning players. (2) is barely visible: they still get "a Legendary". | (2) removes the "pity gives an Exalted carry" lottery, which is the designer's exact case. (1) adds about 30 pulls (2,700 Gems). | Any change needs in-game notice, odds-window text and grandfathered counters (`HeroPermanentPity` / `HeroLimitedPity` keep progress). Raising MaxPity after players bought Gems has bad optics. |
| C. Remove pity | Delete the MaxPity floor. | Worst. At 0.51%, **46% of players who pull 140 times get no Legendary+**, and the P90 to a first Legendary+ is about 450 pulls (40k Gems). Lucky players are unaffected, so the "fast carry" still happens 51% of the time. | Raises variance and doesn't slow the median lucky player. | Not required by Roblox policy. It removes the main fairness feature of a Robux-adjacent gacha and invites "rigged" reviews and refund requests. |

**Pick: Option A, with B(2) held in reserve.** If a Studio pass with every launch key on still shows F20 in under about 3 h, add B(2): set `PityMinTier = 5, PityMaxTier = 5` (a new field) so a pity pull is always Legendary.

**Roblox paid random items notes:**
- Gems are sold for Robux (`ShopConfig`), so both Gem banners are paid random items.
- The game already blocks restricted accounts (`isPaidRandomRestricted`, `DataManager.server.luau` RequestSummon) and shows odds before pulling (`HeroOddsModal`, `HeroBannerOdds`).
- Keep the odds window showing the *rates in force* (FairRates when the key is on) and the pity rule in text. `HeroBannerOdds.luau:5-6` notes that per-pull chances exclude pity, which is fine if the rule text is shown.
- Don't market Gem packs with pity wording ("guaranteed Legendary"). The guarantee is a pull count, not a purchase.

---

## 3. Is "stay on safe floors, streak 10, 5 DPS" a degenerate dominant strategy?

**Yes, for the streak.** The mechanics:
- Each consecutive cleared floor adds +10% relic value, capped at +100%.
- Banking doesn't reset it. Only the run ending resets it: going home, a wipe, or a disconnect.
- **Clearing the same floor again holds it** (`TowerRun.luau:63-65`). The portal says "Rerun Floor N · Keeps +100%" (`:90-91`).
- The multiplier applies to **both relic Gold and relic Gems** (`RelicService.server.luau:822-823`).

The optimal loop is therefore: chain 10 floors a squad trivialises, then rerun the best floor forever at ×2 relic Gems. That doubles the main Gem faucet, which is the pity pace above. On trivial floors a wipe never happens, so the "wipe costs the streak" risk doesn't apply. Auto-rerun (plan C) would make this hands-off.

**"5 DPS, no healer or tank":**
- The designer's squad actually has a Healer: **Diran is a Healer** (`HeroCatalog.luau:260-266`). Edis is a Striker and Aeli a Marksman. So it is "no tank".
- It is strong in live because boss Signatures are light (`SignatureDamageScale` 0), Recall is 6 s, and one over-cap carry ends fights.
- Banner 1 structurally pushes toward this squad: its only Superior is Aeli (Marksman), the Rare is Catio (Berserker), and the tanks are only Aaron (Uncommon) and Ignis (Legendary).

**Counter-tuning that stays fun:**

1. **Trivial floors hold the streak, they don't build it.** A clear adds a streak step only when the squad's Power Ratio (Tower Power / `RecommendedPower`, already computed in `BossFightTracker`) is **≤ 2.0**. Above that, the streak is held. Key: `StreakMaxPowerRatio = 2.0`.
2. **Reruns decay.** The first rerun of the last cleared floor holds the streak. Each later rerun takes 1 step (−10%). Climbing to a new floor rebuilds it. Keys: `StreakRerunHold = 1`, `StreakRerunDecay = 1`.
3. **The streak is mostly Gold.** `StreakGemShare = 0.5`: Gems gain +50% at most, Gold keeps +100%.
4. **Roles matter on bosses, not on trash.** Ramp `SignatureDamageScale` 0.25 → 0.5 with Recall 15 s (`LAUNCH_PRESET.md` combat set). Only after combat Step 11 gives each archetype a Signature answer, because GDD says a v4 no-Healer squad clears only 14% with average play.
5. **A positive formation bonus instead of a penalty:** "Rank and File" gives +4% squad HP per *distinct* archetype in the squad (max +20%). Duplicates like the three Aelis still work but earn no credit.
6. **Longer-term banner fix:** add a second Superior to Call of the Rift (a Vanguard or Healer in `HeroesPoolByStar[4]`), so pulling on banner 1 produces role variety.

---

## 4. Passive / hybrid / active loot rules

### 4.1 What happens today

- **Passive** means the squad is assigned and the Master is elsewhere. It earns **100% of kill Gold** (Market, friend boost and potions apply), kill Gems, Pass XP and combat XP. It gets **no relics, no kill progress and no boss** (`CombatSimulation.server.luau:3796-3833`). Downed heroes respawn in 5 s (`TowerHardcoreConfig.luau:8`), there is no wipe loss, and the Master must be online (`TowerFloorService.luau:719`).
- **Hybrid** (squad on auto-patrol while the Master hauls) is identical to active in code today: `masterHere` is the only switch.

Per minute at F20 (live tables, 30 Regular + 3 Elite kills/min, 1 relic/min):

| | Kills | Relics |
| --- | ---: | ---: |
| Gold | ~8.4k | ~11.3k |
| Gems | ~55 | ~162 |

So **passive gets about 43% of base Gold and about 25% of base Gems**, and less than that against an active player with a streak.

### 4.2 Proposed multipliers

New keys, Player scope, so they can run as experiments. Defaults are today's values.

| Key | Default (live) | Proposed | Effect |
| --- | ---: | ---: | --- |
| `PassiveCacheGoldShare` | 0 | **0.35** | Each relic the unattended squad's kill rolls (same `RollRelic`) is credited to an Expedition Cache worth 35% of its banked Gold (Market applies, streak doesn't). |
| `PassiveCacheGemShare` | 0 | **0.15** | The same, for Gems. Kept low because Gems pace the gacha. |
| `PassiveCacheStoneShare` | 0 | 0 | No Promotion Stones from the cache. |
| `PassiveKillRewardMult` | 1 | 1 | Kill Gold, Gems and XP unchanged. |
| `PassiveXpMult` | 1 | 1 | Hero XP is the binding gate (`ECONOMY_ESTIMATES.md:12`), so don't buff it. |
| `PassiveSupplyMinutes` | ∞ | **45** | Full efficiency for 45 min after the Master last stood on the floor. |
| `PassiveSupplyFloor` | 1 | **0.5** | Kill and cache rewards then decay linearly to 50% at 120 min, so a long online AFK earns half. |
| `PassiveKillProgressShare` | 0 | **0.5** | Passive kills count half toward the boss summon (see §4.3). |

**Resulting ratios** at F20 against active with an average +50% streak (Gold 25.4k, Gems 298). Hybrid and passive assume auto-patrol kills at about 85% of active.

| Mode | Gold/min | % | Gems/min | % | XP | Relics |
| --- | ---: | ---: | ---: | ---: | --- | --- |
| Active (commanding, climbing, streak up to +100%) | 25.4k (31k at cap) | 100% | 298 (379 at cap) | 100% | 100% | physical, contested |
| Hybrid (auto-loop, Master hauls; streak held or decaying) | ~16.7k | ~66% | ~184 | ~62% | ~85% | physical, contested |
| Passive today | ~7.1k | 28% | ~47 | 16% | ~85% | none |
| **Passive proposed (first 45 min)** | **~10.5k** | **~41%** | **~68** | **~23%** | ~85% | cache only |
| Passive proposed after 120 min | ~5.3k | ~21% | ~34 | ~11% | ~43% | cache only |
| Guard Post Lv5, live labor formula (5 workers) | ~1.2k | ~5% | 0 | 0 | 0 | none |
| Guard Post Lv5, launch `GuardPostFrontierShare` 0.10 (18%) | ~3.5k | ~14% | 0 | 0 | 0 | none, **works offline up to 12 h** |

Active > hybrid > passive holds for every resource. **The fortress stays relevant:**
- The Guard Post uses *benched* heroes, so it stacks with an assigned squad, and it is the only offline income.
- The Market multiplies cache Gold, so passive players still want it.

Under `GemReanchor`, passive Gems fall to about 5–10% of active, which is what B wants.

### 4.3 Floor-rerun rules for auto-loop (plan C)

| Event | Active or hybrid (Master on floor) | Passive (squad alone) |
| --- | --- | --- |
| First clear | Unchanged: Gold ×3, `FirstClearGems`, Biome first-clear Gems, a guaranteed Urn or better (PR #465), guaranteed Stones (`CombatSimulation.server.luau:3838-3880`) | **Never.** First clears need the Master. |
| Boss summon | Normal kill progress, round(20 + 1.2f) | Alpha floors only, at 50% progress credit. **Never a Biome Boss** (its Signatures need Recall). |
| Repeat boss/Alpha kill | Gold ×1, kill Gems, coin-flip relic, Stone roll (today). **New `RepeatBossDailyCap = 20`:** past 20 repeat boss/Alpha kills per UTC day, kill Gems and Stones go to 0 (Gold and the relic roll stay). | 50% of the repeat Gold, 0 Gems, 50% Stone chance. Any relic goes to the cache at the shares above. Counts toward the same daily cap. |
| Streak on rerun | Hold 1, then −1 step per rerun (§3). The loop never *builds* the streak. | No run, no streak (`TowerRunService.luau:48`, no run for a passive squad). |
| Relic Gem scale | Already uses max(relic biome, banker's highest biome) under `GemReanchor` (`RelicConfig.luau:287-293`), so low-floor farming gets no newcomer boost. Keep it. | Same rule for cache Gems. |

These rules stop the loop from paying unlimited free value:
- The only uncapped faucet left is Gold. Gold grows 1.055^f and is spawn-rate bound on trivial floors, and the econ model already shows it in surplus.
- Gems and Stones from reruns hit a daily cap.
- The streak cannot be farmed.

---

## 5. Fun factor: making send squad, patrol and hybrid feel good

| # | Idea | Why it lands | Cost |
| --- | --- | --- | --- |
| 1 | **The Dispatch Ledger.** When the squad returns, or the Master steps onto its floor, a wax-sealed parchment unrolls with kills, Gold, the cache tally counting up, "Elites felled", and one line per hero in their own voice ("Forty fell. None stood twice." for Edis). The cache pays out on that reveal. | Turns the passive payout into a ritual and makes the visit (supplies refresh) feel like collecting. It already has data: `DispatchEarnings` / `SquadReceipt` (`TowerFloorService.luau:51-63`). | ~2 days (UI + per-hero line table in `HeroCatalog`) |
| 2 | **Raven from the Tower.** When an unattended squad kills an Alpha, a black raven flies from the tower to the Master's plot and drops a sealed note: a toast with a ViewportFrame still of the boss falling. | A boss kill while away becomes an event, not a number, and it fits the gothic tone. | ~1–2 days |
| 3 | **Porter's Due (hybrid).** Each relic banked within 45 s of its drop chains a "Swift Porter" bonus of +5% Gold, up to +15%. A fumble breaks the chain. Gold only. | Rewards the Master's own movement in hybrid without overtaking active (hybrid stays at about 70%). | ~1 day (RelicService rule + HUD chip) |
| 4 | **Streak heraldry.** At streak 3, 6 and 10, a gothic banner unfurls over the floor's Sanctuary and the squad's weapons pick up a faint ember trail. At 10 a bell tolls and the `TowerStreakHud` turns crimson. When a rerun decays the streak, the banner visibly frays. | Makes the streak readable and aspirational, and the fraying teaches the new rerun rule without a tooltip. | ~2 days (`TowerStreakHud` exists) |
| 5 | **Holdfast pennants in the hub.** The tower facade in Cloister Commons shows a small pennant in the Master's colour on each floor window where their squad is stationed, so other Masters see who holds what. | A social flex at no cost to balance, and it nudges visits ("someone else is on F18"). | ~2–3 days |
| 6 | **Supply wagon prompt.** When Supplies fall below 50%, the War Banner glows and offers "Resupply the squad" (a free walk to the floor or a one-tap travel). | Turns the decay rule into a gentle call to return, not a punishment. | ~0.5–1 day |

---

## 6. Flags and things I could not verify

- **Playtest config:** I assumed every `EconomyTuning` key was at its default. If any launch keys were on, the hour-1 Gem total changes a lot.
- **Kill and relic rates** (30 Regular + 3 Elite kills/min, 1 relic/min) come from the model (`FrontierIncome.luau:13-14`), not telemetry. `TowerTelemetry` logs `tower_floor_clear` and `tower_run_end`; use them to measure real hour-1 Gems/min.
- **Power figures** come from my Python replica of `StatBalance.buildAnchors` with the generic seed. I didn't model Training Grounds, QualityScalar, per-hero seeds or actual weapons, so 75.5M is compared by ratio, not reproduced.
- **Hour-1 fixed Gems** assume all 8 guide lessons, both codes, the weekly chest on day 0, and (optionally) the Group Chest.
- **Hybrid "~85% kill rate"** for auto-patrol versus commanded play is a guess. Measure it once patrol (PR #464) and auto-rerun exist.
- **The model's "Live Core F20 = D4"** disagrees with a 1-hour F20 by about 10×. The model likely assumes squad-wide on-curve rosters and XP gating, and doesn't capture one over-cap carry under the loose live Attunement. Rerun the model with a "pity Exalted in hour 1" persona.
- **Proposed keys** (`StreakMaxPowerRatio`, `StreakRerunHold`, `StreakRerunDecay`, `StreakGemShare`, `Passive*`, `RepeatBossDailyCap`, `PityMaxTier`) don't exist yet. Each needs a GDD §2.5 / §4.1 update. Any saved state (for example a daily boss counter) needs a `DataManager.SyncProfile` migration.
