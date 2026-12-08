# Summon & Upgrade Ceremony Plan

Status: **implemented** on `feat/summon-ceremony` (2026-12-08), pending a Studio pass. Design is now in GDD §4.1.1 (ceremonies, Codex), §7.3 (star visuals) and §7.4.1 (Open Forge roll and reveal). Known gaps: the 3D quench at the Forge and the 7★ "hero catches the weapon" beat are 2D only; Batch Auto-Promote keeps its one-line result at every level; `SummonShowcaseTheme` plays only once its sound id is set in `SoundCatalog`; the glass sample is not replaced yet.

This plan reworks how hero summons, Pit rituals and weapon promotions are presented. It makes first discoveries feel big, makes repeats fast, and gives players who just want to grind a way to skip the ceremony without losing information.

## 1. Decisions

| # | Decision |
| --- | --- |
| D1 | First-discovery cinematics start at **Superior (rarity 4)**. "Stars" are never used to mean rarity: every hero is summoned at 1★. |
| D2 | Every label uses the real rarity names from `HeroCatalog.RarityNames`: Common, Uncommon, Rare, **Superior, Exalted, Legendary, Mythical**, Transcendent, Ascendant, Ethereal, Immortal. Pit star ranks get words of their own that never reuse a rarity name. |
| D3 | "First discovery" means the first time this Master has **ever** owned a template. It is recorded on the server in `profile.Codex`, not inferred from the current roster. Synthesis and auto-feed consume duplicates, so roster-based "NEW" can repeat. |
| D4 | A **Ceremony** setting per system (Summons, The Pit, The Forge) with three levels: **Full**, **New only** (default) and **Quick**. Reduce Motion stays a separate accessibility setting and no longer sets the pace. |
| D5 | Quick mode costs time, never information. Results, NEW badges, rarity glow and stat changes always show, and every skipped first-discovery cinematic can be replayed from the Hero Index. |
| D6 | The 3D camera is never taken during an active fight, bounty or duel. Those moments always use Quick behaviour. |

## 2. Current state (what this builds on)

- `UI/SummonReveal.luau`: the 2D Gilded Grimoire reveal. A 10x plays a teaser, then one tap-gated beat per card (about 2 s each). SKIP jumps straight to the results and also skips any walk-out still to come.
- `Rendering/SummonPortalCutscene.luau`: the 3D walk-out at the player's own `Building_Summoning` portal (0.65 s breach, 1.6 s walk, 2.3 s `SummonPose`). It plays for every Legendary or Mythical pull, duplicates included (`SummonCutsceneRules.ShouldPlayHeroWalkout`).
- `Rendering/PitRitualCutscene.luau`: 3D rituals for synthesis (every synthesis, about 4 s) and promotion.
- `UI/ForgeWorkbench/UpgradeResult.luau`: a 0.85 s 2D panel, the same for every weapon promotion. Weapon visuals depend on rarity only (`WeaponVfxConfig.RarityBands`). Stars never change how a weapon looks.
- NEW badges compare against the current roster (`FacilityController:ShowSummonResults`, `SummonCutsceneRules.CollectOwnedTemplates` + `StampNewMap` in `DataManager` and `ShopService`).
- `SettingsConfig` has `ReduceMotion` and `AlwaysSkillCutscenes` (skill cutscenes play once per hero per session). That is the fatigue model to copy.
- `NewsService` already posts a `BIG_PULL` headline for Legendary+ pulls, so server-wide news is out of scope here.
- Known label bugs: `SummonCutsceneRules` `TIER_LABELS` (4 `EPIC`, 5 `MASTERWORK`, 8 `MYTHICAL • MIRROR`, 10 `SOVEREIGN`, 11 `ETERNAL`). `PitRitualRules` star labels (`EXALTED 3★`, `LEGENDARY 6★`).

## 3. The arrival matrix (Summons)

`SummonCutsceneRules.ResolveArrival(hero, ctx) -> "FULL" | "GLIMPSE" | "POSE" | "CARD"` replaces `ShouldPlayHeroWalkout`.

| Pull | First discovery | Repeat |
| --- | --- | --- |
| Common–Rare | `CARD` (batched in a 10x) | `CARD` |
| Superior / Exalted | `GLIMPSE`: about 2.5 s, breach and pose, no walk | `CARD` (shiny) |
| Legendary / Mythical | `FULL`: the shot sequence in §6.2, about 7–8 s | `POSE`: about 2.5 s |
| Gilded Mirror / Star pack (Robux) | Unchanged pack rules | Unchanged |

The Ceremony level then maps the arrival:

| Level | `FULL` | `GLIMPSE` | `POSE` | `CARD` |
| --- | --- | --- | --- | --- |
| Full | FULL | GLIMPSE | POSE | CARD |
| New only | FULL | GLIMPSE | CARD | CARD |
| Quick | CARD + "Watch arrival" | CARD + "Watch arrival" | CARD | CARD |

A context override (D6) turns anything into `CARD` + "Watch arrival".

## 4. Delivery: five PRs, in order

Each PR is shippable alone and updates `docs/GAME_DESIGN.MD` in the same change.

### PR 1: Labels and the discovery Codex (P0)

**Labels**
- `SummonCutsceneRules.ResolveCutsceneTheme`: drop `TIER_LABELS` and use `HeroCatalog.RarityName(r)` upper-cased (mirror heroes keep their mirror eyebrow).
- `PitRitualRules.STAR_PALETTES` labels: Awakened 2★, Kindled 3★, Arcane 4★, Radiant 5★, Sovereign 6★, Celestial 7★ (no rarity names).
- Spec: every arrival or ritual label is either a `HeroCatalog.RarityNames` entry or a star-rank word, and no star-rank word is a rarity name.

**Codex (save schema v18)**
- New `Shared/Util/DiscoveryRules.luau` (`--!strict`, pure):
  - `EnsureCodex(profile)` repairs `profile.Codex = { Heroes = {[templateId]=true}, Artifacts = {...} }`.
  - `Seed(profile)` adds every template in `profile.Heroes` and `profile.Artifacts`.
  - `Record(profile, kind, items) -> { [uuid]: true }` marks the first item of each template not yet in the Codex, then records it.
- `ProfileMigrations.ToV18` seeds the Codex from the current roster. Bump `CurrentSchema`. `Run` also calls `EnsureCodex`, so a damaged value is repaired every load.
- `DataManager.SyncProfile` sweeps the roster into the Codex (a safety net for grants that don't go through `Record`: Battle Pass, wishlist claims, starters, `/summon`).
- Replace the six `CollectOwnedTemplates` + `StampNewMap` sites with `DiscoveryRules.Record`:
  - `DataManager` (around lines 1288, 1389, 2220, 2252)
  - `ShopService` (around lines 229, 254)
- `RequestSummonFunc` (Gem banners): call `Record` on `summonedList` right after `RollSummons`. Auto-feed has already removed fed heroes from the roster by then, but they are still in the list. Return `FirstDiscovery = { [uuid]: true }`.
- Client: `FacilityController` passes `response.FirstDiscovery` as `PrecomputedNew` and drops its `ownedTemplates` snapshot. The Hero Index "Collected X / Y" counts the Codex.
- Specs: `discovery-rules.spec.luau` covers seeding, two copies in one 10x (only the first is new), a template fed away and pulled again (not new), and repairing a damaged Codex.

### PR 2: Ceremony setting and Quick mode (P1)

- `SettingsConfig`: `CeremonySummons`, `CeremonyPit`, `CeremonyForge` (`"FULL" | "NEW" | "QUICK"`, default `"NEW"`), plus `CeremonyHintShown: boolean`. `Sanitize` fills missing fields, so no schema bump is needed.
- New `Shared/Util/CeremonyRules.luau` (pure):
  - `ResolveArrival` and the level table from §3.
  - `ResolvePit(level, kind, leveledUp)`: Full means always the ritual. New only means promotion always, and synthesis only on a level-up. Quick means the UI result only.
  - `ResolveForge(level, newStars)`: see PR 5.
  - `ContextForcesQuick(ctx)`: in a tower encounter, carrying a bounty, or in a duel.
- Settings UI (`UI/Settings/SettingsApp.luau`): a "Ceremonies" group with the three selectors.
- **Summon screen chip** (`FacilityController` banner cards): a "Ceremony: New only ▸" chip that cycles the summon level in place.
- **Skip-streak hint:** a client session counter. After 5 consecutive skips of the same system's cinematic, one toast offers to switch that system to Quick, then sets `CeremonyHintShown`.
- **Pit:** `SynthesisController` and `PromotionController` ask `CeremonyRules.ResolvePit` before calling `PitRitualCutscene`. The Quick path shows the existing 2D result.
- **Context:** `HubPresence.InTower()` plus the encounter, bounty and duel state the client already holds (confirm the source while implementing: `TowerController`, `DuelController`).
- Reduce Motion keeps its visual reductions but no longer decides whether a cinematic plays.

### PR 3: 10x pacing and skip-to-highlights (P1)

In `UI/SummonReveal.luau` and `SummonRevealFx.luau`:
- **Batched spread:** after the teaser, ten sealed cards fan out like pages torn from the Grimoire. All `Emphasis == 0` cards (Common–Rare) flip together in one wave of under a second. Superior+ cards stay sealed and glowing, then get their own beats in ascending rarity, best last. Their arrival comes from the matrix in §3.
- **Skip to highlights:** the first SKIP (or B or Backspace) fast-forwards to the next sealed card. It never passes a `FULL` or `GLIMPSE` first discovery unless the level is Quick. A second SKIP goes to the results. Today's `Skip()` jump becomes the second press.
- **Upgrade-only suspense:** the teaser's colour and line cap at Superior's. Legendary+ reveals itself through a late "crack" step in `RiftCharge` (the circle settles on purple, then breaks to gold). It never fakes out downward.
- **Quick level:** a single burst, then the results grid with the best card first. The SUMMON AGAIN buttons are live at once.
- Keep keyboard and gamepad parity (Space / Enter / A continue, B / Backspace skip).
- Specs: a pure `SummonPacing` helper (the order of sealed beats, and what each skip press jumps to) unit-tested in `summon-pacing.spec.luau`.

### PR 4: Arrival cinematics (P1)

In `Rendering/SummonPortalCutscene.luau`:
- `Play(hero, { Arrival = "FULL" | "GLIMPSE" | "POSE", ... })`. `GLIMPSE` and `POSE` reuse the current breach and pose phases with shorter timings in `SummonCutsceneRules`.
- **FULL shot list** (about 7–8 s; every shot is skippable with a tap):
  1. Over the Master's shoulder at the portal. Stop hiding the local character for `FULL`; place it on the runway's near end.
  2. A rim-lit silhouette in the portal, eyes only (a longer breach of about 1.4 s with a rising sound).
  3. A low tracking shot of the feet and weapon during the walk (the footstep ripples already exist).
  4. The signature `SummonPose` with the name card. A one-line epithet from the hero's seed appears on `PoseHit` (add `Epithet` to seeds that lack one).
  5. **The contract beat:** the hero turns to the Master and kneels or salutes (a new shared `Pledge` clip in `HeroClips`, with per-archetype variants).
- **Audio:** duck the hub music for the whole cinematic. Generalise `MusicController.PlayStinger` into `Duck(duration)` / `Unduck()`. Play `SummonShowcaseTheme` (already uploaded, currently unused) under `FULL`. Replace `MirrorShatterEmp` with a glass sample (no glass sound in the pack: needs an upload).
- **Loading:** build the hero rig during the 2D charge so the cut to 3D doesn't stutter.
- **Watch arrival:** the Hero Index detail view gets a button for any discovered Superior+ hero. It calls `SummonPortalCutscene.PreviewHero` with `FULL`. The Quick-mode results card links to the same thing.
- Studio check: every launch Superior+ hero (Aeli, Morrigan, Ignis, Diran, Archon, Valeria, Edis, Vane, Solaris, Rhyman, Han, Astrea, Liora, Halcyon) through `FULL`, `GLIMPSE` and `POSE`, on the plot and in the tower pocket stage, on desktop and in the mobile device simulator.

### PR 5: Weapon star visuals and scaled promotion (P1 for visuals, P2 for ceremony)

**Persistent star visuals** (the real payoff of weapon promotion):
- `WeaponVfxConfig.StarLayers[1..7]`:
  - 1★: nothing.
  - 2–3★: engraved neon rune lines.
  - 4–5★: a glowing edge or fuller inlay and a second trail layer.
  - 6★: orbiting motes.
  - 7★: "Awakened", an aura crown plus its own hit spark.
- `GetProfile` gains a star argument. The effect budget is the rarity band plus a capped star bonus (at most +1 band). Gildforged weapons (Band 6) gain only the rune and inlay layers.
- `CombatVfx/WeaponVfx.luau` and `EntityRenderer` pass the artifact's `Star`. Other Masters' weapons keep running one band lower (existing rule). Reduce Motion turns off the orbiting motes.
- The weapon preview in the Smelter, the Backpack and the Forge shows the layers too (`ArtifactPreview`).

**Scaled promotion ceremony** (`CeremonyRules.ResolveForge`):

| Step | Full / New only | Quick |
| --- | --- | --- |
| Any step | 2D hammer reveal: one strike per donor as the donors melt into the ingot (reuses `SummonReveal` `ForgeCharge` pieces) | Today's panel, instant |
| Reaching 4★ (first visible layer) | A short 3D quench at the Forge, the new layer igniting | 2D |
| Reaching 7★ | "Awakening": the equipped hero catches the weapon and strikes their Skill pose | 2D |
| Batch Auto-Promote | One ceremony for the final star, with a climbing star counter | One line |

## 5. Out of scope (follow-ups)

- Reforge: a Godly (0.2%) result moment at the Runesmith's Anvil.
- A sound identity per system (rift, arcane, fire, runes) replacing the shared samples.
- Lifetime milestones: squad slots 2–5 and biome-boss first clears.

## 6. Risks and checks

- **Save schema:** v18 must be idempotent and seed from the roster before any `Record` call. Profiles that fed away templates before v18 can't recover those discoveries (accepted).
- **Performance:** `FULL` cinematics are bounded (about a dozen per player across the Gem banners). Star layers add particles to every equipped weapon, so verify with the MicroProfiler on a 6-player server and on mobile.
- **Highlights:** Roblox limits simultaneous `Highlight`s. The walk-out silhouette is the only new one.
- **Paid random items:** Quick mode and replays don't change odds, costs or any server roll.
- **Tests:** `pwsh tests/run.ps1` (compile + specs) per PR. Summon, Pit and Forge flows need a Studio playtest per PR (Studio MCP when connected).
