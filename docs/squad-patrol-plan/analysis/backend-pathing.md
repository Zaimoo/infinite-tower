# Backend + pathing analysis: squad follow, pathing, Send Squad patrol, hybrid porter, passive loot

Analyst: backend/pathing. Read-only pass over `main`-era code on branch `feat/edis-attack-impact` (HEAD b557f30f, includes eb129e0d).
I didn't run Studio or the test suite, so every in-world claim below comes from reading code. The points I couldn't check are listed in §8.

Paths are relative to `C:\Projects\infinite-tower\`. `CombatSimulation` = `src/ServerScriptService/Combat/CombatSimulation.server.luau`, `Nav` = `src/ServerScriptService/Core/HeroNavigation.luau`, `SM` = `src/ServerScriptService/Combat/SquadMovement.luau`.

---

## 0. How follow works today

- **Positions are 100% server-side.** Every sim tick, `stepHeroSimulation` moves each hero's `simHero.Position`, which is its feet. The client only interpolates it (`EntityRenderer.client.luau:1295-1305`, model pivot at `:1338`). The client's only Y correction is `clampInterpolatedGroundY` (`EntityRenderer:111-133`). It can only raise Y (`math.max`), never lower it, and only while it interpolates between two snapshots with different Y. So any server Y offset shows up exactly as a floating hero. The client doesn't predict hero positions in the tower; `OutskirtsSquadBridge` only runs on floor 0.
- **Follow anchor.** `getMasterGroundPosition` (`CombatSimulation:507-515`) takes `HRP.Position - 3` and passes it to `Nav.Support` (`Nav:151-163`). If the ray straight down drops more than 3.5 studs (it always does mid-jump), Support casts 16 more rays in rings of 0.9 and 1.8 studs and keeps **the highest** hit. That hit can be a crate, a rock or an invisible curb or railing.
- **The trail.** `updateMasterMovementPolicy` (`CombatSimulation:2731-2760`) passes `Nav.Ground(hrp, nil, 3, 50)` into `SM.UpdateMaster` (`SM:322-490`). While `isPlayerJumping` is true (FloorMaterial is Air and Vy > 2.5, `CombatSimulation:576-583`), it records no sample and sets `GapPending`. The first grounded frame after the jump records wherever the Master landed, including the top of a prop.
- **Ground snapping.** `Nav.Ground` (`Nav:55-60`) is one raycast from feet + 2.2 down to feet - 3.5, with an **Exclude** filter: characters, visuals, relics and `NavIgnore`. It uses `RespectCanCollide=true`, so **every CanCollide prop counts as ground**. It returns nil if the *first* hit has `Normal.Y < 0.65`, with no retry. `walkSegment` (`Nav:81-107`) applies that check every 1.5 studs, plus four shoulder rays at ±1.2 studs and a body Blockcast.

---

## 1. Bug 1: the slot-1 hero jumps with the player, then floats or sticks

### H1a (high confidence): the server-side "jump imitation" writes the arc into the authoritative position, and some code paths never undo it

Code:
- Trigger, `CombatSimulation:3086-3095`. Whenever the Master's ascent is detected, *every* non-COMA hero (any state) gets `JumpStart = now + (slot-1)*0.05`, `JumpDuration=0.65`, `JumpHeight=4.8`, and `GroundBaseY = simHero.Position.Y`. **Slot 1 has zero stagger**, so it is always the first hero mid-arc.
- The arc is applied after movement in the FOLLOW branch (`:3263-3272`) and the MOVE_TO_TARGET branch (`:3346-3355`): `Position.Y = GroundBaseY + 4*h*p*(1-p)`.
- `Nav.Step` undoes it only when Step runs: `Nav:350` resets Y to `GroundBaseY` if `JumpStart` is set, and `Nav:504` stores the grounded Y.

Where the elevated Y survives:
1. **ATTACKING branch (`CombatSimulation:3356-3367`).** It calls `Nav.Pause` and attacks with no Step, no Y restore, and **never clears `JumpStart`**. A hero that reaches attack range mid-arc fights while hovering at up to 4.8 studs, for the whole fight. Ranged heroes (big `AttackRange`) and slot 1 hit this most.
2. **EVADE/HOLD branch (`:3289-3303`).** It *bakes* the hover in: `GroundBaseY = Position.Y` while Position is elevated, then sets `JumpStart = nil`.
3. **Re-trigger ratchet (`:3089-3093`).** On the Master's next jump, `GroundBaseY = simHero.Position.Y` copies an elevated Y as the "ground".
4. **Step can't fix a small hover.** If the hover is under 3.5 studs, `Nav:440` finds ground within `MAX_DROP`, so the FALLING branch doesn't fire. `walkSegment` only re-grounds Y on horizontal motion. With no flat distance left to the goal, `step < .01` gives `BlockReason "HEIGHT"` and a break (`Nav:470-471`; `walkSegment:83` returns `from` unchanged). A hero that hovers over its formation slot stays there. Recovery then reports REPATH and UNREACHABLE (`NavigationRecovery`), and follow mode ignores both.
5. **A stale `JumpStart` turns off the buried-in-terrain backstop** (`Nav:354` `if not hero.JumpStart`) and makes the next Step snap Y to a stale `GroundBaseY` (`Nav:350`).

The reliability plan already said not to do this: `docs/tower-movement-reliability-plan.md:84` reads "Keep visual jump offsets from corrupting ground-route progress."

### H1b (high): after a jump, the follow anchor and the trail land on surfaces heroes can't reach, and slot 1 is the slot that ends up "on top"

- While airborne, `getMasterGroundPosition` → `Support` picks the highest hit within 1.8 studs (`Nav:151-163`), and CanCollide props, curbs and railings qualify. On landing, the trail records the top of the prop (`SM:392-472`).
- `SM.ResolveSlotGoal` (`SM:181-218`) tries the candidate offsets in order and accepts the first one `PlaceOnGround` validates (`Nav:164-168`: ground within 2.2 up / 3.5 down of the anchor, plus `clearRoute`). Slot 1 has the **smallest** offsets: lateral -3.2, back 2.6, and the third candidate's lane is -1.1/2.1 (`SM:46-52`, `:193-200`). Its goal is the one most likely to stay *on the same raised surface* as the Master. If every candidate fails, it returns `anchor` itself (`SM:217`), which is the top of the prop.
- Heroes can't jump. Step-up is 2.2 studs (`Nav:14`) and PathfindingService is created with `AgentCanJump=false` (`Nav:191`). So the hero presses against the prop forever. Follow mode has no unstick: `CombatSimulation:3127` only resets the state to FOLLOW_MASTER. The "> 45 stud hard vertical recovery" described in `docs/TOWER_NAVIGATION.md:54` is **not implemented**; that line only drops the target.
- The trail cursor makes it worse: it only advances past a sample with `|dy| <= 3.5` (`SM:686, 703-705`), and shortcuts need `|dy| <= 4.5` (`SM:635`). A prop-top sample over 3.5 studs blocks the cursor until the gap fallback fires, and that needs the hero within 4.5 or 6.5 flat studs of the sample (`SM:738`), which a wide prop footprint can prevent.

### H1c (medium): `distToTerminal` is measured in 3D (`CombatSimulation:3234`)

A hovering hero is never "arrived", so Step runs every tick, makes no flat progress, and the Recovery monitor keeps cycling REPATH and path requests (`Nav:511`). That adds load to the shared PathfindingService queue (`Queue.new(12,512)`, `Nav:184`).

### Fix for bug 1 (do all of these)

1. **Delete the server jump imitation** (`CombatSimulation:3086-3095, 3263-3272, 3346-3355`, the `JumpStart` handling in `Nav:350/354`, and `GroundBaseY` writes that only exist for it). The server position stays feet on the ground at all times.
2. **Make the hop a client cosmetic.** In `EntityRenderer`, for heroes with `meta.OwnerUserId == LocalPlayer.UserId` (metadata already carries it, `EntityRenderer:515, 933`), listen to the local Humanoid's `StateChanged → Jumping` and add a visual Y offset with a per-slot stagger on top of `renderPos` (`:1338`). It needs no protocol change. If other players should see the hop too, use hero Flag bit 8. `TowerProtocol` has `MaxFlags = 63`, heroes only use bits 1, 2 and 4 (`TowerProtocol.luau:4-5`), and bit 8 is mob-only today, so no version bump is needed, only interpretation per entity type.
3. **Add a ground invariant.** At the end of `stepHeroSimulation`, for any hero not FALLING: if `Nav.Ground(pos, .2, 3.5)` hits and `pos.Y - hit.Y > 0.3`, snap to it. It costs one ray per hero per tick.
4. **Use a reachable follow anchor.** While the Master is airborne, or standing on a surface the heroes can't reach (`CanShortcut(lastWalkableSample, supported)` fails, or dy > 2.2 to the previous sample), anchor the formation on the **last walkable trail sample** instead of `Support`. In `ResolveSlotGoal`, reject placed candidates whose Y differs from the hero-reachable base by more than the step-up height.
5. **Add a follow-mode unstick watchdog** (shared with bug 2, below).

---

## 2. Bug 2: changes in height break pathing; heroes get stuck on bumps and props

Ranked:

**H2a (high): the hero solver accepts much less than the Master's Humanoid and PathfindingService do.**
- Every 1.5 studs of travel needs ground with `Normal.Y >= .65` (about 49°). The single ray **returns nil on a steep first hit**, with no next-hit or spherecast fallback (`Nav:58-59`).
- Each step also needs four shoulder rays at ±1.2 studs within 3.5 studs (`Nav:94-97`) and a body Blockcast (`Nav:101-102`).
- The Master's Humanoid walks steep terrain, auto-steps and jumps. Bumpy voxel terrain on `DirectTerrain` floors (Verdant 1–5, the floors testers start on, `docs/TOWER_NAVIGATION.md:29`) and hull-collision rock meshes produce steep normals one stud apart.
- PathfindingService (`AgentRadius 2, AgentCanJump=false`) returns paths that `walkSegment` then refuses. The result is a loop of BLOCKED, then `requestPath`, then REPATH every second, then UNREACHABLE at 3 seconds (`NavigationRecovery.luau`), and follow mode never acts on UNREACHABLE.

**H2b (high): every CanCollide prop counts as ground.**
- The Exclude filter in `Nav:30-31,50` excludes nothing but actors, visuals and NavIgnore.
- Heroes step up onto props of 2.2 studs or less, and slot goals, trail samples and `Support` all resolve onto prop tops. Getting back off fails whenever a shoulder ray lands on a steep face or a gap.

**H2c (high): nothing un-sticks a follow hero.** Only an Emergency Recall `[E]` helps (`docs/TOWER_NAVIGATION.md:54`). The combat path has alternate-position and rejection logic (`SM:1432`), but the follow path doesn't.

**H2d (medium): `Graph.Locate` uses very tight height tolerances** (`TowerNavigationGraph.luau:118-162`):
- A flat terrace needs `|dy| < .25`.
- A connector needs `|dy| <= 2`.
- A landing needs `|dy| < .25`.
- On uneven terrain the location key flips between nodes. `Nav.Step` resets the path every time the key changes (`Nav:409-417`, `resetPath` cancels the queued path job). Heroes also get routed back to porches and platform centres, and the ramp-commit logic (`isMidRamp`, `Nav:371`) doesn't engage when terrain is more than 2 studs off the layout Y.

**H2e (medium): a ray that starts inside geometry misses it.** A bump over 2.2 studs makes the ground ray start inside it, so it reports the ground beyond, and the step ends as a BODY block (this is documented). Heroes can never climb what the Master walks over.

**H2f (low to medium): the height limits don't agree with each other.** Cursor advance allows 3.5 studs (`SM:686,703`), shortcuts 4.5 (`SM:635`, `Nav:115`), and `LEASH_VERTICAL_TELEPORT_DISTANCE = 45` (`CombatSimulation:180`) only drops the target.

### Fix for bug 2 (in order of value)

1. **Whitelist what counts as ground.** During the room build, tag walkable geometry (terraces, decks, ramps, stairs, landings, bridge decks, hidden walking proxies) with CollectionService `NavWalkable`. `Nav.Ground` and `Support` then raycast with an **Include** filter of `{workspace.Terrain, NavWalkable parts}`. Props stay obstacles for the body Blockcast only. Floors that already use Include rays (`TowerFloorService.commit`, `TowerEncounterRuntime.findGrounded`) show the pattern. `TowerRoomBuilder` and `TowerSetPieces` need an audit so walkable set pieces get tagged.
2. **Use a more forgiving ground probe.** Do a `Spherecast` (radius about 0.7) from feet + step-up, accept `Normal.Y >= 0.5` on Terrain hits, and on a steep first hit continue the cast below it once. Shoulder test: 3 of 4 supported is enough. Allow a step-up of 3.0 on Terrain only, keeping stair rise at 1 stud.
3. **Add a stuck watchdog with an unstick ladder** (follow and assigned):
   - Trigger: `NoProgressSeconds >= 3` and `RouteLag > 6`, or Status UNREACHABLE.
   - Steps: (a) clear nav and use the existing lateral escape; (b) `PlaceNear` on the **last walkable trail sample behind the Master** (follow mode) or on the next authored route waypoint (patrol mode), with a blink VFX.
   - Limit: once per 6 s per hero. Never during an active telegraph on that hero or in a boss/Alpha fight within 2 s of a wind-up, so it can't act as a free dodge. Log it through `TowerTelemetry`.
   - Also implement the documented hard vertical recovery when the vertical gap exceeds 45.
4. **Locate tolerance.** On `DirectTerrain` floors, widen the flat-node height tolerance (≤ 2.5) and the connector tolerance (≤ 3.5), and add RouteKey hysteresis: don't reset the path when the key flips between adjacent nodes while the goal is unchanged.
5. **Stop following unreachable trail samples.** Mark a trail sample `WalkableFromPrev=false` whenever it is more than 2.2 studs above the previous one, even without `GapPending`, so heroes use the graph fallback and never chase a prop top.

---

## 3. Why camp finding still fails after eb129e0d

eb129e0d only changes *objective choice* (`SM:882-1256`). Movement is still per-hero, goal-directed navigation to a mob or regroup slot, and the spec test (`tests/squad-movement.spec.luau:502`) is pure ordering with no navigation. So a passing spec doesn't mean the behaviour works in the world. Likely causes, most likely first:

1. **It inherits all of bug 2.** The squad walks to `RegroupAnchor` slots (`SM:1286-1342`) or mob positions through `Nav.Step`. On terrain floors and around props, heroes stall and split up. Tour stop points are layout camp centres at the *layout* Y (`SM:900`). `PlaceOnGround(point, 0)` (`SM:1235-1237`) falls back to the raw point when its 2.2/3.5 window misses the real surface, which happens on `DirectTerrain` floors where the voxel surface is offset from the layout Y.
2. **Committing to a camp pins the squad on one unreachable member.**
   - Step 3 (`SM:1141-1148`) retains the camp while *any* member is "usable".
   - `usableObjective` (`SM:992-1026`) only drops a mob once **every** hero has rejected it, each for 5 s (`SM:1013-1024`, `HandleCombatMoveOutcome`).
   - So one mob in a terrain pocket, on a prop or on a ledge, or one leashing away, holds the whole squad at that camp in a 5 s reject-and-retry loop.
3. **The tour index jumps backwards.**
   - Line `SM:1199-1203` sets `patrol.Index` to the camp of *whatever* mob was chosen, including step 4's "adopt a squadmate's target" (`SM:1151-1163`).
   - A respawned mob from camp A that chases the squad toward B pulls the tour back to A, so the squad ping-pongs between the two nearest camps. That looks exactly like "not patrolling".
4. **The squad ignores mobs that attack it while it moves.** With a committed camp, `HeroTargeting.Select` drops any current target from another camp (`HeroTargeting.luau:219-221`) and won't acquire new ones (`:283`). Heroes walk on while patrols and passing camps hit them, wipe, respawn at the Basin after 5 s (`CombatSimulation:3027-3035`), and the cycle repeats.
5. **Nearest-neighbour by flat distance** (`SM:893-922`) ignores height and connectivity. On authored floors, a camp that is close in plan view can be far by graph (floor 2's broken viaduct, floor 6 with no path across the glowpool), so the order looks random and includes long detours.
6. **The visible tour walk almost never runs.** The "walk the tour" branch (`SM:1227-1241`) only runs when *nothing* on the floor is alive. With camps respawning 10 s after clearing, plus patrols, that is rare. Testers don't see a deliberate "Camp A → Camp B" route, only target-hopping.
7. **The reference position goes stale when everyone is stuck.** `refPos` (`SM:1033-1070`) leaves out heroes with `NoProgressSeconds >= 1` or REPATH/UNREACHABLE status. When the whole squad is stuck, it falls back to the stale `LastEngagementPlatformPosition`, so arrival is never detected.

For verification, `tests/studio-tower-assigned-baseline.luau` and `studio-tower-isolated-assigned.luau` already exist. Extend them to log, over 5 minutes on floors 1, 2, 6 and 9: the sequence of camps visited, time spent per camp, the NavigationStatus histogram per hero, the count of rejections, and the number of watchdog unsticks.

---

## 4. Design: explicit per-floor squad tour and the full loop

### 4.1 Data shape (TowerLayout)

```lua
-- AUTHORED[n].SquadTour = { "BASIN_WEST", "WEST_GALLERY", "UPPER_WEST", "UPPER_EAST", "EAST_GALLERY", "CENTRAL_CROSSING", "BASIN_EAST" }
-- Camp ids in visiting order (never APEX_SANCTUM). Optional per-leg via platforms like the existing
-- AUTHORED Patrols ({ platformIds }) when the graph route between two camps is not the one wanted:
-- AUTHORED[n].SquadTourVia = { ["WEST_GALLERY>UPPER_WEST"] = { "WestGallery", "Bend_WestGallery_WestBastion", "WestBastion" } }

export type TourStop = { CampId: string, Platform: string, X: number, Y: number, Z: number, Radius: number }
export type SquadTour = {
    Stops: { TourStop },
    Legs: { { {X: number, Y: number, Z: number} } },   -- Legs[i] = waypoints from Stops[i] to Stops[i % #Stops + 1] (loop closes)
    ApexLegs: { { {X: number, Y: number, Z: number} } }, -- ApexLegs[i] = Stops[i] -> Apex summon spot
    Apex: {X: number, Y: number, Z: number},
}
function Layout.SquadTour(index: number, floorId: number?): SquadTour
```

- **Waypoints.** Build them exactly the way `Layout.PatrolRoutes` already does (`TowerLayout.luau:5291-5399`, the `pathBetween` connector A/B points plus platform centres), or from `TowerNavigationGraph.Route` between the camp centres, which includes porches. Each waypoint is then a connector endpoint or platform centre that the room builder guarantees is walkable.
- **Generated fallback for floors without `SquadTour`.** Order the camps with a nearest-neighbour or 2-opt pass on **graph route cost** (`Graph.Route` / `Remaining`), not flat distance. Start from the camp nearest the Basin arrival and close the loop. It is deterministic per floor.
- **Spec** (extend `tests/tower-layout-variants.spec.luau`). On all 50 floors: every non-Apex camp appears exactly once; authored ids are valid; every leg's consecutive waypoints sit on one platform or one connector (reuse `Graph.Locate`); every `ApexLeg` reaches the Apex.

### 4.2 Movement model (the key change)

Treat the tour as a **virtual Master**. A server-side anchor walks `Legs[i]` at hero base speed, using a `PatrolPath`-style walker (`src/ReplicatedStorage/Shared/Util/PatrolPath.luau`, adapted to one-way plus looping). Each tick, feed that anchor to `SquadMovement.UpdateMaster(..., Assigned=false-style trail)` and move heroes with the existing `PlanActiveFollow` trail and formation code, which is the most tested mover we have.

The anchor waits (doesn't advance) while the squad's median `RouteLag` is above 12, so the squad stays together. If a hero falls 40 or more route-studs behind, the watchdog places it on the anchor's trail. Authored waypoints remove almost all goal-directed pathfinding between camps.

### 4.3 State machine (new pure module `Combat/SquadPatrol.luau`, `--!strict`, CLI-testable)

```
TOUR(leg i)        anchor walks Legs[i]; arrive Stops[i+1] (within Radius) -> ENGAGE(camp) if alive members else TOUR(i+1)
ENGAGE(camp)       targets restricted to camp members (existing assist list); exit when none alive,
                   or 30 s with no damage dealt -> mark camp skipped this lap -> TOUR(next)
INTERRUPT          any mob whose action/aggro targets a squad hero, within 40 studs of the anchor:
                   fight it, then resume the same leg/waypoint (fixes §3.4)
LOOP               after the last stop -> Lap += 1, TOUR(1)
TO_BOSS            when squadProgress.CurrentKills >= Required and not BossDefeated and now >= NextBossTryAt:
                   walk ApexLegs[current stop]; on arrival -> summonFloorBoss(owner, squadProgress) -> BOSS
BOSS               focus the boss (FocusedTargetNetId semantics); ignore camps
  boss dies   -> CLEAR -> RERUN
  wipe/reset  -> BossAttempts += 1; NextBossTryAt = now + 30 s * attempts; TOUR (nearest stop)
  3 failures  -> HOLD_BOSS: farm camps only, footer "Boss too strong · visit to fight" (until recall/reassign)
RERUN              server equivalent of the Rerun portal minus travel (CombatSimulation:3564-3587):
                   squadProgress = TowerProgress.CreateProgress(floor); clear this owner's ledger.Surge entries;
                   reviveDownedOnTransition(owner); DO NOT rebuild the room / bump RoomGeneration;
                   DO NOT teleport: start TOUR from the stop nearest the Apex (or walk ApexLeg back).
```

**What "floor rerun" means on the server.** Only the owner's personal floor state is reset: the kill counter, the boss flags and their own surge pack. Camps are shared with every Master on that floor and keep their own 10 s wave cycle (`TowerEncounterRuntime:820-960`). Don't call `ResetCamps`; that is for timed events and would hit other players. Don't call `EnsureRoom`. The squad stays where it is.

### 4.4 Master present vs. absent

| | Master on the squad's floor (hybrid, the "porter") | Master absent (unattended) |
| --- | --- | --- |
| Tour / boss / rerun loop | runs as above | runs as above |
| Relics | drop, as today (`masterHere`, `CombatSimulation:3797, 3823`). The Master carries them in the satchel and banks at the Sanctuary. Contested-loot duels are unchanged. | none (unchanged) |
| Kill progress | the Master's own `ActivePlayerProgress` (as today) | a separate `SquadProgress[player]` keyed by the squad's floor |
| Focus `[click]` / Recall `[E]` | work as today (`FocusTarget` is allowed when the Master's floor equals the squad's floor, `CombatSimulation:2242`); the patrol resumes after the 2 s pacify | n/a |
| Boss rewards | today's loop (`:3856-3953`) | new unattended branch, §5.2 |
| Passive loot buff | **off** (relics replace it) | **on** |

- The state machine shouldn't care whether the Master is present. Presence only switches relic drops, the progress store and the reward branch.
- Optional: a "squad follows me" toggle for hybrid, if designers want the old follow behaviour back.
- **Hybrid risk:** relics despawn after 90 to 180 s (`RelicConfig.luau:58-101`). With the squad roaming the whole floor, the porter may lose Geodes before reaching them. Consider a ×1.5 to ×2 despawn time for relics dropped by an assigned squad while its Master is on the floor, and a world marker (UI team).

---

## 5. Rules for unattended clears

### 5.1 Recommendation

Unattended squads may **summon, kill and rerun bosses only on floors the Master has already cleared, and never unlock floors**.

This is already true by construction: `ASSIGN` is limited to `HighestClearedFloor` (`TowerRequestPolicy.luau:7`, enforced at `TowerFloorService.luau:516`), so an assigned squad always sits on a cleared floor. Keep a defensive assert in the unattended boss branch: `mob.FloorId <= profile.HighestClearedFloor`, else no payout and log. Never touch `HighestClearedFloor`, `MaxFloorReached`, first-clear Gems or stones, `ReportProgress("FloorCleared")`, `RecordBiomeBossClear`, `TowerRuns.RecordFloorClear` or the news posts.

Hybrid keeps today's rule that a Master standing on the floor can clear it. That can't unlock anything new either, because the squad's floor is already cleared. So the "AFK in the Sanctuary while the squad climbs" exploit can't happen.

### 5.2 Code that must change

- **Kill progress** (`CombatSimulation:3828-3852`) is gated `if masterHere`. Add an `else` branch that records into `SquadProgress[killer]` (same `TowerProgress.RecordKill`). No surge packs for unattended squads; `CheckSurge` only fires inside `masterHere`.
- **Boss payout loop** (`:3856-3858`) only iterates Masters with `s.FloorId == mob.FloorId`. Add owners with `s.SquadAssignment == mob.FloorId and s.FloorId ~= mob.FloorId` and squad damage ≥ 3% (`DamageLedger[userId]`, which already includes squad damage). Pay a **repeat-kill Gold share only**:
  - Gold: `bossGold × UnattendedBossGoldShare`.
  - Gems: none. Re-read GDD line "a cleared floor is a farm, not a gem fountain": live repeat kills pay 50 or 10 Gems scaled by floor (`TowerFloorConfig.luau:326`).
  - Relic: none.
  - Promotion stones: off, or a reduced chance (design call).
  - Battle Pass XP: none, or counted under the existing daily soft cap.
- **`resetPlayerTowerEncounter`** (`:3446-3467`) runs when the Master leaves (via `ExitToOverworld`, `TowerFloorService.luau:654`):
  - It clears `ActivePlayerProgress` and calls `ClearFloorBoss` when no *other Master* stands there. That would despawn a boss the unattended squad is fighting.
  - Count assigned squads on the floor in `others`, and don't touch `SquadProgress`.
  - It currently resets based on `progress.FloorId or state.FloorId`, which in hybrid mode equals the squad floor. Leaving hybrid must hand the progress over to `SquadProgress` instead of dropping it.
- **`summonFloorBoss`** (`:3425-3444`) toasts the owner wherever they are. For unattended squads, send a squad-scoped message (UI) instead of "Defeat it to open Floor N". `FloorProgressRemote` today assumes the Master's own floor, so give squad progress its own payload or field.
- **Travel seal.** `isBossLocked(player, floorId)` (`:4222-4228`) is called with the *Master's* floor, so an unattended boss fight doesn't seal the Master's travel (good). Recommend that "Recall Squad" stays allowed mid unattended boss fight; `CombatResets` heals the boss.
- **GDD.** `docs/GAME_DESIGN.MD` §2.3 (line 127), §2.5 item 7 (line 155) and §4.5 (line 868), plus `docs/TOWER_NAVIGATION.md` §5, must be rewritten in the same PR.

---

## 6. Passive loot buff (unattended only)

**Where:** the non-boss `Reward` branch, `CombatSimulation:3794-3826`, when `not masterHere`, right after `killGold` is computed at `:3805`.

**Shape (recommended): pay a share of the relic value the squad gives up, as Gold.** This keeps passive below active by construction.

```lua
-- TowerFloorConfig (pure, specced):
function Config.RelicGoldEV(floorId, role): number
    -- reward.RelicChance * Σ_tier P(tier) * biomeTier.Payout.Gold * RelicFloorMultipliers(floorId).gold
-- EconomyTuning.Keys:
UnattendedRelicShare   = { Default = 0,   Min = 0, Max = 0.9, Step = <new>, Scope = "Player", Note = "Share of forgone relic Gold EV paid on unattended kills; 0 = live" }
UnattendedBossGoldShare= { Default = 0,   Min = 0, Max = 0.8, Step = <new>, Scope = "Player", Note = "Repeat boss Gold share for unattended clears; 0 = no unattended boss clears pay" }
-- CombatSimulation Reward, not masterHere:
killGold += math.round(Tuning:Get("UnattendedRelicShare", killer) * TowerRewards.RelicGoldEV(mob.FloorId, mob.Role) * marketMult)
```

- Read the keys through `EconomyTuningService:Get(key, player)`, like the other Player-scope keys.
- Defaults of 0 keep live behaviour. Turn it on through ConfigService.
- Apply `marketMult` so Market parity holds: the Market already multiplies banked relic Gold.

**Why "passive < active" holds:**
- Active gets kill Gold, plus relic Gold EV at the full rate, plus relic **Gems** EV, plus the streak multiplier (up to ×2, GDD §2.5.4), plus jackpots (Hearts, Cores).
- Passive gets kill Gold plus `share × relic Gold EV`, with no Gems from relics.
- With `share < 1` the inequality holds on every floor and role, before even counting Gems and streak.
- Add a spec asserting `passiveGold < activeGoldEV` and `passiveGems <= activeGemsEV` for floors 1..50 × REGULAR/ELITE.

**Rough size** (from code, unverified against the biome payout tables, `RelicConfig.luau:60-102,236`):

| Floor 1 | Kill Gold | Relic Gold EV | Relic Gems EV | Bonus at share 0.5 |
| --- | --- | --- | --- | --- |
| Regular | 80 | ≈14.6 | ≈5 | ≈+9% Gold |
| Elite | 210 | ≈120 | — | ≈+29% Gold |

If designers want the buff more visible than this EV share allows, the simpler alternative is `UnattendedGoldMult` (for example ×1.15), capped in code at `1 + RelicGoldEV/killGold`. Don't add Gems to the passive buff.

**Optional:** an unattended Hero XP multiplier, since XP already flows for assigned squads (`CombatSimulation:1328`).

---

## 7. Risks

- **Save schema.** Tower assignment, patrol state and squad progress are session-only (`TowerFloorService` state, not profile data), so **no migration is needed** for the core feature. A migration in `DataManager.SyncProfile` / `ProfileMigrations` (lazy init, `ProfileCodec` copies arbitrary tables) is only needed if you persist:
  - an auto-rerun or porter-mode preference;
  - a daily cap counter for unattended boss clears (for example `profile.TowerAutomation = { AutoRerun = true, UnattendedBoss = { Day = n, Count = n } }`);
  - or keep "Mercy" attempts (already noted as unsaved).
- **Networking.**
  - Patrol state stays on the server.
  - The client hop needs nothing, or optionally hero Flag bit 8 (no v2 header or record change, `MaxFlags=63`).
  - The squad progress HUD needs a new RemoteEvent payload or field: progress must be labelled with the squad floor.
  - New client→server remotes (a porter/follow toggle, auto-rerun) must validate type and enum, be rate-limited like `remoteThrottled`, and never accept waypoints or floor ids beyond `FloorLimit`.
- **Performance with 6 squads patrolling.**
  - Assigned targeting calls `RouteCost` → `Graph.Route` (a Dijkstra plus two `Locate` scans) per candidate mob: in `SelectAssignedAnchor.cheapest` (`SM:1109-1126`) and in `HeroTargeting.measureDistance` for **every mob × every hero** when no assist set exists (`HeroTargeting:62-65, 101-115`). That is up to 48 mobs × 5 heroes × 10 Hz × 6 squads. Precompute all-pairs node costs once per floor (about 15 nodes) so `RouteCost` becomes `Locate` plus a lookup.
  - Patrolling squads always move, so the cost of `walkSegment` raycasts and Blockcasts (about 6 casts per 1.5 studs per hero) is the steady-state maximum, not an occasional peak.
  - Stuck heroes flood the PathfindingService queue (12 concurrent, 512 queued); the watchdog caps that.
  - Assigned floors keep rooms and terrain resident (`TowerFloorService:753-757` pins `SquadFloorId`). Up to 6 squad floors plus visited floors means voxel terrain memory is the real ceiling. This is unchanged by the feature, but rerun must never rebuild a room.
  - Profile it with `tests/studio-perf-census.luau` and `studio-tower-movement-load.luau`.
- **Exploits.**
  1. AFK online farming of repeat boss Gems, stones or Battle Pass XP. Mitigate with Gold-only unattended boss payouts, an optional daily cap, and no `ReportProgress`/quest credit for unattended clears.
  2. An unattended squad summons the shared floor boss, and other Masters standing on that floor receive full boss rewards (existing ≥ 3% rule). That's acceptable, but note it for the multiplayer design.
  3. Hybrid porter while the Master AFKs in the Sanctuary: relics despawn unpicked, so no gain. First clears are impossible on an assigned floor.
  4. Auto-unstick as a free dodge: forbid it during wind-ups and boss signatures.
  5. Leaving mid-boss to avoid wipe losses: unattended squads have no run (`TowerRunService.AddEarnings` no-ops without a run), so there is nothing to lose. Make sure the run's wipe penalty never applies to unattended wipes.
- **Shared floor state.** Camps, boss and portals are shared per floor. RERUN must stay per-owner; never `ResetCamps`.

---

## 8. Not verified (flagged)

- No Studio playtest. I haven't confirmed which §3 cause dominates in practice. Run the baseline harnesses above first.
- Whether `Graph.Route` returns `{}` (math.huge cost) for real mob positions on specific floors. The eb129e0d message says it did on terrain-heavy floors, while the variants spec claims a route from the Sanctuary to every camp. I haven't checked.
- PathfindingService's slope limit compared with `walkSegment`'s 0.65 normal threshold. The claim that PFS paths fail `walkSegment` is an inference.
- The relic payout numbers in §6 use the base tier payouts; biome tables (`RelicConfig` Biomes / Reanchored) change the EV.
- That the floating bug happens exactly as H1a describes depends on tick timing (`now` deltas). The code paths are certain; how often each happens is not.
- `docs/TOWER_NAVIGATION.md:54` (vertical recovery over 45 studs) doesn't match the code at `CombatSimulation:3127`. Either the doc or the code needs fixing.
