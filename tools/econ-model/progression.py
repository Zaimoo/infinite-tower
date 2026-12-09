"""Module 4: 4,000-Trial Monte Carlo Banner & Stateful Progression Pacing Simulator."""
from __future__ import annotations

import math
import random
from typing import Dict, List, Tuple

from . import inputs as I
from .economy import (
    apply_roll_luck,
    cumulative_hero_xp,
    expected_fodder_xp_per_pull,
    fortress_tree_total_gold,
    frontier_per_minute,
    guard_post_rates,
    hero_promotion_cost_to_star,
    weapon_copies_and_cost_to_star,
)


def _roll_tier_with_soft_pity(rates: List[float], pity_count: int, banner: Dict, rng: random.Random) -> int:
    """Rolls 1..7 tier with optional soft pity ramp over the final 25 pulls before MaxPity."""
    soft_start = banner.get("SoftPityStart")
    max_pity = banner["MaxPity"]
    pity_min = banner["PityMinTier"]  # 5 = Legendary+

    eff_rates = list(rates)
    if soft_start is not None and pity_count >= soft_start and pity_count < max_pity:
        # Linearly ramp Legendary+ total probability up to 45% right before hard pity
        span = max(1, max_pity - soft_start)
        frac = (pity_count - soft_start + 1) / span
        hi_sum = sum(eff_rates[pity_min - 1 :])
        boosted_hi = min(0.50, hi_sum + 0.42 * frac)
        scale_hi = boosted_hi / max(1e-9, hi_sum)
        scale_lo = (1.0 - boosted_hi) / max(1e-9, 1.0 - hi_sum)
        eff_rates = [
            eff_rates[i] * (scale_hi if (i + 1) >= pity_min else scale_lo)
            for i in range(len(eff_rates))
        ]

    u = rng.random()
    c = 0.0
    for i in range(6, 0, -1):
        c += eff_rates[i]
        if u < c:
            return i + 1
    return 1


def simulate_single_target_pulls(banner: Dict, target_tier: int, trials: int = 4000, rng: random.Random | None = None) -> Dict[str, float]:
    """Reproduces exact Section 4 Monte Carlo check (and evaluates soft pity + wishlist spark)."""
    if rng is None:
        rng = random.Random(11)
    rates = banner["Rates"]
    max_pity = banner["MaxPity"]
    limited = banner["Limited5050"]
    any_ex_5050 = banner.get("Featured5050OnAnyLegendary", False)
    spark = banner.get("WishlistSpark")
    hi = rates[4:]
    hs = sum(hi)
    out: List[int] = []

    for _ in range(trials):
        p = 0
        n = 0
        guarantee_featured = False
        while True:
            n += 1
            p += 1
            if spark is not None and n >= spark and target_tier in (6, 7):
                t = target_tier
            elif p >= max_pity:
                if limited and guarantee_featured:
                    t = 7
                elif limited and any_ex_5050:
                    t = 7 if rng.random() < 0.50 else 5
                else:
                    u = rng.random() * hs
                    c = 0.0
                    t = 5
                    for i, x in enumerate(hi):
                        c += x
                        if u < c:
                            t = 5 + i
                            break
            else:
                t = _roll_tier_with_soft_pity(rates, p, banner, rng)
                if t >= 5 and limited and any_ex_5050:
                    if guarantee_featured or rng.random() < 0.50:
                        t = 7
                    else:
                        t = 5 if rng.random() < 0.80 else 6

            if t >= 5:
                p = 0
                if limited:
                    guarantee_featured = (t != 7)
            if t == target_tier:
                break
        out.append(n)

    out.sort()
    cost_per_pull = banner["Cost10X"] / 10.0
    return {
        "MeanPulls": round(sum(out) / len(out), 1),
        "P10Pulls": out[int(0.10 * len(out))],
        "P50Pulls": out[len(out) // 2],
        "P90Pulls": out[int(0.90 * len(out))],
        "MeanGems": round((sum(out) / len(out)) * cost_per_pull),
        "P50Gems": round(out[len(out) // 2] * cost_per_pull),
        "P90Gems": round(out[int(0.90 * len(out))] * cost_per_pull),
    }


def _simulate_roster_gems_curve(cfg: I.ModelConfig, trials: int = 2000, seed: int = 42) -> Dict[int, Tuple[float, float, float]]:
    """Simulates cumulative Gems spent (P10, P50, P90) to satisfy each anchor floor's hero rarity requirements.

    Strategy:
      - Starter roster begins with 1x Common (Gide), 1x Rare (Catio), plus 1st 10-pull showcase Superior (Aeli).
      - Uses Call of the Rift (90 Gems/pull) for Tiers <= 5 & first Exalted, and A Star's Arrival (180 Gems/pull)
        when chasing Mythicals (or cheaper-per-Gem banner under current preset).
    """
    rng = random.Random(seed)
    perm = cfg.permanent_banner
    lim = cfg.limited_banner
    anchors = cfg.expected_squads
    gems_by_anchor: Dict[int, List[float]] = {fl: [] for fl, _, _ in anchors}

    for _ in range(trials):
        owned = {1: 1, 2: 0, 3: 1, 4: 0, 5: 0, 6: 0, 7: 0}
        gems_spent = 0.0
        first_ten_done = False
        p_perm = 0
        p_lim = 0
        lim_guar = False
        perm_spark_prog = 0

        for fl, req_heroes, _ in anchors:
            needed: Dict[int, int] = {}
            for r, _, _ in req_heroes:
                needed[r] = needed.get(r, 0) + 1

            def _satisfied() -> bool:
                # Higher-rarity heroes can stand in for lower-rarity slots if surplus exists,
                # but at anchor floors we match >= rarity greedily from top down.
                avail = dict(owned)
                for req_r in sorted(needed.keys(), reverse=True):
                    rem = needed[req_r]
                    for r_tier in range(7, req_r - 1, -1):
                        take = min(rem, avail.get(r_tier, 0))
                        avail[r_tier] -= take
                        rem -= take
                        if rem == 0:
                            break
                    if rem > 0:
                        return False
                return True

            while not _satisfied():
                if not first_ten_done:
                    # First 10-pull on Call of the Rift (900 Gems, starter grant covers it later)
                    first_ten_done = True
                    gems_spent += perm["Cost10X"]
                    best_t = 0
                    for idx_p in range(10):
                        p_perm += 1
                        perm_spark_prog += 1
                        t = _roll_tier_with_soft_pity(perm["Rates"], p_perm, perm, rng)
                        if idx_p == 9 and best_t < perm["FirstTenPullMinTier"]:
                            t = max(t, perm["FirstTenPullMinTier"])
                        if t >= 5:
                            p_perm = 0
                        best_t = max(best_t, t)
                        owned[t] = owned.get(t, 0) + 1
                    continue

                # Determine highest unsatisfied tier
                top_miss = 4
                for req_r in sorted(needed.keys(), reverse=True):
                    higher_total = sum(owned[k] for k in range(req_r, 8))
                    need_total = sum(needed.get(k, 0) for k in range(req_r, 8))
                    if higher_total < need_total:
                        top_miss = req_r
                        break

                # Choose optimal banner: Limited for Mythical #1 (or #2 if no Perm spark), Perm when Spark is close or tier <= 6
                use_lim = (top_miss == 7) and (
                    perm.get("WishlistSpark") is None or (owned[7] == 0 and perm_spark_prog < 120)
                )
                if use_lim:
                    gems_spent += lim["Cost10X"] / 10.0
                    p_lim += 1
                    if p_lim >= lim["MaxPity"]:
                        if lim_guar:
                            t = 7
                        elif lim.get("Featured5050OnAnyLegendary"):
                            t = 7 if rng.random() < 0.50 else 5
                        else:
                            hi = lim["Rates"][4:]
                            u = rng.random() * sum(hi)
                            c = 0.0
                            t = 5
                            for i, x in enumerate(hi):
                                c += x
                                if u < c:
                                    t = 5 + i
                                    break
                    else:
                        t = _roll_tier_with_soft_pity(lim["Rates"], p_lim, lim, rng)
                        if t >= 5 and lim.get("Featured5050OnAnyLegendary"):
                            t = 7 if (lim_guar or rng.random() < 0.50) else (5 if rng.random() < 0.80 else 6)
                    if t >= 5:
                        p_lim = 0
                        lim_guar = (t != 7)
                    owned[t] = owned.get(t, 0) + 1
                else:
                    gems_spent += perm["Cost10X"] / 10.0
                    p_perm += 1
                    perm_spark_prog += 1
                    spark_cap = perm.get("WishlistSpark")
                    if spark_cap is not None and perm_spark_prog >= spark_cap and top_miss in (6, 7):
                        t = top_miss
                        perm_spark_prog = 0
                    elif p_perm >= perm["MaxPity"]:
                        hi = perm["Rates"][4:]
                        u = rng.random() * sum(hi)
                        c = 0.0
                        t = 5
                        for i, x in enumerate(hi):
                            c += x
                            if u < c:
                                t = 5 + i
                                break
                    else:
                        t = _roll_tier_with_soft_pity(perm["Rates"], p_perm, perm, rng)
                    if t >= 5:
                        p_perm = 0
                    owned[t] = owned.get(t, 0) + 1

            gems_by_anchor[fl].append(gems_spent)

    summary = {}
    for fl, arr in gems_by_anchor.items():
        arr.sort()
        summary[fl] = (
            arr[int(0.10 * len(arr))],
            arr[len(arr) // 2],
            arr[int(0.90 * len(arr))],
        )
    return summary


def _first_clear_totals_range(f_start: int, f_end: int, cfg: I.ModelConfig) -> Tuple[float, float]:
    """Returns (FirstClearGems, FirstClearStones) earned clearing floors `f_start..f_end` inclusive."""
    gems = 0.0
    stones = 0.0
    for f in range(max(1, f_start), f_end + 1):
        gems += cfg.first_clear_floor_gems_base + cfg.first_clear_floor_gems_per_floor * f
        biome_idx = (f - 1) // 5 + 1
        if f % 5 == 0:
            gems += cfg.first_clear_biome_gems_per_tier * biome_idx
            stones += 2 + biome_idx
        else:
            stones += 1 + (biome_idx - 1) // 3
    return gems, stones


MAX_SIM_DAYS = 400
GOLD_ACTIVE_BONUS = 1.18  # Market + Climb Streak modest average (same as the active-hours model)


def _guard_post_for_floor(floor_id: int, cfg: I.ModelConfig) -> Dict[str, float]:
    """Guard Post level and worker quality a typical player has at `floor_id` (same ramp as the retention checkpoints)."""
    gp_level = min(5, 1 + floor_id // 10)
    return guard_post_rates(floor_id, gp_level, min(7, 2 + floor_id // 10), min(7, 1 + floor_id // 10), 5, cfg)


def _light_payer_purchases(cfg: I.ModelConfig) -> Dict[str, float]:
    """What the Light Payer's ~500 R$/season buys besides the Premium Pass (one-off, Day 0 after the Floor 5 hook)."""
    if any(o["Id"] == "starter_rift_pack" for o in cfg.shop_offers):
        pack = next(o for o in cfg.shop_offers if o["Id"] == "starter_rift_pack")
        return {
            "Gems": pack.get("LimitedPulls", 10) * cfg.limited_banner["Cost10X"] / 10.0,
            "IncomeMinutes": pack.get("IncomeMinutes", 0),
            "XpPotionMinutes": pack.get("XpPotionMinutes", 0),
        }
    # Live has no starter pack: the same ~99 R$ buys a Chest of Gems.
    chest = next(o for o in cfg.shop_offers if o["Id"] == "gems_6250")
    return {"Gems": chest["Amount"], "IncomeMinutes": 0}


# Economy implementation plan Step 0 (unified plan §5.3): a failed boss attempt costs about one floor's clear time,
# spent fighting rather than farming, and 25% of the unbanked loot (one floor's worth of income).
FAILED_ATTEMPT_MINUTES = 3.5
FAILED_ATTEMPT_LOOT_SHARE = 0.25


def simulate_persona_calendar(cfg: I.ModelConfig, persona_name: str, step_rows: List[Dict],
                              attempts: Dict[int, float] | None = None) -> Dict:
    """Day-by-day resource simulation of one persona climbing the anchor floors.

    `attempts` maps a boss floor to the expected attempts to a first clear (combat.py). Once a step's resources are
    met, each extra attempt is dead session time (FAILED_ATTEMPT_MINUTES, no income) plus lost loot. None = first try.

    Every faucet pays only the resource it grants:
      - active tower minutes (session x efficiency) pay Gold, Gems, Stones and per-hero combat XP at the farm floor;
      - an overnight Guard Post claim, calendar/weekly IncomeMinutes and raids pay Gold;
      - calendar, quests, raids, weekly chest, Battle Pass and the 7-day starter track pay Gems/Stones;
      - Rested XP doubles combat XP for its first N minutes after an 8h+ break.
    Surplus carries over to the next anchor. Days are 0-based like retention metrics (D0 = install day).
    """
    from .retention import simulate_battle_pass_28d  # local import: retention imports economy only

    p = I.PERSONAS[persona_name]
    eta = p["efficiency"]
    session_min = p["minutes_per_session"]
    play_days_per_week = int(p["days_per_week"])
    bp = cfg.battle_pass
    bp_persona = "Core" if persona_name == "LightPayer" else persona_name
    bp_frac = simulate_battle_pass_28d(cfg)[bp_persona]["LevelAtDay28"] / bp["MaxLevel"]
    bp_rows = [bp["FreeTotals"]] + ([bp["PremiumTotals"]] if p.get("owns_premium_pass") else [])
    quest_share = 0.80 if persona_name == "Casual" else 1.0
    playtime = [r for m, r in I.PLAYTIME_TIERS_LIVE if session_min >= m]
    extra = _light_payer_purchases(cfg) if p.get("robux_per_season") else None

    bank = {"Gold": 0.0, "Gems": 0.0, "Stones": 0.0, "Xp": 0.0, "Traversal": 0.0, "Forge": 0.0}
    days: Dict[int, int | None] = {row["Floor"]: None for row in step_rows}
    gates: Dict[int, str] = {row["Floor"]: "-" for row in step_rows}
    step_idx = 0
    cal_idx = 0
    played_yesterday = False
    last_session_end_min: float | None = None
    played_this_week = False
    sat_at: Dict[str, float] = {}
    rested_pool = 0.0
    potion_pool = 0.0
    dead_left = 0.0  # failed-attempt minutes still to play before the current step's boss falls
    attempts_due = False  # the current step's failed attempts have been charged
    extra_attempts: Dict[int, float] = {}

    def needs_now() -> Dict[str, float]:
        n = step_rows[step_idx]["Needs"]
        per_hero = max(n["XpMaxHero"], n["XpSquad"] / max(1, n["Heroes"]))
        return {"Gold": n["Gold"], "Gems": n["Gems"], "Stones": n["Stones"], "Xp": per_hero,
                "Traversal": n["TraversalHours"], "Forge": n["ForgeHours"]}

    def try_complete(day: int, clock: float) -> None:
        nonlocal step_idx, sat_at, dead_left, attempts_due
        while step_idx < len(step_rows):
            need = needs_now()
            for k, v in need.items():
                if k not in sat_at and bank[k] >= v - 1e-9:
                    sat_at[k] = clock
            if len(sat_at) < len(need):
                return
            fl = step_rows[step_idx]["Floor"]
            extra = max(0.0, (attempts or {}).get(fl, 1.0) - 1.0)
            if extra > 0 and not attempts_due:
                attempts_due = True
                dead_left = extra * FAILED_ATTEMPT_MINUTES
                extra_attempts[fl] = extra
                fp_loss = frontier_per_minute(step_rows[step_idx]["FarmFloor"], cfg, include_alpha_stones=True)
                for k, rate in (("Gold", "GoldPerMin"), ("Gems", "GemsPerMin"), ("Stones", "StonesPerMin")):
                    bank[k] = max(0.0, bank[k] - extra * FAILED_ATTEMPT_LOOT_SHARE * FAILED_ATTEMPT_MINUTES * fp_loss[rate])
            if dead_left > 1e-9:
                return
            attempts_due = False
            days[fl] = day
            gates[fl] = max(sat_at.items(), key=lambda kv: kv[1])[0]
            for k, v in need.items():
                bank[k] = max(0.0, bank[k] - v)
            bank["Traversal"] = 0.0
            bank["Forge"] = 0.0
            sat_at = {}
            step_idx += 1

    for day in range(MAX_SIM_DAYS):
        if step_idx >= len(step_rows):
            break
        dow = day % 7
        played = dow < play_days_per_week
        farm = step_rows[step_idx]["FarmFloor"]
        fp = frontier_per_minute(farm, cfg, include_alpha_stones=True)
        day_start_min = day * 1440.0

        # Battle Pass rewards trickle in on every calendar day (season repeats every 28 days).
        for row in bp_rows:
            potion_pool += row.get("XpPotionMinutes", 0) * bp_frac / bp["SeasonDays"]
            bank["Gold"] += (row.get("Gold", 0) + row.get("IncomeMinutes", 0) * fp["IncomeGoldPerMin"]) * bp_frac / bp["SeasonDays"]
            bank["Gems"] += row.get("Gems", 0) * bp_frac / bp["SeasonDays"]
            bank["Stones"] += row.get("Stones", 0) * bp_frac / bp["SeasonDays"]

        if played:
            played_this_week = True
            # Session-start claims: Guard Post, calendar, quests, playtime, raids, starter track, Rested XP.
            offline_min = 0.0 if last_session_end_min is None else day_start_min + 18 * 60 - last_session_end_min
            gp = _guard_post_for_floor(farm, cfg)
            off_eff = gp["Offline8hGold"] / max(1.0, min(480, gp["MaxOfflineMinutes"]) * gp["OnlineGoldPerMin"])
            bank["Gold"] += min(offline_min, gp["MaxOfflineMinutes"]) * gp["OnlineGoldPerMin"] * off_eff

            if cfg.calendar_resets_on_miss and not played_yesterday:
                cal_idx = 0
            cal = cfg.daily_calendar[cal_idx % 7]
            cal_idx += 1
            bank["Gold"] += cal.get("Gold", 0) + cal.get("IncomeMinutes", 0) * fp["IncomeGoldPerMin"]
            bank["Gems"] += cal.get("Gems", 0) + cfg.daily_quest_completion_gems * quest_share
            bank["Stones"] += cal.get("Stones", 0)
            for r in playtime:
                bank["Gold"] += r["Gold"]
                bank["Gems"] += r["Gems"]
                bank["Stones"] += r["Stones"]
            raid_gems = p["raids_per_active_day"] * I.RAID_AVG_SHARE_GEMS
            bank["Gems"] += raid_gems
            bank["Gold"] += raid_gems * I.RAID_GOLD_PER_GEM
            if day < 7 and cfg.starter_7day_track_gems:
                bank["Gems"] += cfg.starter_7day_track_gems / 7.0
            if extra and day == 0:
                bank["Gems"] += extra["Gems"]
                bank["Gold"] += extra["IncomeMinutes"] * fp["IncomeGoldPerMin"]
                potion_pool += extra.get("XpPotionMinutes", 0)
            # Rested XP accrues per calendar day away and banks up to a cap (catch-up for short/irregular sessions);
            # Hero XP Potions from the Battle Pass rows join the same +100% pool.
            if last_session_end_min is not None and offline_min >= 8 * 60:
                days_away = max(1, round(offline_min / 1440.0))
                rested_pool = min(cfg.rested_xp_pool_cap_minutes or cfg.rested_xp_minutes_per_day,
                                  rested_pool + cfg.rested_xp_minutes_per_day * days_away)
            boost_pool = rested_pool + potion_pool

            # Active play in 5-minute chunks so several anchors can fall on one day.
            chunk = 5.0
            t = 0.0
            while t < session_min - 1e-9 and step_idx < len(step_rows):
                if dead_left > 1e-9:
                    # Failed boss attempts: session time with no income.
                    spent = min(chunk, dead_left)
                    dead_left -= spent
                    t += spent
                    try_complete(day, day_start_min + t)
                    continue
                farm = step_rows[step_idx]["FarmFloor"]
                fp = frontier_per_minute(farm, cfg, include_alpha_stones=True)
                a = chunk * eta
                bank["Gold"] += a * fp["GoldPerMin"] * GOLD_ACTIVE_BONUS * p["friend_gold_mult"]
                bank["Gems"] += a * fp["GemsPerMin"]
                bank["Stones"] += a * fp["StonesPerMin"]
                use_rested = min(chunk, rested_pool)
                use_potion = min(chunk - use_rested, potion_pool)
                rested_pool -= use_rested
                potion_pool -= use_potion
                bonus = (use_rested * cfg.rested_xp_bonus + use_potion * 1.0) / chunk
                bank["Xp"] += a * fp["CombatXpPerHeroMin"] * (1.0 + bonus)
                # Traversal and Forge budgets are in Core-normalised session hours (eta 0.65), like the active-hours table.
                bank["Traversal"] += (chunk / 60.0)
                bank["Forge"] += (chunk / 60.0)
                t += chunk
                try_complete(day, day_start_min + t)
            last_session_end_min = day_start_min + 18 * 60 + session_min
        try_complete(day, day_start_min + 1439)

        if dow == 6 and played_this_week:
            fp = frontier_per_minute(step_rows[min(step_idx, len(step_rows) - 1)]["FarmFloor"], cfg)
            wk = cfg.weekly_chest
            bank["Gold"] += wk.get("Gold", 0) + wk.get("IncomeMinutes", 0) * fp["IncomeGoldPerMin"]
            bank["Gems"] += wk.get("Gems", 0)
            bank["Stones"] += wk.get("Stones", 0)
            played_this_week = False
            try_complete(day, day_start_min + 1439)
        played_yesterday = played

    return {"Days": days, "Gates": gates, "SurplusAtEnd": dict(bank), "ExtraAttempts": extra_attempts}


def simulate_progression(cfg: I.ModelConfig, attempts: Dict[str, Dict[int, float]] | None = None) -> Dict:
    """`attempts` maps a persona to its boss attempts per floor (combat.py); None keeps every boss a first-try clear."""
    mc_rng = random.Random(11)
    han_mc = simulate_single_target_pulls(cfg.permanent_banner, 7, trials=4000, rng=mc_rng)
    astrea_mc = simulate_single_target_pulls(cfg.limited_banner, 7, trials=4000, rng=mc_rng)
    roster_gems = _simulate_roster_gems_curve(cfg, trials=1500, seed=42)

    anchors = cfg.expected_squads
    step_rows = []
    tree_total_gold = fortress_tree_total_gold(cfg)

    # Track carried-over squad state [(rarity, stars, level)] and weapon (rarity, star)
    prev_floor = 0
    prev_squad: List[Tuple[int, int, int]] = [(1, 1, 1), (3, 1, 1)]
    prev_wep = (1, 1)
    prev_gems = (0.0, 0.0, 0.0)
    free_starter_gems = I.STARTER_GEMS + I.ONBOARDING_GUIDE_REWARDS["Gems"] + (cfg.starter_7day_track_gems * 0.35)

    for fl, heroes, (wr, ws) in anchors:
        farm_floor = max(1, fl - 2 if fl >= 10 else max(1, fl - 1))
        fp = frontier_per_minute(farm_floor, cfg, include_alpha_stones=True)

        # 1. Carry-over match heroes by exact rarity (or start fresh at 1★ Lv 1)
        pool = list(prev_squad)
        step_xp_max_hero = 0
        step_total_xp = 0
        step_promo_gold = 0
        step_stones = 0

        for r, s, l in heroes:
            match_idx = None
            best_prog = -1
            for idx, (pr, ps, pl) in enumerate(pool):
                if pr == r:
                    prog_val = ps * 10 + pl
                    if prog_val > best_prog:
                        best_prog = prog_val
                        match_idx = idx
            if match_idx is not None:
                _, ps, pl = pool.pop(match_idx)
                start_s, start_l = min(ps, s), (pl if ps == s else 1)
                xp_already = cumulative_hero_xp(ps, pl)
            else:
                start_s, start_l = 1, 1
                xp_already = 0

            xp_target = cumulative_hero_xp(s, l)
            xp_need = max(0, xp_target - xp_already)
            step_xp_max_hero = max(step_xp_max_hero, xp_need)
            step_total_xp += xp_need
            pg, pst = hero_promotion_cost_to_star(r, start_s, s)
            step_promo_gold += pg
            step_stones += pst

        # 2. Weapon upgrade cost (5 squad weapons, carrying over same-rarity copies if rarity matches)
        wep_target = weapon_copies_and_cost_to_star(wr, ws, cfg)
        if prev_wep[0] == wr:
            wep_prev = weapon_copies_and_cost_to_star(prev_wep[0], prev_wep[1], cfg)
            copies_needed = max(0, 5 * (wep_target["Copies1Star"] - wep_prev["Copies1Star"]))
            wep_gold = max(0.0, 5 * ((wep_target["PedestalGold"] + wep_target["PromoGold"]) - (wep_prev["PedestalGold"] + wep_prev["PromoGold"])))
            wep_gems = max(0, 5 * (wep_target["PromoGems"] - wep_prev["PromoGems"]))
        else:
            copies_needed = 5 * wep_target["Copies1Star"]
            wep_gold = 5 * (wep_target["PedestalGold"] + wep_target["PromoGold"])
            wep_gems = 5 * wep_target["PromoGems"]

        # Fortress Tree slice gated by floor depth (FortressTreeConfig.FloorGate: 0, 5, 10, 15, 20, 25, 35)
        tree_share_by_floor = {1: 0.00, 5: 0.004, 10: 0.015, 15: 0.045, 20: 0.09, 25: 0.25, 30: 0.28, 35: 0.30, 40: 0.02, 45: 0.00, 50: 0.00}
        tree_gold = tree_total_gold * tree_share_by_floor.get(fl, 0.05)

        # Forge reroll time for `copies_needed`
        pedestals = min(6, 1 + fl // 8)
        roll_luck = min(1.25, (fl / 50.0) * 0.85)  # fixed tree + moderate rl_endless ranks
        adj_forge_rates = apply_roll_luck(I.FORGE_ROLL_RATES, roll_luck)
        w_rate = adj_forge_rates[min(wr, 7) - 1]
        batches = (copies_needed / max(1e-6, w_rate)) / pedestals
        sec_per_batch = 0.35 if cfg.forge_batch10_income_minutes > 0 else (pedestals * I.FORGE_MANUAL_SLOT_SEC + I.FORGE_MANUAL_SETTLE_SEC)
        forge_reroll_hours = (batches * sec_per_batch) / 3600.0
        batch_reroll_gold = (batches / 10.0) * cfg.forge_batch10_income_minutes * fp["IncomeGoldPerMin"] if cfg.forge_batch10_income_minutes > 0 else 0.0

        # 3. Gems delta (P10, P50, P90) minus first-clear milestone Gems in this floor band
        fc_gems, fc_stones = _first_clear_totals_range(prev_floor + 1, fl, cfg)
        g10, g50, g90 = roster_gems[fl]
        d_gems_p10 = max(0.0, (g10 - prev_gems[0]) + wep_gems - fc_gems - (free_starter_gems if prev_floor == 0 else 0.0))
        d_gems_p50 = max(0.0, (g50 - prev_gems[1]) + wep_gems - fc_gems - (free_starter_gems if prev_floor == 0 else 0.0))
        d_gems_p90 = max(0.0, (g90 - prev_gems[2]) + wep_gems - fc_gems - (free_starter_gems if prev_floor == 0 else 0.0))

        net_stones = max(0.0, step_stones - fc_stones - (2.0 if prev_floor == 0 else 0.0))

        # 4. Active frontier hours required (at Core η = 0.65, including fodder XP generated by pulls!)
        eta = 0.65
        gold_rate_hr = fp["GoldPerMin"] * 60.0 * eta * 1.18  # Market + Streak modest average
        gem_rate_hr = fp["GemsPerMin"] * 60.0 * eta
        stone_rate_hr = fp["StonesPerMin"] * 60.0 * eta

        # Squad earns Combat XP in parallel on all deployed slots, PLUS fodder XP from summons made in this step!
        fodder_per_pull = expected_fodder_xp_per_pull(cfg.permanent_banner, recipient_eff_lvl=max(1, (fl // 5) * 7))
        pulls_in_step_p50 = max(0.0, (g50 - prev_gems[1]) / 90.0)
        fodder_xp_pool = pulls_in_step_p50 * fodder_per_pull * 0.80  # 80% spare dupes fed
        fodder_synth_gold = fodder_xp_pool * I.PIT_SYNTHESIS["GoldPerXP"]

        combat_xp_per_hero_hr = fp["CombatXpPerHeroMin"] * 60.0 * eta
        # Boss first-clear XP bursts
        boss_xp_burst = (fl - prev_floor) * cfg.combat_xp["BOSS"] * (cfg.combat_xp_floor_growth ** (farm_floor - 1)) * cfg.boss_first_clear_xp_mult
        rem_squad_xp = max(0.0, step_total_xp - fodder_xp_pool - len(heroes) * boss_xp_burst)
        # Parallel combat XP across deployed squad, bounded below by highest single-hero deficit
        xp_hours = max(
            max(0.0, step_xp_max_hero - fodder_xp_pool / max(1, len(heroes)) - boss_xp_burst) / max(1.0, combat_xp_per_hero_hr),
            rem_squad_xp / max(1.0, len(heroes) * combat_xp_per_hero_hr),
        )

        total_gold_need = step_promo_gold + wep_gold + tree_gold + fodder_synth_gold + batch_reroll_gold
        gold_hours = total_gold_need / max(1.0, gold_rate_hr)
        stone_hours = net_stones / max(0.05, stone_rate_hr)
        gem_hours_p10 = d_gems_p10 / max(1.0, gem_rate_hr)
        gem_hours_p50 = d_gems_p50 / max(1.0, gem_rate_hr)
        gem_hours_p90 = d_gems_p90 / max(1.0, gem_rate_hr)

        # Floor traversal baseline (~3.5 min per new floor cleared)
        traversal_hours = (fl - prev_floor) * (3.5 / 60.0)

        candidates_p50 = {
            "Gems (Summons)": gem_hours_p50,
            "Hero XP": xp_hours,
            "Stones": stone_hours,
            "Gold": gold_hours,
            "Forge Rerolls": forge_reroll_hours,
            "Combat Clear": traversal_hours,
        }
        gate = max(candidates_p50.items(), key=lambda kv: kv[1])[0]
        step_hr_p10 = max(gem_hours_p10, xp_hours * 0.9, stone_hours, gold_hours, forge_reroll_hours * 0.7, traversal_hours)
        step_hr_p50 = max(candidates_p50.values())
        step_hr_p90 = max(gem_hours_p90, xp_hours * 1.05, stone_hours * 1.15, gold_hours, forge_reroll_hours * 1.5, traversal_hours)

        step_rows.append({
            "Floor": fl,
            "FarmFloor": farm_floor,
            "Needs": {
                "Gold": total_gold_need,
                "Gems": d_gems_p50,
                "XpMaxHero": max(0.0, step_xp_max_hero - fodder_xp_pool / max(1, len(heroes)) - boss_xp_burst),
                "XpSquad": rem_squad_xp,
                "Heroes": len(heroes),
                "Stones": net_stones,
                "TraversalHours": traversal_hours,
                "ForgeHours": forge_reroll_hours,
            },
            "GatingResource": gate,
            "StepHoursP10": step_hr_p10,
            "StepHoursP50": step_hr_p50,
            "StepHoursP90": step_hr_p90,
            "ResourceBreakdownHrs": {k: round(v, 2) for k, v in candidates_p50.items()},
        })

        prev_floor = fl
        prev_squad = list(heroes)
        prev_wep = (wr, ws)
        prev_gems = (g10, g50, g90)

    # Calendar days per persona come from a day-by-day resource simulation (see simulate_persona_calendar):
    # each faucet only pays the resource it actually grants, so overnight Guard Post Gold no longer counts toward
    # Hero XP or Gem gates.
    persona_calendar = {p_name: simulate_persona_calendar(cfg, p_name, step_rows, (attempts or {}).get(p_name))
                        for p_name in I.PERSONAS}

    cum_p10 = cum_p50 = cum_p90 = 0.0
    timeline = []
    for row in step_rows:
        cum_p10 += row["StepHoursP10"]
        cum_p50 += row["StepHoursP50"]
        cum_p90 += row["StepHoursP90"]

        persona_days = {p_name: persona_calendar[p_name]["Days"][row["Floor"]] for p_name in I.PERSONAS}
        persona_gates = {p_name: persona_calendar[p_name]["Gates"][row["Floor"]] for p_name in I.PERSONAS}

        timeline.append({
            "CalendarGates": persona_gates,
            "Floor": row["Floor"],
            "GatingResource": row["GatingResource"],
            "CumHoursP10": round(cum_p10, 1),
            "CumHoursP50": round(cum_p50, 1),
            "CumHoursP90": round(cum_p90, 1),
            "StepBreakdownHrs": row["ResourceBreakdownHrs"],
            "CalendarDaysP50": persona_days,
        })

    return {
        "HanMonteCarlo": han_mc,
        "AstreaMonteCarlo": astrea_mc,
        "Timeline": timeline,
        "PersonaSurplus": {p_name: persona_calendar[p_name]["SurplusAtEnd"] for p_name in I.PERSONAS},
    }
