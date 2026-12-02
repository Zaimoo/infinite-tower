# Unified Balance Plan: Fun, Retention & Monetization (v4)

**Scope:** economy, progression, balance and combat difficulty for Infinite Tower, designed for the Roblox market.

Status: **v4.1 (2026-12-01): Phase 0 built.** No gameplay value has changed. Phase 0 added measurement only: the fight model (`combat.py`), `tower_boss_fight` telemetry, and the Studio boss bench. Every change in Sections 4.7, 5.4 and 6.3 still awaits team sign-off, then ships in its own PR (Section 10).

- **Model:** `tools/econ-model/` (`python3 -m tools.econ_model --verify --write-doc --check-doc`).
- **Generated report:** `docs/balance/ECONOMY_ESTIMATES.md`, with the v3 numbers for economy, pacing and store.
- **This plan:** decides what to change and why, across all four systems.
- **Combat build plan:** `docs/balance/COMBAT_IMPLEMENTATION_PLAN.md` turns the Section 4 candidates into game steps: files, `CombatTuning` keys, tests, Studio checks and rollout.
- **Economy build plan:** `docs/balance/ECONOMY_IMPLEMENTATION_PLAN.md` does the same for Section 5 (E1–E6) and combat Step 12.

**What changed in v4.1 (Phase 0)**

- **Kiting is the biggest dodge problem, bigger than Recall (Section 4.3).**
  - Telegraphs lock where they start and hit wherever heroes stand at impact.
  - A Shift-sprinting Master pulls the squad out at about 50 studs/s, against bosses that walk at 7 with no gap-closer or ranged basic.
  - In the fight model, holding the squad out of reach and sprinting out of every telegraph clears `96%` of live and `90%` of v3 boss fights with no hero downed. Live and v3 bosses also fall to an AFK squad.
- **The fight model exists** (`tools/econ-model/combat.py`, Section 4.9; report §2.3). Its first tuning pass added candidates C1b, C1c, C3b, C3c and C12 (Section 4.7), plus two anti-kite rules:
  - **C14 gap-closer:** bosses leap onto a squad that holds out of reach.
  - **C15 enrage at 120 s:** ends the endless kite.

  These two beat banning sprint (C13). The ban also stops kiting, but it takes the main dodge away from average players. With the set, skill is worth about `28%` power and kiting clears `18%`. Average play is still just under the band (Section 4.6).
- **Power stays visible (C9, C15).** Boss stats are fixed per floor and never a percentage of the player's HP. So a squad that summoned well or bought heroes takes smaller hits and kills faster: at `2x` the on-curve power, an average player clears in about `27 s` instead of `56 s`, with nobody downed. The Attunement cap moves from the first draft's `1.6x` to `2.5x`, and the enrage pulse now scales with boss ATK, not max HP.
- **Sanctuary reset confirmed in Studio (Section 4.3, item 6).** Pulling the squad into the Arrival sanctuary mid-fight healed it from 73% to 100% while the boss kept all its damage and walked home.
- **`tower_boss_fight` telemetry is live in code (Section 8)**, with dodges split by cause, kiting (chase) time, and reset and sanctuary signals.

**What changed in v4**

- **Combat difficulty is now a pillar.** v1–v3 balanced stat curves, the economy and pacing for a player who is exactly on the power curve. Playtests report that **dodging is too strong and floors are too easy**. The model could not see either, because it has no combat mechanics. v4 adds:
  - a code audit of combat (Sections 4.1–4.5);
  - targets for how hard a fight should be (4.6);
  - combat tuning candidates (4.7) and a biome-by-biome mechanic ladder (4.8);
  - a fight-model spec (4.9) and a Studio measurement protocol (4.10).
- **One shared idea links the systems: the challenge band (Section 1.3).** The economy decides how fast power arrives. Difficulty decides how much power plus skill a floor asks for. The store sells time to power, but never past the Rift Attunement cap. These now have to be tuned together.
- **v3's difficulty tuning went the wrong way.**
  - v3 cut enemy ATK. The weakest on-curve hero now survives 5–7 boss basics, against 1.4–3.7 live, and a boss Signature takes only 20–29% of their HP.
  - v3 also allows Attunement up to 3.0x an on-curve hero.
  - v4 keeps v3's gentler basic attacks, makes Signatures heavy, makes Recall a decision rather than a reflex, and caps Attunement at about 2.5x (v4 first proposed 1.6x; v4.1 raised it so lucky and paying players keep feeling their power).
- **Priorities restated.**
  - Priority #1 is fun and retention, read as one goal: fun is how a session feels, and retention is whether the player comes back.
  - Priority #2 is monetization, and it never sells a way around a skill check.

---

## 1. Goals, Audience & Priorities

### 1.1 The Roblox market we design for

These are design assumptions. Check each one against our own analytics after soft launch.

| Assumption | What it means for balance |
| --- | --- |
| **Most play is on phones and tablets**, on touch, with a small screen and variable ping. | Telegraphs must read on a phone. Recall and Overdrive are big thumb buttons. No windup goes below `1.0 s`: about `0.4 s` to react, plus ping, plus the time heroes need to move. Skill should mean timing and decisions, not lots of fast inputs. |
| **The audience is young.** There is a large under-13 and 13–17 base and a growing 18+ share, and parents often pay. | Numbers have to be easy to read. Early game is generous. Failure is recoverable, with no punishing loss of progress. Paid random items follow `PolicyService`. The U.S. 18+ DevEx rate (`$0.0054`) rewards keeping adults too. |
| **Sessions are short and social.** Players arrive with friends and leave quickly. | Goals take 5–15 minutes. Social moments happen at fixed times: Raids at `:00/:30` UTC, Timed Events, bounty duels, server boosts. Being seen matters: titles, nameplates, Fortress cosmetics. |
| **Discovery rewards engagement and return visits.** Roblox recommendations favour experiences people stay in and come back to. | Retention is also how we get new players. A fun first session and a reason to return tomorrow are the levers with the most effect. |
| **The anime gacha / tower RPG genre is crowded.** Players expect regular updates, codes, events and fair gacha. | Live-ops cadence (weekly events, codes, banners) is planned into the economy, and pity and sparks are visible. |

### 1.2 Priorities and how to settle conflicts

1. **Priority #1: fun and retention.**
   - Every floor asks something of the player, and a win feels earned.
   - New power is felt straight away.
   - There is always a reason to come back: a goal within reach today, a reward waiting tomorrow, and friends in the server.
2. **Priority #2: monetization.**
   - Sell time to power, roster breadth, comfort and status.
   - Never sell skipping a skill check, a fix for frustration we created, or power above the tower's cap.

**When the two conflict, #1 wins.** The design rules carried over from v2 still apply:

1. **Tower Flow Ratio `>= 75%`.** Players spend most of their active time climbing, fighting, extracting, duelling and raiding, not in menus.
2. **Every return trigger matters.** An overnight return, a daily claim or a Raid is worth at least 45–90 minutes of frontier play, at every floor.
3. **A sawtooth curve with no brick walls.** Each biome builds to a readable boss. The first floor of the next biome is a breather. No floor step is `>= 1.75x`.
4. **Monetize breadth, comfort, celebration and prestige, never tedium.**
5. **Limit bad luck.** `P90 <= 2.2x P50` on every chase, through pity, sparks and wishlists.

### 1.3 The challenge band: the idea that ties the pillars together

Define the **Power Ratio** `R` as squad power after Attunement divided by on-curve squad power for that floor. Define three **skill levels**:

- **No input:** the squad is left to fight on its own (AFK).
- **Average:** the player sometimes Recalls and sometimes clicks a Focus target.
- **Skilled:** Recall timed to telegraphs, Overdrive in punish windows, good positioning.

Target outcomes for **boss floors**:

| Power Ratio `R` | No input | Average | Skilled |
| --- | --- | --- | --- |
| `0.8` (under-curve) | Wipe | Usually loses | Clears, tense |
| `1.0` (on-curve) | `<= 40%` clear, loses 2+ heroes | `>= 75%` clear, loses 0–1 hero | `>= 95%` clear, no losses |
| `1.3` | `>= 70%` clear, with losses | Clears | Clears fast |
| `1.6`–`2.5` (lucky, paying or grinding; the Attunement cap is `~2.5`) | Clears | Clears fast | Clears fast, often 2x faster than on-curve |

On **non-boss floors**, the "No input" column is one step easier. Those floors carry the farming and flow, so an on-curve squad with no input clears them, and an under-curve squad loses heroes.

**Skill is worth about 25–30% power, and power can always replace skill.** This one rule connects the four systems:

- **Difficulty** sets the band. Today the band has collapsed: Recall spam makes average play as good as skilled play, and Attunement allows 2–15x on-curve power (Section 4).
- **Progression and economy** supply `R` over time. A player stuck on a boss is at most 1–3 days of Rested XP and return hooks away from `R = 1.3`, which clears without any skill.
- **Retention** comes from the mix: skilled players get tension and mastery, and everyone else gets a reliable way forward.
- **Monetization** sells faster arrival at `R` (time), never `R` above the cap. It also sells things that sit outside the band: roster breadth, cosmetics, comfort and status.

---

## 2. The Unified Loop

| Loop step | System (config owner) | What makes it fun | Retention job | Allowed monetization | Never |
| --- | --- | --- | --- | --- | --- |
| **Climb and fight** | Difficulty (`StatBalance`, `FirstBiomeCombat`, `CombatSimulation`) | Reading telegraphs, timed Recall and Overdrive, new mechanics each biome, boss arcs | A boss to beat this session, with failure that is clear and fair | Cosmetic whistle, skill and clear-emote VFX | Paid revives, Recall cooldown cuts, damage above the cap |
| **Loot and bank** | `TowerFloorConfig`, `RelicConfig`, contested loot | Greed versus safety, theft, duels | Each run ends with a payout and a story | Server Rift Blessing (social) | Loot protection that stops theft |
| **Grow the squad** | XP (`CombatSimulation`, `PitBalanceConfig`), promotion, weapons (`WeaponPromotion`, Open Forge) | Power felt on the next floor | Daily goal: the next star, the next level | XP potions, Pass, Starter Pack (time) | An XP wall built to sell potions |
| **Summon** | `HeroCatalog` banners | Pull excitement, showcase heroes | Collection goals, banner rotation | Gems, Mirror, limited packs, sparks | A pity tail past `2.2x P50`, or Gem sales where `PolicyService` restricts them |
| **Fortress and idle** | `FacilityConfig`, `FortressTreeConfig`, Guard Post | Building your plot, which others can see | Overnight return, Rested XP | Outskirts VIP (comfort), Fortress cosmetics | Offline income that beats active play |
| **Social and live ops** | `RaidConfig`, `TowerEventConfig`, duels, friend boost | Shared bosses, rivalry | Appointments at `:00/:30`, friends | Server boost, leaderboard credit | Pay-to-win in duels |
| **Season** | `BattlePassConfig`, `RewardsConfig` | Steady unlocks | 28-day habit | Premium Pass, `+10` tiers | A Pass that finishes in two days |

---

## 3. Scorecard

One table of targets for every pillar.

- *Live* is the current code.
- *v3* is the model's proposed preset.
- *Source*:
  - **M:** model.
  - **C:** code audit.
  - **S:** Studio measurement (Section 4.10).
  - **T:** live telemetry (Section 8).

| Pillar | Metric | Live | v3 | v4 target | Source |
| --- | --- | ---: | ---: | ---: | :---: |
| Fun | On-curve boss fight length (75% uptime) | `58.5 s` (F10+) | `43.9 s` | `35–55 s` | M, S |
| Fun | Seconds for a boss to down the typical on-curve hero if nothing is dodged | `3.5–9.5 s` (weakest hero, F10–F50) | `12.6–18.6 s` (weakest) | `8–14 s` | M, S |
| Fun | Boss Signature 2 hit: typical hero / weakest hero | weakest `38–103%` | weakest `20–29%` | `45–65%` / `< 100%` | M |
| Fun | Boss basic hit, typical on-curve hero (geometric mean of the squad) | weakest survives `1.36–3.66` | weakest survives `4.86–7.06` | `12–16%` (6–8 hits) | M |
| Fun | Signature damage vs a basic hit | `1.2x–1.4x` | `1.2x–1.4x` | `3.25x–3.9x` | C |
| Fun | Recall cooldown vs shortest boss Signature cooldown | `6 s` vs `10 s` (Recall covers every Signature) | same | `>= 1.2x` (`~15 s`) | C |
| Fun | Boss mechanics that are new in each biome | `0` (one shared kit) | `0` | `>= 1` per biome | C |
| Fun | Boss Phase 2 changes behaviour | No (cosmetic) | No | Yes | C |
| Fun | On-curve boss clear rate, No input / Average / Skilled | `100% / 100% / 100%` | `100% / 100% / 100%` | `<= 40% / >= 75% / >= 95%` (v4 candidates: `38% / 70% / 100%`) | M, S, T |
| Fun | On-curve boss clear rate when the player only kites (holds out of reach, sprints out of every telegraph) | `96%` (0 downs, ~139 s fights) | `90%` | at or below Average (v4 candidates: `18%`) | M, S |
| Fun | Skill worth, as extra power an Average player needs to match a Skilled one | `0%` | `0%` | `25–30%` (v4 candidates: `28%`) | M |
| Fun | Sanctuary reset in a boss fight (heal while the boss keeps its damage) | Confirmed (73% -> 100% squad HP) | same | Closed (C6) | S |
| Balance | Rift Attunement cap vs on-curve hero | `5.1x–25.3x` | `1.7x–3.0x` | `<= 2.5x` | M |
| Balance | Worst single-floor HP step | F10 `15.10x` | F5 `1.73x` | `<= 1.75x` | M |
| Retention | Core reaches F20 / F30 / F40 / F50 | D4 / D11 / – / D103 | D4 / D13 / D26 / D48 | D4–7 / D12–18 / D24–32 / D42–55 | M |
| Retention | Casual days per biome through F35 | F20 D17, F40 D119 | `<= 14` | `<= 14` | M |
| Retention | Grinder reaches F50 | D32 | D20 | `>= D18`, plus a post-F50 endgame | M |
| Retention | Mean boss attempts per first clear (Casual / Core) | `1.0 / 1.0` (model) | `1.0 / 1.0` (model) | `1.5–3` (v4 candidates: `1.5 / 1.2`) | M, S, T |
| Retention | Players stuck on one floor for more than 3 days | unmeasured | not modelled | `< 10%` | T |
| Retention | Overnight return weight (F30 / F50) | `13 / 16 min` | `196 / 223 min` | `>= 45–90 min` | M |
| Retention | Mid/endgame Tower Flow Ratio | `22%` | `99%` | `>= 75%` | M |
| Retention | Battle Pass Lv.30 (Core / Casual) | Day 2 / Lv.30 | Day 19 / Lv.26 | Day 18–22 / Lv.22+ | M |
| Monetization | Store offers flagged as traps or Vault cannibals | traps found (Appendix A, item 11) | `0` | `0` | M |
| Monetization | Light Payer F50 vs Core | 8 days sooner | 3 days sooner | 2–7 days sooner | M |
| Monetization | 30-day net USD per 10k installs (Base) | `$233` | `$593` (`$353` from retention alone) | grow without breaking any row above | M (assumptions) |

---

## 4. Combat & Difficulty (New in v4)

### 4.1 What the Master and squad can do (code facts)

- **`[E]` Recall** (`CombatSimulation.server.luau:139, 2034-2083`).
  - Cooldown `6 s`.
  - Instantly places every living hero next to the Master. The handler has no range check.
  - Pacifies the heroes for `2 s`, so they stop attacking.
  - Clears the heroes' targets and every mob target on them.
  - Does not heal.
  - Enemy hits are checked at impact against where the hero is standing at that moment (`AttackTimeline.luau:44-57, 66-74`). So any telegraph already winding up on a recalled hero misses, basic attacks included.
- **`[Q]` Overdrive** (`:134-137`): `20 s` cooldown, `+40%` attack speed for `5 s`, costs `5` stamina.
- **Hero auto-evade** (`HeroCombatMovement.luau:84-127`).
  - Strikers, Marksmen, Scholars and Healers step out of Special and Signature telegraphs on their own. They react after `0.4 s`, with cooldowns of `14 / 18 / 20 / 22 s`.
  - Vanguards and Berserkers never evade.
  - No hero dodges basic attacks (`TowerEncounterRuntime.luau:118`).
- **Healing.**
  - Healer Skills restore `35%` max HP to the whole squad, `55%` for some heroes (`ArchetypeCombatSkills.luau:295, 454`).
  - A floor's Arrival sanctuary heals `10%` max HP per second and makes heroes untargetable (`TowerHardcoreConfig.luau`, `CombatSimulation.server.luau:3680-3685`, `TowerRoomBuilder.luau:4553-4568`).
  - Downed heroes stay down until the squad changes floor, then stand up at `30%` HP.
- **Moving the squad (kiting)** (`MasterController.client.luau:26-60`, `CombatSimulation.server.luau:2754-2795`).
  - The Master walks at `16` studs/s and Shift-sprints at `48`.
  - Walking leaves heroes fighting: a free-following squad fights around the Master.
  - Sprinting disengages every hero once the Master is `14` studs away. The squad then follows at the Master's speed (about `50` studs/s), so one tap of Shift pulls the whole squad out of any shape.
  - Ranged heroes (`24–32` range) also outrange the boss basic (`14`) and Signature 1 (`22`). On their own they back off `5` studs at half speed every `4 s` when a mob is within `6–9` studs (`HeroCombatMovement.luau:89-99`).
- **The Master is never at risk.** Enemy damage to a player is ignored (`CombatSimulation.server.luau:3340`), and enemies only ever target heroes (`TowerEncounterRuntime.luau:30-36`).
- **No defence stat.** A hit deals `ATK x move multiplier x affix/support modifiers`, minus any barrier (`TowerEncounterRuntime.luau:1082`, `CombatSimulation.server.luau:3339-3368`).
- **Wipe penalty:** the run loses `25%` of the Gold and Gems not yet banked, and the climb streak ends (`TowerHardcoreConfig.luau`).

### 4.2 What enemies do (code facts)

All 40 enemy species in all 10 biomes use one of the generic kits in `FirstBiomeCombat.luau:105-150`. Biome 1's three named enemies have their own move names but the same numbers.

| Role | Moves: shape (windup s / cooldown s / damage x ATK) |
| --- | --- |
| Regular, melee | `ARC` (`0.68 / 1.9 / 1.0`) |
| Regular, ranged | `PROJECTILE` (`0.65 + 0.35` travel `/ 2.2 / 1.0`) |
| Elite | `ARC` (`0.9 / 2.4 / 1.0`); `TARGET_DISC` r9 (`1.4 / 8 / 1.25`) |
| Alpha (floor champion) | `ARC` (`0.9 / 2.2 / 1.0`); `TARGET_DISC` r10 (`1.4 / 7 / 1.3`); `SELF_DISC` r16 (`1.6 / 11 / 1.2`) |
| Biome Boss | `ARC` (`1.1 / 3 / 1.0`); Signature 1 `SELF_DISC` r22 (`1.8 / 10 / 1.2`); Signature 2 `TARGET_DISC` r13 (`2.2 / 14 / 1.4`) |

- **Move choice:** a boss uses the highest-priority move that is off cooldown and within reach of its target (Signature 2, then Signature 1, then basic). It targets the nearest hero, or the Vanguard while taunted (`TowerEncounterRuntime.luau:1110-1182`).
- **Movement and leash** (`FirstBiomeCombat.luau:30, 164-165`). Bosses walk at `7` studs/s (Elites `9`, Regulars `12`). They aggro at `75` studs and give up past a `105`-stud leash from home, or when every hero is in a safe zone. They then walk home **without healing** (`TowerEncounterRuntime.luau:1156`). Bosses have no gap-closer and no ranged basic.
- **Telegraphs lock at the start.** A disc's centre and an arc's facing are fixed when the wind-up begins, and the hit checks where heroes stand at impact (`AttackTimeline.luau:28-57`). Anything that moves `13` studs during a `2.2 s` wind-up is safe.
- **Taunt cancels.** The Vanguard's Skill taunts for `4 s` and cancels any wind-up aimed at another hero (`TowerEncounterRuntime.luau:71-83`). The cooldown is still spent.
- **Phase 2 is cosmetic.** At 50% HP a boss's reported phase changes and nothing else does (`TowerEncounterRuntime.luau:1050`). GDD §2.3 promises an enraged Phase 2 at 55%, with Signatures that deal "heavy damage" and often down heroes. The code does neither.
- **What does scale with depth:**
  - Elite affix chance: `10%` in Biome 1 rising to `23.5%` in Biome 10, with two affixes from Biome 7 (`AffixRules.luau:44`).
  - Support mobs from floor 3 (MEND, WARD, ROUSE).
  - Patrols and surges.

  These add density and stats. None of them changes what a boss asks the player to do.

### 4.3 Why dodging and kiting are too strong

1. **Kiting beats every telegraph, with no cooldown.** Telegraphs lock where they start (Section 4.2) and bosses walk at `7` studs/s. A sprinting Master pulls the squad out at about `50` studs/s, which leaves a `13`-stud disc in `0.3 s` and Signature 1's `22`-stud quake in `0.5 s`. In the fight model (report §2.3), a player who only does this, holding the squad just out of reach where ranged heroes keep shooting, clears `96%` of on-curve live boss fights (`90%` on v3) with no hero downed. Fights just take about twice as long. Recall has a cooldown; sprinting does not.
2. **Recall is always ready.** Its `6 s` cooldown is shorter than every boss Signature cooldown (`10 / 14 s`) and every Elite or Alpha special cooldown (`7–11 s`), so one button answers every big attack.
3. **Recall is instant and has no range limit.** With windups of `1.8–2.2 s`, the player can wait until the last moment and still clear the whole squad out of the shape. Basic attacks can be escaped the same way.
4. **Squishy heroes dodge without input.** Auto-evade covers Specials and Signatures for four of the six archetypes. With no input at all, heroes dodge about `6` Special and Signature hits per live boss fight on their own (fight model).
5. **The cost is small.** Two seconds of pacify is the only price, so pressing `E` whenever a circle appears is a reflex, not a decision. Because nothing is at stake, every play style clears: in the fight model, AFK, average and skilled play all clear `100%` of on-curve live boss fights.
6. **Sanctuary reset: confirmed in Studio (2026-12-01).** Recall has no range check, and the Arrival sanctuary makes heroes untargetable and heals `10%` max HP per second. `tests/studio-boss-bench.luau` (Floor 10, two fights) moved the squad into the Arrival zone at 60% boss HP for 12 s. Squad HP went from `73% -> 100%` and `85% -> 100%`. The boss kept every point of damage (`66,407 -> 66,407` HP), dropped its target and walked home idle. Walking the squad back works too, only slower.
7. **Leash reset (Studio):** pulling the squad `125` studs out past the leash makes the boss walk home without healing (`67,557 -> 67,557` HP). It is a free, penalty-free break from the fight. It only heals the squad when paired with the sanctuary or a Healer Skill.

### 4.4 Why floors are too easy

1. **Signatures barely hurt.** They deal `1.2x–1.4x` a basic hit. Under v3 an undodged Signature takes `20–29%` of the weakest on-curve hero's HP, so there is little worth dodging.
2. **The player has nothing to dodge themselves.** The Master cannot be hit, so their only combat inputs are Recall, Overdrive and Focus.
3. **Floor 50 asks the same thing as Floor 5.** Every boss uses the same three moves and the same windups, and Phase 2 does nothing. Biomes change the numbers and the scenery, not the challenge.
4. **There is too much room above the curve.**
   - Attunement allows `5x–25x` an on-curve hero live, and `1.7x–3.0x` under v3.
   - Grinders, payers and anyone who farms a little overpower each floor and skip its mechanics.
   - Live Floors 1–9 are also trivial with the showcase hero Aeli (Appendix A).
5. **v3 made it worse.** Its ATK cuts raised the boss basic hits the weakest hero survives from `1.4–3.7` to `4.9–7.1`, and shortened on-curve boss fights from `58.5 s` to `43.9 s`.
6. **Sustain is generous.** A `35%` squad heal on every Healer Skill, the sanctuary's `10%`-per-second heal, and Recall's aggro wipe all reduce pressure.

### 4.5 Boss pressure by floor

Model output for the weakest hero in the on-curve squad (`tools/econ-model` `combat.damage_budget`, live boss kit).

How the "time to down" columns are computed:

- Over 70 seconds a boss casts 5 Signature 2s, 5 Signature 1s and 14 basics when a target is always in reach (`combat.boss_cast_schedule`, the live priority and cooldown rules). That is `0.386 x ATK` per second on one target, and `48%` of it comes from Signatures.
- The columns assume every move lands on the weakest hero. That is the worst case: the boss targets the nearest hero, who is often the frontliner.

| Floor | Live: basics survived | Live: Sig 2 hit (% HP) | Live: time to down | v3: basics survived | v3: Sig 2 hit (% HP) | v3: time to down |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 5 | `8.10` | `17%` | `21.0 s` | `5.57` | `25%` | `14.4 s` |
| 10 | `1.36` | `103%` | `3.5 s` | `5.66` | `25%` | `14.7 s` |
| 15 | `2.28` | `61%` | `5.9 s` | `6.20` | `23%` | `16.1 s` |
| 20 | `3.32` | `42%` | `8.6 s` | `7.00` | `20%` | `18.2 s` |
| 30 | `2.44` | `57%` | `6.3 s` | `6.66` | `21%` | `17.3 s` |
| 40 | `2.56` | `55%` | `6.6 s` | `6.98` | `20%` | `18.1 s` |
| 50 | `3.66` | `38%` | `9.5 s` | `4.86` | `29%` | `12.6 s` |

How to read the table:

- **Live is uneven.** Floor 10 is a one-shot wall, and some floors are soft.
- **v3 is even but toothless.** An undodged fight takes `13–19 s` to down the weakest hero, close to half of a `44 s` fight. Add the Healer and Recall, and nothing is at stake.

### 4.6 Difficulty targets

1. **Damage budget for an on-curve boss fight.** These percentages are tuning targets for the floor's reference squad. In game, boss ATK and HP stay fixed numbers per floor, never percentages of the player's HP: a squad that summoned or bought stronger heroes takes proportionally smaller hits and kills faster. Proportions are of the **typical** on-curve hero's max HP: the geometric mean of the squad, which the live curve already keys enemy ATK off (`StatBalance.ExpectedSquads`). v4 first keyed the budget to the weakest hero. The fight model showed that makes floors swing with the squad's power spread: a Mythical carry at F45–F50 trivialises bosses tuned to the weakest hero (report §2.3). So the weakest hero gets a guard instead of a target.
   - **Basic hit:** `12–16%` (C3c sets `1/8`, so 8 hits). This is chip damage that healing covers.
   - **Signature 1:** `40–55%`, multiplier about `3.25x`. **Signature 2:** `45–65%`, about `3.9x`.
   - **Guard:** one undodged Signature never downs the weakest hero from full HP (`< 100%`; the model's worst is `91%` at F50). Two usually do.
   - **Phase 2 combo** (from Biome 3): two Signatures back to back, about `90–110%` of the typical hero. This is the moment GDD §2.3 calls "Dodge vs Coma".
   - **If nothing is dodged:** the typical hero goes down in `8–14 s` (model: `9.8–11.3 s`).
   - **If only basics land:** about `45 s`, roughly one fight. So a skilled player who handles the Signatures loses no one.
   - **Fight length:** boss HP is set so an on-curve Balanced squad needs `50 s` of uptime (C3b). That flattens the `34–56 s` spread the model found across floors.
2. **Recall is a decision.** With a `~15 s` cooldown, the player gets about one Recall per two Signatures. The other has to be handled some other way:
   - the Vanguard, who has the most HP, tanks Signature 1;
   - squishy heroes auto-evade;
   - or the player repositions.
3. **Windups shorten with depth.**
   - Signatures: `2.2 / 1.8 s` in Biomes 1–2, falling to `1.4 / 1.2 s` by Biome 10.
   - Elite and Alpha specials: `1.4 s` falling to `1.0 s`.
   - Hard floor of `1.0 s` (mobile reaction plus ping).
   - Shorter windups also make auto-evade fail more often on large discs. Auto-evade allows `0.4 s` to react, then moves at `0.85x` speed for `0.7x` of the remaining time (`HeroCombatMovement`). A speed-20 hero in a radius-13 disc escapes from anywhere at `2.2 s`, but at `1.2 s` only from within about 5 studs of the edge. So auto-evade weakens naturally where it should.
4. **Every biome adds a mechanic (Section 4.8), and Phase 2 is real.**
   - Phase 2 starts at `55%` HP (GDD) and cuts Signature cooldowns by `25%`.
   - From Biome 3 it adds a combo: Signature 1 into Signature 2.
5. **Power shows, up to a cap.** Boss ATK and HP are fixed per floor, so stronger heroes always mean smaller hits and faster kills. Attunement caps a hero at about `2.5x` an on-curve hero. Up to `1.3x`, mechanics still decide the fight. Past that, power wins on its own: at `2x` an average player clears in about half the time with nobody downed. Lucky and paying players feel their heroes, and the cap stops the tower from becoming trivial at any power (report §2.3, power table).
6. **Mercy for younger players.** After 3 failed attempts on the same boss, the squad gets `+5%` ATK and HP per further attempt, up to `+15%`. It is shown on screen and removed on the clear. Skilled players never see it, and stuck players get unstuck within a session.
7. **Readability first.**
   - Telegraph colours by threat: basic white, special orange, Signature red, combo purple.
   - An audio cue on every Signature.
   - A screen-edge arrow for telegraphs off-screen, which matters on a phone.

### 4.7 Combat tuning candidates

Each candidate ships behind a `ConfigService` key, with the current value as the safe default (`rbx-configs-experimentation`). Each needs Studio and fight-model evidence before it changes in production.

| ID | Change | Where | Expected effect | Risk / mitigation | Key |
| --- | --- | --- | --- | --- | --- |
| **C1** | Recall cooldown `6 s -> 15 s` (A/B `12 / 15 / 18`) | `CombatSimulation.server.luau:139` | Recall covers about half the Signatures and becomes a choice | Feels punishing if Signatures one-shot. Ship together with C3's survivable-at-full-HP budget | `RecallCooldown` |
| **C2** | **Perfect Recall:** a Recall that saves a hero from an impact landing within `0.5 s` gives that hero `+20` skill gauge and shows "Perfect!" | Recall handler, `AttackTimeline` threats | Rewards timing over spam, so dodging becomes skill expression with upside | Tune the gauge so it does not replace Overdrive | `PerfectRecallGauge` |
| **C3** | Signature multipliers `1.2 / 1.4 -> 3.25 / 3.9`; Elite and Alpha specials `1.25–1.3 -> 2.0–2.5`. Flatten boss basic ATK so the weakest hero survives 6–7 basics on every boss floor (v3: F50 `4.86`, so trim F45–F50 boss ATK by about 25%) | `FirstBiomeCombat.luau:113-131`; the fallback kit in `TowerEncounterRuntime.luau:205-255`; `StatBalance` role ATK | Signatures matter: `50–65%` of weakest HP | A squad with no Vanguard has to Recall Signature 1. Check every archetype mix in the fight model | `SignatureDamageScale` |
| **C4** | Windup ladder by biome (Section 4.6, item 3) | `move()` in `FirstBiomeCombat.luau` plus a biome scale | Later biomes ask for faster reads, and auto-evade weakens with depth | Mobile ping: keep the `1.0 s` floor | `TelegraphWindupScale` |
| **C5** | Real Phase 2 at `55%`: Signature cooldowns `-25%`; Signature 1 into Signature 2 combo from Biome 3 | `TowerEncounterRuntime.luau:1050` plus move choice | Fights have a second-half climax, matching the GDD | More boss AI code. Reuse the raid boss enrage pattern (`RaidConfig`) | `BossPhase2` |
| **C6** | Close the reset exploit (confirmed in Studio, Section 4.3 item 6). Recall can't land heroes inside a combat-safe zone while a boss or Alpha they engaged is alive. Sanctuary healing pauses for `8 s` after a hero takes damage. A boss or Alpha that gives up (leash, or every hero safe) regains full HP and resets its cooldowns after `5 s` out of combat | Recall handler, sanctuary heal (`:3680`), `TowerEncounterRuntime.luau:1156` | No more free heals or breaks mid-fight. `tower_boss_fight_detail` `resets` / `sanctuary_seconds` should drop to near zero | Players who walk off by accident restart the boss. The `5 s` grace covers short dodges | `BossResetHeal` |
| **C7** | Auto-evade: **(a)** first rely on C4 (shorter windups); **(b)** if bosses stay trivial, exclude boss Signatures from auto-evade from Biome 3 on (bosses are the Master's job) | `HeroCombatMovement`, `Threats()` | Player input matters at bosses while heroes still look smart | Players may read (b) as heroes getting dumber. Explain it in the Biome 3 intro | `BossSigAutoEvade` |
| **C8** | Biome mechanic ladder (Section 4.8) | New moves and shapes | Novelty and escalation across 50 floors | Content cost. Reuse shapes and raid moves; at most 2 new shapes | per biome |
| **C9** | Attunement cap `<= 2.5x` an on-curve hero (v4 first proposed `1.6x`). The proposed preset allows `1.7x–3.0x`, so trim headroom on the floors above `2.5x` | `StatFormulas.luau:191-235`, `TowerFloorConfig.luau:179-190` | Luck and purchases show in the tower up to `2.5x`. At `2x` an average player's boss fight takes about `27 s` instead of `56 s`, Signatures take `24%` instead of `49%`, and nobody goes down (report §2.3, power table). Beyond the cap, power still shows in raids and the Power Leaderboard | Above about `1.3x`, the fight's mechanics stop deciding the outcome. That is the price of letting power show. Skill still sets how fast and clean the clear is | `AttunementHeadroom` |
| **C10** | Mercy buff (Section 4.6, item 6) | Tower run state | Fewer rage-quits on boss walls | Abuse by failing on purpose is harmless; log usage | `BossMercy` |
| **C11** | *Experiment:* some Signatures also mark the Master's position. A hit staggers the Master (no damage) and locks Recall and Overdrive for `2 s` | Encounter runtime, Master controller | Gives the player something to dodge with their own thumb | A big feel change. A/B only after C1–C5 | `MasterPressure` |
| **C1b** | Recall pacify `2 s -> 1 s` | `CombatSimulation.server.luau:140` | A Recall costs less damage, so pressing it when it matters pays off for average players. In the fight model, average play fell below AFK until this shipped with C1c | Cheaper Recall spam. C1's cooldown is the limit | `RecallPacify` |
| **C1c** | Recall lands the squad `8` studs behind the Master, on the side away from the boss | Recall handler, `getFormationOffset` | A Recall by a Master standing close to the boss still clears Signature 1's `22`-stud quake | None found | `RecallLandingOffset` |
| **C3b** | Boss HP, a fixed number per floor, set so the floor's reference on-curve squad (`ExpectedSquads`) needs `50 s` of uptime. Never scaled to the player's own squad | `StatBalance` boss role HP | Removes the `34–56 s` fight-length spread across floors, so the band holds floor to floor | The Studio bench must confirm the squad's real DPS | (data) |
| **C3c** | Boss ATK, a fixed number per floor, keyed to the reference squad's geometric-mean HP: a basic is `1/8` of it, with the weakest-hero guard (Section 4.6). Never scaled to the player's own squad | `StatBalance` boss role ATK | Removes the swing from a Mythical carry or a weak fifth slot | Weak heroes take bigger hits. The guard keeps any one Signature under `100%` | (data) |
| **C12** | Telegraphs track: a `TARGET_DISC`'s centre and an `ARC`'s facing follow the target until `0.8 s` before impact, then lock with a visible flash and sound | `AttackTimeline.Start/Step` (re-aim until the lock), telegraph VFX | Dodging becomes timing: move on the flash, not on sight. Kiting early no longer works, and auto-evade on the target fails, as it should for a boss | Needs a clear lock cue on phones. Keep the lead at `>= 0.8 s` (a lead of `1.0 s` let kiting back to `100%` in the model) | `TelegraphLockLead` |
| **C13** | *Fallback, not in the v4 set:* no sprint while a boss or Alpha is engaged. The squad follows at hero speed (`20`), and a `6`-stud pull radius replaces the `14`-stud sprint disengage | `MasterController`, `SquadMovement`, `CombatSimulation.server.luau:2759-2795` | Kiting falls from `90%` to `5%`, but Average falls from `72%` to `54%`: sprint is how normal players dodge (report §2.3, anti-kite table) | Feels sluggish and punishes the wrong players. Use only if C14 + C15 fail in playtests | `BossFightSprint` |
| **C14** | Gap-closer: a boss or Alpha with no hero in basic reach for `1 s` leaps onto its target. The leap has a `1.0 s` wind-up, is a `TARGET_DISC` r8 at `2.0x`, tracks like C12, and has an `8 s` cooldown. It lands the boss on the squad | Boss kit (one shared move), `TowerEncounterRuntime` move choice (today the boss only walks when nothing is in reach, `:1199-1206`) | Holding out of reach stops paying: AFK falls from `48%` to `40%`. It does not stop sprint-kiting on its own, since a sprint dodges the leap too | One new shape-free move. Needs a readable leap telegraph | `BossGapCloser` |
| **C15** | Enrage: `120 s` into a boss or Alpha fight, an unavoidable pulse hits every hero for the boss's ATK each second, with a visible timer from `90 s`. That is about `12%` of an on-curve hero's HP per second, and half that for a squad at `2x`, so stats still count | Encounter runtime (fight clock), boss HUD | Ends the endless kite: Kite only falls from `89%` to `17%`. On-curve fights take 40–70 s and stronger squads finish sooner, so honest fights never see it | Under-curve squads that stall lose. That is the band's `R = 0.8` row anyway, and mercy (C10) helps the next attempt | `BossEnrageSeconds` |

The fight model's v4 candidate set is C1 + C1b + C1c + C2 + C3 + C3b + C3c + C4 + C5 + C10 + C12 + C14 + C15 (`combat.V4_RULES`). Report §2.3 has its results and the anti-kite comparison. C6 is not modelled: the model has no sanctuary or leash.

### 4.8 Biome mechanic ladder

Each biome adds one new mechanic. The **Alpha** on that biome's floors 1–4 shows it in a weaker form, and the **Biome Boss** tests it together with the earlier ones. Reuse existing shapes (`ARC`, `SELF_DISC`, `TARGET_DISC`, `PROJECTILE`) and raid mechanics wherever possible. Floor redesigns follow `biome-floor-redesign`, so each biome's mechanic can ship with its floors.

| Biome (floors) | New mechanic | What it teaches |
| --- | --- | --- |
| 1 Verdant (1–5) | Current kit: arc, self disc, target disc | Read circles; Recall |
| 2 Fungal (6–10) | Lingering zones: Signature 2 leaves a spore pool for `6 s` that damages anyone standing in it | Don't stand in it; reposition after dodging |
| 3 Ashen (11–15) | Phase 2 combo: Signature 1 then Signature 2 within `1 s` | Recall timing, now that the cooldown matters |
| 4 Frozen (16–20) | Wide line attack (a wide `PROJECTILE` corridor) that slows | Sidestep instead of Recall |
| 5 Infernal (21–25) | Donut: safe inside, hit outside (new `RING` shape) | Go in, not out, the opposite of the Recall instinct |
| 6 (26–30) | Delayed detonations: three discs land one after another | Reading a sequence |
| 7 (31–35) | Adds: the boss summons two Elites at Phase 2 | Target priority with Focus |
| 8 (36–40) | Shield phase: break a shield within `8 s` or take a squad-wide blast | DPS check and Overdrive timing |
| 9 (41–45) | Split marks: two `TARGET_DISC`s on different heroes | Spacing (`SPREAD`) |
| 10 Abyssal (46–50) | Remix of everything, plus a soft enrage (`+10%` damage every `10 s` after `90 s`) | Mastery. This is also the base for the post-F50 endgame (E8) |

### 4.9 Fight model (`tools/econ-model/combat.py`, built)

The difficulty module compares HP and ATK only. The fight model plays the fights. Report §2.3 has its output, and `--verify` runs it.

- **Simulation.** Event-driven and seeded: boss actions resolve exactly, and hero damage and skill gauge advance in steps of up to `0.5 s`. It runs `100` fights per cell, and the full grid takes about `25 s`.
  - The boss follows the live rules: move priority and cooldowns starting at cast, the `2.2 s` spawn idle, and nearest-hero targeting.
  - Telegraphs lock at the start and hit wherever heroes stand at impact.
  - A wind-up is dropped if its target goes down, or if a taunt pulls it to the Vanguard.
- **Squad.**
  - Hero HP and DPS per anchor hero, weighted by archetype using `HeroCatalog` averages normalised to the neutral `300 HP / 40 ATK` hero. Kit damage covers Specials and Skills, with `75%` attack uptime.
  - The skill gauge charges `20` per three attacks.
  - The Healer heals `35% + 3%/s` on its Skill and `8%` to the lowest ally every Special.
  - The Vanguard gets a `40%` barrier and a `4 s` taunt.
  - Auto-evade uses the `planEvade` budget and per-archetype cooldowns.
- **Player policies.**
  - **No input**, **Average** and **Skilled** (the band).
  - **Recall reflex** and **Kite only** (diagnostics for Section 4.3).
  - Moving the squad uses the live sprint-disengage rule, or C13's walk rule. Kite only holds the squad `24` studs out, where Marksmen and Scholars still shoot, until the boss walks or leaps into reach.
- **Scenarios.** Live (live stats and rules), v3 (proposed stats, live rules) and v4 (proposed stats plus the candidate set). Each runs at `R = 0.8 / 1.0 / 1.3 / 1.6` (Live and v3 at `0.8 / 1.0` only), with three squad mixes and the Floor 12 Alpha.
- **Outputs.**
  - Clear rate, fight length and heroes downed.
  - Signature hits taken, and dodges by Recall, auto-evade, moving and taunt.
  - Damage share from Signatures.
  - The damage budget.
  - Skill worth: the extra power an Average player needs to match a Skilled one.
  - Expected attempts per boss for each persona, with mercy.
- **`--verify` checks.**
  - Live and v3 reproduce the audit: AFK and kite-only on-curve clears are `>= 95%`.
  - v4 meets the damage budget and the weakest-hero guard on every boss floor.
  - In v4: Skilled clears `>= 95%`; Average beats AFK; kiting is no better than Average; Recall reflex trails Skilled by `> 25` points; skill is worth `20–35%`; and the Attunement-cap squad clears without input.
  - The full band is reported, not asserted, until the model is calibrated.
- **First results (v4 candidates, on-curve).** No input `38%`, Average `70%`, Skilled `100%`, Kite only `18%`, Recall reflex `50%`; skill is worth `+28%` power. Misses:
  - **Average is just under target.** It reaches `70%` against `>= 75%`, and misses on 5 floors at `R = 1.0`. No input misses `<= 40%` on 5 floors.
  - **Anti-kite options compared** (report §2.3):

    | Option | Average | Kite only |
    | --- | ---: | ---: |
    | No rule | `72%` | `90%` |
    | C13 no sprint | `54%` | `5%` |
    | C14 gap-closer | `70%` | `89%` |
    | C14 + C15 (chosen) | `70%` | `17%` |
  - **Floors still differ.** F35–F40 are harsh and F5–F10 soft.
  - **A squad without a Healer is locked out.** It clears `14%` with average play. Signatures need an answer in every archetype before C3 ships, such as a small personal barrier on each hero's Skill.
- **Not modelled.** No arena geometry or pathing (the boss walks straight at a held squad), no sanctuary or leash, no Phase 2 combo for Alphas, and no adds. Players are scripted.
- **Calibration.** Fit against the Studio bench (Section 4.10) before trusting absolute clear rates, the same way `FrontierIncome` was checked against Studio.

### 4.10 Studio measurement protocol

Use Studio MCP (`roblox-studio-mcp`, `rbx-unit-test`). See the memory notes on real floor origins, stale terrain and the separate `_G` that MCP code runs in.

1. **Bench script (built):** `tests/studio-boss-bench.luau` (server) plus `tests/studio-boss-bench-client.luau` (client policies).
   - The bench parks the floor's mobs and spawns the biome's boss kit on an Elite's spot.
   - It sets boss HP to the squad's DPS x `TTK / R` and boss ATK to the squad's geometric-mean HP / `BasicHits / R`, so any test profile gets an on-curve fight.
   - It reads each fight's numbers from `BossFightTracker`, the same ledger the telemetry uses.
   - Client policies: none, Recall reflex, and sprint-kite.
2. **Floors:** `5, 10, 20, 30, 45`, one Alpha floor (`12`), at `R = 0.8 / 1.0 / 1.3`.
3. **Record per fight** (from the tracker):
   - result and fight length;
   - heroes downed;
   - Signature casts and hits;
   - dodges by Recall, auto-evade and moving;
   - Recalls and Overdrives;
   - chase seconds;
   - resets and sanctuary seconds.
4. **Exploit checks:**
   - Sanctuary: **confirmed** (Section 4.3, item 6).
   - Leash: a free break, not a heal (item 7).
   - The Attunement cap clamping as the model says: to do.
5. **First run (2026-12-01).** The tracker and probes work end to end.
   - The test profile had one deployed hero at power ratio `0.09` for Floor 10. Two no-input fights cleared in `42–46 s`: 5–6 Signature casts, 3 hits, 2 auto-evades, `6–7 s` of boss chase.
   - Two sprint-kite fights at `BasicHits = 4` wiped in about 20 s: 1 dodge by moving, 2–3 of 3 Signatures landing.
   - **Calibration needs a 5-hero on-curve test profile**, then the runs in item 2 for the baseline and, once Phase 1 code exists, for C1 + C3 + C5 + C12 + C14 + C15.

---

## 5. Economy & Progression

### 5.1 Where v3 left it

Full detail: "What changed in v3" in `ECONOMY_ESTIMATES.md`.

- **Day-by-day persona simulation.** Calendar days now come from it. v2 counted overnight Guard Post Gold as general progress, which hid that its tuning let Core finish Floor 50 on about D26 and Grinders on about D9.
- **Hero XP is the only binding gate.**
  - Gold, Gems and Stones run in surplus for every persona.
  - Core ends F50 with about `2.61B` Gold unspent, about 86 hours of F50 income.
  - Pacing is tuned on combat XP (`7/20/35/65 x 1.033^(f-1)`) plus a `+200%` Rested XP pool (30 min per day away, banked to 90).
- **v3 pacing results:**

  | Persona | F20 | F30 | F40 | F50 |
  | --- | ---: | ---: | ---: | ---: |
  | Core | D4 | D13 | D26 | D48 |
  | Casual | D11 | D36 | D71 | D129 |
  | Grinder | – | – | – | D20 |

  Light Payers reach F50 3 days before Core.
- **Difficulty curve.**
  - Refitted anchors grow about `5.8x–6.3x` in squad DPS per biome.
  - The worst floor step is `1.73x`.
  - Attunement uses the on-curve per-hero power two floors ahead with `1.25` headroom. v4 tightens this (C9).
- **Store.** Every offer is priced on one anchor: Robux per active hour saved at F25, relative to the Vault of Gems. No offer is flagged.
- **Targets that cannot be met as written:**
  - A `3.5x–5.0x` per-biome DPS band, with the current F5 and F50 squads.
  - Casual F30/F40/F50 at D25–30/D45–55/D50–60. v3 uses a cadence rule instead: at most 14 days per biome through F35.
  - Grinders finish F50 on D20, so a post-F50 endgame is a launch requirement.

### 5.2 Pacing targets

`run.py` `PLAN_PACING_TARGETS` mirrors this table, and the report compares v3 against it. Day numbers count from D0, the install day.

`--verify` enforces Core windows widened by a day or two: D4–7, D12–18, D24–32 and D42–55. v3 showed the Casual F30–F50 dates cannot be met with a 30-minute, 5-day week, so `--verify` replaces them with a cadence rule: at most 14 days per biome through F35.

| Milestone | Core (75–90 min, 7 days/wk) | Casual (30 min, 5 days/wk) | Retention hook unlocked |
| --- | --- | --- | --- |
| **Floor 5 (Biome 1 Boss)** | Session 1 (~25–35 min) | Session 1 (~30 min) | Showcase hero Skill, 3-hero squad, Raids open |
| **Floor 10 (Biome 2 Boss)** | Day 1–2 | Day 3–4 | Full 5-hero squad, first `2★` promotions, the first real Signature test |
| **Floor 20 (Biome 4 Boss)** | Day 5–7 | Day 10–14 | Exalted hunt, endless `ForgeLuck`, active Raid tier |
| **Floor 30 (Biome 6 Boss)** | Day 14–18 | Day 25–30 (unreachable; cadence rule instead) | Full Exalted/Superior `3★–4★` squad, Reforge |
| **Floor 40 (Biome 8 Boss)** | Day 26–32 | Day 45–55 (unreachable; cadence rule instead) | Legendary `4★–5★` core, Calamity Hearts |
| **Floor 50 (Season pinnacle)** | Day 42–55 | Day 50–60 (unreachable); across about 2 seasons | Mythical and Legendary `7★`; leaderboard and prestige |
| **Battle Pass Lv. 30** | Day 18–22 of 28 | Lv. 22–26 (Lv. 30 with a 2x weekend) | A daily quest habit |

### 5.3 What harder combat changes

1. **Pacing needs an attempts factor.** v3 assumes every boss falls on the first try. Under the v4 band:
   - Casuals (average skill) take about 1.5–2.5 attempts per boss.
   - Core players take about 1.3–2.
   - Grinders (skilled, often above the curve) take about 1.1.
   - The fight model agrees for the v4 candidate set (report §2.3, with mercy): Casual `1.5` (worst F35: `2.6`), Core `1.2`, Light Payer `1.1`, Grinder `1.0`.

   Each failed attempt costs roughly a floor's clear time and `25%` of unbanked loot. The fight model's attempts output (Section 4.9) feeds `progression.simulate_persona_calendar` (report §4.4). **Result (v4.2):** the calendar barely moves. Core F50 stays on D48, and only Casual F15 (D4→D7, across a weekend) and Core F45 (D34→D35) shift, because Hero XP is still the binding gate and a failed attempt costs minutes, not days. No XP has to be given back. If telemetry shows more attempts than the model, give XP back (`CombatXpFloorGrowth` or the Rested bonus) rather than easing difficulty.
2. **A lower Attunement cap (C9) narrows the paths that skip a fight with power.** Grinders and Light Payers gain less from being above the curve, which supports the `Grinder F50 >= D18` target. Light Payers should still arrive 2–7 days before Core. A gap under 2 days means the store sells nothing that matters for progress, and a gap over 7 days reads as a skip.
3. **Being stuck becomes the main retention risk.** The fixes are the mercy buff (C10), Rested XP that is visible on the defeat screen, and a "next cheapest upgrade" hint after a failed attempt. Telemetry tracks the share of players stuck for more than 3 days (Section 8).
4. **The Gold surplus is a lever.** Spend it on sinks that are fun and social without gating progress (E7). Do not spend it on consumables that undo the challenge, such as Signature shields.

### 5.4 Economy and progression candidates

**Status labels:**

- *modelled*: in the v3 `proposed` preset.
- *signed*: approved in the report's sign-off list.
- *new*: added in v4.

| ID | Change | Status |
| --- | --- | --- |
| **E1** | **Unified F1–F50 curve and Attunement fix.**<br>- One continuous anchor curve in `StatBalance.luau`, about `5.9x` per biome, with breathers on Floors `6, 11 … 46` and an accurate `RecommendedPower`.<br>- `AttunementReferencePower` uses on-curve per-hero power; C9 tightens the cap.<br>- Fix the low DPS of permanent-banner seeds (`Catio`, `Ignis`, `Diran`, at `0.41x–0.57x` Han).<br>- Trim the 9 test weapons from `createDefaultPlayerProfile`. | modelled |
| **E2** | **Weapon donor rule, Option A:** `1..6` same-rarity `1★` donors, `22` copies to `7★`, replacing the live `S!` factorial (`5,040` copies). Add Batch Auto-Promote, and a frontier-scaled Gold cost on bulk 10x Open Forge rerolls. | signed |
| **E3** | **Gem re-anchoring.**<br>- Cut per-minute Gems from trash kills by about `3x–4x`.<br>- Move them into first clears, quests, the non-resetting calendar, the weekly chest and Raids.<br>- Free auto-synthesis of Common/Uncommon fodder.<br>- Soft pity over the last 25 pulls, and a `300`-pull Wishlist Spark on Call of the Rift (Han `P90`: `3,428` to `300` pulls). | modelled |
| **E4** | **Combat XP and Rested XP.**<br>- Combat XP `7/20/35/65 x 1.033^(f-1)`, and fix Alphas granting Regular XP.<br>- `+200%` Rested XP (30 min per day away, banked to 90).<br>- No XP wall built to sell potions. | modelled |
| **E5** | **Welcome-back loop.**<br>- Guard Post pays `10–18%` of `FrontierIncome` (Lv.1–5).<br>- Non-resetting 7-day calendar.<br>- One-time 7-day New Master track.<br>- `IncomeMinutes`-scaled Gold in Calendar, Weekly Chest and Pass. | modelled |
| **E6** | **Quest-weighted Battle Pass.** Kill Pass XP soft-capped and quests buffed. Core Lv.30 on D18–22, Casual Lv.22+, Grinder about D14. A repeatable chest every `2,000` XP past Lv.30. | modelled |
| **E7** | **Gold sinks for the surplus.** Fortress cosmetics and decor that the 8-player server can see, Reforge, endless Forge Luck, hero dye/skin variants bought with Gold. Nothing that gates progress or undoes difficulty. | new |
| **E8** | **Post-F50 endgame (launch requirement).** Endless "Ascension" floors that remix the biome mechanics (Section 4.8) with weekly modifiers, a season leaderboard and prestige titles. The mechanic ladder makes this content cheap. | new |

---

## 6. Monetization (Priority #2)

### 6.1 Rules

- **Sell:**
  - Time to power (potions, Pass, Starter Pack, XP), up to the Attunement cap.
  - Roster breadth (banners, Mirror).
  - Comfort (Forge Auto-Roll, Outskirts VIP).
  - Celebration and status (skins, whistle and skill VFX, clear emotes, nameplates, Server Rift Blessing, leaderboard credit).
- **Never sell:**
  - Revives.
  - Recall or Overdrive cooldown cuts.
  - Damage or HP above the cap.
  - Wins in duels.
  - Anything that removes friction we added on purpose.
  - Randomized paid items where `PolicyService` restricts them.
- **Timing:**
  - Show offers after a win: boss clear, first clear, level-up.
  - Never show them on a wipe or defeat screen. A defeat screen shows free help: Rested XP, the cheapest upgrade, mercy status. This matters for a young audience and protects trust.

### 6.2 How difficulty and monetization interact

- **Harder bosses mean clearer goals.** "I need one more star before the Ashen boss" is a goal that free and paid progress both serve. Potions, Pass and the Starter Pack become more useful without any paywall.
- **The Attunement cap protects fairness in the tower.** Raids and the Power Leaderboard stay uncapped, so whales still have somewhere to flex.
- **Boss clears are celebration moments.** Clear emotes, skins and the Server Rift Blessing sell best there, and they are social: the whole server sees them.

### 6.3 Store candidates

These carry over from v2 and v3. Values are in `ECONOMY_ESTIMATES.md` §5.

1. **Fix live traps and bugs first.**
   - Unify on the Vault of Gems anchor.
   - Rebundle Star's Arrival packs to beat raw Gems by `+25–35%`.
   - Make the Premium Pass worth `5–6x` raw Gems, with a seasonal cosmetic.
   - Align `RestrictedGemsPerPull`.
   - Let paid summons overflow the `50`-slot cap, so `ProcessReceipt` never holds paid items back. **Done 2026-12-03** (the Gilded Anvil was the one path that refused).
   - Credit GamePasses to `DonatedLeaderboard`. **Done 2026-12-03.**
   - Close the `PolicyService` gap: separate `PaidGems`, or hide Gems where paid random items are restricted, and offer deterministic bundles there.
2. **A 4-tier ladder.**
   - **First purchase (`49–99 R$`):** one-time Rift Starter Pack (10 limited pulls, `120` income minutes, `60` XP-potion minutes), shown after the Floor 5 boss clear, plus a one-time `2x` first-buy bonus on each Gem tier.
   - **Comfort (`149–699 R$`):** Outskirts VIP (`299 R$`), Fast Summon/Merge (`149 R$`), Premium Pass `+10` tiers (`699 R$`), Potion Kit.
   - **Prestige and social (repeatable):** Server Rift Blessing (`149 R$`, server-wide `+50%` Gold / `+25%` relic drops for 15 min, with an announcement and leaderboard credit), Gilded Mirror, and the `22`-copy `7★` Gilded Anvil.
   - **Gems:** `499 R$` (13,000) and `999 R$` (27,500) tiers.
3. **Cosmetics (new in v4).** Hero skins, Recall/Overdrive whistle VFX, boss-clear emotes and Fortress decor. They sit outside the challenge band, so they can be sold hard without hurting fairness.
4. **Platform multipliers.**
   - Live `GetProductInfoAsync` prices (regional pricing).
   - `MarketplaceService:RankProductsAsync` for shelf order.
   - An External Storefront listing.
   - Contextual shortcut chips at the Summoning Altar.
   - `R15 Only` Avatar Settings, required for the `$0.0054` U.S. 18+ DevEx rate.

---

## 7. The Model (`tools/econ-model/`)

Python 3, standard library only. `inputs.py` maps every constant to its live `file:line` and defines two presets: `live` (exact current code) and `proposed`.

### 7.1 Personas

| Persona | Schedule | Session behaviour | Tower efficiency `η` | Skill (v4) | Social / live ops |
| --- | --- | --- | --- | --- | --- |
| **Casual** | 30 min/day, 5 days/week | 1 tower run plus Hub upgrades; misses 2 UTC days a week | `0.55` | Average | 1 Timed Event per session, 2 Raids a week, 0 friends |
| **Core (target anchor)** | 75–90 min/day, 7 days/week | 2–3 runs, claims daily rewards, potions on boss pushes | `0.65` | Average to Skilled | 1 Raid a day, 2 Timed Events a day, 1 friend |
| **Grinder** | 4 h/day, 7 days/week | Continuous farming, optimal Guard Post | `0.75` | Skilled, above the curve | 3+ Raids a day, max streak |
| **Light Payer** | Core schedule, ~400–800 R$ a season | Starter Pack plus Premium Pass (or Forge Auto-Roll) | `0.65` | Average to Skilled | Same as Core |

### 7.2 Modules

| Module | Covers | Status |
| --- | --- | --- |
| `retention.py` | Return-hook minutes, Tower Flow Ratio, first-session timeline | v3 |
| `difficulty.py` | HP/ATK steps, boss TTK, hits survived, Attunement for all 50 floors | v3 |
| `economy.py` | Every faucet and sink by floor and persona | v3 |
| `progression.py` | Monte Carlo P10/P50/P90 and the day-by-day persona calendar with binding gates, plus boss attempts from `combat.py` (report §4.4) | v4.2 |
| `shop_funnel.py` | Offer value on one anchor, Pass curves, funnel and 30-day LTV | v3 |
| `combat.py` | Fight simulation, dodge and kite policies, challenge band, damage budget, attempts (Section 4.9) | v4.1, not yet calibrated |

---

## 8. Telemetry & Live Ops

Already logged:

- `OnboardingService` logs `LogOnboardingFunnelStepEvent` and reads the `"OnboardingArm"` config.
- `TowerTelemetry` logs `tower_floor_clear`, `tower_run_end` and `tower_wipe`.

`LogEconomyEvent`, `LogFunnelStepEvent` and `LogProgressionStart/CompleteEvent` have no call sites. Fill these gaps before soft launch (`rbx-instrument-analytics`):

1. **Onboarding funnel past Floor 1:** add `FirstForgeBuy`, `ClearedFloor5` and `ClearedFloor10`.
2. **Combat and difficulty (built in v4.1).** `BossFightTracker` records every Biome Boss and floor Alpha fight. Fields stay low-cardinality, with the floor as `F05`..`F50` and buckets for power and attempt. `TowerTelemetry.BossFight` logs:
   - `tower_boss_fight`: value = seconds; fields = result (`clear` / `wipe` / `abandon`), floor, power band (squad power / `RecommendedPower`).
   - `tower_boss_fight_downs`: value = heroes downed; fields = result, floor, attempt (`1`..`4+`, counted per session).
   - `tower_boss_fight_sig_hits`: value = hero hits from Specials and Signatures; fields = result, floor, power band.
   - `tower_boss_fight_detail`: value = count; fields = kind, floor, result. Kinds:
     - `dodge_recall`, `dodge_evade`, `dodge_move`;
     - `recall`, `overdrive`;
     - `chase_seconds` (kiting);
     - `sanctuary_seconds` and `resets` (the Section 4.3 exploits).

   Still to add with Phase 1: Perfect Recalls (C2) and mercy level (C10).

   Also derive from progression events:
   - attempts per first clear;
   - days stuck on a floor;
   - churn within 48 h of a failed boss.
3. **Progression:** floor attempt start, complete and fail for Floors `1..50`, plus `SquadPower / RecommendedPower` at the clear.
4. **Economy:** every Gold, Gems and Stones source and sink, with `endingBalance` and a low-cardinality `itemSku`.
5. **Session flow and store funnel:**
   - `TowerFlowRatio` (tower seconds vs menu seconds).
   - Inventory-full rejections.
   - `StoreOpened -> OfferViewed -> PromptShown -> ReceiptGranted`.
6. **`ConfigService` keys and A/B tests:**
   - Combat: `RecallCooldown`, `SignatureDamageScale`, `TelegraphWindupScale`, `BossPhase2`, `BossMercy`, `AttunementHeadroom`.
   - Economy: `CombatXpFloorGrowth`, `RestedXpBonus`, `GuardPostFrontierShare`, `PassKillXpCap`, `GemsPerVault`.

   Run 14–60 day experiments, with Creator Hub Early Harm Detection guardrails on D1, session length and revenue per DAU.

---

## 9. Constraints & Launch Blockers

- **No unapproved config edits.** This phase is limited to `tools/econ-model/` and `docs/balance/` until the team signs off on specific candidates.
- **`UnlockAllFloorsForTesting`** was `true` (`TowerFloorConfig.luau:38`). **Fixed 2026-12-03:** it is `false`; Studio testers set the Workspace attribute `UnlockAllFloors` instead (ignored outside Studio).
- **`ShopConfig` IDs and `PolicyService`.** All `ProductId`s and `GamePassId`s are `0`. Keep them at `0` until `RestrictedGemsPerPull` parity and the paid-random-items gap are fixed.
- **`ProfilePersistence` Studio fallback.** `ProfilePersistence.Load` set `available = true` even when Studio API access fails on `UpdateAsync`, so join stalled for 14+ s and the tester was kicked. **Fixed 2026-12-03:** Studio tries once and then plays unsaved. The 6 boot errors on `rbxassetid://203785492` are not in the code or the saved place and did not come back in two Studio boots on 2026-12-03; recheck after the next publish.
- **Combat exploit fix:** the sanctuary reset is confirmed (Section 4.3, item 6). C6 is built (`CombatResets`, combat implementation plan Step 2) and must ship before any difficulty playtest or tuning.
- **DevEx eligibility:** Avatar Settings must be `R15 Only`.
- **GDD sync.** Every shipped candidate updates `docs/GAME_DESIGN.MD` in the same PR: §2.3 for Phase 2 and Signatures, and §4.2 for the curve.
- **Git:** branch from `main`, conventional commits, one PR per phase item, no stacked PRs.

---

## 10. Roadmap

| Phase | Work | Ships | Depends on |
| --- | --- | --- | --- |
| **0. Measure** | **Done:** `tower_boss_fight` telemetry; Studio boss bench (Section 4.10); `combat.py` fight model with dodge and kite policies; sanctuary exploit confirmed. **Left:** calibrate `combat.py` on the bench with a 5-hero on-curve test profile | Tests, tools and telemetry only; no gameplay change | – |
| **1. Combat feel** | Step by step in `COMBAT_IMPLEMENTATION_PLAN.md`. C6 exploit fix first. Then the anti-kite set: C12 telegraph lock, C14 gap-closer and C15 enrage (C13 no-sprint only as a fallback), C1/C1b/C1c Recall, C2 Perfect Recall, C3/C3b/C3c boss damage and HP, C5 Phase 2, C10 mercy, all behind `ConfigService`. Then C4 windups, C14 anti-kite and C9 Attunement | One PR per candidate, with GDD §2.3 updates | Phase 0 numbers |
| **2. Economy and progression** | E1–E6, step by step in `ECONOMY_IMPLEMENTATION_PLAN.md`. Re-run the model with the attempts factor first | Config PRs plus `ProfileMigrations` where saves change | Phase 1 tuning, so attempts are known |
| **3. Store and compliance** | Live store bugs, `PolicyService`, the 4-tier ladder, cosmetics | Shop PRs | Can run alongside Phases 1–2 |
| **4. Content** | C8 biome mechanic ladder, one biome per PR with its floor redesign; E7 Gold sinks; E8 post-F50 endgame | Content PRs | Phase 1 boss AI hooks |
| **5. Soft launch** | A/B tests on the Section 8 keys; recalibrate the model on telemetry (clear times, attempts, retention) | Config only | Phases 0–3 |

**Why combat comes first:**

- It changes the pacing inputs: attempts and the Attunement cap.
- It changes what the store's time-savers are worth.
- Store bug fixes don't depend on it, so they can ship in parallel.

---

## 11. Done When

- **`--verify` reproduces the live baseline.** `python3 -m tools.econ_model --verify` reproduces every number in Appendix A. It also checks the proposed preset against:
  - **Difficulty (v3):** biome DPS growth `5.0x–6.5x`; per-floor step `<= 1.75x`; `>= 3.5` boss hits survived; Attunement `<= 3.0x` an on-curve hero.
  - **Pacing (v3):** Core F20 by D4–7, F30 by D12–18, F40 by D24–32, F50 by D42–55; Casual biome `<= 14` days through F35; Grinder F50 no earlier than D18.
  - **Session flow and Pass (v3):** flow ratio `>= 75%`; Core Pass Lv.30 on D18–22; Casual Lv.22 or higher by Day 28.
  - **Store (v3):** no trap offers, and none that cannibalise the Vault.
- **v4 checks in `--verify` (v4.1):**
  - Done: live and v3 reproduce the audit (AFK and kite-only clear on-curve bosses).
  - Done: the v4 damage budget (typical hero) and the weakest-hero guard hold on every boss floor.
  - Done: v4's skill invariants hold (Skilled `>= 95%`, Average above AFK, kiting no better than Average, skill worth `20–35%`).
  - Still to add: the full challenge band on every boss floor (Section 1.3), after calibration.
  - Still to add: Attunement `<= 2.5x`.
  - Done (v4.2): pacing still holds after the attempts factor (report §4.4).
- **`--check-doc` passes:** `ECONOMY_ESTIMATES.md` matches the model's output.
- **The Studio bench has run** on Floors 5/10/20/30/45 for the baseline and for C1 + C3 + C5 + C12 + C14 + C15, with a 5-hero on-curve test profile. The results are recorded in `ECONOMY_ESTIMATES.md` and fitted into `combat.py`. (v4.1: the bench and both exploit probes work; calibration runs are still to do.)
- **The team has signed off** on each candidate in Sections 4.7, 5.4 and 6.3 that ships in a phase.

---

## Appendix A: Live Baseline Audit (v2, still reproduced by `--verify`)

These are the findings that v2 audited against live code. `--verify` re-asserts the numbers, and the Appendix C script reproduces them. The fixes are tracked in Sections 4.7, 5.4 and 6.3.

### A.1 Frontier Income per Minute (100% Efficiency, No Multipliers)

Uses `FrontierIncome` rates (30 Regular + 3 Elite kills + 1 banked Regular Geode/Urn mix per minute; excludes Alphas, Bosses, Climb Streak, Market, Events, Raids, and First-Clears):

| Floor | Gold/min | Gems/min | Gems/hour | Call of the Rift pulls/hr (90 G) | Stones/min (Relics + Elites) |
| --- | ---: | ---: | ---: | ---: | ---: |
| 1 | 3,391 | 144 | 8,664 | 96 | 0.12 |
| 10 | 7,127 | 167 | 10,021 | 111 | 0.29 |
| 20 | 26,754 | 213 | 12,776 | 142 | 1.34 |
| 30 | 97,077 | 306 | 18,333 | 204 | 2.39 |
| 40 | 422,963 | 377 | 22,606 | 251 | 3.44 |
| 50 | 1,605,919 | 457 | 27,415 | 305 | 4.49 |

### A.2 Critical Retention, Difficulty & Balance Findings (Code + Live Studio MCP Audit)

Verified against both Git source and the live Studio place (`placeId: 136256010643848`, `universeId: 10771894864`) via Roblox Studio MCP (`execute_luau`, `script_grep`, `http_get`, and live playtest).

#### Retention and difficulty blockers (missed in v1)

1. **Floors 1–9 Are Trivialized by Showcase `Aeli`, Then Floor 10 Hits a `15.1x` HP / `17x` UI Brick Wall.**
   - In Studio (`execute_luau`), a brand-new Master's guaranteed first 10-pull Superior (`hero_aeli` 1★ Lv 1 + starter `art_hunters_shortbow`) starts at **`33,470` Hero Power (`2,616.3 DPS`, `7,307 HP`)** — compared to starter `hero_gide` at `927` Power (`57 DPS`).
   - Unlevelled 1★ Lv 1 Aeli **one-shots Floor 1 Regulars (`380 HP`)**, solos the **Floor 5 Biome Boss (`42,647 HP`, `300 ATK`) in ~16 s**, and clears **Floor 9 (`RecommendedPower = 30,000`, `ApexHP = 79,713`) with zero upgrades** — teaching new players for 9 floors that leveling, promoting, and forging don't matter.
   - Then `CurveStartFloor = 10` switches from `legacyAnchors x towerCombatScale` (`HP = 0.13`) straight to unscaled `ExpectedSquads x TowerDifficulty` (`HP = 1.35`): Regular HP jumps **`15.10x` in one floor** (`10,628 -> 160,495`), Boss/Apex HP jumps **`25.2x`** (`79,713 -> 2,006,185`), UI `RecommendedPower` jumps **`17.0x`** (`30,000 -> 510,000`), and the Floor 10 Boss (`1,784 ATK`) kills the weakest expected squad hero (`2,429 HP`) in **1.36 basic hits** (1 Signature hit one-shots them).

2. **Permanent Banner (`Call of the Rift`) Suffers `<0.5x` Archetype DPS Starvation vs `StatBalance`.**
   - `StatBalance.ExpectedSquads` calibrates every floor's HP assuming `Han`'s Striker seed (`40 ATK / 0.85 s = 1.00x DPS`).
   - Live Studio seed audit (`HeroCatalog.Seeds`) shows `Call of the Rift` drops **zero DPS heroes at Tier 2, Tier 3, or Tier 5**: Tier 2 `Aaron` (`0.57x` Han DPS), Tier 3 `Catio` (`0.49x`), and **both** Tier 5 Exalteds — `Ignis` (`0.49x` Vanguard) and `Diran` (`0.41x` Healer) — deal **less than half** the expected DPS! Meanwhile, Limited Tier 5 `Archon` deals **`1.83x` Han DPS (`4.5x` Diran)**.
   - Result in Studio: an on-curve `Call of the Rift` squad at Floor 10 (`269k` Power vs `510k` `RecommendedPower`, **`1.89x` deficit**) and Floor 30 (`140.7M` vs `270M`, **`1.92x` deficit**) faces `2x–2.5x` longer boss fights purely from banner seed imbalance.

3. **Endgame Difficulty Spikes `31.4x` Across Floors 40 -> 45.**
   - Midgame biomes grow expected squad DPS by **3.1x–5.7x** per 5 floors (`F15->20: 3.44x`, `F20->25: 3.13x`, `F35->40: 5.42x`), then **Floor 40 -> 45 explodes by `31.39x`** (`748.8M` -> `23.50B` DPS) and **Floor 45 -> 50 by `16.90x`** (`397.2B` DPS). Players hit an abrupt "pull a Mythical and 6★ your roster or quit" cliff at Floor 41.

4. **Weapon Promotion Has an Unintended `N!` Factorial Explosion (`5,040` Copies for 7★), and v1 Modelled a Deleted Forge.**
   - Live Forge uses **Open Forge Pedestals** (`0 Gold` timed rerolls, Urn-priced pedestal purchases from `625 G` Common to `1,750,000 G` Standard / `2,280,000 G` Enhanced Mythical, `ForgeAutoRoll` GamePass at `199 R$`, plus uncapped `rl_endless` Roll Luck), **not** `5,000 / 45,000 Gold` banner pulls.
   - Simultaneously, `StatBalance.WeaponPromotionCosts` asks for `1, 2, 3, 4, 5, 6` donors per star (designed for **21 1★ duplicates = 22 copies total to 7★**, per `docs/economy_balancing_tables.md:141` and `docs/forge-roll-system-redesign-plan.md:89`), **while `WeaponPromotion.IsDonorFor` also enforces `donor.Star == target.Star`**.
   - Combining both turns weapon copies into **factorials (`S!`)**: `1★ = 1`, `2★ = 2`, `3★ = 6`, `4★ = 24`, `5★ = 120`, `6★ = 720`, **`7★ = 5,040` copies**!
   - Under `S!`: five 5★ Legendary weapons for Floor 50 require **600 Legendaries** (~20,000 6-pedestal rerolls = **~19 hours of watching anvil animations** at base luck), and a single **7★ Gilded Anvil** Robux weapon would require **5,040 pulls (~226,000 Robux / ~\$2,800)** instead of 22 copies (~1,000 Robux).

5. **Gem Hyper-Abundance (`96–305 Pulls/Hour`) Breaks Summon Excitement, Menu Flow, and Return Hooks.**
   - Floor 1 pays **8,664 Gems/hr (`96 pulls/hr`)** because a Floor 1 Geode pays `94 Gems` on top of `45 kill Gems/min`.
   - Consequences for retention:
     - **Menu-churn loop:** Pulling ~100 heroes/hr against a `50`-slot hero cap (`125` max) forces players out of the Tower every 5–8 minutes to manually feed Commons in The Pit.
     - **Fodder eclipses combat XP 3:1:** One Call of the Rift pull averages **326 raw fodder XP** (`~179 XP` even at the `0.55` efficiency floor). At 100+ pulls/hr, synthesis feeds **18k–30k+ XP/hr** via tedious menu clicks while active combat is capped at **11,250 XP/hr** (`25 XP / 8 s`).
     - **Return hooks feel worthless:** Daily Calendar (`50–300 Gems` = **20 s to 2 min** of Floor 1 play), Playtime (`165 Gems` across 60 min), Weekly Chest (`500 Gems` = **3.5 min**), and Free Battle Pass (`880 Gems` across 28 days = **6 min**) lose all pull power.
     - **Streak punishment hurts Casuals:** `RewardsConfig.Daily` resets to Day 1 on a single missed UTC day, so a `5 days/week` Casual player **never reaches Day 7 (`300 Gems + 3 Stones`)**.

6. **Rift Attunement Actually Caps Heroes at `5.2x–14.9x` On-Curve Power in Studio, Not `1.25x`.**
   - `StatFormulas.luau:193` states the cap is `1.25x` an on-curve hero two floors ahead. However, live Studio evaluation of `StatFormulas.GetAttunementCap(f)` against `ExpectedSquadPower / SquadSize` shows the per-hero cap is **`14.86x` on Floor 10** (`1.0M` cap vs `67.3k` hero), **`11.30x` on Floor 15**, **`10.66x` on Floor 30**, and **`5.20x` on Floor 50** (`5.0T` single-hero cap vs `4.80T` for the **entire 5-hero squad**!), because `AttunementReferencePower` sums HP across all ~25+ floor mobs.

#### Confirmed and refined v1 findings, plus Studio compliance findings

7. **Battle Pass Finishes in 2–3.5 Hours Instead of 3–4 Weeks.**
   - Active play earns `235 Pass XP/min` (`30x5 + 3x20 + 1x25`), completing all `30,000 XP` in **2.1 hours** (`3.5 hours` at `η = 0.6`). Quests + claims alone yield `~1,545 XP/day` (~19.4 days), which is healthy — uncapped kill XP is the sole culprit.

8. **Combat XP Is Flat Across All 50 Floors and Misclassifies Camp Alphas.**
   - `CombatSimulation:1144` grants `25 XP` (`REGULAR`), `65 XP` (`ELITE`), or `150 XP` (`BOSS`) every 8 s per hero. Camp `ALPHA` mobs fall into the `else` branch and grant **25 XP**, and `TowerFloorConfig.XPReward` (`20 x 1.055^(f-1)`) is dead code. Reaching `7★ Lv 10` takes `664,744 XP` (`191,495 XP` for the 7th star alone = **17 hours of pure Regular combat** per squad cycle if fodder weren't spammed).

9. **Gold Inflates `474x` (`3.39k -> 1.61M/min`), Rendering Guard Post & Non-Endless Fortress Nodes Obsolete.**
   - Relic Gold jumps `1,340x` from Biome 1 Geode (`325 G`) to Biome 10 Geode (`435,500 G` x `3.45` floor mult).
   - Live Studio `FortressTreeConfig` fixed nodes total **`2,072,700 Gold`** across 8 branches (`Divine 515.5k`, `ForgePedestals 472.5k`, `Martial 302.2k`, `Commerce 266.5k`, `Storage 222.5k`, `Outskirts 170.5k`, `ForgeLuck 99.5k`, `Command 23.5k`) — **77 seconds of Floor 50 income**.
   - Even a maxed Lv.5 Guard Post with **five 7★ Lv.10 Mythical synergy workers** at Biome 10 produces **31,436 Gold/min** — **1.9% of active Floor 50 Gold/min**, killing the offline "welcome back" dopamine loop in mid/late game.

10. **Mythical Banner Disparity (`3x` Cost Gap & `3,428`-Pull P90 Tail).**
    - Monte Carlo (4,000 trials): **Han** (`Call of the Rift`, `90 Gems/pull` in 10x) averages **1,536 pulls (`138k Gems`)**, `P50 = 1,091`, **`P90 = 3,428 pulls (`308k Gems`)**. **Astrea** (`A Star's Arrival`, `180 Gems/pull` in 10x) averages **256 pulls (`46k Gems`)**, `P50 = 216`, **`P90 = 451 pulls (`81k Gems`)** because 50/50 guarantees Astrea after at most one off-banner Exalted+ pity.

11. **Monetization Friction, `PolicyService` Gap, & U.S. 18+ DevEx Rate (`\$0.0054`) Found in Studio.**
    - **Broken value anchors:** `Vault of Gems` (`199 R$` for `15,700 Gems`) = **78.9 Gems/R\$**, whereas `Star's Arrival 10-Pull` (`239 R$` for `1,800 Gems` value) = **7.5 Gems/R\$ (`10.5x` worse)**, `Premium Pass` (`399 R$`) holds only `3,520 Gems` (~`45 R$` at Vault rate) + `41 Stones` + potions, and `RestrictedGemsPerPull` = **~3 Gems/R\$ (`26x` worse)**.
    - **Paid purchase soft-cap failure (`ShopService:133`, `DataManager:RollSummons`):** If a buyer purchases a `449–499 R$` Gilded Anvil or Mirror 10-pack while near the `50`-item bag cap, `grant()` throws an assertion and `ProcessReceipt` returns `NotProcessedYet` — deducting the player's Robux while withholding their paid items until they manually clear backpack space!
    - **Missing GamePass prestige credit & entry points (`ShopService:65-83`, `script_grep`):** Developer Products credit `TotalRobuxDonated` / `DonatedLeaderboard` (`RobuxDonatedTotals_V1`), **but GamePasses (`ForgeAutoRoll`) do not**. Across the entire client UI, only `ShopPanel`, `BattlePassPanel`, and `ForgeRollHud` prompt purchases — Summoning Altar, Raid Lobby, Outskirts, and Boss Clear screens have zero contextual store links.
    - **Compliance gap (`PolicyService`):** `ArePaidRandomItemsRestricted` converts direct summon packs to Gems while `ShopConfig.Gems` remains purchasable and `DataManager:RequestSummon` has **zero `PolicyService` check** when spending Robux-bought Gems on random banners.
    - **Starter profile leftovers (`DataManager:490-507`):** `createDefaultPlayerProfile` still grants **9 starter weapons** (including a Tier-2 Uncommon `art_runic_longsword` and duplicate fodder test weapons).
    - **DevEx rate update (Roblox Creator Docs, effective June 8, 2026):** Eligible Earned Robux from verified U.S. 18+ players cashes out at **`\$0.0054`/Robux** (+42% over the `\$0.0038` standard rate) **only if** project Avatar Settings enforce **R15 Only** (no R6 spawning).

---

## Appendix B: Authoritative Live Code Sources

Read these directly. Where an older doc (`GAME_DESIGN.MD`, `economy_balancing_tables.md`, or earlier versions of this plan) disagrees with the code, **the code is what runs**.

| System | Live File | Actual Runtime Behavior |
| --- | --- | --- |
| Floor enemy stats & difficulty | `src/ReplicatedStorage/Shared/Config/StatBalance.luau:84-194` | Floors 1–9 use `legacyAnchors x towerCombatScale`; Floors 10–50 switch abruptly (`CurveStartFloor = 10`) to `ExpectedSquads x BiomeStep x TowerDifficulty` (`1.35x HP`, `1.20x->1.00x ATK`) |
| Kill rewards, relics, stones | `src/ReplicatedStorage/Shared/Config/TowerFloorConfig.luau:41, 195-305` | Kill Gold `x1.055^(f-1)`; Kill Gems `1/5/10/50 x (1 + 0.02(f-1))`; Relic Gold `+5%/floor`, Gems `+1%/floor`; first-clear & repeat Stone tables |
| First-clear, boss & run rules | `src/ServerScriptService/Combat/CombatSimulation.server.luau:3355-3510`; `src/ReplicatedStorage/Shared/Config/TowerHardcoreConfig.luau:6-18` | First clear pays `3x` Boss Gold, `+(10 + 2f)` Gems, `+300 x BiomeTier` Biome Boss Gems, guaranteed Relic & Stones; Climb Streak `+10%/floor` up to `+100%` relic value; Wipe loses `25%` unbanked Gold/Gems; `StarterGems = 900` |
| Relic payouts | `src/ReplicatedStorage/Shared/Config/RelicConfig.luau:171` | `BIOME_PAYOUTS`: Geode/Urn/Core/Heart Gold, Gems, and Stones across 10 biomes |
| Reference frontier income | `src/ReplicatedStorage/Shared/Util/FrontierIncome.luau:13-31` | 30 Regular kills + 3 Elite kills + 1 Regular relic banked per minute |
| Hero promotion, combat XP & fodder | `src/ReplicatedStorage/Shared/Config/PitBalanceConfig.luau:13-39`; `src/ReplicatedStorage/Shared/Util/StatFormulas.luau:33-57`; `src/ReplicatedStorage/Shared/Util/PitMath.luau:18-80` | XP curve `round(50 x E^1.45)`; Promotion `1.5x` combat/star, Gold `x1..x60` by rarity; Fodder `EffectiveStars = clamp(Stars + Rarity - 1, 1, 7)` -> `100 x 3^(E_s - 1) + 25 x E_lvl` (`1 Gold/XP`) |
| Combat XP grant | `src/ServerScriptService/Combat/CombatSimulation.server.luau:1138-1166` | Flat `25` (`REGULAR` and `ALPHA`!), `65` (`ELITE`), `150` (`BOSS`) per hero per 8 s cooldown; `TowerFloorConfig.XPReward` is unread |
| Hero banners, pity & 50/50 | `src/ReplicatedStorage/Shared/Config/HeroCatalog.luau:40-145`; `src/ServerScriptService/Core/DataManager.server.luau:1015-1068` | Call of the Rift (`100/900` Gems, pity 120, 1st 10-pull Superior+); A Star's Arrival (`200/1800` Gems, pity 100, 50/50 at hard pity); Gilded Mirror (Robux, tiers 7–11, 80-pull Spark) |
| **Open Forge pedestals** *(replaces old 5k-Gold gacha)* | `src/ReplicatedStorage/Shared/Config/ArtifactCatalog.luau:55-112, 212-221`; `src/ReplicatedStorage/Shared/Util/ForgeRollRules.luau:107-224`; `src/ServerScriptService/Core/ForgeRollService.luau:247-340` | **Rerolls cost 0 Gold** (animation cooldown `0.42s/slot + 0.30s` manual; `0.14s/slot + 0.28s` with `ForgeAutoRoll` GamePass). Buying a weapon off a pedestal costs Urn-scaled Gold (`625 G` Common .. `1.75M G` Mythical, `x1.30` Enhanced). Sell returns `100..40,000 G` |
| Weapon promotion & Reforge | `src/ReplicatedStorage/Shared/Config/StatBalance.luau:41-62`; `src/ReplicatedStorage/Shared/Util/WeaponPromotion.luau:6-9`; `src/ReplicatedStorage/Shared/Config/ReforgeConfig.luau:17-43` | Donors `1..6` for `1★->7★`, **requiring `donor.Rarity == target.Rarity` AND `donor.Star == target.Star`**; Reforge rolls `5,000 G x RarityGoldFactor x (1 + 0.5(S-1))`, Epic pity at 50 |
| Facilities, Guard Post & Fortress Tree | `src/ReplicatedStorage/Shared/Config/FacilityConfig.luau:37-160`; `src/ReplicatedStorage/Shared/Config/FortressTreeConfig.luau:43-204`; `src/ServerScriptService/Core/OfflineRewardService.luau:52-101` | 8 branches: Squad (`1->5` slots), Storage (`50->125` caps), Guard Post, Market, Training Grounds, God's Blessing (`+50%` summon luck cap), Forge Pedestals (`1->6`), and **uncapped `rl_endless` Forge Roll Luck** (`50k G x 1.22^rank`, `+5%/rank`) |
| Raids & Timed Tower Events | `src/ReplicatedStorage/Shared/Config/RaidConfig.luau:41-67`; `src/ReplicatedStorage/Shared/Config/TowerEventConfig.luau:42-140` | Raids every 30 min (`:00`/`:30` UTC, up to `2,000 Gems` + `25 Gold/Gem` + Urn/Heart); 5-min Tower Events every 16 min (`2x Gold`, `2x Relic drops`, `Relic Rain`, `1.5x Kill progress`) |
| Onboarding, Free Rewards, Pass, Potions & Shop | `GuideConfig.luau:31-75`; `RewardsConfig.luau:17-56`; `BattlePassConfig.luau:20-145`; `PotionConfig.luau:33-66`; `ShopConfig.luau:41-125`; `ShopService.server.luau:27-209`; `DonatedConfig.luau:9-10` | Chains `v3/v4/v5`; calendar, weekly chest, playtime tiers, friend boost, Group Chest; 30-level Pass; 5 potions; idempotent `ProcessReceipt` feeding `DonatedLeaderboard` (`RobuxDonatedTotals_V1`) + `ForgeAutoRoll` GamePass (`199 R$`) |
| Rift Attunement | `src/ReplicatedStorage/Shared/Util/StatFormulas.luau:191-235`; `src/ReplicatedStorage/Shared/Config/TowerFloorConfig.luau:179-190` | Caps tower hero power using `1.25 x AttunementReferencePower(floor + 2) / ExpectedSquadSize(floor)` |
| Squad commands (Recall, Overdrive) | `src/ServerScriptService/Combat/CombatSimulation.server.luau:134-140, 2000-2083` | `[E]` Recall: `6 s` cooldown, instantly places living heroes at the Master (no range check), `2 s` pacify, clears targets, no heal. `[Q]` Overdrive: `20 s` cooldown, `+40%` attack speed for `5 s` |
| Hero auto-evade and manoeuvres | `src/ServerScriptService/Combat/HeroCombatMovement.luau:84-127`; `CombatSimulation.server.luau:2509-2612` | Striker/Marksman/Scholar/Healer evade Special and Signature telegraphs (`0.4 s` reaction, `14/18/20/22 s` cooldowns); Vanguard and Berserker never evade; nobody dodges basics |
| Enemy kits | `src/ReplicatedStorage/Shared/Config/FirstBiomeCombat.luau:105-150`; `src/ServerScriptService/Combat/TowerEncounterRuntime.luau:205-255` | One generic kit per role for all 10 biomes. Boss: `ARC` 1.1/3/1.0, `SELF_DISC` 1.8/10/1.2, `TARGET_DISC` 2.2/14/1.4 (windup s / cooldown s / damage) |
| Enemy AI, hits and damage | `src/ServerScriptService/Combat/TowerEncounterRuntime.luau:30-36, 98-122, 1038-1190`; `src/ReplicatedStorage/Shared/Util/AttackTimeline.luau:44-81`; `CombatSimulation.server.luau:3339-3368` | Nearest-hero targeting; hits checked at impact against current positions; damage `ATK x multiplier` with no defence stat; the Master cannot be hit; Phase 2 is cosmetic (`:1050`) |
| Healing, sanctuary and wipes | `src/ReplicatedStorage/Shared/Config/TowerHardcoreConfig.luau`; `CombatSimulation.server.luau:3680-3685`; `src/ServerScriptService/Core/TowerRoomBuilder.luau:4553-4568` | Arrival sanctuary: untargetable, `10%` max HP per second; revive at `30%` on floor change; a wipe loses `25%` unbanked |
| Master movement and kiting | `src/StarterPlayerScripts/Input/MasterController.client.luau:26-60`; `CombatSimulation.server.luau:2754-2795`; `src/ReplicatedStorage/Shared/Config/FirstBiomeCombat.luau:30, 164-165` | Master walks `16`, sprints `48`; sprinting `14+` studs from the squad disengages it and it follows at ~`50`; bosses walk `7`, aggro `75`, leash `105`, and walk home without healing |
| Boss fight telemetry (v4.1) | `src/ServerScriptService/Combat/BossFightTracker.luau`; `TowerTelemetry.luau` (`BossFight`); hooks in `TowerEncounterRuntime.luau` (action start, hit, resolve, chase, reset) and `CombatSimulation.server.luau` (Recall, Overdrive, downs, wipe, mob death, sanctuary, 5 Hz sweep) | One ledger per Master per boss or Alpha fight. Ends as `clear` / `wipe` / `abandon`, logged as `tower_boss_fight*` events (Section 8) |
| Elite affixes and support mobs | `src/ReplicatedStorage/Shared/Util/AffixRules.luau:13-44`; `src/ReplicatedStorage/Shared/Util/SupportRules.luau:25-28` | Affix chance `10%` (Biome 1) to `23.5%` (Biome 10), 2 affixes from Biome 7; MEND/WARD/ROUSE supports from floor 3 |

---

## Appendix C: Live-Code Verification Script

Standard-library Python 3. Reproduces all baseline income, difficulty cliffs, weapon promotion factorials, XP/fodder ratios, and banner Monte Carlo numbers in Appendix A.

```python
import math, random
random.seed(11)

# RelicConfig BIOME_PAYOUTS: [(Geode gold, gems, stones), (Urn gold, gems, stones)] per biome 1..10
P = [[(325,94,0),(625,139,0)],[(1450,102,0),(1950,152,1)],[(3400,110,0),(4500,165,1)],[(9000,125,1),(11500,190,2)],
     [(22000,140,1),(27500,215,2)],[(32500,155,2),(39000,240,3)],[(65000,170,2),(78000,265,4)],[(130000,185,3),(152750,290,4)],
     [(240500,200,3),(279500,315,4)],[(435500,215,4),(507000,340,5)]]

def per_min(f):  # FrontierIncome: 30 Regular + 3 Elite kills + 1 banked Regular relic/min (100% eff)
    prog, (g, u) = (f - 1) / 49, P[(f - 1) // 5]
    uc = 0.12 + 0.13 * prog
    gold = 30 * round(80 * 1.055**(f - 1)) + 3 * round(210 * 1.055**(f - 1))
    gems = 30 * round(1 * (1 + .02 * (f - 1))) + 3 * round(5 * (1 + .02 * (f - 1)))
    gold += (g[0] * (1 - uc) + u[0] * uc) * (1 + .05 * (f - 1))
    gems += (g[1] * (1 - uc) + u[1] * uc) * (1 + .01 * (f - 1))
    stones = (g[2] * (1 - uc) + u[2] * uc) + 3 * (0.04 + 0.04 * prog)
    return round(gold), round(gems), round(stones, 2)

def xp_to(stars, level):  # StatFormulas: round(50 * E^1.45), E = (stars-1)*10 + level
    return sum(round(50 * E**1.45) for E in range(1, (stars - 1) * 10 + level))

# StatBalance: live tower difficulty & Floor 9 -> 10 stitch check
RP, RS, WS, BS = [0,20,60,180,540,1400,3500,7000], [0,.05,.075,.10,.13,.165,.20,.30], [0,1,1.6,2.5,4,6.5,10,16], [.85,.95,1.05,1.15,1.3]
sched = lambda iv: math.ceil(max(0.10, iv) / 0.10 - 1e-10) * 0.10
hrc = lambda t: (1.0 if t <= 3 else 0.5) * ((3 * 1.35)**(t - 1))
leg = [(f, sz * round(40 * (3**(hs-1))*(1.08**(hl-1))*(1.35**(hr-1)) * (1 + RP[wr]*WS[ws]/40)) / sched(.85/(1+RS[wr])),
        round(300 * (3**(hs-1))*(1.08**(hl-1))*(1.35**(hr-1)))) for f,sz,hs,hl,hr,wr,ws in [(1,2,2,5,2,1,1),(5,3,2,10,2,2,1),(10,4,3,10,3,3,1)]]
SQ = [(10,[(3,2,5),(3,2,1),(3,1,10),(2,1,10)],(3,1)),(15,[(4,2,5),(3,2,10),(3,2,5),(3,2,5),(3,1,10)],(4,1)),
      (20,[(4,3,1),(4,2,10),(3,3,1),(3,2,10),(3,2,10)],(4,2)),(25,[(5,2,5),(4,3,5),(4,3,1),(4,2,10),(3,3,5)],(5,1)),
      (30,[(5,3,10),(5,3,5),(5,3,5),(4,3,10),(4,4,1)],(5,2)),(35,[(6,3,10),(5,4,5),(5,4,5),(5,4,1),(5,3,10)],(5,3)),
      (40,[(6,4,10),(6,4,5),(5,5,5),(5,5,1),(5,4,10)],(6,2)),(45,[(7,6,1),(6,6,1),(6,5,10),(6,5,10),(6,5,10)],(6,4)),
      (50,[(7,7,10),(7,7,10),(6,7,10),(6,7,10),(6,7,10)],(6,5))]
anc = []
for fl, hs, (wr, ws) in SQ:
    p, iv, gs = RP[wr]*WS[ws], sched(.85/(1+RS[wr])), [hrc(r)*(1.5**(s-1))*(1.08**((s-1)*10+l-1)) for r,s,l in hs]
    anc.append((fl, sum(round(40*g*(1+p/40))/iv for g in gs), math.exp(sum(math.log(300*g) for g in gs)/len(gs)), min(300*g for g in gs)))
TCS = [(1,.225,.175),(2,.24,.26),(3,.27,.41),(4,.30,.52),(5,.32,.66),(10,.13,.46)]

def tower_enemy(fl, rm=(2, 0.04)):
    lst = leg if fl < 10 else anc
    a, b = max(v for v in lst if v[0] <= fl), min(v for v in lst if v[0] >= fl)
    t = 0 if a[0] == b[0] else (fl - a[0]) / (b[0] - a[0])
    dps, hp, st = a[1]*(b[1]/a[1])**t, a[2]*(b[2]/a[2])**t, BS[(fl-1)%5]
    hs, ak = 1.35, 1 + 0.2 * max(0.0, min(1.0, (50 - fl) / 10))
    if fl < 10:
        for i in range(1, len(TCS)):
            if fl <= TCS[i][0]:
                lo, hi = TCS[i-1], TCS[i]; u = (fl - lo[0]) / (hi[0] - lo[0])
                hs *= lo[1]*(hi[1]/lo[1])**u; ak *= lo[2]*(hi[2]/lo[2])**u; break
    return round(round(dps*rm[0]*st)*hs), max(1, round(round(hp*rm[1]*st)*ak))

def sim(rates, pity, limited, target_tier, trials=4000):  # DataManager pity + 50/50
    out, hi = [], rates[4:]; hs = sum(hi)
    for _ in range(trials):
        p = n = 0; g = False
        while True:
            n += 1; p += 1
            if p >= pity:
                if limited and g: t = 7
                else:
                    u = random.random() * hs; c = 0; t = 5
                    for i, x in enumerate(hi):
                        c += x
                        if u < c: t = 5 + i; break
            else:
                u = random.random(); c = 0; t = 1
                for i in range(6, 0, -1):
                    c += rates[i]
                    if u < c: t = i + 1; break
            if t >= 5:
                p = 0
                if limited: g = (t != 7)
            if t == target_tier: break
        out.append(n)
    out.sort()
    return round(sum(out)/len(out), 1), out[len(out)//2], out[int(.9*len(out))]

perm, lim = [.7514,.18,.047,.0165,.0033,.0015,.0003], [.6114,.24,.095,.038,.012,.003,.0006]
for f in [1, 10, 20, 30, 40, 50]: print("Floor", f, "income/min:", per_min(f))
print("F9->F10 Regular HP/ATK:", tower_enemy(9), "->", tower_enemy(10), f"(x{tower_enemy(10)[0]/tower_enemy(9)[0]:.2f} HP)")
print("F10 Boss ATK vs weakest hero HP:", tower_enemy(10, (25, 0.12))[1], "vs", round(anc[0][3]), f"({anc[0][3]/tower_enemy(10,(25,0.12))[1]:.2f} hits)")
print("F40->F45->F50 DPS jumps:", f"x{anc[7][1]/anc[6][1]:.2f}", f"x{anc[8][1]/anc[7][1]:.2f}")
print("XP 1*Lv1->7*Lv10:", xp_to(7, 10), "| Perm fodder EV/pull:", round(sum(p*(100*3**i+25) for i,p in enumerate(perm)), 1))
print("Weapon copies to 5*/7* (live factorial vs 1* donors):", (math.factorial(5), math.factorial(7)), "vs", (1+sum(range(1,5)), 1+sum(range(1,7))))
print("Han:", sim(perm, 120, False, 7), "| Astrea:", sim(lim, 100, True, 7))
```
