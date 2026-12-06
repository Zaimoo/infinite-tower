# Infinite Tower · Hub, game feel and player experience

**Design review and implementation plan · 5 December 2026 · baseline `6f2529c`**

Give the player a clear view of their party, a destination they can recognize on foot, and one obvious next action. The strongest image in the game is already there. A small party leaves a warm, torchlit fortress, crosses a garden, and approaches an enormous red Tower. The current interface often obscures that journey.

**Ship first** the phone layout fix, safe relic travel, and a quieter arrival at the Wayfinder Dais. Then playtest the walk from a fortress to the Tower with the new signage before spending time dressing the entire garden.

[Findings](#findings-in-priority-order) · [Hub art direction](#hub-environment-and-art-direction) · [HUD layout](#hud-layout-and-input) · [Navigation](#navigation-and-quality-of-life) · [Player loop](#menus-and-the-full-player-loop) · [Game feel](#game-feel-sound-and-motion) · [Implementation phases](#delivery-plan) · [Release checks](#verification-and-release-criteria)

![The Commons facing north from the red runner, with People closed](plaza.jpg)

*Play mode, camera deliberately aligned with the Dais. Even with People closed, the distant raid title spans the statue and both companions. This is the most important view to improve.*

## Review coverage

I inspected the Rojo-connected Studio place, its baked layout and runtime client, and the Luau for travel, guides, menus, rendering, input, audio and progression. I used a returning profile, saw loading and offline earnings, visited the plot, Commons and Tower entrance, opened Squad, and switched the running client to an iPhone 13 simulation in both orientations. Screenshots here are from that session or the Edit overview identified below.

The fresh-player chain, deeper progression screens, combat feedback and audio recommendations draw on source inspection. Validate them with a new profile, headphones, a real controller, physical phones and a populated server. The simulator changed input and viewport mid-session, so repeat cold starts on each device. All targets below are proposed acceptance criteria.

## Findings in priority order

| Priority | Evidence | Player impact and decision |
| --- | --- | --- |
| P0 | **Observed** · portrait bottom controls overlap. Touch still shows Q and E. | Players lose information and can hit the wrong control. Give the bottom of the screen one layout owner, resolve hints (`Q`/`E`/`V`/`F`) from current input, and fix additional `388px` overflows (`ConfirmDialog`, `TowerEventHud.Popup`, `LootStolenBanner`, `ForgeRollHud`, `TowerController`). |
| P0 | **Source** · fast travel calls the relic drop before the informational toast. | A routine tap can cost contested loot. Offer a route to safety and require explicit consent bound to the unique carried `RelicId` (currently only `TierId` is replicated as `CarryingRelic`). |
| P0 | **Source** · touch focus-targeting raycasts `GetMouseLocation()` instead of `input.Position`; touch tooltips flip `true → false` on a single tap (`MouseEnter` + `Activated`). | Mobile players miss tap-to-target and cannot open `SquadPowerBadge` / `TowerEventHud` / `PartiallyDefeatedSquadBanner` details. Fix touch raycast coordinates and separate hover from touch tap toggles. |
| P1 | **Observed** · my avatar faced the Dais after Hub travel while the camera looked west across the runner. | The player arrives without seeing the landmark. Orient once on successful travel and yield immediately to manual input. |
| P1 | **Observed** · hero bars overlap at home. The raid title cuts across the skyline in the Commons. | The scene reads as floating text. All 9 world `BillboardGui`s currently use fixed `Offset` pixels and only `FacilityLabelController` hides during modals (via `0.5s` polling). Reserve full labels for nearby interactions, danger and the tracked goal, and route all world boards through `WindowManager.Changed`. |
| P1 | **Observed** · nine rail actions, travel, currency, timer, power, party and Assign surround an idle player. People opened even in a solo session. | All activities look equally urgent. Let location and current task decide what earns space. **Platform constraint:** Roblox's default CoreGui `PlayerList` cannot be toggled, collapsed for solo, or have its `24×22` close target resized from Luau; meeting those requirements requires disabling CoreGui `PlayerList` and shipping a slim custom People drawer (or scoping them out). |
| P1 | **Observed and source** · Squad, Assign and Tower look related but open three different flows. | Make the subject explicit. Players edit a party, send that party to a floor, or travel there themselves. |
| P1 | **Observed** · the offline panel extends below the short viewport (`560×420` fixed), with other HUD elements and topbar Settings visible behind it. | Fit the receipt with `ModalFit`, call `_G.SetModalFocusMode(true)`, make the scrim block clicks, route `Continue` through `WindowManager.Close`, and cancel its delayed count-up/SFX/burst on early dismiss. |
| P1 | **Source** · `FacilityCamera` waits `0.5s` before opening a station modal, never cancels its `0.45s` return tween, and `ViewSquad` restores `Scriptable` without guarding. | Stations feel laggy (~`700ms` to open) and opening `ViewSquad` during `FacilityCamera` release can permanently lock the camera. Overlap modal open with the push-in, cancel release tweens cleanly, and guard `prevCameraType`. |
| P2 | **Design judgment** · repeated fortress silhouettes, open lawns and similar paths make destinations hard to distinguish at avatar height. | Differentiate junctions, frame the skyline and give each destination a recognizable shape. |
| P2 | **Observed** · the black loading screen, line-art mascot and electric blue Skip give little preview of the world. | Connect the first frame to the fortress and give a truthful loading status. |

## Hub environment and art direction

[Overhead layout in Studio](plan.jpg) · The Edit preview has a much darker grade than Play. Judge lighting in the running client. The active [HubLayout](../../../src/ReplicatedStorage/Shared/Config/HubLayout.luau) has **eight plots**, a 480 × 640 stud Commons, a central Dais and a south causeway. Use these dimensions when reconciling older planning documents.

### Keep the geography and give each route an identity

The fountain, lit windows, dark crenellations, cyan crystal and red runner are memorable. The spokes already form a useful mental map. From the ground, long lawns have few intermediate landmarks, several exits look similar, and the most conspicuous label can belong to the far side of the map. Spend the art budget where a player decides which way to turn.

**Landmark map, looking north from Hub arrival** · Schematic positions follow the current layout. The player's home can be any numbered plot.

```text
                       Plot 4        Plot 5

    Plot 3       Reforge       Pool        Raid       Plot 6

    Plot 2 ────────────── Wayfinder Dais ──────────── Plot 7
                                │
                           Hub arrival
                                │
    Plot 1        Gazebo    Red runner    Boards      Plot 8
                                │
                            South Gate
                                │
                             Causeway
                                │
                           Tower entrance
```

| View or district | Proposed environment pass | How to judge it |
| --- | --- | --- |
| **Home courtyard** | Keep the blue fountain as the anchor. Frame the Summoning Altar with paired warm banners and a distinct arch. Break up the continuous paving with worn borders, drainage seams and small planting beds against walls. Repeat a personal crest at the bridge and courtyard entrance. | From spawn, a newcomer can identify the altar and the way out. From a bridge, a returning player can distinguish home. |
| **Wayfinder Dais** | Give the blocky central statue a readable silhouette, a stepped dark plinth with a brass compass inlay and a suspended faceted cyan crystal. Separate the crystal from the statue in projection. Move bulky seating into two side bays. Use flush route emblems at the rim. | From the runner, the crystal clears the party and sits below the top controls. Players can gather without standing on the through route. |
| **North garden** | Make the reflecting pool a calm backdrop. Frame Reforge to the northwest with a split stone arch and warm metalwork. Frame Raid to the northeast with a violet ring visible above planting. Use distinct emblems on the first branch and again at each threshold. | At the Dais, players can point to both stations with distant text hidden. The Reforge route leads onto its bridge. |
| **Plot spokes** | Cluster trees, low hedges, flowering shrubs and paired lanterns around bends. Alternate open views and shaded pockets. Give each bridge a number plus crest. Keep the local home beacon and subdue empty plots. | Check all eight approaches, including the two northern plots. Players can see the next marker before passing the current one. |
| **South promenade** | Make the glossy granite runner read as worn crimson fabric or matte inlaid stone. Add narrow stitched or bevelled borders. Repeat the Tower arch shape at the South Gate. Use the gazebo and leaderboard as side destinations with a place to stop. | The runner reads continuously from the Dais. Groups reading boards leave the main lane clear. |
| **Causeway and Tower** | Keep the existing traveling pulse and transition into Dread. Narrow the hottest red to edges and runes. Reveal the threshold with a darker center, lit stone jambs, a readable floor medallion and soft side light on the party. | At close range, players can see the doorway, the walkable floor and where to enter with bloom on or off. |

![Close camera study of the Tower threshold](gate.jpg)

*Deliberately positioned close to the gate. The red surface and near-black floor lose most of the doorway detail at this angle. Check the whole approach and default zoom before choosing final exposure.*

**Composition and materials.** Work at three distances. At the skyline, separate the crystal, portal ring and Tower silhouette using height and negative space. At a junction, use banners, arches and low walls. At arm's length, use edge trim, chipped stone, moss at seams and restrained brass accents. A single modular arch, planter, banner, lantern bracket and paving border can serve all eight plots. Keep the broad central lanes open for squads. Use low-detail distant islands and a softer horizon gradient to reduce the visible dark band behind the garden.

**Lighting and life.** Keep Sanctuary warm around faces, windows and meeting points. Use cooler shadows and deeper reds toward the Tower. Test against pale sky, dark clothing and low graphics with global shadows off. Ground objects with material value changes and subtle baked contact shading where necessary. Preserve player brightness and FOV settings. Add a few localized signs of activity, such as ripples at the pool, a banner stirring at the junction and an idle greeting from an existing worker. Let the raid ring brighten only while open. Put the social gathering spot within sight of the Dais, with room for party portraits.

**Build order.** Greybox one view from the runner, one fork to Reforge and the south threshold. Walk them at normal zoom with a full party. Approve silhouettes in grayscale, then materials, lighting and motion. Expand the kit to remaining spokes after that test. Preserve bridge clearances, the Reforge chasm, grass exclusions, prompt reach and authored paths. Update path meshes and masks together if a route moves.

## HUD, layout and input

[Portrait evidence with People closed](narrow.jpg) · In the iPhone simulation the client reported **388 × 762** portrait and **749 × 388** landscape. In portrait, Assign occupied x 220–288 and y 642–694, while Power occupied x 246–376 and y 648–692. Their hit rectangles intersect by **42 × 44** logical pixels. The Gems chip also covered the hourglass. Landscape wrapped the rails into extra columns. Travel buttons measured about 74 × 30, and the People close target measured 24 × 22. Studio reported Sensor orientation and Touch as preferred input during the phone checks.

### Proposed default layout

| Region | Roomy hub | Narrow or short touch viewport |
| --- | --- | --- |
| Top safe area | Home · Hub · Tower Gate, current location marked with a pin. People count and Settings in a utility menu. | One **Travel** control opens the same three labeled destinations. Keep the current goal visible beside or below it. |
| Left | Squad, Backpack, Upgrades, More. Index lives in More. | Squad, Bag and More in one compact strip above the movement zone. Upgrades and Index in More. |
| Center | Avatar, party and destination. One nearby action prompt. | Same clear view, with the prompt reachable above the thumb zones. |
| Right | One current objective or tracked destination. A quiet Rewards entry groups claims, Pass and timers. Store remains labeled in More. | Fold rewards into More with one claim count. Reserve the action side for the current interaction and usable abilities. |
| Lower safe area | Compact party status and **Send squad**. Group Gold and Gems in one row. Put Power in party details and event time in the event entry. | Single summary row above movement and jump. Expand party or wallet on tap. If space runs out, move secondary values into their panels. |

Keep one-tap travel when it fits. Give players a direct way to reopen People on touch and gamepad alongside Tab. Start it collapsed for solo and compact views. Retain access to every store, reward, event and settings surface. Replace perpetual Store motion with one brief response to a deliberate interaction. Reserve red badges for claims or problems requiring action. A possible upgrade count can live inside Upgrades.

### Visibility by play state

- **Home or Commons** shows the next goal, party readiness and travel. Hide floor-only whistles. A remotely deployed squad still needs its status, View Squad and danger alert.
- **Tower floor** replaces progression shortcuts with floor progress, boss state, available whistles, carry status and the route to safety. Keep cooldowns in stable positions. A temporarily cooling ability stays visible.
- **Raid or duel** prioritizes encounter time, objective and permitted actions. Suppress unrelated headlines, shop animation and travel where blocked. Show the exit condition.
- **Window or reveal** gives the active surface focus. Keep relevant spending currency and critical alerts. Closing restores the prior selection, scroll and camera ownership. Queue routine claims behind the reveal.
- **Overlapping states** resolve in this order for attention. Confirmation or critical danger, active interaction, guide step, pinned destination, passive event, social news. Keep essential danger visible during a popup. Resume suspended guidance when the higher priority ends.

### Roblox implementation

1. In [HudApp](../../../src/StarterPlayerScripts/UI/Hud/HudApp.luau) and `Hud/Components`, calculate the usable rectangle once from the inset-aware root. Reserve the Roblox top bar, touch movement and jump zones, then allocate the party and wallet as one group. Reflow by measured width **and** height. Use layouts and automatic sizing for content. Collapse secondary items before shrinking type. Avoid applying insets twice to the separate travel layer. Also clamp narrow-viewport widths for `Kit/ConfirmDialog` (`460px`), `TowerEventHud.Popup` (`440px`), `LootStolenBanner` (`520px`), `ForgeRollHud` header pills, and `TowerController` (`830×560`), and move `HudApp`'s unconditional 5 Hz root `setTick` into leaf timer components so idle Hub frames do not rebuild the full HUD tree.
2. Recompute on root resize, input change, text preference, drawer expansion and raid/goal visibility. Test the largest party, long localized labels, big balances and simultaneous badges. Aim for at least 44 × 44 logical pixels per touch action after scaling, including close and back. Keep the visual icon smaller when needed. Hide `TouchGui` while any modal is in focus (not just the legacy blacksmith modal).
3. Derive visibility from existing `Hud/Store`, `Whistles`, encounter state and `WindowManager.Changed`. Route the offline receipt through `_G.SetModalFocusMode(true)`, a blocking scrim, `ModalFit` (or `WindowScale`), `WindowManager.Close`, and cancellable count-up timers. Note that Roblox CoreGui `PlayerList` cannot be toggled or resized from Luau — either replace it with a lightweight custom People drawer or keep default CoreGui behavior as-is.
4. Use `UserInputService.PreferredInput` live. Show `Q`/`E`/`V`/`F` only for keyboard, tap targets for touch and bound controller glyphs for gamepad. Fix `MasterController` touch targeting (`input.Position`, not `GetMouseLocation()`), eliminate touch `MouseEnter` + `Activated` double-toggles (`SquadPowerBadge`, `TowerEventHud`, `PartiallyDefeatedSquadBanner`) and sticky touch hover states, bind `Backspace` alongside `ButtonB` for inner back-steps (`BackpackPanel`, `HeroIndex`, `ShopPanel`, `BattlePassPanel`, `FacilityPanel`), gate the `B` shop hotkey when modals are open, and have `ActionPrompt` call `InputHoldEnd()` if hidden mid-hold and respect `ModalFocus`. Follow the existing Backpack focus handling. Set initial selection, directional neighbors, scroll-to-selection and return focus when a child closes. Backspace, B and the visible Back control dismiss one layer. Leave Roblox system menu access intact.
5. In `Input/MasterController.client.luau`, sprint currently snaps Shift each frame with a 3× multiplier and its `baseWalkSpeed` heuristic fights `RelicService`'s 60 Hz `WalkSpeed` writes while carrying a relic. Give touch a reachable sprint toggle and gamepad a conflict-tested stick binding through the same sprint state, add a smooth ramp / subtle FOV feedback, and separate client sprint state from server speed debuffs. Clear held state on interruption, respawn, modal open and input change. Verify parity for focus targeting and intentional relic drop (`[R]` currently drops without confirmation). Respect chat, prompts, movement penalties and modal ownership. Compare stop distance and overshoot at the altar before tuning speed.
6. Use the current `UI/Kit`, `Hud/Theme` and `Shared/Util/GildedGrimoire` tokens. Keep expressive Fredoka titles, recognizable portraits, ink silhouettes and gold primary actions. **Update [TextReadability.luau](../../../src/StarterPlayerScripts/UI/TextReadability.luau) first** — it currently forces a `1.8–3px` `ReadabilityInk` `UIStroke` onto every `PlayerGui` text element (including `10–12px` body copy and gold buttons that opted out). Exempt dense body copy / modal interiors and honor explicit opt-outs, align numerical columns, replace raw weapon emojis in `Hud/HeroIndex.luau`, and reconcile the older [theme notes](../../ui/GILDED_GRIMOIRE.md) (Cinzel vs. Fredoka) when the style pass ships.

Pair color with shape and text for rarity, ownership, danger and locks. Test enlarged text, stronger panel backgrounds, reduced motion, muted sound and focus rings over both lighting grades. Use Roblox preferences alongside the game's settings. [Roblox accessibility guidance](https://create.roblox.com/docs/production/publishing/accessibility) · [Gamepad navigation](https://create.roblox.com/docs/input/gamepad)

## Navigation and quality of life

### Make travel predictable

Use **Home** for the player's fortress, **Hub** for the Commons and **Tower Gate** for the physical entrance. Keep existing destination IDs, including `Island`, for compatibility. In the floor selector distinguish **Go to Floor 3** from **Send squad to Floor 3**. On return, show the next legal action based on the actual squad, carried item and last accessible floor. Never imply that pressing Tower Gate starts a floor.

The [plot travel handler](../../../src/ServerScriptService/Core/PlotManager.server.luau) already faces the character toward the destination. After a successful jump, give the local camera a one-time yaw alignment toward the landmark, preserving zoom and pitch within readable limits. Cancel on look input. Respect first person, shift lock, active facility and squad cameras, cinematics and reduced motion. Offer a static direction cue when alignment would interrupt control. Avoid replaying the camera move on ordinary walking or replication updates.

Show immediate pressed and pending states through the existing debounce. Resolve on server success, denial or bounded timeout. If the destination is still streaming, keep a small arrival hint until the path or prompt is ready. A failed request restores controls and explains the next action. Test repeated taps, stale responses, queued players, death mid-travel and boss locks.

**Protect the relic.** Today `HudApp.requestTeleport` fires immediately and `PlotManager` drops contested cargo before showing “Dropped”. Make carrying a persistent state with **Find sanctuary**. When travel would drop loot, offer **Keep relic** as the default and **Drop relic and travel** as the explicit alternative. Cancel leaves the player where they are. Banking success comes from the authoritative payout.

- Extend the existing travel contract with a request ID and an optional short-lived confirmation tied to the player, destination and specific carried `RelicId` (replicate `CarryingRelicId` or return it in the denial response, since `CarryingRelic` currently holds only `TierId`). Reject unconfirmed travel while carrying, including old clients. Return the reason to the requesting client. Ordinary travel keeps its single tap.
- Revalidate cargo identity, alive state, plot, cooldown, duel, boss lock and landing availability on confirmation. Consume consent once. Abort if the relic changed or the drop failed. Prevent duplicate drops on retries. Keep the separate Tower transport readiness flow intact. Cover late pickup between tap and server receipt, same-tier swaps, cancellation and double confirmation.

### Make the Dais useful after onboarding

Let players pin one destination from Travel or a contextual **Show route** action. Start with Summon, home Forge, Reforge at the Runesmith, Raid, home bridge and Tower Gate. Use the same icon and verb in the menu, ground emblem, prompt and objective. A small Dais directory can open that same list on foot. Display availability and the next unlock condition. Preserve existing proximity and ownership rules.

Reuse the trail, beacon and edge arrow in [OnboardingGuide](../../../src/StarterPlayerScripts/UI/OnboardingGuide.client.luau). Map stable destination IDs to `HubLayout` anchors and authored walking points. Route through bridges, gates and the safe Reforge crossing. When an anchor streams out, point to the next known junction and resolve the live prompt when it returns. Clear on arrival, cancel or invalidation. Suspend a pin during required lessons and resume afterwards. Avoid parallel arrows.

The guide locates controls by names such as `TowerRailButton`, `IslandRailButton`, `HubRailButton` and `SquadRailButton`. Preserve the identifiers or migrate their lookups in the same change. Also add Settings' `"ExitButton"` to `OnboardingGuide`'s `CLOSE_NAMES` and guard `TowerController` against `visitingFloor == 60` (`RAID_FLOOR > 50`). When a control moves inside a drawer, highlight the opener first, wait for the target to mount, then advance. If it disappears, release the input mask. Exercise the v3, v4 and v5 chains, Later, Resume and Skip against [GuideConfig](../../../src/ReplicatedStorage/Shared/Config/GuideConfig.luau).

### Give world labels a distance budget

The [raid board](../../../src/ServerScriptService/Raid/RaidPortalKit.luau) is 460 × 112 with a 900-stud maximum. [Reforge](../../../src/ServerScriptService/Core/ReforgeService.luau) uses 320 × 64 out to 260 studs. Fixed screen sizes explain why distant titles dominate a short viewport.

- **Far** shows architecture, the home crest and the selected destination. Put raid timing in its event entry. **Approaching** reveals a compact icon and short name. **Nearby** reveals the action and relevant cost, timer or lock. Start trials at 120 and 35 studs, with a small buffer at each boundary to avoid flicker.
- Rank visible candidates locally by urgency, selection and proximity. Reject overlapping projected rectangles, including reserved HUD space. Cap expanded noncritical signs at two. Preserve live boss and downed-hero warnings. Hide healthy idle gauges and stars in safe areas, restoring detail on inspection or danger.
- Coordinate `Rendering/EntityRenderer`, `FacilityLabelController`, `PlotBeaconController`, group chest signs and the server-created boards. Keep server text authoritative. Cache tagged candidates, handle stream-in/out, and refresh at a modest cadence or on state changes. Reuse current culling and modal rules. Test eight occupied plots and a raid opening during a guide.

## Menus and the full player loop

![Squad Deploy at desktop test size](squad.jpg)

*Squad has a useful master/detail arrangement, recognizable portraits and a clear selection border. Three locked columns receive more space than the two playable slots. The power badge also asks players to interpret several numbers at once.*

| Moment | Change to implement | Completion check |
| --- | --- | --- |
| Join and return | Keep the mascot if it is a studio signature. Frame it briefly with a Tower silhouette, then show a truthful stage such as “Preparing your fortress”. Retain queue position, Skip and timeout behavior. Shrink automatic offline earnings into a dismissible receipt with details expandable. | Cold, warm and queued joins all explain the wait. Continue is reachable, and the receipt cannot issue a second payout. |
| First summon | Let the altar own the first goal. Carry the newly revealed portrait into **Add to squad** when eligible, or **View hero** when full. Keep the existing reveal skip and show the result once. | A new player can identify their pull in the next screen. A returning player can repeat without watching every flourish. |
| Squad | Combine locked slots into one “Next slot · Upgrades” entry on small screens. Keep active slots, swap preview and Done visible. Move detailed stats into a sheet on phones. Explain base, attuned and effective Tower power on demand. Use one formatter across HUD and selector. | Swap, cancel and reopen retain selection and filters. Players can explain which power matters for their next floor. |
| Backpack, Index and hero pickers | Reuse sort/filter behavior, preserve the last scroll anchor on return, label equipped, resting and unavailable states, and explain full capacity beside the blocked action. Distinguish owned inventory from collection discovery. | A player can find a new hero, inspect it and return to the same row. |
| Forge, Pit, Reforge and Upgrades | Use a shared sequence of selection, cost, before/after, confirmation and result. Carry the selected hero across permitted links. Route players to physical stations when required. Surface missing resources and the next prerequisite beside the button. | Every locked action has a readable reason on touch and pad. Rejected or delayed requests retain context. |
| Tower entry and repeated runs | Highlight the last valid floor and next unlocked floor. Keep existing power checks. Show squad readiness, action subject and expected destination together. Preserve the current biome on Back. | A player can distinguish traveling alone from assigning the squad and recover from a rejected transfer. |
| Floor, boss, defeat and return | Keep telegraphs, objective and critical health above decorative effects. Show carried versus banked rewards. After defeat, explain the limiting condition and provide a relevant route to recover, adjust squad or retry when eligible. After banking, show one receipt and the next available choice. | A muted player can tell whether loot is safe and how to continue. Repeated floor clears avoid duplicate banners. |
| Events, social, Store and Pass | Show availability, time remaining and eligibility in one place. Link a raid alert to its route. Keep earned claims visually distinct from purchases. Open People from the same control on all devices. Use the existing board plaza for comparison and meeting friends. | Players can find claims, friends and the shop within two deliberate menu choices from idle. A raid notification yields to urgent play. |

## Game feel, sound and motion

Aim for a calm home, anticipation on the crossing, decisive Tower feedback and relief on banking. The project already has `UIFeel`, Kit motion, haptics, music crossfades, ambient controllers and cutscene settings. Tune those systems together.

| Moment | Picture and movement | Sound and feedback |
| --- | --- | --- |
| Walking with heroes | Let companions settle just outside the central sightline at arrival. Test visual spacing around doorways and sudden turns. Preserve authoritative movement and interaction positions. | Blend quiet footfalls by stone, grass and runner. Limit overlapping companion steps. |
| Home to Commons | Let the fountain, crystal and nearby lanterns lead. Keep the camera under player control. | Crossfade local water, wind and a subtle crystal tone by distance. Check existing emitters first. Route through ambience settings. |
| Approaching the Tower | Let the existing pulse lead toward the threshold. Reveal the entry action before the screen fills with red. | Thin the garden bed, introduce a low gate tone and give successful entry one short cue. |
| Buttons and transactions | Start with 80–120 ms press feedback and 160–220 ms panel transitions. Show pending immediately. Animate a balance change once after confirmation. | One tap sound, one distinct success or denial. Rate-limit repeated cues. Pair haptics with a visible response. |
| Summon, skill and victory | Spend the longest reveal on first discovery or a milestone. Keep repeat actions skippable. Suppress camera takeover during an urgent decision. | Duck competing layers for a single focal cue. Restore levels after skip, death or interruption. |
| Reduced stimulation | Replace shake, sweeps, looping attention motion and large flashes with a steady outline or short fade. Preserve timing information and state changes. | Respect separate Music, SFX and Ambience controls. Convey every critical cue visually. |

Check `Audio/MusicController`, `Audio/AudioManager`, `Shared/Config/SoundCatalog`, `Rendering/CommonsController`, `HubLightingController`, `HubEffectCulling` and `SettingsGraphicsEngine` together:
- **Audio routing & Hub silence:** `MusicController.PlayForFloor(0)` stops music and ambience in the Hub even though `SanctuaryHubTheme` exists in `SoundCatalog`; `FoggyWindController` creates `FoggyWindAmbience` without assigning `SG_Ambience` (bypassing the Ambience slider); `UIFeel.Sfx` fallback looks for `"SFX"` instead of `"SG_SFX"`; and `AudioManager`'s `LATE_DROP_SECONDS = 0.25` drops cold short SFX before its 2 s batch warmup finishes.
- **Movement, combat & banking polish:** Unify hero leash/snap thresholds (`SquadMovement` 36, `CombatSimulation` vertical 45, `EntityRenderer` 85 studs) with a subtle teleport shimmer and fix `SegSpeed` `[1.0, 2.2]` slow-walk skating; subscribe `RelicVisualController` to `EXTRACT_PRIVATE`/`EXTRACT_SAFE_ZONE` for banking VFX/SFX and apply its 300-stud cull to `GroundRing`; overlap `FacilityCamera` pan with modal open and cancel its release tween; guard `CombatFeedback` crit `ScreenShake` with `UIFeel.ReducedMotion()`; add an outer max-radius ring to boss telegraphs and protect danger telegraphs from `EnemyAnimationController`'s `MAX_EFFECTS = 12` cap; gate `TowerAtmosphereController` (`UnderIslandCloudSea`) and `FoggyWindController` on `HubPresence.InTower()`.
- **Asset mismatch `203785492`:** Verified via Studio MCP — this warning fires even in **Edit mode** yet returns **0 hits** across `src/` and all 40,608 descendants of the 10 game services (matching [ECONOMY_ESTIMATES_PLAN.md](../../balance/ECONOMY_ESTIMATES_PLAN.md#L614)). Treat it as an external Studio plugin/avatar/place-external warning rather than a `SoundCatalog` bug.

## Delivery plan

Allow roughly **7–12 person-days through step 2** and **20–34 person-days for the full pass**. These are planning estimates for an experienced team reusing the current kit, with effort summed across roles. Re-estimate custom art after the first camera review. Each row can ship and be evaluated independently once its dependencies pass.

| Order | Owner and effort | Work package and dependency | Exit test |
| --- | --- | --- | --- |
| 0 | Design + QA · 1 day | Record baseline views, timing and profiler traces. Include fresh, returning and full-party profiles. | Repeatable cases and reference captures at identical camera positions. |
| 1A · P0 | UI engineer · 2–4 days | Fix bottom layout, input hints, touch targets and offline fit. Start from the portrait reproduction. | No intersecting unrelated hit targets in either orientation, including rotation with the drawer open. |
| 1B · P0 | Gameplay engineer · 1–2 days | Add guarded relic travel and denial feedback. Can run alongside 1A. | Cancel, stale cargo and retries cannot cause an unintended drop. Normal travel stays one tap. |
| 2 · P1 | Client engineer · 3–5 days | Deliver the first playable pass from Home through Hub to Tower Gate. Collapse People, contextualize rails, clarify labels, orient arrivals and reduce distant signs. Update guide targets alongside navigation. | A tester can travel, find the Dais, identify the gate and tell Send squad from personal travel on each input. |
| 3 · P1 | Environment artist + client engineer · 5–8 days | After the new camera framing, prototype the Dais, Reforge fork, threshold and reusable pin. Run the walking test before replicating art. | Four of five unfamiliar testers choose the correct first path to each requested landmark without coaching. |
| 4 · P2 | UI + gameplay · 4–7 days | Apply the proven layout to Squad, selector, inventory and progression windows. Connect summon, bank and recovery handoffs. | Complete one fresh loop and one repeat loop per input, including cancel, full inventory and failed travel. |
| 5 · P2 | Art + audio + QA · 4–7 days | Extend approved details to all spokes. Tune movement, audio, effects and loading. Profile a full hub and revisit low graphics. | Meet the checks below. Record before/after captures, measured costs and remaining exceptions. |

**First release boundary.** Ship through step 2, then observe players. If they still miss the correct branch, adjust its framing and signage before adding more navigation UI. Defer a full map rebuild, permanent minimap, additional currencies and a new UI framework. The existing hub geometry and shared kit support the proposed pass.

### Roblox integration and rollback

- Keep shared layout and destination metadata under `src/ReplicatedStorage/Shared/Config`. Client presentation belongs under `src/StarterPlayerScripts/{UI,Rendering,Input,Audio}`. Keep movement permissions, rewards and progression decisions under `src/ServerScriptService`. The loading view lives in `src/ReplicatedFirst/LoadingScreen`.
- Edit `BaseOverhaul/CloisterBuilder`, `IslandBuilder`, `CausewayBuilder` and the relevant Tower builders in Git. Bump `HubOverhaul.Version` for baked geometry changes. Save Sanctuary lighting into Edit mode (the current place saves `ClockTime = 0.50` + storm post-FX, causing the dark Edit preview in [plan.jpg](plan.jpg)). Update the [rebake helper](../../../tests/studio-rebake-hub.luau) to also call `RewardsService.BuildGroupChestStation`, and refresh `SceneryBake` whenever `WallsBuilder`/`IslandBuilder` tiles change so plots do not fall back to 2k+ parts. Run the rebake helper in a test copy, then compare Edit and Play, including runtime replacements. Verify floor contact, collision proxies, bridge widths, scatter exclusions and arrival clearance.
- Use Rojo live sync and Studio MCP for parity. Keep existing project mappings, Rokit pins and Wally dependencies. Run `rojo build -o build.rbxl` before committing implementation. Check the Studio place separately because the project mapping covers scripts and packages while the place also holds authored assets.
- Land travel protection independently of visual changes. Keep the server able to reject unsafe requests during mixed client versions. Roll back layout and environment independently using the previous Git revision and matching baked place. Retain the cargo guard if presentation rolls back.

## Verification and release criteria

**Device and interaction checks**

| Test | Pass condition |
| --- | --- |
| Reproduce 388 × 762, 749 × 388 and 852 × 455, then test small Android, notched phone, tablet, 1280 × 720, desktop and ultrawide | No clipped primary action, overlapping controls or unreachable close target. Open chat, Roblox top bar, movement and jump remain usable. Rotate with a modal, prompt and drawer active in separate runs. |
| Controller-only and live keyboard → touch → pad switches | Hints update immediately. Focus stays visible through nested pickers, confirms, scrolling and Back. Sprint, travel, party management, target selection and banking work without a mouse. |
| Fresh, returning, queued and interrupted joins | Guide reaches the right control in every active chain. Skip, Later, respawn and reconnect recover input. Offline credit appears once. |
| Two clients, then all eight plots occupied | Check simultaneous arrival, visiting, owner crests, crowded signs, raid state, competing relic pickup and a player leaving mid-action. No stale marker or duplicate reward. |
| Low graphics, muted, reduced motion, high contrast, larger text and expanded translations | Route, prompt, danger, cost and confirmation still read. Compare bright garden and dark gate. |

**Regression coverage.** Add a pure layout regression for the measured portrait intersection and a server test for consent tied to the wrong relic. Extend the existing UI kit, hub layout, cobble path, grass mask, onboarding funnel, carry/steal, Tower transport and settings specs where affected. In Studio, adapt `tests/studio-part3-mobile-client.luau`, `studio-ui-kit-client.luau` and `studio-perf-census.luau`. Inspect actual PlayerGui rectangles, selection and console errors after transitions settle.

**Performance.** Capture cold join, a 60-second idle plaza, a sprint across the busiest bridge, a raid opening, a crowded floor and ten travel/menu cycles. Compare p95 frame time, worst hitch, memory, instance count, draw calls and stream readiness on matched hardware. Initial targets are ≤33.3 ms on the agreed low-end phone and ≤16.7 ms on the reference desktop during steady play. Investigate regressions above 5% and sustained memory growth. Measure real devices. Reuse meshes, disable unnecessary decorative collision and shadows, bound local effects by distance and clean up streamed instances. Preserve simple landmark silhouettes on Low. [Existing performance plan](../../performance-plan.md)

**Usability.** Give five unfamiliar testers the same tasks before and after, using different people where possible to limit learning bias. Ask them to summon, set a squad, get to Floor 1, secure loot, find Reforge on foot and return home. Record first turn, wrong opens, backtracks, time to useful input, time to each destination and whether help was needed. Target four of five independent completions per task, zero accidental relic drops and a 25% reduction in median time to find Reforge. Treat this small sample as directional.

**Live follow-up.** Compare new and returning players separately by device and guide chain. Watch first pull, squad set, Tower entry, first bank, next floor and repeat visits. The existing [onboarding funnel](../../../src/ReplicatedStorage/Shared/Util/OnboardingFunnel.luau) backfills earlier milestones. Use direct authoritative event timestamps for actual elapsed times and completion counts. Track travel denial reason, route start/arrival/cancel and aggregate Store/Rewards discovery to catch regressions from regrouping. Establish the baseline before setting live lift targets.
