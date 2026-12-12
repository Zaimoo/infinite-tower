# Hero Roster Expansion (Common – Superior)

> **Goal:** Expand both Gem banners (*Call of the Rift* and *A Star's Arrival*) to **4 Common, 2 Uncommon, 2 Rare, and 2 Superior** heroes each (**11 new heroes total**: 5 for *Call of the Rift*, 6 for *A Star's Arrival*), without disrupting gacha economy, tower progression, facility scaling, or high-rarity prestige.
>
> **Status:** built on `feat/hero-roster-expansion` (data, kits, VFX, sound, faces, hair, costumes, clips, tests), with faces and hair uploaded and wired. A live Play check of the attacks is still to do (§6). Review notes and the changes they led to are in §5.
>
> Grounded in `src/ReplicatedStorage/Shared/Config/HeroCatalog.luau`, `src/ReplicatedStorage/Shared/Config/ArchetypeCombatSkills.luau`, `src/ServerScriptService/Combat/HeroSkillEffects.luau`, `src/ReplicatedStorage/Shared/Config/StatBalance.luau`, and `docs/GAME_DESIGN.MD` (§4.1–§4.4).

---

## 1. Roster Gap & Target Matrix

*The Gilded Mirror* is Robux-only Tiers 7–11 and is untouched. Legendary (T5), Exalted (T6), and Mythical (T7) pools on both Gem banners are also untouched.

### Call of the Rift (Permanent Banner — `100 / 900 Gems`)

| Rarity (Tier Rate) | Existing | Added | Final Pool (4 / 2 / 2 / 2) | Per-Hero Rate |
| :--- | :--- | :---: | :--- | :---: |
| **Common** (`75.14%`) | Gide (Berserker), Shurn (Scholar) | **+2** | Gide, Shurn, **Bram** (Vanguard), **Kestrel** (Marksman) | `18.785%` |
| **Uncommon** (`18.00%`) | Aaron (Vanguard) | **+1** | Aaron, **Corvin** (Striker) | `9.000%` |
| **Rare** (`4.70%`) | Catio (Berserker) | **+1** | Catio, **Tamsin** (Healer) | `2.350%` |
| **Superior** (`1.65%`) | Aeli (Marksman) | **+1** | Aeli, **Orin** (Scholar) | `0.825%` |

### A Star's Arrival (Limited Banner — `200 / 1,800 Gems`)

| Rarity (Tier Rate) | Existing | Added | Final Pool (4 / 2 / 2 / 2) | Per-Hero Rate |
| :--- | :--- | :---: | :--- | :---: |
| **Common** (`61.14%`) | Jenna (Marksman) | **+3** | Jenna, **Pell** (Vanguard), **Mira** (Striker), **Wren** (Scholar) | `15.285%` |
| **Uncommon** (`24.00%`) | Velkist (Striker) | **+1** | Velkist, **Draxen** (Berserker) | `12.000%` |
| **Rare** (`9.50%`) | Eolka (Scholar) | **+1** | Eolka, **Lyra** (Marksman) | `4.750%` |
| **Superior** (`3.80%`) | Morrigan (Vanguard) | **+1** | Morrigan, **Celeste** (Healer) | `1.900%` |

### Archetype & Facility Coverage (Tiers 1–4 Combined: 20 Heroes)

| Archetype (Weapon) | Preferred Facility (`+25%`) | Call of the Rift (T1–T4) | A Star's Arrival (T1–T4) | Total |
| :--- | :--- | :--- | :--- | :---: |
| **Vanguard** (`SWORD_SHIELD`) | Guard Post | **Bram** (C), Aaron (U) | **Pell** (C), Morrigan (S) | 4 |
| **Marksman** (`BOW`) | Guard Post | **Kestrel** (C), Aeli (S) | Jenna (C), **Lyra** (R) | 4 |
| **Scholar** (`STAFF`) | Training Grounds | Shurn (C), **Orin** (S) | **Wren** (C), Eolka (R) | 4 |
| **Striker** (`DAGGERS`) | Training Grounds | **Corvin** (U) | **Mira** (C), Velkist (U) | 3 |
| **Berserker** (`AXE`) | Market | Gide (C), Catio (R) | **Draxen** (U) | 3 |
| **Healer** (`TOME`) | God's Blessing | **Tamsin** (R) | **Celeste** (S) | 2 |

---

## 2. Balance Safeguards (Why This Won't Disrupt Balance)

1. **Zero Gacha / Pity / Fodder Inflation:**
   - Both banners roll **rarity tier first** (`banner.Rates[tier]`), then pick uniformly from `HeroesPoolByStar[tier]`. Total Common, Uncommon, Rare, Superior, Legendary, Exalted, and Mythical rates, hard pity (`120` / `100`), soft pity, 10-pull Rare+ floor, and Auto-Feed fodder XP remain **100% unchanged**.
   - Promotion uses Lv.10 + Gold + Promotion Stones (no duplicate copies), and the Codex grants no stat/luck bonuses.
   - Synthesis `+5%` Archetype Affinity XP becomes **more balanced** across all 6 archetypes instead of skewing heavily toward Berserker/Scholar/Marksman.

2. **Strictly Inside Existing Stat & Power Bands:**
   - Every hero's `Base Power` (`10 * BaseATK / ScheduledInterval + BaseHP`, accounting for `0.10s` 10 Hz tick rounding) sits squarely inside existing peers of the same rarity and archetype:
     - **Common (T1):** `630–659` Base Power (existing peers: Jenna `635`, Gide `667`, Shurn `680`).
     - **Uncommon (T2):** `760–815` Base Power (existing peers: Aaron `810`, Velkist `850`).
     - **Rare (T3):** `733` DPS / `487` Healer Base Power (existing peers: Catio `680`, Eolka `750`).
     - **Superior (T4):** `730` DPS / `543` Healer Base Power (existing peers: Morrigan `650`, Aeli `745`).
   - Native 1★ stats obey `HeroRarityCombat(t)` (`1.0x` / `4.05x` / `16.40x` / `33.22x`) and `HeroRarityLabor(t)` (`1.0x` / `1.51x` / `2.29x` / `1.73x`) with no `ALL`-facility labor exceptions (reserved for Legendary Archon & Mythical Astrea).

3. **Zero Kit Power Creep (Archetype Budgets Preserved):**
   - **All 9 Common, Uncommon, and Rare heroes** inherit **100% pure archetype combat multipliers and effects** — matching Gide, Shurn, Jenna, Aaron, Velkist, Catio, Eolka, Aeli, and Morrigan. Zero passives, zero custom execute/pull/reflect mechanics (those remain exclusive to Exalted/Mythical/Mirror/Battle Pass heroes).
   - **The 2 Superiors** stay strictly within the archetype numerical budget and reuse **existing** `HeroSkillEffects` primitives with zero new server code:
     - **Orin (Scholar):** splits the standard `3.50x` Skill over `3` ticks (`0.20s` apart) for rolling-thunder identity (exact same total damage).
     - **Celeste (Healer):** uses existing `TWIN_MEND` (`2 x 4% = 8%` total heal across 2 wounded allies — identical total healing to base `ALLY_MINI_HEAL` `8%`, and strictly below Exalted Liora's `2 x 5% = 10%` + Waystones + passive).

4. **Controlled Early-Game Healer Access (Why Rare & Superior, Not Common):**
   - Currently, **zero Healers exist below Legendary (T5)**, locking early-to-mid players out of both squad sustain and God's Blessing's `+25%` labor synergy until hitting `0.33%–1.2%` odds or 100–120 pity.
   - Because Healer heals scale off **ally `% Max HP`** (`HeroSkillEffects.luau`), putting a Healer at **Common** would trivialize Biome 1 (Floors 1–5). Placing them at **Rare** (*Call of the Rift*, `2.35%/pull`) and **Superior** (*A Star's Arrival*, `1.90%/pull`) makes sustain realistically reachable by Biome 2 without breaking Floor 1–5 pacing.
   - Endgame cheese is impossible: at `1★`, Tamsin (`4,429 HP`) and Celeste (`8,968 HP`) have `1/8th`–`1/4th` the HP of Legendary Valeria/Diran (`35k–40k HP`) and `1/37th`–`1/18th` of Exalted Liora (`163k HP`), so deep-floor AoEs down them immediately unless replaced.

---

## 3. Call of the Rift — 5 New Hero Concepts

Theme: **Grounded frontier delvers, Cloister watchmen, and lower-tower faction survivors** (Solmere, Velmari Lampkeepers, Kairnfolk).

### 1. Bram — *The Gatehouse Levy* (`hero_bram`)
- **Banner / Rarity:** Call of the Rift · **Common (1)**
- **Archetype / Facility:** Vanguard (`SWORD_SHIELD`) · `FACILITY_GUARD_POST`
- **Body Type:** `Heavy` (male)
- **Epithet:** *"Holds the gate until someone better arrives."*
- **Stats (1★ Base → Native):** `HP 430 (430)` · `ATK 24 (24)` · `Interval 1.15s (sched 1.2s)` · `Range 6` · `Labor 14.0 (14.0)` · `Base Power 630`
- **Kit (Pure Vanguard budget):**
  - **Basic — Watchman's Cut (`1.00x`):** Steady overhead blade cut from behind the shield.
  - **Special — Gatebreaker Shove (`1.40x` + `CONE_STAGGER`, up to 2 others in `10` studs @ `0.50x`):** Steps into a braced shield slam that fans an iron-spark shockwave cone.
  - **Skill — Palisade Stand (`40% Max HP` barrier `6s`, `25`-stud taunt `4s`, `1.1s` cast):** Hammers sword against shield, rolling out an amber-iron taunt ring and encasing Bram in a warded bastion shell.
- **Look & Palette:** Slate-iron brigandine over muted moss tunic, worn leather pauldrons, brass buckles, short cropped brown hair, stubbled steady face. VFX: Warm torch-amber & slate steel (`#D49A4A` / `#8C96A0`).

### 2. Kestrel — *The Causeway Scout* (`hero_kestrel`)
- **Banner / Rarity:** Call of the Rift · **Common (1)**
- **Archetype / Facility:** Marksman (`BOW`) · `FACILITY_GUARD_POST`
- **Body Type:** `Slim` (female)
- **Epithet:** *"Counts the targets before she counts the arrows."*
- **Stats (1★ Base → Native):** `HP 210 (210)` · `ATK 35 (35)` · `Interval 0.80s (sched 0.8s)` · `Range 28` · `Labor 14.0 (14.0)` · `Base Power 648`
- **Kit (Pure Marksman budget):**
  - **Basic — Featherline Shot (`1.00x`):** Flat, crisp hunting arrow on a clean arc.
  - **Special — Split-Shaft Volley (`1.50x` + `PIERCING_LINE`, 1 extra mob in `32` studs @ `0.75x`):** Fires a 3-arrow fan whose center bodkin punches straight through its target with wind rings.
  - **Skill — Watchfire Rain (`2.80x` over `4` ticks `0.15s`, `16`-stud radius, `20%` DEF shred `5s`):** Looses a red-fletched flare overhead; four waves of fletched arrows rain onto the painted sigil.
- **Look & Palette:** Russet leather ranger vest, cream linen sleeves, olive half-cloak with a brass lookout whistle, hip quiver, high copper-brown ponytail, freckled hazel eyes. VFX: Copper-ember & pale gold (`#E07A48` / `#F0C878`).

### 3. Corvin — *The Alleyway Fixer* (`hero_corvin`)
- **Banner / Rarity:** Call of the Rift · **Uncommon (2)**
- **Archetype / Facility:** Striker (`DAGGERS`) · `FACILITY_TRAINING`
- **Body Type:** `Standard` (male)
- **Epithet:** *"Never pays full price, never fights face-on."*
- **Stats (1★ Base → Native):** `HP 290 (1,175)` · `ATK 42 (170)` · `Interval 0.78s (sched 0.8s)` · `Range 6` · `Labor 15.0 (22.7)` · `Base Power 815`
- **Kit (Pure Striker budget):**
  - **Basic — Gutter Flick (`1.00x`):** Quick horizontal low slash.
  - **Special — Cross-Street Feint (`1.60x` + `MULTI_CRIT` `25%` for `1.5x`, `2` ticks `0.08s`):** Scissor-cross strike landing in two rapid steel glints.
  - **Skill — Cobblestone Flurry (`3.20x` primary + `1.60x` splash in `12` studs, `1.0s` cast):** Low spinning blade flurry kicking up cold steel crescents and sparks across `12` studs.
- **Look & Palette:** Charcoal cropped vest over soot-black wraps, slate-teal scarf, buckled forearm bracers, tousled ash-brown bangs over one eye, sly half-grin. VFX: Cold steel-cyan & spark silver (`#62C4D8` / `#D8E4EC`).

### 4. Tamsin — *The Velmari Lamp-Sister* (`hero_tamsin`)
- **Banner / Rarity:** Call of the Rift · **Rare (3)**
- **Archetype / Facility:** Healer (`TOME`) · `FACILITY_GODS_BLESSING`
- **Body Type:** `Slim` (female)
- **Epithet:** *"Keeps a wick dry for the darkest floor."*
- **Stats (1★ Base → Native):** `HP 270 (4,429)` · `ATK 26 (426)` · `Interval 1.15s (sched 1.2s)` · `Range 24` · `Labor 18.0 (41.2)` · `Base Power 487`
- **Kit (Pure Healer budget):**
  - **Basic — Lampfire Bolt (`1.00x`):** Launches a buoyant seafoam-mint wick orb from her open tome.
  - **Special — Oil-Wick Balm (`1.20x` + `ALLY_MINI_HEAL` `8%` Max HP to lowest-HP ally):** Strikes the target with a bright phosphor spark while a lantern-green mote flies to heal the most wounded ally.
  - **Skill — Lampkeeper's Vigil (`35% Max HP` squad heal, `25`-stud aura, `1.2s` cast):** Unfurls a Velmari gill-wheel glyph across the squad, dropping calm seafoam light columns onto every living ally.
- **Look & Palette:** Pale sage & parchment hooded cloak with teal trim, leather apothecary satchel at the waist, soft silver-mint wavy bob, warm sea-green eyes. VFX: Seafoam phosphor & cream (`#5CE0B8` / `#F0E6B8`).

### 5. Orin — *The Kairnfolk Storm-Cantor* (`hero_orin`)
- **Banner / Rarity:** Call of the Rift · **Superior (4)**
- **Archetype / Facility:** Scholar (`STAFF`) · `FACILITY_TRAINING`
- **Body Type:** `Standard` (male)
- **Epithet:** *"Hears the thunder six floors before the cloud."*
- **Stats (1★ Base → Native):** `HP 230 (7,639)` · `ATK 50 (1,661)` · `Interval 1.00s (sched 1.0s)` · `Range 28` · `Labor 20.0 (34.6)` · `Base Power 730`
- **Kit (Scholar budget; budget-neutral 3-tick Skill):**
  - **Basic — Copper-Arc Spark (`1.00x`):** Crisp storm-blue bolt crackling with copper sparks.
  - **Special — Forked Cairn-Bolt (`1.40x` + `CHAIN_LIGHTNING`, chains to up to `2` mobs in `14` studs @ `0.70x`):** Snaps a jagged forked lightning bolt arcing between nearby enemies.
  - **Skill — Highland Tempest (`3.50x` primary + `2.10x` splash in `20` studs, **`3` ticks `0.20s` apart**, `1.25s` cast):** Raises a hammered-copper storm ring overhead, dropping three rolling thunderbolts across the `20`-stud zone.
- **Look & Palette:** Deep storm-slate highland coat, hammered copper shoulder guards, braided wool sash, swept-back storm-grey hair with copper beads, pale electric-blue eyes. VFX: Storm-blue & hammered copper (`#55A8FF` / `#D98A4E`).

---

## 4. A Star's Arrival — 6 New Hero Concepts

Theme: **Astral wanderers, Halcyr star-archivists, Runeguard squires, and twilight/celestial devotees** matching Astrea, Solaris, Eolka, Morrigan, Velkist, and Jenna.

### 6. Pell — *The Observatory Page* (`hero_pell`)
- **Banner / Rarity:** A Star's Arrival · **Common (1)**
- **Archetype / Facility:** Vanguard (`SWORD_SHIELD`) · `FACILITY_GUARD_POST`
- **Body Type:** `Heavy` (male)
- **Epithet:** *"Polishes his shield until the stars show in it."*
- **Stats (1★ Base → Native):** `HP 440 (440)` · `ATK 23 (23)` · `Interval 1.15s (sched 1.2s)` · `Range 6` · `Labor 14.0 (14.0)` · `Base Power 632`
- **Kit (Pure Vanguard budget):**
  - **Basic — Starplate Slash (`1.00x`):** Disciplined diagonal guard cut.
  - **Special — Astrolabe Bash (`1.40x` + `CONE_STAGGER`, up to 2 others in `10` studs @ `0.50x`):** Sweeps his brass-rimmed shield forward, bursting a silver-blue crescent cone.
  - **Skill — Halcyr Ward (`40% Max HP` barrier `6s`, `25`-stud taunt `4s`, `1.1s` cast):** Plants his feet to pulse an indigo-and-brass warding ring that draws enemies in and wraps him in a star-glass barrier.
- **Look & Palette:** Vellum-white surcoat over lapis-navy plate, brass belt and collar rings, neat dark-navy hair, resolute bright blue eyes. VFX: Lapis starlight & brass (`#6D94FF` / `#E6C26E`).

### 7. Mira — *The Comet-Step Runner* (`hero_mira`)
- **Banner / Rarity:** A Star's Arrival · **Common (1)**
- **Archetype / Facility:** Striker (`DAGGERS`) · `FACILITY_TRAINING`
- **Body Type:** `Slim` (female)
- **Epithet:** *"Arrives before the lantern light catches up."*
- **Stats (1★ Base → Native):** `HP 270 (270)` · `ATK 35 (35)` · `Interval 0.85s (sched 0.9s)` · `Range 6` · `Labor 13.0 (13.0)` · `Base Power 659`
- **Kit (Pure Striker budget):**
  - **Basic — Comet Nick (`1.00x`):** Darting twin-dagger slash trailing cyan star-motes.
  - **Special — Shooting-Star Cross (`1.60x` + `MULTI_CRIT` `25%` for `1.5x`):** Low-step X-slash that flares comet-rose on a critical hit.
  - **Skill — Meteor Dash (`3.20x` primary + `1.60x` splash in `12` studs, `1.0s` cast):** Zips around the target in a tight comet-tail ring of cyan and rose slashes.
- **Look & Palette:** Midnight-indigo hooded tunic with star-pink trim, wrapped fingerless gloves, silver waist sash, sleek lavender-black bob, sharp violet eyes. VFX: Star-cyan & comet-rose (`#64E0FF` / `#FF8AD4`).

### 8. Wren — *The Chart-Scribe Apprentice* (`hero_wren`)
- **Banner / Rarity:** A Star's Arrival · **Common (1)**
- **Archetype / Facility:** Scholar (`STAFF`) · `FACILITY_TRAINING`
- **Body Type:** `Standard` (male)
- **Epithet:** *"Misspelled one star and lit up the whole corridor."*
- **Stats (1★ Base → Native):** `HP 215 (215)` · `ATK 44 (44)` · `Interval 1.00s (sched 1.0s)` · `Range 26` · `Labor 18.0 (18.0)` · `Base Power 655`
- **Kit (Pure Scholar budget):**
  - **Basic — Star-Ink Dart (`1.00x`):** Flicks a glowing golden-blue star-glyph bolt from the staff.
  - **Special — Constellation Snap (`1.40x` + `CHAIN_LIGHTNING`, chains to up to `2` mobs in `14` studs @ `0.70x`):** Snaps crisp golden star-chart lines between nearby enemies.
  - **Skill — Fallen Almanac (`3.50x` primary + `2.10x` splash in `20` studs, `0.3s` travel, `1.2s` cast):** Opens a spinning brass star-chart overhead and drops a blazing cyan-gold star-shard meteor across `20` studs.
- **Look & Palette:** Oversized indigo scholar mantle with vellum cuffs, brass inkwell belt pouch, tousled sandy-blond hair, wide curious amber eyes. VFX: Celestial gold & astral blue (`#F5CE62` / `#5B88FF`).

### 9. Draxen — *The Meteorite Breaker* (`hero_draxen`)
- **Banner / Rarity:** A Star's Arrival · **Uncommon (2)**
- **Archetype / Facility:** Berserker (`AXE`) · `FACILITY_MARKET`
- **Body Type:** `Heavy` (male)
- **Epithet:** *"If it fell from the sky, he can split it in two."*
- **Stats (1★ Base → Native):** `HP 340 (1,377)` · `ATK 42 (170)` · `Interval 1.00s (sched 1.0s)` · `Range 6` · `Labor 20.0 (30.2)` · `Base Power 760`
- **Kit (Pure Berserker budget):**
  - **Basic — Sky-Iron Hew (`1.00x`):** Heavy sweeping greataxe chop showering molten brass sparks.
  - **Special — Crater Drop (`1.50x` + `SEISMIC_STAGGER`, all others in `8` studs @ `0.50x`):** Overhand slam ringing the floor with an `8`-stud glowing meteorite fracture.
  - **Skill — Starfall Rupture (`2.60x` primary + `1.30x` splash in `18` studs, `1.15s` cast):** Drives his axe down to erupt jagged star-obsidian and violet-gold crystal spikes across `18` studs.
- **Look & Palette:** Soot-black leather apron over burnt-umber tunic, brass-studded vambraces, crater-scarred dark-violet shoulder guard, spiky dark auburn hair, fierce amber eyes. VFX: Star-forge orange & meteorite violet (`#FF7A38` / `#B468FF`).

### 10. Lyra — *The Dusk-String Huntress* (`hero_lyra`)
- **Banner / Rarity:** A Star's Arrival · **Rare (3)**
- **Archetype / Facility:** Marksman (`BOW`) · `FACILITY_GUARD_POST`
- **Body Type:** `Slim` (female)
- **Epithet:** *"Looses on the beat between two stars."*
- **Stats (1★ Base → Native):** `HP 220 (3,609)` · `ATK 41 (673)` · `Interval 0.80s (sched 0.8s)` · `Range 30` · `Labor 16.0 (36.6)` · `Base Power 733`
- **Kit (Pure Marksman budget):**
  - **Basic — Dusk-Feather Arrow (`1.00x`):** Silvery-indigo arrow leaving a crisp crescent wake.
  - **Special — Moon-Pierce Volley (`1.50x` + `PIERCING_LINE`, 1 extra mob in `32` studs @ `0.75x`):** Three-arrow spread whose central silver shaft punches through to the foe behind.
  - **Skill — Lunar Hail (`2.80x` over `4` ticks `0.15s`, `16`-stud radius, `20%` DEF shred `5s`):** Fires a silver moon-flare that opens a crescent sigil overhead, dropping four crisp waves of starlight arrows.
- **Look & Palette:** Deep twilight-plum coat with silver crescent trim, midnight-blue trousers, feathered shoulder capelet, long moon-silver hair tied half-up, cool violet eyes. VFX: Moon-silver & twilight violet (`#C8D6FF` / `#926BFF`).

### 11. Celeste — *The Vespers Cantor* (`hero_celeste`)
- **Banner / Rarity:** A Star's Arrival · **Superior (4)**
- **Archetype / Facility:** Healer (`TOME`) · `FACILITY_GODS_BLESSING`
- **Body Type:** `Slim` (female)
- **Epithet:** *"Reads the quietest verse when the fight is loudest."*
- **Stats (1★ Base → Native):** `HP 270 (8,968)` · `ATK 30 (996)` · `Interval 1.10s (sched 1.1s)` · `Range 26` · `Labor 19.0 (32.8)` · `Base Power 543`
- **Kit (Healer budget; reuses existing `TWIN_MEND` at exact `8%` total heal):**
  - **Basic — Vesper Chime (`1.00x`):** Soft pearl-gold starlight orb launched from her gilt tome.
  - **Special — Twin Star-Hymn (`1.20x` + `TWIN_MEND`, heals `2` most wounded living allies for `4%` Max HP each = `8%` total):** Strikes the foe with a golden chime while two soft motes mend the two most wounded allies (strictly below Exalted Liora's `2 x 5% = 10%`).
  - **Skill — Starlight Sanctuary (`35% Max HP` squad heal, `25`-stud aura, `1.2s` cast):** Unfurls a silver-and-gold celestial choir ring underfoot, pouring starlight columns onto every living squad hero.
- **Look & Palette:** Pearl-white and pale-celadon choir vestments with gold astrolabe trim, sheer celestial stole, long champagne-blond hair with a slim gold circlet, serene sky-blue eyes. VFX: Pearl starlight & sky gold (`#FFF1C2` / `#9CD6FF`).

---

## 5. Review & Improvements

The draft held up: every number sits inside its archetype budget and rarity band. The review changed these things:

1. **Renames.** Tessa → **Kestrel**, Talia → **Mira**, Alden → **Pell**, Vela → **Lyra**. The drafted names read too close to heroes in the same picker (Tessa / Talia / Tamsin; Vela / Velkist / Valeria; Alden beside Aaron, Aeli, Archon and Astrea).
2. **Existing heroes' odds are diluted, not unchanged.** Tier rates are untouched, but a tier's rate is split evenly between its heroes, so each existing hero's own odds fall (Gide 37.6% → 18.8% a pull; Aeli 1.65% → 0.825%). This is intended. It also makes duplicates of a chosen hero slower, which the GDD now says.
3. **Superior labor is below Rare.** `HeroRarityLabor` is 1.73× at Superior and 2.29× at Rare (an existing quirk of the curve; Aeli and Morrigan share it). It is kept so the new heroes match their peers, and it is flagged here so a later labor pass covers all of them.
4. **NativeLabor** is set from the current formula (`BaseLabor × HeroRarityLabor`), not copied from older heroes, whose hand-set values have drifted.
5. **Tamsin is reachable.** The 10-pull Rare+ floor lands Rare often enough that a Healer arrives in the first few ten-pulls on *Call of the Rift*. That is the point of the slot, and it is the reason Healers stay out of Common.
6. **TWIN_MEND has no range.** Celeste's two motes find the two most wounded living allies anywhere in the squad, as Liora's do. The kit text says "the two most wounded allies", not "nearby".
7. **Every hero gets its own animation**, not only a Skill clip: an idle stance from their description, and Basic, Special and Skill clips (`HeroClips.Overrides`). Each keeps its weapon's Release beat, so server hit timing is unchanged. Orin's three strikes and Corvin's two cuts land on their server ticks.
8. **Two new VFX styles** where the shared ones could not draw the promise: `THUNDERHEAD` (Orin: a storm ring overhead and one bolt per tick) and `STARFALL` (Wren: a brass star-chart and a falling star-shard). The other nine reuse the shared styles with their own palettes and sizes, and every Skill radius equals its kit's (tested).
9. **Per-hero sound.** Recipes may set `Sound = { Cast, Impact, Charge, Extra }` per tier from `SoundCatalog` SFX cues (tested to exist and to be SFX, not ambience), so each hero's Skill sounds like its fiction (Bram's hammer on the shield, Orin's thunder, Draxen's crater).
10. **`DropWeight` is unused** by the summon code (tiers roll first, then a uniform pick). The new seeds set it for consistency only.

## 6. Build Status

| Piece | Where | State |
| :--- | :--- | :--- |
| Seeds, pools, epithets | `HeroCatalog` | Done |
| Kits | `ArchetypeCombatSkills` | Done (no new server code) |
| Skill VFX and sound | `SkillVfxCatalog`, `SkillVfx` | Done |
| Faces | `assets/faces/hero_<id>_face.png` (`make_roster_faces.py`) | Uploaded and wired (IDs in `hero-art-pipeline.md` §7) |
| Hair | `tools/make_<id>_hair_ugc.py` (headless Blender), `assets/hair/<id>_hair.fbx` + strand texture | Uploaded, checked by mirrored vertex, wired in `HeroCostumes.MESHES` |
| Costumes | `HeroCostumes` blocks 27–37 | Done; checked in Studio (front, back, idle and Skill poses) |
| Clips | `HeroClips.Overrides` | Done |
| Tests | `tests/roster-expansion.spec.luau`, count bumps in `hero-rig` / `combat-vfx` | Pass |

Still to do: a Play check of each hero's attacks and the `THUNDERHEAD` / `STARFALL` Skill effects in a live fight.
