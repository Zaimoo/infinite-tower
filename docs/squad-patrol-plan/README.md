# Squad Patrol, Pathing & Loot: The Plan

*From the 2026-12-09 playtest notes. Four analysts reviewed them: Backend, Frontend/UI, QA/QoL and Economy/Fun. The step-by-step build spec is `IMPLEMENTATION_PLAN.md`, and the analysts' full reports are in `analysis/`.*

---

## The short version

Sending your squad out should feel like running an **expedition**. The squad walks a set route through the floor's camps, clears each one, loops until the boss shows up, kills it, and starts the floor over. You can drop in at any time as the **porter**: relics start falling and you carry them home. Today that loop breaks in three places: heroes get stuck on terrain, the patrol can't find camps, and the loot tracker shows the wrong amounts. This plan fixes all three, finishes the loop, and gives passive squads a fair share of the loot.

---

## What we found

### Heroes float after you jump
When you jump, the server makes your heroes jump too. When the jump ends, it saves the hero's mid-air height as its new ground height and never brings it back down. Your slot-1 hero usually stands still next to you, so it's the one left hanging, and each further jump lifts it higher. **Fix:** the server stops moving heroes into the air. Their hop becomes a visual effect on your screen only, and heroes are pulled back to the ground every tick.

### Heroes get stuck on bumps and props
Heroes follow stricter walking rules than you do. A bump you walk over is a wall to them. On top of that, every crate, rock and railing counts as "ground", so heroes climb onto props and can't get down. Nothing rescues a stuck hero today. **Fix:**
- Only real floor surfaces count as ground.
- Heroes can handle steeper terrain.
- A **stuck watchdog** blinks a stuck hero back onto the path. It can't be used as a free dodge during boss attacks.

### The patrol can't find camps
Yesterday's patrol change only decided *which* camp to visit next. Walking there still used the broken movement above. The patrol also had faults of its own:
- One mob a squad couldn't reach held the whole squad in place.
- A mob chasing the squad dragged it back to the previous camp, so it ping-ponged.
- Heroes ignored mobs attacking them on the way, and wiped.

**Fix:** each floor gets a **preset route** (Camp A → B → C … → back to A). An invisible guide walks that route and the squad follows it in formation, using the movement code that already works well when following you.

### The loot tracker is wrong
Your Gold and Gems were always paid correctly. Only the display was wrong:
- It updated once every 30 seconds and threw away the last stretch when you recalled.
- It stopped counting while you were visiting your squad.
- It ignored XP, Promotion Stones, Pass XP and boss Gold.
- Some Gold was counted in two places.

**Fix:** the server keeps one ledger per expedition, recorded at the moment each reward is actually paid, and sends it at most once a second. When the expedition ends you get a final receipt.

### Pity isn't what made floor 20 fall in an hour
The 1-hour run reached floor 20 because a fresh account earns about **10–14k Gems in its first hour**, which is 115–160 pulls. Pity at 120 pulls is just the last step. A 2★ Edis alone was about 72% of that squad's power, and the squad was about 4× stronger than floor 20 expects. The fix for this already exists: the launch economy settings, which are built but switched off. With them on, the first hour buys about 70–80 pulls, so pity is out of reach and the squad is capped closer to the intended curve.

---

## What we decided

| | Decision |
| --- | --- |
| **Pity** | Stays. No change. We switch on the launch economy settings instead, then rerun the 1-hour test. |
| **Climb streak** | **+5% per floor** (was +10%), still capped at +100%, which now takes 20 floors in a row. No extra rules or special cases. |
| **Hybrid (porter)** | **Kept as it is.** Send the squad, visit the floor, relics drop, carry them home. Relic duels work as before. |
| **Passive squads** | Buffed to **50% of the Gold and 35% of the Gems** an active player earns on the same floor. They never earn less than today. |
| **Decay** | **None.** Passive income doesn't shrink over time. |
| **Squad boss kills** | An unattended squad **can** summon and kill the boss, then rerun the floor, but **only on floors you've already cleared**. It never unlocks new floors or extends your streak. |

### How the three ways to play compare (floor 20, per minute, before any streak)

| Mode | What you do | Gold | Gems | Relics |
| --- | --- | --- | --- | --- |
| **Active** | Command your squad and climb | 100% | 100% | Yes, plus the streak bonus |
| **Hybrid** | Send the squad, visit, carry the relics | Close to active | Close to active | Yes |
| **Passive** | Send the squad and go do something else | **50%** (was about 36%) | **35%** (was about 22%) | No (paid as a share instead) |

*Note: the passive numbers are from a model, not a measured run. We'll measure once the new patrol is in and adjust the two settings if needed.*

---

## The expedition loop

```
SEND SQUAD
   └─> Camp A ─> Camp B ─> Camp C ─> … ─> back to Camp A   (fight anything that attacks on the way)
          └─ enough kills? ─> walk to the Apex ─> BOSS
                                   ├─ boss dies  ─> RERUN the floor (no loading, squad stays put)
                                   └─ squad loses ─> retry later; after 3 losses, keep farming camps
                                                      and show "Boss too strong · visit to fight"
```

**You can drop in at any point.** The same loop keeps running, relics start falling, and you carry them home. You can still focus targets and use Recall.

**Recall always works,** even during a boss fight. Today a squad that touches a boss can lock Recall for good, and we're fixing that.

---

## What you'll see

The squad bar at the top gets rebuilt in the gothic Grimoire style:

```
[squad] F12 · CAMP C · 3/6   [==== BOSS 64% ====]   +18.2K/h   [VIEW] [VISIT] [▾]
        RELICS OFF
```

- **Bar states:** walking to a camp, clearing, boss summoned, boss fight (red HP bar), cleared with a rerun countdown, squad down, and **STALLED · Boss too strong** with a link to upgrade the squad.
- **Expand it** to see the route as camp chips (A → B → C → boss), the run timer, and a **ledger**: Gold, Gems, XP and Stones since you sent the squad, per hour, this run and last run, plus kills, bosses and reruns.
- **The relic chip** reads `RELICS OFF` while you're away and `RELICS ON` / `SATCHEL 2/4` while you're there.
- **Nudges:**
  - *"Boss soon · Visit for its relic"* when the boss is almost up.
  - A receipt toast when you recall.
  - *"Floor 12 cleared by your squad · run 3"* after each clear.
- **The route on the floor:** in squad view (V), glowing lines and letter markers over the camps.
- **The floor selector** says *JOIN SQUAD · F12* on the floor your squad is working.

---

## Bugs we're fixing along the way

- A boss that one Master's squad kills for another Master can lose its relic. That relic will now go to whoever is there.
- A Master can steal relics while their squad is on a different floor, and then nobody can duel them. Now you need a hero on the floor to pick up someone else's relic.
- When the last Master leaves a floor, a boss that a squad is still fighting gets deleted. That stops.
- Popping in at 1% boss HP currently earns full rewards for a fight your squad did alone. Now only damage dealt while you were there counts.
- An onboarding lesson can start while your squad is on another floor, and then it fails. That stops.

---

## Build order

| # | PR | Can start |
|---|---|---|
| 1 | Heroes land after you jump | Now |
| 2 | Heroes handle bumps, props and slopes (stuck watchdog) | After 1 |
| 3 | Loot tracker shows what was actually paid | Now |
| 4 | Preset camp route per floor | After 2 |
| 5 | Squads kill the boss and rerun the floor | After 4 |
| 6 | Passive buff (50% Gold / 35% Gems) | After 5 |
| 7 | New squad bar, route, ledger and relic chip | After 3 and 5 |
| 8 | Relic duel and onboarding bug fixes | Now |
| 9 | 5% streak and launch economy settings | Now (settings flip after 6) |

Each PR ships with tests and a Studio checklist: jumping in place 10 times, a 5-minute patrol on one floor per biome, a loot ledger check against actual Gold, a 2-player porter and duel run, and recall during a boss.

## Later, if we want more flair

- **Dispatch Ledger:** a wax-sealed note on recall, with a line from each hero in their own voice.
- **A raven from the tower** when your squad kills a boss while you're away.
- **Streak banners** that unfurl over the Sanctuary at 5, 10 and 20 floors.
- **Pennants on the hub tower** marking the floor your squad holds.

## Still to confirm

- Which floor and props the stuck-hero report came from, so we can reproduce it in Studio.
- Real kill and relic rates once the patrol works, to check the 50% / 35% passive numbers.
