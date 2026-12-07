# Relic Satchel plan

Status: planned, not built. Branch `feat/relic-satchel`.

## The feature

A Master starts able to carry **1 relic**. The Fortress Tree's new **Satchel** branch raises that by 1 per node, up to **6**. Carried relics stack on the Master's back like a simulator backpack, and each one slows them a little more. Banking takes the whole stack in one trip.

- **Bigger targets.** A fuller satchel glows brighter and shows a value line every Master on the floor can see (`carrying 4 relics · 2.1K Gems`), so everyone knows who's worth hunting. "One more camp or bank now" becomes the run's main decision.
- **What a duel wins:** the loser's most valuable relic plus one other at random. The loser keeps the rest, so a loss hurts without wiping out the run.
- Out of scope for now: the Robux pass and Battle Pass capacity sources. The capacity function takes them later as extra terms.

## What assumes one relic today

| Where | Assumption |
| --- | --- |
| `RelicService.server.luau` | `CarrierToRelic: { [Player]: ActiveRelic }`. Pickup refuses when the player already carries one. One weld at `CFrame.new(0, 5.2, 0)` over the head. Drop, fumble, death, bank and `GiveRelicTo` all act on that single relic. The speed penalty comes from one relic's tier. |
| Character attributes | `CarryingRelic` (tier id) and `CarryingRelicId`, read by `HoldingAnimationController`, `MasterController`, `RivalLesson`, `OnboardingService`, `RaidService`, `TowerFloorService` and `PlotManager`. |
| `TowerFloorService.commit` | `CaptureCargo` returns one record per adapter, and `#records > 1` rejects the trip with `CARGO_CHANGED`. |
| `PlotManager` + `TravelGuard` | `GetCarriedRelicInfo` returns one `{ RelicId, TierId, DisplayName }`, and the confirm token is bound to one relic. |
| `CombatSimulation` duels | `Contests: { [relicId]: Contest }`. `findDrop(contest.DropId)`, `record.DuelLocked`, despawn push-back, `GiveRelicTo(winner, contest.DropId)`, the Steal prompt, the Wanted list and the result text (`PrizeName`) all assume one relic. |
| `LootDuel` | `Contest.DropId`, `CanChallengeCarrier` "Hands full" rule, `Resolve(contest, drop, winner)` on a single drop. |
| `DuelController` / `LootContested` remote | `DropId` in STOLEN/CLEAR payloads. |
| `RelicVisualController` | One carried model, with its beam, ring and bob hidden while carried. |

## Design decisions

1. **Relics stay separate entities.** Each keeps its own `ActiveRelic` record (tier, floor multipliers, killer, owner, despawn and lockouts). Only the carry side changes: `CarrierToRelic` becomes `Satchels: { [Player]: { ActiveRelic } }`, ordered by pickup.
2. **Capacity:** `RelicSatchel.Capacity(tree) = clamp(1 + FacilityLevel(tree, "Satchel"), 1, 6)`. It's computed from owned nodes like `ForgePedestals` and `InventoryCapacity`, so there's no save field and no migration (`FortressTree.Nodes` already tolerates new ids).
3. **Speed:** `multiplier = clamp(1 - (heaviest tier's penalty + 0.05 × (count - 1)), 0.35, 1)`. Jump is off if any carried relic disables it. One relic plays exactly as it does today. Constants go in `RelicConfig.Satchel`.
4. **Despawn:** a relic's despawn clock **stops while it's carried** and resumes when it's dropped. Today a carried Geode still vanishes after 90 s, which rules out a multi-camp satchel. The ground timer, seal and fumble lock stay as they are.
5. **Stack visuals:** relic `n` welds behind the back at `CFrame.new(0, 1.2 + (n - 1) × step, 1.4)` with a smaller client model scale (about 0.55) so 6 fit. Even a single relic goes on the back, and `HoldingAnimationController` drops the overhead pose, so 1 and 6 look the same, just taller.
6. **Satchel glow and value line:** the server keeps one `SatchelBillboard` on the carrier's head (AlwaysOnTop, `MaxDistance` set to cover a floor room) with `carrying N relics · X Gems` and a `PointLight` whose brightness grows with `count / capacity`. The per-relic billboards turn off while carried. Values use the same floor-scaled base value as the relic billboard (before Market and streak).
7. **Contests keyed by satchel:** `Contests: { [defenderUserId]: Contest }`. A thief has one bounty however many relics they stole: each theft adds to `contest.StolenIds` and `contest.Victims` and refreshes `ExpiresAt`. If a victim picks their relic back up, it leaves `StolenIds`, and the contest closes when `StolenIds` is empty. A re-steal moves the id from the old thief's contest to the new one.
8. **Duel prize = `LootDuel.PickPrize(relics, rng)`:** the loser's highest-value relic (Gems, then Gold, at its floor) plus one other at random. The winner gets them through `GiveRelicTo`. Anything over their capacity lands at their feet, owned by them, with the loser locked out. **Stakes are symmetric:** a challenger who loses pays the same prize from their own satchel (nothing if it's empty). That replaces the "Hands full" guardrail with real risk. If a thief who lost carries nothing, the prize falls back to their stolen relics still lying on the floor.
9. **Lockouts and the duel lock:** while a duel runs, every relic in both satchels is `DuelLocked` and its despawn is paused (already true from point 4). `LootDuel.Resolve` applies `LockedOut[loser]` to each prize relic.
10. **Death, fumble, wipe, travel drop:** the whole satchel spills, with relics fanned in a ring around the Master. A fumble locks all of them to the fumbler for 5 s, as today.
11. **Banking:** the whole stack pays out in one trip with one combined toast (`Banked 4 relics: +X Gems, +Y Gold, +Z Stones`). Per-relic side effects stay per relic: Heart news, the Archon roll, `ReportProgress`, Pass XP and the stolen flag.

## Steps

1. **Config and rules (pure, testable)**
   - `FortressTreeConfig`: Satchel branch `rs_1`–`rs_5`, a "Satchel" facility, `BaseRelicSatchel = 1`, `MaxRelicSatchel = 6`. Suggested names and costs: Leather Strap 2,000 (F0), Lashed Frame 8,000 (F5), Iron-Bound Pack 30,000 (F10), Runed Harness 100,000 (F20), Reliquary Carrier 300,000 (F30).
   - `FortressTree.RelicSatchel(tree)`.
   - New `Shared/Util/RelicSatchel.luau`: `Capacity`, `SpeedMultiplier(specs)`, `DisablesJump(specs)`, `StackOffset(i)`, `Value(relics)`, `FormatValueLine(count, gems)`.
   - `LootDuel`: `PickPrize`, satchel-keyed `NewContest`/`NewCarryContest` (`SatchelUserId`, `StolenIds`, `Victims`), `Resolve` over a list of prize drops, and `CanChallengeCarrier` without "Hands full".
2. **RelicService:** `Satchels`, pickup up to capacity ("Satchel full|Bank first · N/N"), stack welds, the speed rule, the despawn pause, spill on drop/fumble/death, whole-stack banking, the satchel billboard and light. Keep `GetCarriedRelic` (returns the top relic) for old callers, and add `GetSatchel(player)`, `GetSatchelInfo(player)` and `GiveRelicsTo(winner, ids)`. Attributes: keep `CarryingRelic` (top tier), add `CarryingRelicCount`.
3. **TowerFloorService:** adapters may return a list from `CaptureCargoAll`. Move every record on travel and replace `#records > 1` with `> MaxRelicSatchel`.
4. **PlotManager / TravelGuard:** bind the confirm token to the satchel (sorted relic ids) and name the count in the prompt (`Drop 3 relics?`).
5. **CombatSimulation:** satchel-keyed contests, `registerPickup` adds to the thief's contest, `startDuel` locks both satchels, `finishDuel` uses `PickPrize` + `GiveRelicsTo`, Steal prompt usable conditions, the Wanted list, and a `PrizeName` like "the Calamity Heart and a Mana Geode".
6. **Client:** `RelicVisualController` (scaled back-stack models, glow), `HoldingAnimationController` (no overhead pose), `DuelController` (contest id is the thief's UserId), and a HUD chip for `N / cap` while carrying. `FortressTreeController`: branch colour and icon (`Backpack` is taken, so add a `Satchel` icon to `GrimoireIcons` or reuse `EventRelicRain`), layout `rs_1 (2,-1)`, `rs_2 (4,-2)`, `rs_3 (6,-3)`, `rs_4 (8,-4)`, `rs_5 (10,-5)` (the free 330° diagonal between Command and Commerce), tooltip `SATCHEL · %d / 6 RELICS`, and the unlock toast in `FortressTreeService` (`Carry %d relics`).
7. **Docs:** GDD §4.3 (Satchel branch), §5.5 (stacking, speed, despawn pause, satchel billboard) and §6.1 (satchel-keyed contests, prize rule, symmetric stakes, no "empty hands" rule). Update the CLAUDE.md contested-loot line.
8. **Tests:** new `tests/relic-satchel.spec.luau` (capacity 1→6, speed curve, prize pick with ties and a single relic, value line), plus updates to `forge-roll.spec`-style tree tests, to `LootDuel` specs and to the `studio-part2-server` / `studio-tower-extraction` scripts, which pick up and bank. Run `pwsh tests/run.ps1`, then a Studio playtest: stack 3, travel, fumble, a two-client duel.

## Open questions

- Should a capacity bought with Robux or the Battle Pass stack on top of the tree's 6, or count toward the same cap?
- Symmetric stakes (point 8): confirm that a challenger who loses should give up relics, not just take a lockout and a cooldown.
- The despawn pause while carried (point 4) is a balance change to single-relic carrying too.
