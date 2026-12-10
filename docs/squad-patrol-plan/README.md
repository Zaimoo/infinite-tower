# Squad Pathing & Loot: The Plan

*From the 2026-12-09 playtest notes. Four analysts reviewed them: Backend, Frontend/UI, QA/QoL and Economy/Fun. The step-by-step build spec is `IMPLEMENTATION_PLAN.md`, and the analysts' full reports are in `analysis/`.*

---

## The short version

Heroes get stuck on terrain and props, and the loot tracker for a sent squad shows the wrong amounts. This plan fixes both, rebuilds the squad bar around an accurate ledger, keeps hybrid play (drop in as the **porter** and carry the relics home) as it is, and halves the climb streak bonus.

**Scope change (2026-12-09):** the squad patrol (preset camp route, unattended boss kills and reruns) and the passive-income buff are no longer in this plan. Squad patrol is being built separately with a different approach.

---

## What we found

### Heroes float after you jump
When you jump, the server makes your heroes jump too. When the jump ends, it saves the hero's mid-air height as its new ground height and never brings it back down. Your slot-1 hero usually stands still next to you, so it's the one left hanging, and each further jump lifts it higher. **Fix:** the server stops moving heroes into the air. Their hop becomes a visual effect on your screen only, and heroes are pulled back to the ground every tick.

### Heroes get stuck on bumps and props
Heroes follow stricter walking rules than you do. A bump you walk over is a wall to them. On top of that, every crate, rock and railing counts as "ground", so heroes climb onto props and can't get down. Nothing rescues a stuck hero today. **Fix:**
- Only real floor surfaces count as ground.
- Heroes can handle steeper terrain.
- A **stuck watchdog** blinks a stuck hero back onto the path. It can't be used as a free dodge during boss attacks.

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

## What you'll see

The squad bar at the top gets rebuilt in the gothic Grimoire style:

```
[squad] F12   [==== BOSS 64% ====]   +18.2K/h   [VIEW] [VISIT] [▾]
        RELICS OFF
```

- **Bar states** (boss, rerun, squad down) come from the separately built squad patrol.
- **Expand it** to see the **ledger**: Gold, Gems, XP and Stones since you sent the squad, per hour, this run and last run, plus kills and bosses.
- **The relic chip** reads `RELICS OFF` while you're away and `RELICS ON` / `SATCHEL 2/4` while you're there.
- **Nudges:**
  - *"Boss soon · Visit for its relic"* when the boss is almost up.
  - A receipt toast when you recall.
  - *"Floor 12 cleared by your squad · run 3"* after each clear.
- **The floor selector** says *JOIN SQUAD · F12* on the floor your squad is working.

---

## Bugs we're fixing along the way

- A boss that one Master's squad kills for another Master can lose its relic. That relic will now go to whoever is there.
- A Master can steal relics while their squad is on a different floor, and then nobody can duel them. Now you need a hero on the floor to pick up someone else's relic.
- An onboarding lesson can start while your squad is on another floor, and then it fails. That stops.

---

## Build order

| # | PR | Can start |
|---|---|---|
| 1 | Heroes land after you jump | Now |
| 2 | Heroes handle bumps, props and slopes (stuck watchdog) | After 1 |
| 3 | Loot tracker shows what was actually paid | Now |
| 7 | New squad bar, ledger and relic chip | After 3 |
| 8 | Relic duel and onboarding bug fixes | Now |
| 9 | 5% streak and launch economy settings | Now |

Each PR ships with tests and a Studio checklist: jumping in place 10 times, a loot ledger check against actual Gold, and a 2-player porter and duel run.

PRs 4–6 (camp route, unattended boss and rerun, passive buff) were dropped from this plan; the numbers are kept so earlier references stay valid.

## Later, if we want more flair

- **Dispatch Ledger:** a wax-sealed note on recall, with a line from each hero in their own voice.
- **A raven from the tower** when your squad kills a boss while you're away.
- **Streak banners** that unfurl over the Sanctuary at 5, 10 and 20 floors.
- **Pennants on the hub tower** marking the floor your squad holds.

## Still to confirm

- Which floor and props the stuck-hero report came from, so we can reproduce it in Studio.
- Which squad status the separate squad patrol exposes (camp, boss, rerun), so the new squad bar can show it.
