"""Module 1: Player Retention, Return-Hook Weight, Session Flow & Battle Pass Pacing."""
from __future__ import annotations

from typing import Dict, List

from . import inputs as I
from .economy import apply_roll_luck, frontier_per_minute, guard_post_rates, weapon_copies_and_cost_to_star


def compute_return_hook_minutes(floor_id: int, gp_level: int, w_rarity: int, w_star: int, cfg: I.ModelConfig) -> Dict[str, float]:
    """Measures how many minutes of active frontier play an overnight return + daily claim delivers."""
    fp = frontier_per_minute(floor_id, cfg, include_alpha_stones=True)
    active_gpm = fp["GoldPerMin"] * 0.65  # Core efficiency
    active_gems_pm = fp["GemsPerMin"] * 0.65

    gp = guard_post_rates(floor_id, gp_level, w_rarity, w_star, 5, cfg)
    offline_8h_gold = gp["Offline8hGold"]

    # Average Daily Calendar day value
    avg_cal_gold = sum(
        d.get("Gold", 0) + d.get("IncomeMinutes", 0) * fp["IncomeGoldPerMin"]
        for d in cfg.daily_calendar
    ) / 7.0
    avg_cal_gems = sum(d.get("Gems", 0) for d in cfg.daily_calendar) / 7.0 + cfg.daily_quest_completion_gems

    gold_equiv_min = (offline_8h_gold + avg_cal_gold) / max(1.0, active_gpm)
    gem_equiv_min = avg_cal_gems / max(0.1, active_gems_pm)
    # +B% combat XP for N min saves N x B min of combat XP (B = 1.0 live default, 2.0 proposed)
    rested_xp_equiv_min = cfg.rested_xp_minutes_per_day * cfg.rested_xp_bonus

    return {
        "Floor": floor_id,
        "Offline8hGold": offline_8h_gold,
        "OfflineGoldFrontierMinutes": offline_8h_gold / max(1.0, active_gpm),
        "DailyClaimPlusOfflineGoldMin": gold_equiv_min,
        "DailyLoginAndQuestGemMin": gem_equiv_min,
        "RestedXpBonusMin": rested_xp_equiv_min,
        "TotalReturnHookMinutes": gold_equiv_min + rested_xp_equiv_min,
    }


def compute_tower_flow_ratio(floor_id: int, storage_rank: int, pedestals: int, roll_luck: float, target_wep_tier: int, target_wep_star: int, cfg: I.ModelConfig) -> Dict[str, float]:
    """Computes share of an active hour spent playing the Tower vs Pit cleanup & Forge rerolling."""
    fp = frontier_per_minute(floor_id, cfg, include_alpha_stones=True)
    gems_per_hr = fp["GemsPerMin"] * 60.0 * 0.65
    pulls_per_hr = gems_per_hr / 90.0  # 10x Call of the Rift rate

    # Hero inventory churn: capacity starts at 50 + 25 * ceil(storage_rank/2); assume ~30 free slots
    free_hero_slots = 28 + 12 * (storage_rank // 2)
    if cfg.auto_synth_fodder:
        pit_Trips_per_hr = 0.25  # occasional manual check-in; Commons/Uncommons auto-feed!
        pit_minutes_per_hr = pit_Trips_per_hr * 0.75
    else:
        pit_Trips_per_hr = pulls_per_hr / max(10.0, free_hero_slots)
        pit_minutes_per_hr = pit_Trips_per_hr * 2.2  # Hub teleport + walk to Pit + select donors + return

    # Weapon anvil time amortized per hour of progression in this biome (~6 hours per mid/late biome)
    wep_req = weapon_copies_and_cost_to_star(target_wep_tier, target_wep_star, cfg)
    copies_for_squad = 5 * wep_req["Copies1Star"]
    adj_rates = apply_roll_luck(I.FORGE_ROLL_RATES, roll_luck)
    tier_rate = adj_rates[target_wep_tier - 1]
    expected_slot_rolls = copies_for_squad / max(1e-6, tier_rate)
    expected_reroll_batches = expected_slot_rolls / max(1, pedestals)

    if cfg.forge_batch10_income_minutes > 0:
        # Instant 10x rerolls cut animation lock by ~8x
        sec_per_batch = 0.35
    else:
        sec_per_batch = pedestals * I.FORGE_MANUAL_SLOT_SEC + I.FORGE_MANUAL_SETTLE_SEC

    total_forge_min = (expected_reroll_batches * sec_per_batch) / 60.0
    # Spread weapon forging across a ~8-hour mid/endgame biome window (capped at 45 min/hr ceiling)
    forge_min_per_hr = min(40.0, total_forge_min / 8.0)

    menu_min = min(55.0, pit_minutes_per_hr + forge_min_per_hr)
    flow_ratio = max(0.05, 1.0 - menu_min / 60.0)
    return {
        "Floor": floor_id,
        "PullsPerHour": pulls_per_hr,
        "PitMinutesPerHour": round(pit_minutes_per_hr, 1),
        "ForgeMinutesPerHour": round(forge_min_per_hr, 1),
        "TotalForgeHoursForBiome": round(total_forge_min / 60.0, 2),
        "TowerFlowRatio": round(flow_ratio, 3),
    }


def simulate_battle_pass_28d(cfg: I.ModelConfig) -> Dict[str, Dict]:
    """Simulates 28-day Battle Pass progression across Casual, Core, and Grinder personas."""
    bp = cfg.battle_pass
    target_xp = bp["MaxLevel"] * bp["XpPerLevel"]
    results = {}

    for p_name in ("Casual", "Core", "Grinder"):
        p = I.PERSONAS[p_name]
        active_tower_min = p["minutes_per_session"] * p["efficiency"]
        # Uncapped combat pass XP per active frontier minute
        combat_xp_per_min = (
            30.0 * bp["KillRegular"]
            + 3.0 * bp["KillElite"]
            + 0.25 * bp["KillAlpha"]
            + 1.0 * bp["RelicBanked"]
        )
        raw_combat_day = active_tower_min * combat_xp_per_min
        if bp["DailyCombatXpSoftCap"] is not None and raw_combat_day > bp["DailyCombatXpSoftCap"]:
            cap = bp["DailyCombatXpSoftCap"]
            combat_day = cap + (raw_combat_day - cap) * bp["PostCapRate"]
        else:
            combat_day = raw_combat_day

        # Playtime tiers reached in session
        playtime_claims = sum(1 for m, _ in I.PLAYTIME_TIERS_LIVE if p["minutes_per_session"] >= m)
        quest_share = 0.80 if p_name == "Casual" else 1.00
        daily_fixed = (
            bp["DailyClaim"]
            + playtime_claims * bp["PlaytimeClaim"]
            + bp["DailyQuestsTotalXp"] * quest_share
            + p["raids_per_active_day"] * bp["Raid"]
        )
        weekly_fixed = bp["WeeklyClaim"] + bp["WeeklyQuestsTotalXp"] * (0.75 if p_name == "Casual" else 1.0)

        xp = 0.0
        day_hit_max = None
        for day in range(1, bp["SeasonDays"] + 1):
            dow = (day - 1) % 7 + 1  # 1..7
            played = dow <= int(p["days_per_week"])
            if played:
                xp += combat_day + daily_fixed
                # Average ~1.5 new floor clears per active day in early/mid season
                if day <= 20:
                    xp += 1.5 * (bp["FloorBoss"] + bp["FirstClear"])
            if dow == 7:
                xp += weekly_fixed
            if day_hit_max is None and xp >= target_xp:
                day_hit_max = day

        # Hours of pure active play to finish the track if uncapped (Session-1/2 check)
        pure_grind_hours = target_xp / max(1.0, combat_xp_per_min * 60.0 * p["efficiency"])
        bonus_chests = max(0, int((xp - target_xp) // 2000))
        results[p_name] = {
            "DayReachedMax": day_hit_max,
            "LevelAtDay28": min(bp["MaxLevel"], int(xp // bp["XpPerLevel"])),
            "TotalSeasonXp": round(xp),
            "PureGrindHoursUncapped": round(pure_grind_hours, 1),
            "PostMaxBonusChests": bonus_chests,
        }
    return results


def analyze_retention(cfg: I.ModelConfig) -> Dict:
    checkpoints = [
        (1, 1, 2, 1),
        (10, 2, 3, 2),
        (20, 3, 4, 3),
        (30, 4, 5, 3),
        (40, 5, 6, 4),
        (50, 5, 7, 7),
    ]
    return_hooks = [compute_return_hook_minutes(f, gp, wr, ws, cfg) for f, gp, wr, ws in checkpoints]
    flow_stages = [
        compute_tower_flow_ratio(10, 1, 2, 0.05, 3, 1, cfg),
        compute_tower_flow_ratio(20, 2, 3, 0.30, 4, 2, cfg),
        compute_tower_flow_ratio(30, 4, 4, 0.50, 5, 2, cfg),
        compute_tower_flow_ratio(40, 5, 5, 0.75, 6, 2, cfg),
        compute_tower_flow_ratio(50, 6, 6, 1.00, 6, 5, cfg),
    ]
    # Casual 4-week calendar Day-7 completions (5 days/week -> misses Sat/Sun!)
    casual_day7_in_28d = 0 if cfg.calendar_resets_on_miss else int((5 * 4) // 7)
    return {
        "ReturnHooks": return_hooks,
        "FlowStages": flow_stages,
        "BattlePass28d": simulate_battle_pass_28d(cfg),
        "CasualDay7CompletionsPerSeason": casual_day7_in_28d,
    }
