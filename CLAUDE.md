# Infinite Tower: Become a Master!

A Roblox squad-command action RPG with extraction and fortress progression, inspired by *Pick Me Up, Infinite Gacha*. The player is a **Master** who commands a squad of up to 5 gacha heroes. Squads climb a 50-floor Infinite Tower split into 10 biomes, with a Biome Boss every 5 floors. Between runs, the player develops a private Fortress Plot. Each server holds 6 players, one plot each, around the circular Cloister Commons hub in front of the tower (`HubLayout`).

`docs/GAME_DESIGN.MD` is the source of truth for design. Read the relevant section before changing a system, and update it in the same change when behaviour changes.

## Roblox skills

Also follow `AGENTS.md`. Before working on a topic, use the matching `roblox-*` skill, such as `roblox-luau`, `roblox-networking`, `roblox-security` or `roblox-data-stores`. For hero work use `hero-creation` (a whole hero: kit, look, grip, animations, VFX; `docs/hero-creation-pipeline.md`) or `hero-remodel` (look only; `docs/hero-art-pipeline.md`). For a biome's tower floors use `biome-floor-redesign` (plan, a guide image per floor, layout, terrain, kit, set pieces, Studio checks, one PR per floor).

## Layout (Rojo, `default.project.json`)

- `src/ReplicatedStorage/Shared/Config/`: authoritative data tables, including `HeroCatalog`, `ArtifactCatalog`, `ArchetypeCombatSkills`, `StatBalance`, `FacilityConfig`, `TowerFloorConfig` and `MobCatalog`.
- `src/ReplicatedStorage/Shared/Util/`: shared logic, including `StatFormulas`, `WeaponPromotion`, `TowerProtocol` and `AttackTimeline`.
- `src/ReplicatedStorage/Assets/`: procedural builders (`WeaponModelBuilder`, `TowerEnemyRigs`), and `ArtPackVisuals` (template attachment and a generic animator for non-hero rigs).
- `src/ReplicatedStorage/Assets/HeroRig/`: code-authored hero rigs. The pieces are `HeroRigSpec` (skeleton, sockets, axis convention), `HeroCostumes` (every hero's look as data), `HeroRegistry` (builds the templates), `HeroSockets` and `HeroLoadout` (weapons), and `HeroClips` and `HeroAnimator` (client animation). Contract and history: `docs/hero-rig-rebuild-plan.md`.
- `src/ServerScriptService/Core/`: `DataManager` (profiles, artifacts, equip/craft/summon remotes, save migration), plus tower floors, traversal, the Pit and offline rewards.
- `src/ServerScriptService/Combat/`: `CombatSimulation` (the 5 Hz server-authoritative sim) and `TowerEncounterRuntime`.
- `src/StarterPlayerScripts/`: `UI` (Forge, HUD, Squad, Facility and Tower controllers), `Rendering` (`EntityRenderer`, which interpolates at 60 FPS) and `Input`.
- `tests/`: `*.spec.luau` suites and the `studio-*` playtest scripts.

## Architecture rules

- The server is authoritative. Clients only render and send requests, and the server validates every remote argument.
- Networking uses binary buffers: 14-byte records in the Central Hub, and the room-local v2 protocol in the tower (46-byte header, 24 bytes per entity, at most 32 records per batch). See GDD §8.
- New config modules use `--!strict` Luau. Match the surrounding style: config files use tabs, and some util modules use dense one-line style.
- `DataManager.SyncProfile` runs lazy migrations on saved profiles. Any change to the save schema needs a migration there. Never assume old profiles match the new shape.

## Core design facts

- **Heroes** have combat stats plus a labor output used by facilities. Hero banners: *Call of the Rift* (permanent, 1★–7★) and *A Star's Arrival* (limited, 1★–7★). Call of the Rift costs 100 Gems for one pull or 900 for ten, and A Star's Arrival 200 or 1,800 (`Cost1X`/`Cost10X` on each banner). The level cap is 50.
- **Archetypes** set role, base stats, attack interval, range, labor and weapon type. Each hero has its own Basic/Special/Skill kit (`ArchetypeCombatSkills`, keyed by hero, falling back to archetype). Basic and Special attacks charge a 0–100 skill gauge.
- **Artifacts are weapons.** Each hero equips one, and each archetype allows exactly one weapon type:

  | Archetype | Weapon |
  | --- | --- |
  | Vanguard | `SWORD_SHIELD` |
  | Striker | `DAGGERS` |
  | Marksman | `BOW` |
  | Berserker | `AXE` (two-handed greataxe) |
  | Scholar (mage) | `STAFF` |
  | Healer | `TOME` |

  There are no rings and no separate shields.
- **Artifact rarity** is inherent (16 tiers, Common to Origin) and never upgrades. Star promotion (1★–7★, multipliers 1.0 to 16.0×) is the only stat-tier upgrade, and it consumes 1★ donors of the same rarity tier (any weapon type; 22 copies make a 7★) at the Forge Smelter (`ForgeWorkbenchController`), which also has Batch Auto-Promote. The Weapon Reforge at the Runesmith's Anvil in the hub adds one capped enchantment per weapon for Gems (GDD §7.6). Formula: `WeaponDamageMultiplier = 1 + Power/40`. Non-Robux weapons are rolled in 3D at the **Open Forge** (`ForgeRollService` / `ForgePedestalController`): striking or pressing F at the Anvil rerolls all unlocked pedestals (1–6 via `ForgePedestals` in the Fortress Tree) **for free** across the 84-weapon roster (7 launch tiers × 6 types × Standard/Enhanced) using uncapped **Roll Luck** (`ForgeLuck` branch + `RollLuck.luau`, separate from `GodsBlessing` hero summon luck), with an optional **Forge Auto-Roll** GamePass (`ShopConfig.Passes.ForgeAutoRoll`). Walking up to an occupied pedestal buys that 1★ weapon for Relic-floor scaled Gold (`ArtifactCatalog.GetPedestalCost`, `5,230` to `2.7M` Gold; no pity counters). Unwanted artifacts sell for Gold; heroes and artifacts start capped at 50 (expandable via `Storage`).
- **Fortress facilities:** support facilities are unlocked and levelled in the Fortress Tree (which also opens squad slots 2–5). There is no Infirmary; benched heroes recover stamina passively. The Guard Post makes AFK/offline Gold, the Market multiplies tower loot, and the Training Grounds multiply squad combat power.
- **Relics:** a Mana Geode is the 100-Gem baseline (Urn 300, Core 1,000, Heart 5,000), scaled by floor. Abyssal Cores drop only from Elites and Calamity Hearts only from Alphas and Biome Bosses (`TowerFloorConfig.RelicDrops`).
- **Free rewards (GDD §4.8):** daily 7-day calendar, weekly chest, playtime rewards (at most 7 tiers within 60 minutes, reset daily) and promo codes, all reset on UTC. Config is `RewardsConfig`, rules `RewardRules`, server `RewardsService`. Promo codes are server-only: built-ins in `ServerScriptService/Core/RewardCodes`, plus live codes from the Creator Hub `promoCodes` experience config (`ConfigService`, validated by `RewardCodeRules`). The friend boost gives +10% tower Gold per Roblox friend in the server, up to +30%.
- **Battle Pass and potions (GDD §4.9):** 28-day UTC seasons, 50 levels of 1,500 XP (kill and relic XP soft-capped daily; the hero rewards are at Lv.50), a free row and a Robux premium row (`ShopConfig.Pass`, granted only by `ShopService`). Potions (Gold, Gems, Luck, Hero XP, Pass XP) live in the Backpack and start timed boosts that count down only while the player is online. Config is `BattlePassConfig` and `PotionConfig`, rules `BattlePassRules` and `PotionRules`, server `BattlePassService` and `PotionService`.
- **Contested loot:** relics drop physically and stack in a **Relic Satchel** on the Master's back (1–6 via the Fortress Tree's **Satchel** branch, `RelicSatchel`), banking together in one trip with despawn paused while carried. Stealing a relic opens or updates a satchel-keyed 3-minute bounty (`Contests[SatchelUserId]`): any other Master who gets close and presses F starts a squad duel (carriers can also be challenged directly with symmetric stakes), and the winner takes the loser's highest-value relic plus one random other (`LootDuel.PickPrize`, `RelicService.GiveRelicsTo`). Defeated heroes enter `COMA`.

## Testing

```bash
pwsh tests/run.ps1
```

This compiles every `src` script with the official Luau CLI, then runs the spec suites (pit, forge, combat-skills, tower*). If the CLI is missing, add `-InstallLuau`. Visual and multiplayer behaviour needs a Studio playtest. The `tests/studio-*` scripts help, and Studio MCP can drive Studio when it is connected.

## Git

- Branch off `main` and merge through pull requests.
- Use conventional commits, such as `feat(scope): ...`, `fix(...)` and `docs: ...`.
