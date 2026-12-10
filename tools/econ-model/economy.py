"""Module 3: Economy Faucets, Sinks, Open Forge Pedestals, Weapon Costs & Inflation."""
from __future__ import annotations

import dataclasses
import math
from typing import Dict, List, Tuple

from . import inputs as I
from .difficulty import hero_rarity_labor, luau_round


def round_significant(value: float) -> int:
    """Matches ArtifactCatalog.luau:78-84 & FrontierIncome.luau:34-38."""
    if value < 1000:
        return luau_round(value)
    step = 10 ** (math.floor(math.log10(value)) - 2)
    return luau_round(value / step) * int(step)


def rarity_gold_factor(tier: int) -> float:
    """Matches StatBalance.luau:52-56 `B.RarityGoldFactor`."""
    idx = max(1, min(int(tier), len(I.RARITY_GOLD_MULTIPLIER) - 1))
    return float(I.RARITY_GOLD_MULTIPLIER[idx])


def xp_required_for_next_level(stars: int, level: int) -> int:
    """Matches StatFormulas.luau:34-36 `round(50 * E^1.45)`."""
    eff = (stars - 1) * 10 + level
    return luau_round(50.0 * (eff ** 1.45))


def cumulative_hero_xp(target_stars: int, target_level: int) -> int:
    """Total XP from 1★ Lv 1 to `target_stars`★ Lv `target_level`."""
    eff_end = (target_stars - 1) * 10 + target_level
    return sum(luau_round(50.0 * (e ** 1.45)) for e in range(1, eff_end))


def frontier_per_minute(floor_id: int, cfg: I.ModelConfig, include_alpha_stones: bool = False) -> Dict[str, float]:
    """Computes unboosted 100%-efficiency frontier rates per minute on `floor_id`."""
    prog = (floor_id - 1) / (I.FLOOR_COUNT - 1)
    biome_idx = (floor_id - 1) // I.FLOORS_PER_BIOME
    geode, urn, core, heart = cfg.biome_relic_payouts[biome_idx]
    urn_chance = 0.12 + (0.25 - 0.12) * prog

    reg_gold = luau_round(I.BASE_ROLE_REWARDS["REGULAR"][0] * (I.REWARD_GOLD_PER_FLOOR ** (floor_id - 1)))
    eli_gold = luau_round(I.BASE_ROLE_REWARDS["ELITE"][0] * (I.REWARD_GOLD_PER_FLOOR ** (floor_id - 1)))
    base_kill_gold = 30.0 * reg_gold + 3.0 * eli_gold
    kill_gold = base_kill_gold * I.KILL_GOLD_MULTIPLIER

    # Kill Gems: integer round in live where base >= 1; fractional EV supported in proposed
    def _kill_gem(role: str) -> float:
        base = cfg.kill_gems_by_role[role]
        scaled = base * (1.0 + cfg.kill_gem_floor_scaling * (floor_id - 1)) * I.KILL_GEM_MULTIPLIER
        return float(luau_round(scaled)) if base >= 1.0 else scaled

    kill_gems = 30.0 * _kill_gem("REGULAR") + 3.0 * _kill_gem("ELITE")

    relic_gold_mult = I.relic_gold_floor_mult(floor_id)
    relic_gem_mult = 1.0 + I.RELIC_GEM_FLOOR_SCALING * (floor_id - 1)
    relic_gold = (geode[0] * (1.0 - urn_chance) + urn[0] * urn_chance) * relic_gold_mult
    relic_gems = (geode[1] * (1.0 - urn_chance) + urn[1] * urn_chance) * relic_gem_mult

    # Repeat stone drops: Regular banked relic + 3 Elites (+ optional 0.25 Alpha/min)
    elite_stone_chance = 0.04 + 0.04 * prog
    stones = (geode[2] * (1.0 - urn_chance) + urn[2] * urn_chance) + 3.0 * elite_stone_chance
    if include_alpha_stones:
        alpha_chance = 0.30 + 0.40 * prog
        alpha_mult = 1.5 if (biome_idx + 1) >= 6 else 1.0
        stones += 0.25 * alpha_chance * alpha_mult
    stones *= cfg.repeat_stone_scale

    # Combat XP per hero per minute: capped by cooldown (at most 60 / Cooldown awards/min)
    c_xp = cfg.combat_xp
    floor_xp_mult = cfg.combat_xp_floor_growth ** (floor_id - 1)
    awards_per_min = 60.0 / c_xp["Cooldown"]
    # Mix of Regular (90%) + Elite (10%) triggers during active combat
    avg_award = (0.90 * c_xp["REGULAR"] + 0.10 * c_xp["ELITE"]) * floor_xp_mult
    combat_xp_per_hero_min = awards_per_min * avg_award

    return {
        "Floor": floor_id,
        "GoldPerMin": kill_gold + relic_gold,
        # FrontierIncome.GoldPerMinute: kills at their base table Gold. Prices and rewards in minutes of income use it.
        "IncomeGoldPerMin": base_kill_gold + relic_gold,
        "GemsPerMin": kill_gems + relic_gems,
        "StonesPerMin": stones,
        "CombatXpPerHeroMin": combat_xp_per_hero_min,
        "KillGoldShare": kill_gold / max(1.0, kill_gold + relic_gold),
        "RelicGoldShare": relic_gold / max(1.0, kill_gold + relic_gold),
    }


def patrol_gold_ratio(floor_id: int, payouts) -> float:
    """Matches FrontierIncome.PatrolGoldRatio: (kills at the paid 3x rate + relic) / (kills at the base table + relic)
    on `floor_id`, with the dense-floor Regular bonus. Tree and pedestal prices are multiplied by it so they cost the
    same minutes of play as before kill rewards tripled. `payouts` is the relic table (live or re-anchored)."""
    f = max(1, floor_id)
    prog = (f - 1) / (I.FLOOR_COUNT - 1)
    geode, urn = payouts[(f - 1) // I.FLOORS_PER_BIOME][0], payouts[(f - 1) // I.FLOORS_PER_BIOME][1]
    urn_chance = 0.12 + (0.25 - 0.12) * prog
    dense = I.DENSE_REGULAR_SCALE if f >= I.DENSE_FLOOR_FROM else 1.0
    reg_raw = I.BASE_ROLE_REWARDS["REGULAR"][0] * (I.REWARD_GOLD_PER_FLOOR ** (f - 1))
    eli_raw = I.BASE_ROLE_REWARDS["ELITE"][0] * (I.REWARD_GOLD_PER_FLOOR ** (f - 1))
    relic = (geode[0] * (1.0 - urn_chance) + urn[0] * urn_chance) * I.relic_gold_floor_mult(f) * dense
    base = 30.0 * dense * luau_round(reg_raw) + 3.0 * luau_round(eli_raw)
    paid = 30.0 * dense * luau_round(reg_raw * I.KILL_GOLD_MULTIPLIER) + 3.0 * luau_round(eli_raw * I.KILL_GOLD_MULTIPLIER)
    return (paid + relic) / (base + relic)


def fortress_tree_node_cost(gold: int, gate: int, minutes, cfg: I.ModelConfig) -> int:
    """Matches FortressTree.BaseCost: max(Gold, minutes x frontier Gold/min at gate) x the patrol Gold ratio at the
    gate, rounded to 3 significant figures. Income and the ratio use the live (base) relic table in every preset, so
    GemReanchor never lowers tree prices."""
    price = float(gold)
    if minutes:
        base = dataclasses.replace(cfg, biome_relic_payouts=I.BIOME_RELIC_PAYOUTS_LIVE)
        price = max(price, minutes * frontier_per_minute(max(1, gate), base)["IncomeGoldPerMin"])
    if price <= 0:
        return 0
    return round_significant(price * patrol_gold_ratio(gate, I.BIOME_RELIC_PAYOUTS_LIVE))


def fortress_tree_total_gold(cfg: I.ModelConfig) -> int:
    """Every bought Fortress Tree node once (Eternal Stoking excluded)."""
    return sum(fortress_tree_node_cost(g, gate, m, cfg) for _, g, gate, m in I.FORTRESS_TREE_NODES)


def compute_open_forge_pedestal_costs(cfg: I.ModelConfig) -> Dict[int, Dict[str, float]]:
    """Matches ArtifactCatalog.luau Open Forge Standard/Enhanced pedestal prices (three Urns x the patrol Gold ratio).
    Always the live (base) relic table: GemReanchor never changes pedestal prices."""
    table: Dict[int, Dict[str, float]] = {}
    for tier_idx, target_floor in enumerate(I.FORGE_RARITY_TARGET_FLOOR, start=1):
        biome_idx = (target_floor - 1) // 5
        urn_gold = I.BIOME_RELIC_PAYOUTS_LIVE[biome_idx][1][0]
        gold_mult = I.relic_gold_floor_mult(target_floor)
        std_cost = round_significant(urn_gold * gold_mult * patrol_gold_ratio(target_floor, I.BIOME_RELIC_PAYOUTS_LIVE) * I.FORGE_PEDESTAL_PRICE_MULT)
        enh_cost = round_significant(std_cost * I.FORGE_ENHANCED_COST_MULT)
        blended_cost = (1.0 - I.FORGE_ENHANCED_SHARE) * std_cost + I.FORGE_ENHANCED_SHARE * enh_cost
        table[tier_idx] = {
            "TargetFloor": target_floor,
            "BaseRollRate": I.FORGE_ROLL_RATES[tier_idx - 1],
            "StandardGold": std_cost,
            "EnhancedGold": enh_cost,
            "BlendedGold": blended_cost,
        }
    return table


def apply_roll_luck(base_rates: List[float], luck_bonus: float) -> List[float]:
    """Matches RollLuck.luau / SummonLuck.luau: upper tiers multiplied by (1 + luck), tier 1 absorbs remainder."""
    if luck_bonus <= 0:
        return list(base_rates)
    mult = 1.0 + luck_bonus
    upper = [r * mult for r in base_rates[1:]]
    s_upper = sum(upper)
    if s_upper >= 1.0:
        return [0.0] + [u / s_upper for u in upper]
    return [1.0 - s_upper] + upper


def weapon_copies_and_cost_to_star(rarity: int, target_star: int, cfg: I.ModelConfig) -> Dict[str, float]:
    """Computes 1★ copies, promotion Gold, and promotion Gems needed to build ONE weapon at `target_star`."""
    if target_star <= 1:
        ped = compute_open_forge_pedestal_costs(cfg).get(min(rarity, 7), {"BlendedGold": 0.0})["BlendedGold"]
        return {"Copies1Star": 1, "PromoGold": 0.0, "PedestalGold": ped if rarity <= 7 else 0.0, "PromoGems": 0}

    rf = rarity_gold_factor(rarity)
    ped_unit = compute_open_forge_pedestal_costs(cfg).get(min(rarity, 7), {"BlendedGold": 0.0})["BlendedGold"] if rarity <= 7 else 0.0

    if cfg.weapon_donor_mode == "live_factorial":
        # Live bug: donors must match target.Star AND count = 1..6 -> S! copies and recursive promo Gold!
        copies = 1
        promo_gold = 0.0
        promo_gems = 0
        for s in range(1, target_star):
            donors, base_g, gems = I.WEAPON_PROMOTION_COSTS[s]
            step_g = luau_round(base_g * rf)
            # Building (1 + donors) items at star `s`, then paying step_g + gems once to reach `s + 1`
            promo_gold = (1 + donors) * promo_gold + step_g
            promo_gems = (1 + donors) * promo_gems + gems
            copies = (1 + donors) * copies
        return {
            "Copies1Star": copies,
            "PromoGold": promo_gold,
            "PedestalGold": copies * ped_unit,
            "PromoGems": promo_gems,
        }

    # Option A (approved): 1..6 donors of 1★ same-rarity duplicates -> 1 + sum(1..S-1) copies!
    donors_sum = sum(I.WEAPON_PROMOTION_COSTS[s][0] for s in range(1, target_star))
    copies = 1 + donors_sum
    promo_gold = sum(luau_round(I.WEAPON_PROMOTION_COSTS[s][1] * rf) for s in range(1, target_star))
    promo_gems = sum(I.WEAPON_PROMOTION_COSTS[s][2] for s in range(1, target_star))
    return {
        "Copies1Star": copies,
        "PromoGold": float(promo_gold),
        "PedestalGold": copies * ped_unit,
        "PromoGems": promo_gems,
    }


def hero_promotion_cost_to_star(rarity: int, start_star: int, target_star: int) -> Tuple[int, int]:
    """Returns (Gold, PromotionStones) to promote one hero from `start_star` to `target_star`."""
    rf = rarity_gold_factor(rarity)
    gold = 0
    stones = 0
    for s in range(start_star, target_star):
        base_g, st = I.HERO_PROMOTION_COSTS[s]
        gold += luau_round(base_g * rf)
        stones += st
    return gold, stones


def guard_post_rates(floor_id: int, gp_level: int, worker_rarity: int, worker_star: int, worker_lvl: int, cfg: I.ModelConfig) -> Dict[str, float]:
    """Computes Guard Post online Gold/min and capped overnight offline Gold."""
    _, max_workers, base_gpm, max_off_min, off_eff = I.GUARD_POST_LEVELS[gp_level]
    eff_lvl = (worker_star - 1) * 10 + worker_lvl
    labor_one = 16.0 * hero_rarity_labor(worker_rarity) * (1.35 ** (worker_star - 1)) * (1.0 + 0.05 * (eff_lvl - 1)) * 1.25
    sum_labor = max_workers * labor_one
    boss_tier = floor_id // 5
    perk_rate = 1.10 if gp_level >= 5 else 1.0
    perk_off_min = 120 if gp_level >= 3 else 0

    formula_rate = (base_gpm * perk_rate + I.GUARD_POST_LABOR_MULT * sum_labor) * (1.0 + I.GUARD_POST_BOSS_TIER_MULT * boss_tier)

    if cfg.guard_post_frontier_share_by_level:
        fp_gpm = frontier_per_minute(max(1, floor_id), cfg)["IncomeGoldPerMin"]
        share = cfg.guard_post_frontier_share_by_level[gp_level]
        rate = max(formula_rate, fp_gpm * share)
    else:
        rate = formula_rate

    cap_min = max_off_min + perk_off_min
    return {
        "OnlineGoldPerMin": rate,
        "MaxOfflineMinutes": cap_min,
        "Offline8hGold": math.floor(min(480, cap_min) * rate * off_eff),
        "OfflineCapGold": math.floor(cap_min * rate * off_eff),
    }


def expected_fodder_xp_per_pull(banner: Dict, recipient_eff_lvl: int = 25) -> float:
    """Expected Pit synthesis XP per banner summon (PitMath.GetSynthesisXP)."""
    ev = 0.0
    for idx, prob in enumerate(banner["Rates"]):
        rarity = idx + 1
        eff_stars = min(7, rarity)
        base_xp = I.PIT_SYNTHESIS["BaseXP"] * (I.PIT_SYNTHESIS["StarMultiplier"] ** (eff_stars - 1)) + I.PIT_SYNTHESIS["LevelXP"] * 1
        gap = max(0, recipient_eff_lvl - 1 - I.PIT_SYNTHESIS["EfficiencyGrace"])
        eff = max(I.PIT_SYNTHESIS["MinimumEfficiency"], 1.0 - gap * I.PIT_SYNTHESIS["EfficiencyLossPerLevel"])
        ev += prob * math.floor(base_xp * eff + 0.5)
    return ev


def build_economy_summary(cfg: I.ModelConfig) -> Dict:
    sample_floors = [1, 5, 10, 15, 20, 25, 30, 35, 40, 45, 50]
    floor_table = [frontier_per_minute(f, cfg, include_alpha_stones=True) for f in sample_floors]
    strict_check_table = [frontier_per_minute(f, cfg, include_alpha_stones=False) for f in [1, 10, 20, 30, 40, 50]]
    pedestals = compute_open_forge_pedestal_costs(cfg)

    # Squad promotion & weapon sink summary for Floor 50 target squad
    f50_squad = cfg.expected_squads[-1]
    _, f50_heroes, (f50_wr, f50_ws) = f50_squad
    f50_hero_gold = 0
    f50_hero_stones = 0
    for r, s, _ in f50_heroes:
        g, st = hero_promotion_cost_to_star(r, 1, s)
        f50_hero_gold += g
        f50_hero_stones += st

    wep_5star = weapon_copies_and_cost_to_star(f50_wr, f50_ws, cfg)
    wep_7star_myth = weapon_copies_and_cost_to_star(7, 7, cfg)
    wep_7star_anvil = weapon_copies_and_cost_to_star(8, 7, cfg)

    gold_f1 = frontier_per_minute(1, cfg)["GoldPerMin"]
    gold_f50 = frontier_per_minute(50, cfg)["GoldPerMin"]

    return {
        "FloorTable": floor_table,
        "StrictCheckTable": strict_check_table,
        "PedestalTable": pedestals,
        "GoldInflationRatio": gold_f50 / gold_f1,
        "FortressTreeFixedGold": fortress_tree_total_gold(cfg),
        "Floor50SquadHeroPromoGold": f50_hero_gold,
        "Floor50SquadHeroPromoStones": f50_hero_stones,
        "Floor50SingleWeaponSpec": (f50_wr, f50_ws),
        "Floor50FiveWeaponsCost": {
            "TotalCopies": 5 * wep_5star["Copies1Star"],
            "PedestalGold": 5 * wep_5star["PedestalGold"],
            "PromoGold": 5 * wep_5star["PromoGold"],
            "PromoGems": 5 * wep_5star["PromoGems"],
        },
        "Mythical7StarSingleWeapon": wep_7star_myth,
        "Anvil7StarSingleWeapon": wep_7star_anvil,
        "PermFodderXpAtEffFloor": expected_fodder_xp_per_pull(cfg.permanent_banner, recipient_eff_lvl=30),
        "PermFodderXpRaw": expected_fodder_xp_per_pull(cfg.permanent_banner, recipient_eff_lvl=1),
    }
