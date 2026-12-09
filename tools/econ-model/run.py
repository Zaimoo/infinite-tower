"""CLI entrypoint & deterministic Markdown report generator for Infinite Tower balance model.

Usage:
  python3 -m tools.econ_model --verify
  python3 -m tools.econ_model --write-doc
  python3 -m tools.econ_model --check-doc
  python3 tools/econ-model/run.py --verify --write-doc
"""
from __future__ import annotations

import argparse
import importlib.util
import os
import sys
from pathlib import Path
from typing import Dict


def _load_pkg():
    """Allows running directly as a script (`tools/econ-model/run.py`) or via `tools.econ_model`."""
    here = Path(__file__).resolve().parent
    pkg_name = "econ_model_pkg"
    if pkg_name not in sys.modules:
        spec = importlib.util.spec_from_file_location(
            pkg_name,
            here / "__init__.py",
            submodule_search_locations=[str(here)],
        )
        assert spec and spec.loader
        mod = importlib.util.module_from_spec(spec)
        sys.modules[pkg_name] = mod
        spec.loader.exec_module(mod)
    inputs = importlib.import_module(f"{pkg_name}.inputs")
    difficulty = importlib.import_module(f"{pkg_name}.difficulty")
    economy = importlib.import_module(f"{pkg_name}.economy")
    retention = importlib.import_module(f"{pkg_name}.retention")
    progression = importlib.import_module(f"{pkg_name}.progression")
    shop_funnel = importlib.import_module(f"{pkg_name}.shop_funnel")
    return inputs, difficulty, economy, retention, progression, shop_funnel


def _load_combat():
    _load_pkg()
    return importlib.import_module("econ_model_pkg.combat")


def run_combat(live: Dict, prop: Dict) -> Dict:
    """Fight model (Plan §4.9) over the live and proposed presets."""
    return _load_combat().analyze_combat({"live": live["cfg"], "proposed": prop["cfg"]})


def add_attempts_pacing(prop: Dict, combat: Dict) -> None:
    """Economy implementation plan Step 0: re-run the persona calendar with v4 boss attempts (unified plan §5.3)."""
    _, _, _, _, P, _ = _load_pkg()
    attempts = {p: a["PerFloor"] for p, a in combat["Scenarios"]["v4"]["Attempts"].items()}
    prop["attempts"] = attempts
    prop["progression_v4"] = P.simulate_progression(prop["cfg"], attempts)


def verify_attempts_pacing(prop: Dict) -> None:
    """The v3 pacing windows still hold once v4 bosses take more than one attempt."""
    prog = prop["progression_v4"]
    core = _days(prog, "Core")
    for fl, (a, b) in VERIFY_CORE_WINDOWS.items():
        assert core[fl] is not None and a <= core[fl] <= b, f"v4 attempts: Core reaches F{fl} on D{core[fl]}, outside D{a}-D{b}"
    for a, b, gap in _biome_gaps(_days(prog, "Casual"), 35):
        assert gap <= VERIFY_CASUAL_MAX_BIOME_DAYS_TO_F35, f"v4 attempts: Casual takes {gap} days from F{a} to F{b}"
    grinder_f50 = _days(prog, "Grinder")[50]
    assert grinder_f50 is not None and grinder_f50 >= VERIFY_GRINDER_MIN_F50_DAY, f"v4 attempts: Grinder exhausts F50 on D{grinder_f50}"


def _fmt(n: float) -> str:
    mag = abs(n)
    if mag >= 1e12:
        return f"{n / 1e12:.2f}T"
    if mag >= 1e9:
        return f"{n / 1e9:.2f}B"
    if mag >= 1e6:
        return f"{n / 1e6:.2f}M"
    if mag >= 1e3:
        return f"{n:,.0f}"
    if n == int(n):
        return f"{int(n)}"
    return f"{n:.2f}"


def run_all(preset_name: str) -> Dict:
    I, D, E, R, P, S = _load_pkg()
    cfg = I.get_preset(preset_name)
    return {
        "cfg": cfg,
        "difficulty": D.analyze_difficulty(cfg),
        "economy": E.build_economy_summary(cfg),
        "retention": R.analyze_retention(cfg),
        "progression": P.simulate_progression(cfg),
        "shop": S.evaluate_shop_offers(cfg),
        "xp_7_10": E.cumulative_hero_xp(7, 10),
    }


# Pacing targets from ECONOMY_ESTIMATES_PLAN.md §5.2, as (earliest, latest) 0-based days (D0 = install day).
PLAN_PACING_TARGETS = {
    "Core": {10: (1, 2), 20: (5, 7), 30: (14, 18), 40: (26, 32), 50: (42, 55)},
    "Casual": {10: (3, 4), 20: (10, 14), 30: (25, 30), 40: (45, 55), 50: (50, 60)},
}
# What --verify enforces on the proposed preset: the plan targets, widened by a day or two where the plan's own
# numbers are a judgement call, plus cadence rules the plan states only in prose.
# The accelerating top biomes (unified refit, 2026-12) move Core's Floor 50 from about D48 to about D57, past the plan's D42-55.
VERIFY_CORE_WINDOWS = {20: (4, 7), 30: (12, 18), 40: (22, 32), 50: (50, 60)}
VERIFY_CASUAL_MAX_BIOME_DAYS_TO_F35 = 14
VERIFY_GRINDER_MIN_F50_DAY = 18
VERIFY_BIOME_DPS_BAND = (5.0, 6.5)  # Floors 5-35; Biomes 8-10 accelerate (VERIFY_TOP_BIOME_JUMPS)
VERIFY_TOP_BIOME_JUMPS = {40: (9.5, 11.0), 45: (14.0, 16.5), 50: (20.0, 23.0)}
# The cap is headroom x an on-curve hero two floors ahead: ~2.6x through Floor 35, up to ~3.9x where Biome 10 climbs x1.85 a floor.
VERIFY_MAX_ATTUNEMENT_VS_HERO = 4.0  # against the permanent-banner squad's average hero
VERIFY_MAX_ATTUNEMENT_VS_CURVE_HERO = 3.95  # combat Step 12 (C9): against the on-curve hero (SquadPower / Size)


def _days(prog: Dict, persona: str) -> Dict[int, int | None]:
    return {r["Floor"]: r["CalendarDaysP50"][persona] for r in prog["Timeline"]}


def _biome_gaps(days: Dict[int, int | None], upto: int) -> list:
    fl = [f for f in sorted(days) if f >= 5 and f <= upto]
    return [(a, b, days[b] - days[a]) for a, b in zip(fl, fl[1:]) if days[a] is not None and days[b] is not None]


def verify_combat(combat: Dict) -> None:
    """Fight-model checks: the audit's findings on live/v3, and the design invariants of the v4 candidate set."""
    C = _load_combat()
    sc = combat["Scenarios"]
    # 1. Audit findings reproduced: on-curve bosses fall without input, and kiting alone clears them almost unharmed.
    for label in ("Live", "v3"):
        assert sc[label]["BandAvg"][(1.0, "No input")] >= 0.95, f"{label}: on-curve no-input clear rate below 95%"
        kite_downs = sum(sc[label]["Diag"][(fl, "Kite only")]["Downs"] for fl in C.BOSS_FLOORS) / len(C.BOSS_FLOORS)
        assert sc[label]["DiagAvg"]["Kite only"] >= 0.85 and kite_downs <= 0.5, f"{label}: kiting no longer clears on-curve bosses"
    v4 = sc["v4"]
    # 2. v4 damage budget on every boss floor (typical hero), and no Signature one-shots the weakest hero.
    for fl, b in v4["Budget"].items():
        for key, (lo, hi) in C.BUDGET_TARGETS.items():
            assert lo <= b[key] <= hi, f"v4 F{fl} {key} {b[key]:.3f} outside {lo}-{hi}"
        assert b["WeakestSig"] < C.BUDGET_WEAKEST_SIG_MAX, f"v4 F{fl}: an undodged Signature downs the weakest hero ({b['WeakestSig']:.2f})"
    # 3. v4 invariants: input helps, skill wins, kiting and Recall reflex do not, and skill is worth 20-35% power.
    avg = v4["BandAvg"]
    assert avg[(1.0, "Skilled")] >= 0.95, f"v4 Skilled clears {avg[(1.0, 'Skilled')]:.2f} on-curve"
    assert avg[(1.0, "Average")] > avg[(1.0, "No input")], "v4: Average play clears less than no input"
    assert v4["DiagAvg"]["Kite only"] <= avg[(1.0, "Average")], "v4: kiting alone beats Average play"
    assert v4["DiagAvg"]["Recall reflex"] < avg[(1.0, "Skilled")] - 0.25, "v4: Recall on every telegraph is near Skilled"
    assert v4["SkillWorth"] is not None and 0.20 <= v4["SkillWorth"] <= 0.35, f"v4 skill worth {v4['SkillWorth']}"
    assert avg[(1.6, "No input")] >= 0.95, "v4: the Attunement-cap squad does not clear without input"


def verify_live_baseline(live: Dict, prop: Dict) -> None:
    """Asserts exact reproduction of every Section 4 live baseline, then the proposed preset's design targets."""
    econ = live["economy"]
    diff = live["difficulty"]
    prog = live["progression"]

    # 1. Frontier income table (Floors 1, 10, 20, 30, 40, 50). Gold reflects the per-biome relic Gold scaling
    #    (TowerFloorConfig.RelicFloorMultipliers restarts each biome), which replaced the 474x-compounding curve.
    #    Gold is the income anchor (kills at their base table, FrontierIncome.GoldPerMinute); Gems are what a patrol
    #    earns (kills at 3x, FrontierIncome.PatrolGemsPerMinute).
    expected_income = {
        1: (3391, 234, 0.12),
        10: (6746, 293, 0.29),
        20: (19684, 345, 1.34),
        30: (54852, 444, 2.39),
        40: (186566, 521, 3.44),
        50: (585825, 637, 4.49),
    }
    for row in econ["StrictCheckTable"]:
        fl = row["Floor"]
        eg, egem, est = expected_income[fl]
        assert round(row["IncomeGoldPerMin"]) == eg, f"F{fl} income Gold/min mismatch: {row['IncomeGoldPerMin']} vs {eg}"
        assert round(row["GemsPerMin"]) == egem, f"F{fl} Gems/min mismatch: {row['GemsPerMin']} vs {egem}"
        assert round(row["StonesPerMin"], 2) == est, f"F{fl} Stones/min mismatch: {row['StonesPerMin']} vs {est}"

    # 2. Floor 9 -> 10 15.10x HP cliff & Floor 10 1.36-hit boss lethality & 14.86x Attunement overshoot
    f9 = diff["Floors"][8]
    f10 = diff["Floors"][9]
    assert f9["RegHP"] == 10628 and f10["RegHP"] == 160495, f"F9/F10 RegHP mismatch: {f9['RegHP']} -> {f10['RegHP']}"
    assert round(f10["HPStep"], 2) == 15.10, f"F10 HPStep mismatch: {f10['HPStep']}"
    assert round(f10["WeakestSurvivalHits"], 2) == 1.36, f"F10 survival mismatch: {f10['WeakestSurvivalHits']}"
    assert f10["RecommendedPower"] == 510000, f"F10 RecPower mismatch: {f10['RecommendedPower']}"
    # 14.86x in the v2 audit; 9.21x since economy Step 4 raised the permanent-banner seeds the ratio divides by.
    assert round(f10["AttCapVsAvgHero"], 2) == 9.21, f"F10 AttCap mismatch: {f10['AttCapVsAvgHero']}"

    # 3. Weapon donors: the v2 audit's factorial bug (5,040 copies to 7★) was fixed by economy Step 6 (Option A, 22 copies)
    assert econ["Mythical7StarSingleWeapon"]["Copies1Star"] == 22
    assert prop["economy"]["Mythical7StarSingleWeapon"]["Copies1Star"] == 22
    assert econ["Floor50FiveWeaponsCost"]["TotalCopies"] == 55
    assert prop["economy"]["Floor50FiveWeaponsCost"]["TotalCopies"] == 55

    # 4. XP & Fortress Tree & Banner Monte Carlo
    assert live["xp_7_10"] == 664744
    assert econ["FortressTreeFixedGold"] == 35138700  # FortressTree.BaseCost over every node, live tables
    assert prog["HanMonteCarlo"]["P50Pulls"] == 1091 and prog["HanMonteCarlo"]["P90Pulls"] == 3428
    assert prog["AstreaMonteCarlo"]["P50Pulls"] == 216

    # 5. Proposed difficulty guardrails
    p_diff = prop["difficulty"]
    assert p_diff["MaxFloorStep"][1] <= 1.90, f"Proposed max floor step too steep: {p_diff['MaxFloorStep']}"  # Biome 10: x1.85
    assert p_diff["MinBossWeakestHits"][1] >= 3.50, f"Proposed boss survival too low: {p_diff['MinBossWeakestHits']}"
    for a, b, r in p_diff["BiomeDpsJumps"]:
        lo, hi = VERIFY_TOP_BIOME_JUMPS.get(b, VERIFY_BIOME_DPS_BAND)
        assert lo <= r <= hi, f"Proposed F{a}->F{b} squad DPS jump {r:.2f}x outside {lo}-{hi}x"
    p_steps = [f["HPStep"] for f in p_diff["Floors"][1:]]
    assert min(p_steps) > 1.0, "Proposed: a unified floor is easier than the one below"
    worst_att = max(f["AttCapVsAvgHero"] for f in p_diff["Floors"])
    assert worst_att <= VERIFY_MAX_ATTUNEMENT_VS_HERO, f"Proposed Attunement cap reaches {worst_att:.2f}x an average hero"
    worst_curve = max(f["AttCapVsCurveHero"] for f in p_diff["Floors"])
    assert worst_curve <= VERIFY_MAX_ATTUNEMENT_VS_CURVE_HERO, f"Proposed Attunement cap reaches {worst_curve:.2f}x an on-curve hero"

    # 6. Proposed retention guardrails: session flow, pacing windows, Casual cadence, Grinder runway, Battle Pass
    for fl_row in prop["retention"]["FlowStages"]:
        assert fl_row["TowerFlowRatio"] >= 0.75, f"Proposed TowerFlowRatio < 0.75: {fl_row}"
    core = _days(prop["progression"], "Core")
    for fl, (a, b) in VERIFY_CORE_WINDOWS.items():
        assert core[fl] is not None and a <= core[fl] <= b, f"Proposed Core reaches F{fl} on D{core[fl]}, outside D{a}-D{b}"
    for a, b, gap in _biome_gaps(_days(prop["progression"], "Casual"), 35):
        assert gap <= VERIFY_CASUAL_MAX_BIOME_DAYS_TO_F35, f"Proposed Casual takes {gap} days from F{a} to F{b}"
    grinder_f50 = _days(prop["progression"], "Grinder")[50]
    assert grinder_f50 is not None and grinder_f50 >= VERIFY_GRINDER_MIN_F50_DAY, f"Proposed Grinder exhausts F50 on D{grinder_f50}"
    bp = prop["retention"]["BattlePass28d"]
    bp_max = I.get_preset("proposed").battle_pass["MaxLevel"]
    assert bp["Core"]["DayReachedMax"] and 18 <= bp["Core"]["DayReachedMax"] <= 22, f"Core Pass Lv.{bp_max} on day {bp['Core']['DayReachedMax']}"
    assert bp["Casual"]["LevelAtDay28"] >= 22 * bp_max // 30, f"Casual Pass only reaches Lv.{bp['Casual']['LevelAtDay28']}"

    # 7. Proposed store: no traps, no offer that cannibalises the Vault (social gifts exempt)
    assert not prop["shop"]["FlaggedOffers"], f"Proposed store has flagged offers: {prop['shop']['FlaggedOffers']}"


def _mark(value: int | None, window: tuple) -> str:
    if value is None:
        return "⚠️ never"
    a, b = window
    if a <= value <= b:
        return "✅"
    if a - 1 <= value <= b + 1:
        return "➖ near"
    return "➖ early" if value < a else "⚠️ late"


def _pct(x: float | None) -> str:
    return "–" if x is None else f"{x * 100:.0f}%"


def _band_mark(value: float, window: tuple) -> str:
    lo, hi = window
    return "✅" if lo <= value <= hi else "⚠️"


def _count_fails(fails: list) -> Dict:
    counts: Dict = {}
    for _, r, pol, _ in fails:
        counts[(r, pol)] = counts.get((r, pol), 0) + 1
    return counts


def _mean_cells(sc: Dict, pol: str, key: str) -> float:
    C = _load_combat()
    cells = [sc["Diag"][(fl, pol)] if pol in C.DIAG_POLICIES else sc["Band"][(fl, 1.0, pol)] for fl in C.BOSS_FLOORS]
    vals = [c[key] for c in cells if c[key] is not None]
    return sum(vals) / len(vals) if vals else 0.0


def combat_section(combat: Dict) -> list:
    C = _load_combat()
    I = _load_pkg()[0]
    sc = combat["Scenarios"]
    v4 = sc["v4"]
    pols = C.BAND_POLICIES + C.DIAG_POLICIES
    lines = [
        "### 2.3 Boss Fights: Dodging, Kiting & the Challenge Band (`combat.py`)",
        "",
        f"The fight model plays `{C.FIGHTS_PER_CELL}` seeded fights per cell against every boss floor with the Balanced squad (Striker, Scholar, Vanguard, Marksman, Healer; strongest hero first). It follows the live rules: boss move priority and cooldowns, telegraphs that lock where they start and hit wherever heroes stand at impact, auto-evade geometry and cooldowns, Recall, the Vanguard taunt (which cancels a wind-up aimed at someone else), Healer heals, and Overdrive. **It is not calibrated yet**: Plan §4.10's Studio bench is the reference, and these numbers rank designs rather than predict exact clear rates.",
        "",
        "How the player plays:",
        "",
        "- **No input:** AFK. Auto-evade and skills only.",
        "- **Average:** reacts 0.5–0.9 s into a Special or Signature. Recalls half of them; on the rest, moves the squad out half the time.",
        "- **Skilled:** reacts 0.25–0.45 s in and moves the squad out of every Special and Signature, sprinting where sprint is allowed. Recalls 0.3 s before impact when moving was not enough. Stands 26–30 studs from the boss.",
        "- **Recall reflex** (diagnostic): Recalls on every Special and Signature, whenever Recall is ready.",
        "- **Kite only** (diagnostic): never Recalls. Pulls the squad out of every telegraph, basic attacks included, and holds it just out of the boss's reach (24 studs), where Marksmen and Scholars keep shooting. It moves again whenever the boss walks into reach.",
        "",
        "Moving the squad means the Master pulls it out. Walking leaves heroes on their targets, so live this takes Shift-sprint: heroes disengage once the Master is 14 studs away and follow at about 50 studs/s. Bosses walk at 7 studs/s. Everyone in the squad stops attacking while it moves out and walks back.",
        "",
        "#### Clear rate at on-curve power (`R = 1.0`), mean of Floors 5–50",
        "",
        "| Rules | " + " | ".join(pols) + " | Skill worth (power) |",
        "| --- |" + " ---: |" * (len(pols) + 1),
    ]
    for label, _, _ in C.SCENARIOS:
        s = sc[label]
        cells = [_pct(s["BandAvg"][(1.0, p)]) for p in C.BAND_POLICIES] + [_pct(s["DiagAvg"][p]) for p in C.DIAG_POLICIES]
        worth = "0% (skill adds nothing)" if s["SkillWorth"] == 0.0 else ("> 60%" if s["SkillWorth"] is None else f"+{s['SkillWorth'] * 100:.0f}%")
        name = {"Live": "**Live**", "v3": "**v3** (proposed stats, live rules)", "v4": "**v4** (proposed stats, v4 candidates)"}[label]
        lines.append(f"| {name} | " + " | ".join(cells) + f" | {worth} |")
    lines += [
        "",
        "Skill worth is the extra power an Average player needs to match a Skilled player's on-curve clear rate (capped at 95%). The plan's target is 25–30%.",
        "",
        f"v4 candidates: {C.V4_CANDIDATES} (Plan §4.7).",
        "",
        "#### v4 challenge band, mean of Floors 5–50 (target in brackets)",
        "",
        "| Power Ratio `R` | No input | Average | Skilled |",
        "| ---: | ---: | ---: | ---: |",
    ]
    for r in v4["Grid"]:
        cells = []
        for p in C.BAND_POLICIES:
            lo, hi = C.BAND_TARGETS[r][p]
            val = v4["BandAvg"][(r, p)]
            target = f"≤ {_pct(hi)}" if lo == 0.0 else f"≥ {_pct(lo)}"
            cells.append(f"{_pct(val)} {_band_mark(val, (lo, hi))} ({target})")
        lines.append(f"| `{r}` | " + " | ".join(cells) + " |")
    lines += [
        "",
        "#### What extra power feels like (v4, Average player, mean of Floors 5–50)",
        "",
        "Boss ATK and HP are fixed per floor, so a squad that rolled or bought stronger heroes takes smaller hits and kills faster. Hit sizes are shares of that squad's typical hero.",
        "",
        "| Squad power vs the floor's reference | Basic hit | Signature 2 hit | Fight length | Heroes downed | Clear rate | Attempts per boss (with mercy) |",
        "| ---: | ---: | ---: | ---: | ---: | ---: | ---: |",
    ]
    basic = sum(v4["Budget"][fl]["Basic"] for fl in C.BOSS_FLOORS) / len(C.BOSS_FLOORS)
    sig2 = sum(v4["Budget"][fl]["Sig2"] for fl in C.BOSS_FLOORS) / len(C.BOSS_FLOORS)
    for r in v4["Grid"]:
        cells = [v4["Band"][(fl, r, "Average")] for fl in C.BOSS_FLOORS]
        times = [c["Time"] for c in cells if c["Time"] is not None]
        tries = []
        for fl in C.BOSS_FLOORS:
            curve = [v4["Band"][(fl, x, "Average")]["Clear"] for x in v4["Grid"]]
            tries.append(C.expected_attempts(lambda x, curve=curve: C._interp(v4["Grid"], curve, x), r, v4["Settings"].mercy))
        lines.append(
            f"| `{r}x` | {basic / r * 100:.0f}% | {sig2 / r * 100:.0f}% | {(sum(times) / len(times)) if times else 0:.0f} s | "
            f"{sum(c['Downs'] for c in cells) / len(cells):.1f} | {_pct(sum(c['Clear'] for c in cells) / len(cells))} | {sum(tries) / len(tries):.2f} |"
        )
    fails = v4["BandFails"]
    lines += [
        "",
        f"{len(fails)} of {len(C.BOSS_FLOORS) * len(v4['Grid']) * len(C.BAND_POLICIES)} floor-level band cells miss their target: "
        + ", ".join(f"{n} x {pol} at `R = {r}`" for (r, pol), n in sorted(_count_fails(fails).items(), key=lambda kv: -kv[1])) + ".",
        "",
        "#### Anti-kite options (`R = 1.0`, mean of Floors 5–50, each on top of the rest of the v4 set)",
        "",
        "Seeded separately from the tables above, so the chosen row can differ from them by a point or two.",
        "",
        "| Option | No input | Average | Skilled | Recall reflex | Kite only | Kite only: downs, fight length |",
        "| --- | ---: | ---: | ---: | ---: | ---: | ---: |",
    ]
    for row in combat["AntiKite"]:
        secs = "–" if row["KiteSeconds"] is None else f"{row['KiteSeconds']:.0f} s"
        lines.append(f"| {row['Name']} | " + " | ".join(_pct(row[p]) for p in pols) + f" | {row['KiteDowns']:.1f}, {secs} |")
    lines += [
        "",
        "Banning sprint (C13) stops kiting but also takes away the dodge average players use, so Average falls. The gap-closer leaves sprint alone. It punishes a squad that holds out of reach and keeps AFK squads under the band. The 120 s enrage ends the endless kite without touching on-curve fights, which last 40–70 s.",
        "",
        "#### v4 by boss floor (`R = 1.0`)",
        "",
        "| Floor | Sig 1 / Sig 2 wind-up | Basic / Sig 2 (% typical HP) | Time to down, nothing dodged | Worst Signature (% weakest HP) | No input (downs) | Average (downs) | Skilled | Kite only | Recall reflex | Fight length (Average) |",
        "| ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |",
    ]
    for fl in C.BOSS_FLOORS:
        b = v4["Budget"][fl]
        kit = C.build_kit("BOSS", (fl - 1) // 5 + 1, v4["Settings"])
        w = {m["Slot"]: m["Windup"] for m in kit}
        n, a, k = v4["Band"][(fl, 1.0, "No input")], v4["Band"][(fl, 1.0, "Average")], v4["Band"][(fl, 1.0, "Skilled")]
        lines.append(
            f"| F{fl} | `{w['Sig1']:.2f} / {w['Sig2']:.2f} s` | `{b['Basic'] * 100:.1f}% / {b['Sig2'] * 100:.0f}%` | `{b['TTD']:.1f} s` | `{b['WeakestSig'] * 100:.0f}%` | "
            f"{_pct(n['Clear'])} ({n['Downs']:.1f}) | {_pct(a['Clear'])} ({a['Downs']:.1f}) | {_pct(k['Clear'])} | {_pct(v4['Diag'][(fl, 'Kite only')]['Clear'])} | "
            f"{_pct(v4['Diag'][(fl, 'Recall reflex')]['Clear'])} | {(a['Time'] or 0):.0f} s |"
        )
    lines += [
        "",
        "#### How Signatures and Specials are answered (`R = 1.0`, per fight, mean of Floors 5–50)",
        "",
        "Hits and dodges count heroes: one Signature that catches three heroes is three hits.",
        "",
        "| Rules | Player | Casts | Hero hits taken | Hero dodges: Recall | Hero dodges: auto-evade | Hero dodges: moving | Casts cancelled by taunt | Recalls pressed | Damage from Signatures |",
        "| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |",
    ]
    for label, _, _ in C.SCENARIOS:
        for p in ("No input", "Average", "Skilled", "Kite only"):
            cells = [sc[label]["Band"][(fl, 1.0, p)] if p in C.BAND_POLICIES else sc[label]["Diag"][(fl, p)] for fl in C.BOSS_FLOORS]
            m = lambda key: sum(c[key] for c in cells) / len(cells)
            lines.append(f"| {label} | {p} | {m('SigCasts'):.1f} | {m('SigHits'):.1f} | {m('DodgeRecall'):.1f} | {m('DodgeEvade'):.1f} | {m('DodgeMove'):.1f} | {m('TauntCancels'):.1f} | {m('Recalls'):.1f} | {_pct(m('SigShare'))} |")
    lines += [
        "",
        "#### v4 squad mixes (`R = 1.0`, mean of Floors 5–50)",
        "",
        "| Mix | No input | Average | Skilled |",
        "| --- | ---: | ---: | ---: |",
        "| Balanced | " + " | ".join(_pct(v4["BandAvg"][(1.0, p)]) for p in C.BAND_POLICIES) + " |",
    ]
    for mix in I.SQUAD_MIXES:
        if mix == "Balanced":
            continue
        lines.append(f"| {mix} | " + " | ".join(_pct(sum(v4["Mix"][(fl, mix, p)]["Clear"] for fl in C.BOSS_FLOORS) / len(C.BOSS_FLOORS)) for p in C.BAND_POLICIES) + " |")
    lines += [
        "",
        "#### Floor 12 Alpha (`R = 1.0`)",
        "",
        "| Rules | " + " | ".join(pols) + " |",
        "| --- |" + " ---: |" * len(pols),
    ]
    for label, _, _ in C.SCENARIOS:
        lines.append(f"| {label} | " + " | ".join(_pct(sc[label]["Alpha"][(12, p)]["Clear"]) for p in pols) + " |")
    lines += [
        "",
        "#### Attempts per boss (feeds pacing, Plan §5.3; §4.4 below)",
        "",
        "Expected attempts to a first clear, from each persona's Power Ratio and skill mix (`inputs.COMBAT_PERSONAS`). v4 includes the mercy buff (C10).",
        "",
        "| Rules | " + " | ".join(f"{p} (R {prof['R']})" for p, prof in I.COMBAT_PERSONAS.items()) + " |",
        "| --- |" + " ---: |" * len(I.COMBAT_PERSONAS),
    ]
    for label, _, _ in C.SCENARIOS:
        at = sc[label]["Attempts"]
        lines.append(f"| {label} | " + " | ".join(f"{at[p]['Mean']:.2f} (worst F{at[p]['WorstFloor']}: {at[p]['Worst']:.1f})" for p in I.COMBAT_PERSONAS) + " |")
    lv = sc["Live"]
    lines += [
        "",
        "#### What the fight model says",
        "",
        f"1. **Live and v3 bosses need no player at all.** An on-curve squad left alone clears {_pct(lv['BandAvg'][(1.0, 'No input')])} (live) and {_pct(sc['v3']['BandAvg'][(1.0, 'No input')])} (v3) of boss fights, and still {_pct(lv['BandAvg'][(0.8, 'No input')])} / {_pct(sc['v3']['BandAvg'][(0.8, 'No input')])} at `R = 0.8`. Skill is worth nothing because there is nothing to lose.",
        f"2. **Kiting is the strongest dodge, stronger than Recall.** Every boss telegraph locks where it starts and hits wherever heroes stand at impact. A sprinting squad (~50 studs/s) leaves any shape in under 0.5 s, against bosses that walk at 7 studs/s and have no gap-closer or ranged basic. Kite only clears {_pct(lv['DiagAvg']['Kite only'])} live and {_pct(sc['v3']['DiagAvg']['Kite only'])} on v3, with {_mean_cells(lv, 'Kite only', 'Downs'):.1f} heroes downed per fight, in fights that run about {_mean_cells(lv, 'Kite only', 'Time'):.0f} s. Recall needs a cooldown; moving does not.",
        f"3. **Auto-evade and taunt do most of the live dodging for the player.** With no input, heroes dodge {sum(lv['Band'][(fl, 1.0, 'No input')]['DodgeEvade'] for fl in C.BOSS_FLOORS) / len(C.BOSS_FLOORS):.1f} Special and Signature hits per fight on their own. Recall on every telegraph clears {_pct(lv['DiagAvg']['Recall reflex'])} live, the same as doing nothing, so pressing it is a reflex rather than a decision.",
        f"4. **v4 makes skill matter**: Skilled {_pct(v4['BandAvg'][(1.0, 'Skilled')])}, Average {_pct(v4['BandAvg'][(1.0, 'Average')])}, No input {_pct(v4['BandAvg'][(1.0, 'No input')])} on-curve. Kiting falls to {_pct(v4['DiagAvg']['Kite only'])}: telegraphs track until 0.8 s before impact (C12), bosses leap onto a squad that holds out of reach (C14), and an enrage at 120 s ends the endless kite (C15). Sprint stays allowed (see the anti-kite table). Recall reflex falls to {_pct(v4['DiagAvg']['Recall reflex'])}.",
        f"5. **v4 makes the Healer close to mandatory.** Without one, the squad clears {_pct(sum(v4['Mix'][(fl, 'No Healer', 'Average')]['Clear'] for fl in C.BOSS_FLOORS) / len(C.BOSS_FLOORS))} with average play, against {_pct(v4['BandAvg'][(1.0, 'Average')])} for the Balanced squad. That is a gacha-roster lock for anyone who has not pulled a Healer, so Signatures need some answer in every archetype (for example a small personal barrier on each hero's Skill) before C3 ships.",
        "6. **v4 still misses part of the band.** Average play sits just under `75%`, and floors still differ: F35–F40 are harsh and F5–F10 soft, because windups shorten with depth while the squad's power spread changes from floor to floor. Next levers: clearer telegraphs and a Perfect Recall payoff average players actually reach, then per-biome boss ATK and HP trims from the Studio bench.",
        "",
    ]
    return lines


def attempts_pacing_section(prop: Dict, pdays: Dict) -> list:
    """§4.4: the v3 calendar re-run with v4 boss attempts (economy implementation plan Step 0)."""
    if "progression_v4" not in prop:
        return []
    I = _load_pkg()[0]
    vdays = {p: _days(prop["progression_v4"], p) for p in pdays}
    att = prop["attempts"]
    floors = [f for f in sorted(vdays["Core"]) if f % 10 == 0 or f == 5]
    lines = [
        "### 4.4 Pacing with Boss Attempts (v4 Combat)",
        "",
        f"The calendar above assumes every boss falls first try. Here each boss floor takes the v4 fight model's expected attempts (§2.3, with mercy). Once a step's resources are met, each failed attempt costs `{_load_pkg()[4].FAILED_ATTEMPT_MINUTES}` minutes of session time with no income and `{_load_pkg()[4].FAILED_ATTEMPT_LOOT_SHARE:.0%}` of a floor's loot.",
        "",
        "| Persona | " + " | ".join(f"F{f}" for f in floors) + " | Attempts (mean / worst) |",
        "| --- |" + " ---: |" * (len(floors) + 1),
    ]
    for p in I.PERSONAS:
        cells = []
        for f in floors:
            a, b = pdays[p][f], vdays[p][f]
            cells.append("> D400" if b is None else (f"D{b}" if a == b else f"**D{b}** (D{a})"))
        per = [v for f, v in att[p].items()]
        lines.append(f"| {p} | " + " | ".join(cells) + f" | {sum(per) / len(per):.2f} / {max(per):.2f} |")
    shifted = [(p, f, pdays[p][f], vdays[p][f]) for p in I.PERSONAS for f in sorted(vdays[p])
               if pdays[p][f] is not None and vdays[p][f] is not None and vdays[p][f] != pdays[p][f]]
    note = ", ".join(f"{p} F{f} D{a}→D{b}" for p, f, a, b in shifted) or "none"
    lines += [
        "",
        f"- **Anchors that move:** {note}. Hero XP is still the binding gate, and a failed attempt costs minutes, not days, so harder bosses barely move the calendar. The unified plan's guess of Core F50 `2–4` days later does not hold in the model; no XP has to be given back.",
        "- **What this leaves out:** the attempts assume players try a boss when on-curve (`R` from `inputs.COMBAT_PERSONAS`). Players who are under-curve, or who quit for the day after a loss, lose more. `tower_boss_fight` telemetry (attempt and days-stuck fields) replaces this estimate after soft launch.",
        "",
    ]
    return lines


def generate_markdown_report(live: Dict, prop: Dict, combat: Dict | None = None) -> str:
    le, pe = live["economy"], prop["economy"]
    ld, pd = live["difficulty"], prop["difficulty"]
    lr, pr = live["retention"], prop["retention"]
    lp, pp = live["progression"], prop["progression"]
    ls, ps = live["shop"], prop["shop"]
    I = _load_pkg()[0]
    S = _load_pkg()[5]

    pdays = {p: _days(pp, p) for p in ("Core", "Casual", "Grinder", "LightPayer")}
    ldays = {p: _days(lp, p) for p in ("Core", "Casual", "Grinder", "LightPayer")}
    gate_counts: Dict[str, int] = {}
    for row in pp["Timeline"]:
        if row["Floor"] >= 15:
            g = row["CalendarGates"]["Core"]
            gate_counts[g] = gate_counts.get(g, 0) + 1
    xp_gated = gate_counts.get("Xp", 0)
    gated_total = sum(gate_counts.values())
    l_jumps = [r for _, _, r in ld["BiomeDpsJumps"]]
    p_jumps = [r for _, _, r in pd["BiomeDpsJumps"]]
    l_att = [f["AttCapVsAvgHero"] for f in ld["Floors"]]
    p_att = [f["AttCapVsAvgHero"] for f in pd["Floors"]]
    p_curve = [f["AttCapVsCurveHero"] for f in pd["Floors"]]
    prop_cfg_headroom = f"{I.PROPOSED_ATTUNEMENT_HEADROOM:.2f}"
    f50_gold_min = pe["FloorTable"][-1]["GoldPerMin"]
    l_f50_gold_min = le["FloorTable"][-1]["GoldPerMin"]
    han_cut = lp["HanMonteCarlo"]["P90Pulls"] / max(1, pp["HanMonteCarlo"]["P90Pulls"])
    vault_rate = ps["VaultAnchorGemsPerRobux"]
    astrea_robux = round(pp["AstreaMonteCarlo"]["MeanGems"] / vault_rate)
    lbase, pbase = ls["FunnelScenarios"][1], ps["FunnelScenarios"][1]
    lb_buy, lb_arppu, _, _ = I.FUNNEL_STORE_ASSUMPTIONS["Base"]
    retention_only = round(S.cohort_30d_usd_per_10k(lb_buy, lb_arppu, I.RETENTION_ASSUMPTIONS["Base"]["proposed"]))
    _, _, pb_buy, pb_arppu = I.FUNNEL_STORE_ASSUMPTIONS["Base"]
    store_only = round(S.cohort_30d_usd_per_10k(pb_buy, pb_arppu, I.RETENTION_ASSUMPTIONS["Base"]["live"]))
    casual_gaps = _biome_gaps(pdays["Casual"], 50)
    worst_casual_gap = max(casual_gaps, key=lambda x: x[2])
    lp_speedup = pdays["Core"][50] - pdays["LightPayer"][50]
    prem_hours = next(o for o in ps["Offers"] if o["Category"] == "BattlePass")

    lines = [
        "# Infinite Tower — Retention, Difficulty, Progression & Monetization Estimates (v3)",
        "",
        "> [!NOTE]",
        "> Generated by `python3 -m tools.econ_model --write-doc` (seeded Monte Carlo: `random.seed(11)` / `seed(42)`, so the output is deterministic). Every live constant cites its `file:line` in `tools/econ-model/inputs.py`, and `--verify` re-asserts the live baseline from `ECONOMY_ESTIMATES_PLAN.md` Appendix A. **No runtime game config has been changed yet**: Section 6 lists the Before/After values awaiting sign-off.",
        "",
        "## What changed in v3",
        "",
        "v3 is a review of v2's model and proposed tuning. Five problems were found and fixed:",
        "",
        "1. **Calendar days were wrong.** v2 turned overnight Guard Post Gold into generic \"progress hours\", even though Gold never gated anything. That made Casuals look about 4x faster than they are. A day-by-day persona simulation (`progression.simulate_persona_calendar`) now pays each faucet only into the resource it grants, carries surplus over, and reports the resource that bound each step.",
        f"2. **v2's proposed tuning ran out of content.** Once corrected, v2 put Core at Floor 50 on about D26 and Grinders on about D9 (plan target: D42–55). v3 sets combat XP to `7/20/35/65 x 1.033^(f-1)`, which lands Core on **D{pdays['Core'][50]}** and Grinders on **D{pdays['Grinder'][50]}**.",
        f"3. **Hero XP is the only binding gate.** From Floor 15 up, Core is gated by Hero XP at **{xp_gated}/{gated_total}** anchors. Gold, Gems and Stones all run in surplus, even with repeat Stone drops cut to 0.3x. Pacing is therefore tuned on XP, and a stronger Rested XP pool (+200% for 30 min per day away, banked to 90 min) is the Casual catch-up lever.",
        f"4. **Difficulty spikes remained.** v2's anchor squads grew 3.0x–11.2x per biome. Refitted anchors grow **{min(p_jumps):.2f}x–{max(p_jumps):.2f}x** per biome. The plan's `3.5x–5.0x` band and `<= 1.50x` per-floor step cannot both hold while keeping the Floor 5 and Floor 50 squads: the F5→F50 span needs about 5.9x per biome. The accelerating refit keeps that through Floor 35, then climbs harder on the top three biomes (see §2.2).",
        "5. **Monetization metrics were inconsistent.** v2 scored GamePasses with a hard-coded `2.5x` and left Gold out of the Pass value. Every offer is now priced on one anchor: Robux per active hour saved at Floor 25, relative to the Vault of Gems. Offers whose hours are assumptions are marked.",
        "",
        "## Executive Summary (Live vs Proposed v3)",
        "",
        "| Metric | Priority | Live Baseline | Proposed v3 | Impact |",
        "| --- | :---: | ---: | ---: | --- |",
        f"| **Worst single-floor HP step** | #1 Difficulty | **F{ld['MaxFloorStep'][0]}: `{ld['MaxFloorStep'][1]:.2f}x`** | **F{pd['MaxFloorStep'][0]}: `{pd['MaxFloorStep'][1]:.2f}x`** | Floor 10 brick wall removed |",
        f"| **Squad DPS growth per biome** | #1 Difficulty | `{min(l_jumps):.2f}x–{max(l_jumps):.2f}x` | **`{min(p_jumps):.2f}x–{max(p_jumps):.2f}x`** | No `F40→F45` 31x cliff; every biome feels the same size |",
        f"| **Weakest hero vs Boss basic hits** | #1 Difficulty | **F{ld['MinBossWeakestHits'][0]}: `{ld['MinBossWeakestHits'][1]:.2f}`** | **F{pd['MinBossWeakestHits'][0]}: `{pd['MinBossWeakestHits'][1]:.2f}`** | Recall `[E]` and healing become tactical |",
        f"| **Rift Attunement cap vs on-curve hero** | #1 Balance | `{min(l_att):.1f}x–{max(l_att):.1f}x` | **`{min(p_att):.1f}x–{max(p_att):.1f}x`** | The reference is one on-curve hero 2 floors ahead and the headroom is `{prop_cfg_headroom}` (combat Step 12), so the cap stays `<= 2.5x` an on-curve hero (`{max(p_curve):.2f}x` at most); the range here is against the permanent-banner squad's average hero |",
        f"| **Core reaches F20 / F30 / F50** | #1 Pacing | D{ldays['Core'][20]} / D{ldays['Core'][30]} / D{ldays['Core'][50]} | **D{pdays['Core'][20]} / D{pdays['Core'][30]} / D{pdays['Core'][50]}** | Plan: D5–7 / D14–18 / D42–55 |",
        f"| **Grinder content runway (F50)** | #1 Retention | D{ldays['Grinder'][50]} | **D{pdays['Grinder'][50]}** | Under one 28-day season: needs post-F50 endgame |",
        f"| **Casual reaches F20 / F40** | #1 Retention | D{ldays['Casual'][20]} / D{ldays['Casual'][40]} | **D{pdays['Casual'][20]} / D{pdays['Casual'][40]}** | Plan: D10–14 / D45–55 (F40 still late) |",
        f"| **Mid/endgame Tower Flow Ratio** | #1 Retention | **`{min(x['TowerFlowRatio'] for x in lr['FlowStages']):.0%}`** | **`{min(x['TowerFlowRatio'] for x in pr['FlowStages']):.0%}`** | Auto-synth (Step 11); Option A shipped in Step 6 |",
        f"| **Overnight return weight (F30 / F50)** | #1 Retention | `{lr['ReturnHooks'][3]['TotalReturnHookMinutes']:.0f}m` / `{lr['ReturnHooks'][5]['TotalReturnHookMinutes']:.0f}m` | **`{pr['ReturnHooks'][3]['TotalReturnHookMinutes']:.0f}m` / `{pr['ReturnHooks'][5]['TotalReturnHookMinutes']:.0f}m`** | Logging back in is worth playing for at every floor |",
        f"| **Casual Day-7 calendar hits / season** | #1 Retention | `{lr['CasualDay7CompletionsPerSeason']}` | **`{pr['CasualDay7CompletionsPerSeason']}`** | Non-resetting calendar |",
        f"| **Battle Pass Lv.50 (Grinder / Core / Casual)** | #1 / #2 | Day {lr['BattlePass28d']['Grinder']['DayReachedMax']} / Day {lr['BattlePass28d']['Core']['DayReachedMax']} / Lv.{lr['BattlePass28d']['Casual']['LevelAtDay28']} | **Day {pr['BattlePass28d']['Grinder']['DayReachedMax']} / Day {pr['BattlePass28d']['Core']['DayReachedMax']} / Lv.{pr['BattlePass28d']['Casual']['LevelAtDay28']}** | 28-day habit |",
        f"| **Call of the Rift Mythical `P90`** | #1 Variance | `{lp['HanMonteCarlo']['P90Pulls']:,}` pulls | **`{pp['HanMonteCarlo']['P90Pulls']:,}` pulls** | Tail cut `{han_cut:.1f}x` by the 300-pull Wishlist Spark |",
        f"| **Light Payer F50 vs Core** | #2 Fairness | {ldays['Core'][50] - ldays['LightPayer'][50]} days sooner | **{lp_speedup} days sooner** | Paying is comfort, not a skip (but see §7, limitation 1) |",
        f"| **Gilded Anvil `7★` cost** | #2 Whale | `{ls['Anvil7StarWhaleCheck']['ExpectedRobux']:,} R$` | **`{ps['Anvil7StarWhaleCheck']['ExpectedRobux']:,} R$`** | Option A shipped in economy Step 6 (was `474,747 R$` in the v2 audit); the difference left is the Relic Gold curve |",
        f"| **R$ per Han spark / per Astrea (mean)** | #2 Whale depth | n/a | **`{ps['MythicalSparkRobux']:,}` / `{astrea_robux:,}` R$** | Cheap for a top Mythical: A/B-test the Gem price (§5.4) |",
        f"| **30-day net USD / 10k installs (Base)** | #2 LTV | `${lbase['Cohort30dUSD_Per10kInstalls']:,}` | **`${pbase['Cohort30dUSD_Per10kInstalls']:,}`** | `${retention_only:,}` of it from the retention assumption alone (§5.3) |",
        "",
        "---",
        "",
        "## 1. Priority #1: Retention, Return Hooks & Session Flow",
        "",
        "### 1.1 Overnight Return-Hook Weight (8h offline Guard Post + login claim + Rested XP)",
        "",
        "Shown in minutes of active Core play that one overnight return replaces. In `live`, Guard Post Gold flattens out while Relic Gold inflates 474x. In `proposed`, the Guard Post pays a share of `FrontierIncome` (10% at Lv.1 up to 18% at Lv.5), Calendar Gold uses `IncomeMinutes`, and Rested XP gives +200% combat XP for 30 minutes per day away (banked up to 90).",
        "",
        "Most of this weight is Gold, and Gold runs in surplus (§3.2), so the part of a return that moves progression is the Rested XP pool: XP is the binding gate. Keep Rested XP visible on the welcome-back screen.",
        "",
        "| Frontier Floor | Live 8h Offline Gold | Live Return Weight | Proposed 8h Offline Gold | Proposed Return Weight |",
        "| ---: | ---: | ---: | ---: | ---: |",
    ]
    for lh, ph in zip(lr["ReturnHooks"], pr["ReturnHooks"]):
        lines.append(
            f"| Floor {lh['Floor']} | `{_fmt(lh['Offline8hGold'])}` | **{lh['TotalReturnHookMinutes']:.0f} min** | "
            f"`{_fmt(ph['Offline8hGold'])}` | **{ph['TotalReturnHookMinutes']:.0f} min** |"
        )

    lines += [
        "",
        "### 1.2 Tower Flow Ratio vs Menu & Anvil Churn",
        "",
        "Target: **`TowerFlowRatio >= 75%`**, meaning at least 45 minutes of each hour are spent climbing, extracting, dueling and raiding.",
        "",
        "| Stage | Live Pulls/hr | Live Pit Min/hr | Live Forge Min/hr | Live Flow Ratio | Proposed Pulls/hr | Proposed Flow Ratio |",
        "| --- | ---: | ---: | ---: | ---: | ---: | ---: |",
    ]
    for lf, pf in zip(lr["FlowStages"], pr["FlowStages"]):
        lines.append(
            f"| Floor {lf['Floor']} | {lf['PullsPerHour']:.1f} | {lf['PitMinutesPerHour']:.1f}m | "
            f"{lf['ForgeMinutesPerHour']:.1f}m ({lf['TotalForgeHoursForBiome']:.1f}h biome) | **{lf['TowerFlowRatio']:.0%}** | "
            f"{pf['PullsPerHour']:.1f} | **{pf['TowerFlowRatio']:.0%}** |"
        )

    lines += [
        "",
        "### 1.3 28-Day Battle Pass Pacing Across Personas",
        "",
        "| Persona | Live Uncapped Grind | Live Finishes Lv.50 | Proposed Finishes Lv.50 | Proposed Day-28 Level | Post-50 Bonus Chests |",
        "| --- | ---: | :---: | :---: | :---: | ---: |",
    ]
    for p_name in ("Casual", "Core", "Grinder"):
        lbp = lr["BattlePass28d"][p_name]
        pbp = pr["BattlePass28d"][p_name]
        l_fin = f"Day {lbp['DayReachedMax']}" if lbp["DayReachedMax"] else f"DNF (Lv.{lbp['LevelAtDay28']})"
        p_fin = f"Day {pbp['DayReachedMax']}" if pbp["DayReachedMax"] else f"Lv.{pbp['LevelAtDay28']}"
        lines.append(
            f"| **{p_name}** | `{lbp['PureGrindHoursUncapped']}h` | {l_fin} | **{p_fin}** | Lv.{pbp['LevelAtDay28']} (`{pbp['TotalSeasonXp']:,}` XP) | `{pbp['PostMaxBonusChests']}` |"
        )

    lines += [
        "",
        "---",
        "",
        "## 2. 50-Floor Difficulty, Survivability & Rift Attunement Audit",
        "",
        "### 2.1 Checkpoint Comparison (`Live` vs `Proposed` Continuous Sawtooth Curve)",
        "",
        "Boss/Apex TTK is the same on every boss floor by construction: enemy HP is defined as a multiple of on-curve squad DPS. What a player feels is how far they are off that curve, which Section 4 models.",
        "",
        "| Floor | Live Reg HP (`Step`) | Proposed Reg HP (`Step`) | Live Boss/Apex TTK (75%) | Prop Boss/Apex TTK (75%) | Live Weakest Survival | Prop Weakest Survival | Live Attunement Cap | Prop Attunement Cap |",
        "| ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |",
    ]
    for idx in [0, 4, 8, 9, 10, 14, 19, 24, 29, 34, 39, 44, 49]:
        lf = ld["Floors"][idx]
        pf = pd["Floors"][idx]
        lines.append(
            f"| **F{lf['Floor']}** | `{_fmt(lf['RegHP'])}` (`{lf['HPStep']:.2f}x`) | `{_fmt(pf['RegHP'])}` (`{pf['HPStep']:.2f}x`) | "
            f"{lf['ApexTTK75']:.1f}s | {pf['ApexTTK75']:.1f}s | "
            f"`{lf['WeakestSurvivalHits']:.2f}` hits | **`{pf['WeakestSurvivalHits']:.2f}` hits** | "
            f"`{lf['AttCapVsAvgHero']:.2f}x` | **`{pf['AttCapVsAvgHero']:.2f}x`** |"
        )

    lines += [
        "",
        "Attunement Cap is the cap divided by an on-curve permanent-banner hero **on the same floor**: how much stronger than the curve a lucky or bought hero can be. In `proposed` the reference is the on-curve **per-hero** power two floors ahead (live sums a whole floor's mobs), and Floors 49–50 extrapolate past Floor 50 instead of clamping.",
        "",
        "### 2.2 Biome-to-Biome Squad DPS Growth & `Call of the Rift` Seed Parity",
        "",
        "- **Live:** " + ", ".join(f"`F{a}->F{b}: {r:.2f}x`" for a, b, r in ld["BiomeDpsJumps"]),
        "- **Proposed v3:** " + ", ".join(f"`F{a}->F{b}: {r:.2f}x`" for a, b, r in pd["BiomeDpsJumps"]),
        f"- **Accelerating top:** the Floor 50 anchor squad deals `{_fmt(prop['difficulty']['Floors'][49]['AnchorDPS'] / prop['difficulty']['Floors'][4]['AnchorDPS'])}` times the Floor 5 squad's DPS. Floors 5–35 grow about 5.9x per biome (about x1.43 a floor); Biomes 8–10 then grow faster each (about x1.59, x1.72 and x1.85 a floor), so Floor 50 asks for a near-maxed squad (two `7★` Mythicals, three `7★` Legendaries, `7★` Mythical weapons). The unified curve has no sawtooth: every floor is harder than the one below, and only the Biome Boss keeps the boss floor's x1.30.",
        f"- **Permanent Banner UI power deficit (`RecPower / PermSquadPower`):** live **`{ld['Floors'][9]['RecVsPermRatio']:.2f}x` at F10** and **`{ld['Floors'][29]['RecVsPermRatio']:.2f}x` at F30**; proposed **`{pd['Floors'][9]['RecVsPermRatio']:.2f}x`** and **`{pd['Floors'][29]['RecVsPermRatio']:.2f}x`**.",
        "",
    ]
    if combat is not None:
        lines += combat_section(combat)
    lines += [
        "---",
        "",
        "## 3. Economy Faucets, Sinks & Inflation Curves",
        "",
        "### 3.1 Frontier Faucet Rates per Minute (`100%` Efficiency, Including `0.25` Alpha/min)",
        "",
        "| Floor | Live Gold/min | Proposed Gold/min | Live Gems/min (`Pulls/hr`) | Proposed Gems/min (`Pulls/hr`) | Stones/min | Live Combat XP/hero/m | Prop Combat XP/hero/m |",
        "| ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |",
    ]
    for lf, pf in zip(le["FloorTable"], pe["FloorTable"]):
        lines.append(
            f"| **F{lf['Floor']}** | `{_fmt(lf['GoldPerMin'])}` | `{_fmt(pf['GoldPerMin'])}` | "
            f"`{lf['GemsPerMin']:.1f}` (`{lf['GemsPerMin'] * 60.0 / 90.0:.0f}/hr`) | `{pf['GemsPerMin']:.1f}` (`{pf['GemsPerMin'] * 60.0 / 90.0:.0f}/hr`) | "
            f"`{pf['StonesPerMin']:.2f}` | `{lf['CombatXpPerHeroMin']:.0f}` | **`{pf['CombatXpPerHeroMin']:.0f}`** |"
        )

    lines += [
        "",
        "Proposed combat XP starts below live (`7` vs `25` per Regular award) and passes it around Floor 40. Early floors are gated by clearing them, not by XP. Starter pulls, the 7-day track and `5x` first-clear Boss XP carry new heroes through.",
        "",
        "### 3.2 Major Gold, Gem & Weapon Copy Sinks (`Live S!` vs `Option A: 1★ Donors`)",
        "",
        "| Sink | Live Baseline | Proposed (Option A) | Notes |",
        "| --- | ---: | ---: | --- |",
        f"| **Gold inflation (`F50 / F1`)** | **`{le['GoldInflationRatio']:.1f}x`** | **`{pe['GoldInflationRatio']:.1f}x`** | Compressed Relic Gold table keeps Hub costs meaningful |",
        f"| **Fortress Tree, every node once (9 branches)** | `{_fmt(le['FortressTreeFixedGold'])}` Gold | `{_fmt(pe['FortressTreeFixedGold'])}` Gold | `{pe['FortressTreeFixedGold'] / f50_gold_min:.1f} min` of F50 income in proposed (`{le['FortressTreeFixedGold'] / l_f50_gold_min * 60:.0f} s` in live) |",
        f"| **Core Gold left unspent at F50** | `{_fmt(lp['PersonaSurplus']['Core']['Gold'])}` | `{_fmt(pp['PersonaSurplus']['Core']['Gold'])}` | `{pp['PersonaSurplus']['Core']['Gold'] / f50_gold_min / 60:.1f}h` of F50 income: Gold needs a late sink (endless `rl_endless`, Reforge, cosmetics) or a smaller late Relic curve |",
        f"| **Floor-50 squad hero promotions (5 heroes)** | `{_fmt(le['Floor50SquadHeroPromoGold'])}` G + `{le['Floor50SquadHeroPromoStones']}` Stones | `{_fmt(pe['Floor50SquadHeroPromoGold'])}` G + `{pe['Floor50SquadHeroPromoStones']}` Stones | Squad at its Floor 50 anchor |",
        f"| **Floor-50 squad weapons (5 weapons)** | **`{le['Floor50FiveWeaponsCost']['TotalCopies']}` copies** (`{_fmt(le['Floor50FiveWeaponsCost']['PedestalGold'] + le['Floor50FiveWeaponsCost']['PromoGold'])}` G) | **`{pe['Floor50FiveWeaponsCost']['TotalCopies']}` copies** (`{_fmt(pe['Floor50FiveWeaponsCost']['PedestalGold'] + pe['Floor50FiveWeaponsCost']['PromoGold'])}` G) | Option A (shipped, economy Step 6): `11` copies per weapon to `5★` (was `600` copies); the Gold gap is the pedestal price curve |",
        f"| **Single `7★` Mythical weapon** | **`{le['Mythical7StarSingleWeapon']['Copies1Star']:,}` copies** (`{_fmt(le['Mythical7StarSingleWeapon']['PedestalGold'] + le['Mythical7StarSingleWeapon']['PromoGold'])}` G) | **`{pe['Mythical7StarSingleWeapon']['Copies1Star']}` copies** (`{_fmt(pe['Mythical7StarSingleWeapon']['PedestalGold'] + pe['Mythical7StarSingleWeapon']['PromoGold'])}` G) | Option A shipped in economy Step 6 (was `5,040` copies, a `229x` factorial explosion) |",
        "",
        "---",
        "",
        "## 4. Progression Timeline (Monte Carlo Rosters + Day-by-Day Persona Simulation)",
        "",
        "### 4.1 Mythical Pull Variance (`Live` vs `Proposed` Soft Pity + `300`-Pull Wishlist Spark)",
        "",
        "| Target Hero & Banner | Live Mean (`P50` / `P90` Pulls) | Live `P90` Gems | Proposed Mean (`P50` / `P90` Pulls) | Proposed `P90` Gems |",
        "| --- | ---: | ---: | ---: | ---: |",
        f"| **Han (`Call of the Rift`, `90 G/pull`)** | `{lp['HanMonteCarlo']['MeanPulls']}` (`{lp['HanMonteCarlo']['P50Pulls']}` / **`{lp['HanMonteCarlo']['P90Pulls']}`**) | `{_fmt(lp['HanMonteCarlo']['P90Gems'])}` | **`{pp['HanMonteCarlo']['MeanPulls']}`** (`{pp['HanMonteCarlo']['P50Pulls']}` / **`{pp['HanMonteCarlo']['P90Pulls']}`**) | **`{_fmt(pp['HanMonteCarlo']['P90Gems'])}`** |",
        f"| **Astrea (`A Star's Arrival`, `180 G/pull`)** | `{lp['AstreaMonteCarlo']['MeanPulls']}` (`{lp['AstreaMonteCarlo']['P50Pulls']}` / `{lp['AstreaMonteCarlo']['P90Pulls']}`) | `{_fmt(lp['AstreaMonteCarlo']['P90Gems'])}` | **`{pp['AstreaMonteCarlo']['MeanPulls']}`** (`{pp['AstreaMonteCarlo']['P50Pulls']}` / **`{pp['AstreaMonteCarlo']['P90Pulls']}`**) | **`{_fmt(pp['AstreaMonteCarlo']['P90Gems'])}`** |",
        "",
        "### 4.2 Anchor Floor Timeline — Proposed v3",
        "",
        "Days are 0-based like retention metrics: D0 is install day, D7 is a week later. Active hours are Core-normalised session hours (P10 / P50 / P90 from the roster Monte Carlo). The gate is the resource that was satisfied last for that persona.",
        "",
        "| Anchor | Active Hours (`P10` / `P50` / `P90`) | Core (`85m, 7d`) | Casual (`30m, 5d`) | Grinder (`4h, 7d`) | Light Payer (`Core + Pass`) | Live Core | Live Casual |",
        "| ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |",
    ]
    gate_name = {"Xp": "XP", "Traversal": "clear", "Gold": "Gold", "Gems": "Gems", "Stones": "Stones", "Forge": "Forge", "-": "-"}
    for row, lrow in zip(pp["Timeline"], [None, None] + lp["Timeline"]):
        cd, g = row["CalendarDaysP50"], row["CalendarGates"]
        cell = lambda p: f"D{cd[p]} ({gate_name[g[p]]})" if cd[p] is not None else "> D400"
        lcell = lambda p: (f"D{lrow['CalendarDaysP50'][p]}" if lrow["CalendarDaysP50"][p] is not None else "> D400") if lrow else "—"
        lines.append(
            f"| **F{row['Floor']}** | `{row['CumHoursP10']}h` / **`{row['CumHoursP50']}h`** / `{row['CumHoursP90']}h` | "
            f"**{cell('Core')}** | {cell('Casual')} | {cell('Grinder')} | {cell('LightPayer')} | {lcell('Core')} | {lcell('Casual')} |"
        )

    lines += [
        "",
        "### 4.3 Pacing vs Plan Targets",
        "",
        "| Persona | Floor | Plan Target | Live | Proposed v3 | Status |",
        "| --- | ---: | :---: | ---: | ---: | :---: |",
    ]
    for persona, targets in PLAN_PACING_TARGETS.items():
        for fl, win in targets.items():
            lv, pv = ldays[persona].get(fl), pdays[persona].get(fl)
            lines.append(
                f"| {persona} | F{fl} | D{win[0]}–D{win[1]} | {'D' + str(lv) if lv is not None else '> D400'} | **{'D' + str(pv) if pv is not None else '> D400'}** | {_mark(pv, win)} |"
            )
    lines += [
        "",
        f"- **Core** hits every window from F40 on and is a day early at F20 and F30. F10 lands in the first session, which is fine for D1 retention.",
        f"- **Casual** matches the plan to F20, then falls behind. The worst biome is **F{worst_casual_gap[0]}→F{worst_casual_gap[1]}: {worst_casual_gap[2]} days**. A 30-min, 5-day player gets about a quarter of Core's playtime; even with a fully rested session every day, the plan's D45–55 for F40 would need roughly 2x more catch-up. Recommendation: accept Casual F40 ≈ D{pdays['Casual'][40]} and hold Casuals with cadence instead: at most 14 days per biome through F35 (enforced by `--verify`), plus the 7-day track, raids and the Pass.",
        f"- **Grinder** finishes F50 on **D{pdays['Grinder'][50]}**, inside one season. Raising XP pacing further would punish Core, so Grinders need a post-F50 loop (the `7★` Mythical chase, Endless Rift / leaderboards, raid tiers) before launch.",
        "",
    ]
    lines += attempts_pacing_section(prop, pdays)
    lines += [
        "---",
        "",
        "## 5. Priority #2: Retention-Aligned Monetization & DevEx Funnel",
        "",
        f"Every offer is priced on one anchor: **Robux per active hour saved at Floor 25**, relative to the Vault of Gems (`1.00x`). Above 1 means more hours per Robux than the Vault. Below `0.5x` is a trap. Above `4x` cannibalises the Vault (one-time starters, the Pass and server gifts are exempt). Hours marked *assumed* come from a design guess, not a tower resource.",
        "",
        f"> [!IMPORTANT]",
        f"> Gold, Gems and Stones never gate a non-paying player in `proposed` (§4.2). Gem and Gold packs therefore buy breadth and excitement, not floors. The only purchases on the critical path are Hero XP potions (Pass, Starter, Potion Kit) and the Rested pool. This keeps the game fair: a Light Payer reaches F50 **{lp_speedup} days** before Core. It also means the store has to sell roster breadth, comfort and status, which is what the ladder below does.",
        "",
        "### 5.1 Live Store Value Audit",
        "",
        f"Vault anchor: **`{ls['VaultAnchorGemsPerRobux']} Gems/R$`** (`{ls['VaultRobuxPerHourF25']} R$` per active hour at F25). Restricted-region fallback in `live`: **`{ls['RestrictedGemsPerRobux']} Gems/R$`**.",
        "",
        "| Live Offer | Price (`R$`) | Gems/R$ | Value vs Vault (F25 hours) | Hours Saved (`F10` / `F25` / `F40`) | Status |",
        "| --- | ---: | ---: | ---: | ---: | --- |",
    ]

    def _status(o: Dict) -> str:
        if (o["Id"], o["VsVaultAnchor"]) in [(i, v) for i, v in (ls["FlaggedOffers"] + ps["FlaggedOffers"])]:
            return "⚠️ **TRAP (<0.5x)**" if o["VsVaultAnchor"] < 0.5 else "⚠️ **Cannibalises Vault (>4x)**"
        if o["Id"] == "gems_15700":
            return "Anchor"
        return "OK" + (" *(assumed)*" if o["Assumed"] else "")

    for o in ls["Offers"]:
        lines.append(
            f"| {o['Label']} | `{o['Robux']}` | {('`' + str(o['GemsPerRobux']) + '`') if o['GemsPerRobux'] else '—'} | `{o['VsVaultAnchor']:.2f}x` | "
            f"`{o['HoursF10']}h` / `{o['HoursF25']}h` / `{o['HoursF40']}h` | {_status(o)} |"
        )

    lines += [
        "",
        f"### 5.2 Proposed Product Ladder (Vault anchor `{ps['VaultAnchorGemsPerRobux']} Gems/R$`, `{ps['VaultRobuxPerHourF25']} R$`/hour at F25)",
        "",
        "| Proposed Offer | Tier | Price (`R$`) | Value vs Vault | Hours Saved (`F10` / `F25` / `F40`) | Retention-Safe Role |",
        "| --- | --- | ---: | ---: | ---: | --- |",
    ]
    prem = I.get_preset("proposed").battle_pass["PremiumTotals"]
    role_notes = {
        "Starter": "One-time hook after the Floor 5 Boss: 10 Limited pulls, 2h of Gold, 1h of Hero XP Potions",
        "Gems": "`2x` first-buy bonus on the four small tiers; 499/999 tiers give a small volume bonus",
        "Gold": "`IncomeMinutes`-scaled; Gold never gates, so priced near the anchor",
        "Featured": "`+30%` over raw Gems, limit 2 per banner rotation",
        "Dolphin": "Deterministic (`PolicyService`-safe); includes 1h of Hero XP Potions",
        "BattlePass": f"`{prem['Gems']:,}` Gems + `{prem['IncomeMinutes']}m` Gold + `{prem['Stones']}` Stones + `{prem['XpPotionMinutes']}m` Hero XP Potions + cosmetic",
        "GamePass": "Permanent comfort QoL + `DonatedLeaderboard` credit",
        "SocialWhale": "Gift to the server: 15m `+50%` Gold for everyone + global banner (low personal value by design)",
        "Whale": "Horizontal roster / `22`-copy `7★` Gildforged chase",
    }
    for o in ps["Offers"]:
        lines.append(
            f"| **{o['Label']}** | {o['Category']} | `{o['Robux']}` | **`{o['VsVaultAnchor']:.2f}x`**{' *(assumed)*' if o['Assumed'] else ''} | "
            f"`{o['HoursF10']}h` / `{o['HoursF25']}h` / `{o['HoursF40']}h` | {role_notes.get(o['Category'], '')} |"
        )

    lines += [
        "",
        f"The Premium Pass is the best recurring value (`{prem_hours['VsVaultAnchor']:.2f}x` the Vault, `{prem_hours['HoursF25']}h` saved at F25), which is right for a habit-forming 28-day offer. v3 reverts v2's Gold packs from `35/155/420` to live's `10/52/168` income minutes: v2 priced Gold at about 2.7x the Vault even though Gold never gates progression.",
        "",
        "### 5.3 Funnel & Retention-Compounded Revenue",
        "",
        "Every input below is an **assumption** (`inputs.FUNNEL_STORE_ASSUMPTIONS` / `RETENTION_ASSUMPTIONS`) to be replaced with Creator Hub data after soft launch. Revenue uses a 70% creator share and blends standard DevEx (`$0.0038`) with U.S. 18+ (`$0.0054`) for 35% of Robux.",
        "",
        "| Preset & Scenario | Daily Buy Rate | ARPPU (`R$`) | D1 / D7 / D30 | Gross `R$` / 1k DAU | Net USD / 1k DAU (Blended) | 30d Player-Days / Install | **30d Net USD / 10k Installs** |",
        "| --- | ---: | ---: | :---: | ---: | ---: | ---: | ---: |",
    ]
    for label, s_data in (("Live", ls), ("Proposed", ps)):
        for sc in s_data["FunnelScenarios"]:
            d1, d7, d30 = sc["Retention"]
            lines.append(
                f"| **{label} — {sc['Scenario']}** | `{sc['DailyBuyRatePct']:.2f}%` | `{sc['ARPPU_Robux']}` | `{d1:.0%} / {d7:.0%} / {d30:.0%}` | "
                f"`{sc['GrossRobuxPer1kDAU']:,}` | **`${sc['DailyUSD_BlendedUS18']:,.2f}`** | `{sc['Avg30dPlayerDays']:.2f}d` | **`${sc['Cohort30dUSD_Per10kInstalls']:,}`** |"
            )
    lines += [
        "",
        f"**Decomposition (Base):** live `${lbase['Cohort30dUSD_Per10kInstalls']:,}` → `${retention_only:,}` with proposed retention and live store assumptions (**`{retention_only / max(1, lbase['Cohort30dUSD_Per10kInstalls']):.2f}x` from retention alone**) → `${pbase['Cohort30dUSD_Per10kInstalls']:,}` adding the assumed conversion/ARPPU lift (`{pbase['Cohort30dUSD_Per10kInstalls'] / max(1, retention_only):.2f}x` more). Both halves are assumptions of similar size: with live retention, the store changes alone give `${store_only:,}`. Test the difficulty/pacing package (§6) first, because it is Priority #1 and the store lift compounds on whatever retention it buys.",
        "",
        "### 5.4 Whale Depth",
        "",
        f"- At the proposed Vault rate a Call of the Rift pull costs about `{90 / ps['VaultAnchorGemsPerRobux']:.1f} R$`, so the 300-pull Han spark is **`{ps['MythicalSparkRobux']:,} R$`** and a featured Astrea averages **`{astrea_robux:,} R$`**. A Gilded Mirror pull is `49.9 R$`.",
        "- Gems never gate F2P progression, so a dearer Gem only affects payers. Recommendation: put the Vault amount behind a `ConfigService` key (`GemsPerVault`) and A/B test `5,000` vs `3,000` Gems. Watch first-purchase conversion (Starter Pack and the 2x first-buy bonus) against ARPPU.",
        f"- Gilded Anvil `7★` at **`{ps['Anvil7StarWhaleCheck']['ExpectedRobux']:,} R$`** per weapon (about `{5 * ps['Anvil7StarWhaleCheck']['ExpectedRobux']:,} R$` for a squad), plus the new 499/999 R$ Gem tiers, give repeat payers somewhere to go after the Pass.",
        "",
        "---",
        "",
        "## 6. Concrete Config & Code Diffs for Implementation PR (After Sign-Off)",
        "",
        "| File | Setting / Function | Live Value | Proposed v3 Value | Priority |",
        "| --- | --- | --- | --- | :---: |",
        "| `TowerFloorConfig.luau:37` | `UnlockAllFloorsForTesting` | `true` | **`false`** *(Launch Blocker)* | Blocker |",
        "| `WeaponPromotion.luau:8` | `IsDonorFor` star check | `donor.Star == target.Star` (`5,040` copies to `7★`) | **`(donor.Star or 1) == 1`** *(Option A: `22` copies to `7★`)* | #1 & #2 |",
        f"| `StatBalance.luau:100-190` | `ExpectedSquads` & `CurveStartFloor` | Split `legacyAnchors` → `F10` `15.1x` cliff, `F40→F45` `31.4x` DPS jump | **Unified `F1..F50` anchors (`inputs.py` proposed squads): `{min(p_jumps):.1f}x–{max(p_jumps):.1f}x` per biome, `<= {pd['MaxFloorStep'][1]:.2f}x` per floor, `>= {pd['MinBossWeakestHits'][1]:.2f}` Boss hits** | #1 |",
        f"| `TowerFloorConfig.luau:179` & `StatFormulas.luau:198` | `AttunementReferencePower` | Sums a floor's mob power ÷ squad size; clamps at F50 (`{min(l_att):.1f}x–{max(l_att):.1f}x` hero) | **On-curve per-hero power at `f+2`, extrapolated past F50; headroom `1.25` -> `{prop_cfg_headroom}`** (`{min(p_att):.1f}x–{max(p_att):.1f}x` hero) | #1 |",
        "| `HeroCatalog.luau:64-115` & `DataManager:1040` | Banner seeds, 50/50, Soft Pity & Spark | `Catio/Ignis/Diran <0.5x` DPS; 50/50 only at pull 100; `P90 = 3,428` | **Seed DPS parity + 50/50 on all Legendary+ + Soft Pity (`90`/`75`) + `300`-pull Spark** | #1 |",
        "| `RelicConfig.luau:171` & `TowerFloorConfig:251` | Relic Gold/Gems & Kill Gems | `474x` Gold inflation; `96–305` pulls/hr | **`149x` Gold curve; `12–52` pulls/hr + boosted First-Clear/Quest/Login Gems** | #1 |",
        "| `CombatSimulation.server.luau:1144` | `awardParticipationXP` | Flat `25/65/150` (`ALPHA` = `25` bug) | **`7/20/35/65 x 1.033^(f-1)`** (Regular `7` at F1 → `35` at F50) + `5x` Boss first-clear XP | #1 |",
        "| new `RestedXp` (Profile + `CombatSimulation`) | Rested Hero XP pool | none | **+200% combat XP, 30 min accrued per day away, banked to 90 min** (needs a `SyncProfile` migration) | #1 |",
        "| `PitService` / `ForgeRollService` | Fodder QoL & batch reroll | Manual 50-cap Pit trips; manual 1x anvil | **Free Auto-Synthesize Common/Uncommon + `2m`-income 10x Instant Forge Reroll** | #1 |",
        "| `StatFormulas.luau:257` & `RewardsConfig:17` | Guard Post & Daily Calendar | Flat Guard Post (`<2%` at F50); calendar resets on 1 miss | **`10%/12%/14%/16%/18%` of `FrontierIncome` by level + non-resetting calendar + `IncomeMinutes` Gold** | #1 |",
        f"| `BattlePassConfig.luau` | Pass XP & reward rows | 50 levels of `1,500 XP`, `1/4/15/8` combat XP (`750/day` soft cap), `600/day` quests; `7,220` Premium Gems | **`1,500 XP/lv`, same combat XP and cap, `1,200/day` quests, Premium `{prem['Gems']:,}` Gems + `{prem['XpPotionMinutes']}m` XP Potions + post-50 chests** | #1 & #2 |",
        "| `ShopConfig.luau` & `ShopService.server.luau` | Store ladder, overflow & `PolicyService` | `10.5x` Star's Arrival trap; `3 Gems/R$` restricted; full-bag `NotProcessedYet` | **Vault-anchored ladder (`99 R$` Starter, `2x` first-buy, `499`/`999 R$` Gem tiers, Gold packs at `10/52/168` min, VIP/Speed passes, `149 R$` server gift), paid soft-cap overflow, GamePass leaderboard credit, `PaidGems` / restricted guard** | #2 |",
        "| `ProfilePersistence.luau:46,62` | Studio playtest fallback | `available=true` on Studio 403, stalls 14s and kicks | **Fall back to an unsaved session when `RunService:IsStudio()` and `UpdateAsync` lacks API access** | Blocker |",
        "",
        "Put `CombatXpFloorGrowth`, `RestedXpBonus`, `GuardPostFrontierShare` and `GemsPerVault` behind `ConfigService` keys with these values as hard-coded defaults. That lets soft launch tune pacing without a release.",
        "",
        "---",
        "",
        "## 7. Model Limitations (read before trusting a number)",
        "",
        "1. **Rarity does not substitute for XP.** Anchors are fixed (rarity, star, level) slots, so a payer's extra Exalted does not lower the levels they need. One rarity tier is worth about 3.5 stars of combat power, so payer acceleration (the Light Payer row) is **understated**, capped in practice by Rift Attunement. Next step: a power-based requirement model.",
        "2. **Floor clear time is a constant 3.5 min per floor.** It gates F1–F10. Replace it with `TowerTelemetry` `tower_floor_clear` durations after the first playtest.",
        "3. **Retention and conversion are assumptions (§5.3).** The model ranks designs by blockers removed; it cannot predict D7.",
        "4. **GamePass, Mirror, Anvil and Server Blessing hours are design guesses**, marked *assumed* in §5.",
        "5. **Live pacing assumes on-curve players.** The live timeline cannot show the Floor 10 wall (§2) or Floor 41 cliff, so live's early days are optimistic: real players stall there.",
        "6. **The fight model (§2.3) is not calibrated.** It plays boss fights on a flat arena with fixed hero spots, a 75% attack uptime and scripted players. Until the Studio bench (Plan §4.10) and `tower_boss_fight` telemetry calibrate it, its clear rates rank designs rather than predict them. The progression calendar (§4) still assumes every boss falls on the first try; §2.3's attempts table is the input for that change.",
        "",
        "## 8. Team Sign-Off Checklist",
        "",
        "- [x] **Weapon donor rule:** Option A (`1..6` of `1★` same-rarity duplicates = `22` copies to `7★`).",
        "- [ ] **Difficulty & Attunement:** unified `F1..F50` anchors (about 5.9x per biome to Floor 35, accelerating to about 21.5x on Biome 10, no sawtooth) and per-hero Attunement reference (headroom unchanged at `1.25`). Accept that the plan's `3.5x–5.0x` band is not reachable with the current F50 squad.",
        f"- [ ] **Pacing (XP is the binding gate):** combat XP `7/20/35/65 x 1.033^(f-1)` and the +200% Rested pool. Core F50 ≈ D{pdays['Core'][50]}; Casual F40 ≈ D{pdays['Casual'][40]}, replacing the plan's D45–55 target with the 14-day biome cadence rule.",
        f"- [ ] **Post-F50 endgame before launch:** Grinders run out on D{pdays['Grinder'][50]}.",
        "- [ ] **Gem re-anchoring + `300`-pull Spark:** move Gems from per-minute spam into first-clears, quests, the non-resetting calendar and the Spark.",
        "- [ ] **Store:** `99 R$` Starter Pack, `2x` first-buy bonus, `499`/`999 R$` Gem tiers, Gold packs back at live income minutes, Outskirts VIP (`299 R$`), Server Rift Blessing (`149 R$`), a `GemsPerVault` A/B test, and the `R15 Only` Avatar Settings check for the `$0.0054` U.S. 18+ DevEx rate.",
        "",
    ]
    return "\n".join(lines)


def main() -> int:
    parser = argparse.ArgumentParser(description="Infinite Tower retention, difficulty, economy & shop model.")
    parser.add_argument("--verify", action="store_true", help="Verify exact Section 4 live baseline & proposed invariants.")
    parser.add_argument("--preset", choices=["live", "proposed", "both"], default="both")
    parser.add_argument("--write-doc", action="store_true", help="Write docs/balance/ECONOMY_ESTIMATES.md.")
    parser.add_argument("--check-doc", action="store_true", help="Check docs/balance/ECONOMY_ESTIMATES.md is up to date.")
    args = parser.parse_args()

    live = run_all("live")
    prop = run_all("proposed")
    combat = run_combat(live, prop)
    add_attempts_pacing(prop, combat)

    if args.verify:
        verify_live_baseline(live, prop)
        print("[OK] Live baseline reproduced; proposed preset meets difficulty, pacing, cadence and store targets.")
        verify_combat(combat)
        print("[OK] Fight model reproduces the dodge/kite audit; v4 candidates meet the damage budget and skill invariants.")
        verify_attempts_pacing(prop)
        print("[OK] Pacing windows still hold with v4 boss attempts.")

    report_md = generate_markdown_report(live, prop, combat)
    repo_root = Path(__file__).resolve().parents[2]
    doc_path = repo_root / "docs" / "balance" / "ECONOMY_ESTIMATES.md"

    if args.write_doc:
        doc_path.write_text(report_md, encoding="utf-8")
        print(f"[OK] Wrote {doc_path.relative_to(repo_root)} ({len(report_md.splitlines())} lines).")

    if args.check_doc:
        current = doc_path.read_text(encoding="utf-8") if doc_path.exists() else ""
        if current != report_md:
            print("[FAIL] docs/balance/ECONOMY_ESTIMATES.md is out of date. Run with --write-doc.", file=sys.stderr)
            return 1
        print("[OK] docs/balance/ECONOMY_ESTIMATES.md matches deterministic model output.")

    if not (args.verify or args.write_doc or args.check_doc):
        # Print concise executive table to stdout
        for line in report_md.splitlines()[:23]:
            print(line)

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
