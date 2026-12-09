"""Module 2: 50-Floor Difficulty, Survivability, Seed Parity & Rift Attunement Model."""
from __future__ import annotations

import math
from typing import Dict, List, Tuple

from . import inputs as I


def luau_round(x: float) -> int:
    """Matches Luau `math.round` for non-negative numbers (half rounds up)."""
    return int(math.floor(x + 0.5)) if x >= 0 else -int(math.floor(-x + 0.5))


def round_power(raw: float) -> int:
    """Matches TowerFloorConfig.luau:160-164 `roundPower`."""
    if raw < 100:
        return luau_round(raw)
    step = 10 ** (math.floor(math.log10(raw)) - 1)
    return luau_round(raw / step) * int(step)


def scheduled_interval(interval: float) -> float:
    """Matches StatBalance.luau:69-71 `B.ScheduledInterval`."""
    return math.ceil(max(I.TICK_SECONDS, interval) / I.TICK_SECONDS - 1e-10) * I.TICK_SECONDS


def hero_rarity_combat(tier: int) -> float:
    """Matches StatBalance.luau:20-25 `B.HeroRarityCombat`."""
    comp = 1.0 if tier <= I.RARITY_COMP_FULL_TIER else I.RARITY_COMP_ABOVE
    return comp * ((I.LEGACY_SUMMON_COMBAT_MULT * I.HERO_RARITY_COMBAT_MULT) ** (tier - 1))


def hero_rarity_labor(tier: int) -> float:
    """Matches StatBalance.luau:26-28 `B.HeroRarityLabor`."""
    comp = 1.0 if tier <= I.RARITY_COMP_FULL_TIER else I.RARITY_COMP_ABOVE
    return comp * ((I.LEGACY_SUMMON_LABOR_MULT * I.HERO_RARITY_LABOR_MULT) ** (tier - 1))


def build_anchors(cfg: I.ModelConfig) -> Tuple[List[Dict], List[Dict]]:
    """Builds legacy anchors (Floors 1..9 when unified_curve=False) and ExpectedSquads anchors."""
    legacy = []
    for fl, sz, hs, hl, hr, wr, ws in I.LEGACY_BUILDS:
        g = (I.LEGACY_SUMMON_COMBAT_MULT ** (hs - 1)) * (I.LEVEL_MULT ** (hl - 1)) * (I.HERO_RARITY_COMBAT_MULT ** (hr - 1))
        power = I.RARITY_POWER[wr] * I.WEAPON_STAR_MULTIPLIERS[ws]
        dmg = luau_round(40.0 * g * (1.0 + power / I.WEAPON_POWER_DIVISOR))
        hp = luau_round(300.0 * g * (1.0 + power / I.WEAPON_HP_DIVISOR))
        iv = scheduled_interval(0.85 / (1.0 + I.RARITY_SPEED[wr]))
        legacy.append({
            "Floor": fl,
            "DPS": sz * dmg / iv,
            "HP": float(hp),
            "MinHP": float(hp),
            "Size": sz,
            "SquadPower": sz * luau_round(10.0 * (dmg / iv) + hp),
        })

    anchors = []
    for fl, heroes, (wr, ws) in cfg.expected_squads:
        power = I.RARITY_POWER[wr] * I.WEAPON_STAR_MULTIPLIERS[ws]
        iv = scheduled_interval(0.85 / (1.0 + I.RARITY_SPEED[wr]))
        dps = 0.0
        log_hp = 0.0
        min_hp = float("inf")
        sq_power = 0
        for r, s, l in heroes:
            eff_lvl = (s - 1) * 10 + l
            g = hero_rarity_combat(r) * (I.HERO_PROMOTION_MULT ** (s - 1)) * (I.LEVEL_MULT ** (eff_lvl - 1))
            hit = luau_round(40.0 * g * (1.0 + power / I.WEAPON_POWER_DIVISOR))
            hp = float(luau_round(300.0 * g * (1.0 + power / I.WEAPON_HP_DIVISOR)))
            h_dps = hit / iv
            dps += h_dps
            log_hp += math.log(hp)
            min_hp = min(min_hp, hp)
            sq_power += luau_round(10.0 * h_dps + hp)
        anchors.append({
            "Floor": fl,
            "DPS": dps,
            "HP": math.exp(log_hp / len(heroes)),
            "MinHP": min_hp,
            "Size": len(heroes),
            "SquadPower": sq_power,
        })
    return legacy, anchors


def _interp_anchor(floor_id: int, cfg: I.ModelConfig, legacy: List[Dict], anchors: List[Dict]) -> Dict:
    lst = legacy if (not cfg.unified_curve and floor_id < 10) else anchors
    a, b = lst[0], lst[-1]
    for v in lst:
        if v["Floor"] <= floor_id:
            a = v
    for v in lst:
        if v["Floor"] >= floor_id:
            b = v
            break
    t = 0.0 if a["Floor"] == b["Floor"] else (floor_id - a["Floor"]) / (b["Floor"] - a["Floor"])
    dps = a["DPS"] * ((b["DPS"] / a["DPS"]) ** t)
    hp = a["HP"] * ((b["HP"] / a["HP"]) ** t)
    min_hp = a["MinHP"] * ((b["MinHP"] / a["MinHP"]) ** t)
    sq_pow = a["SquadPower"] * ((b["SquadPower"] / a["SquadPower"]) ** t)
    return {"DPS": dps, "HP": hp, "MinHP": min_hp, "Size": a["Size"], "SquadPower": sq_pow}


def get_floor_stats(floor_id: int, role: str, cfg: I.ModelConfig, legacy: List[Dict], anchors: List[Dict]) -> Tuple[int, int]:
    """Matches StatBalance.GetFloorStats (unscaled by TowerDifficulty)."""
    mult_hp, mult_atk = cfg.role_multipliers[role]
    interp = _interp_anchor(floor_id, cfg, legacy, anchors)
    if cfg.unified_curve:
        step = I.UNIFIED_BOSS_STEP if role == "BOSS" else 1.0
    else:
        step = I.BIOME_STEP[(floor_id - 1) % 5]
    return luau_round(interp["DPS"] * mult_hp * step), luau_round(interp["HP"] * mult_atk * step)


def get_tower_floor_stats(floor_id: int, role: str, cfg: I.ModelConfig, legacy: List[Dict], anchors: List[Dict]) -> Tuple[int, int]:
    """Matches StatBalance.GetTowerFloorStats (live tower combat stats)."""
    raw_hp, raw_atk = get_floor_stats(floor_id, role, cfg, legacy, anchors)
    td = cfg.tower_difficulty
    share = max(0.0, min(1.0, (50.0 - floor_id) / (50.0 - td["AtkTaperFrom"])))
    hp_scale = td["HP"]
    atk_scale = 1.0 + (td["ATK"] - 1.0) * share

    if not cfg.unified_curve and floor_id < 10:
        tcs = I.TOWER_COMBAT_SCALE_LIVE
        for i in range(1, len(tcs)):
            if floor_id <= tcs[i][0]:
                lo, hi = tcs[i - 1], tcs[i]
                u = (floor_id - lo[0]) / (hi[0] - lo[0])
                hp_scale *= lo[1] * ((hi[1] / lo[1]) ** u)
                atk_scale *= lo[2] * ((hi[2] / lo[2]) ** u)
                break
    return luau_round(raw_hp * hp_scale), max(1, luau_round(raw_atk * atk_scale))


def early_relief_at(floor_id: int, cfg: I.ModelConfig) -> Tuple[float, float]:
    """Matches StatBalance.EarlyReliefAt."""
    if cfg.unified_curve or floor_id >= 10:
        return 1.0, 1.0
    tcs = I.TOWER_COMBAT_SCALE_LIVE
    for i in range(1, len(tcs)):
        if floor_id <= tcs[i][0]:
            lo, hi = tcs[i - 1], tcs[i]
            u = (floor_id - lo[0]) / (hi[0] - lo[0])
            return lo[1] * ((hi[1] / lo[1]) ** u), lo[2] * ((hi[2] / lo[2]) ** u)
    return 1.0, 1.0


def recommended_power(floor_id: int, cfg: I.ModelConfig, legacy: List[Dict], anchors: List[Dict]) -> int:
    """Matches TowerFloorConfig `RecommendedPower`."""
    sq_pow = _interp_anchor(floor_id, cfg, legacy, anchors)["SquadPower"]
    if cfg.unified_curve or floor_id >= 10:
        return round_power(sq_pow)
    hp_r, atk_r = early_relief_at(floor_id, cfg)
    return round_power(sq_pow * math.sqrt(hp_r * atk_r))


def attunement_reference_power(floor_id: int, cfg: I.ModelConfig, legacy: List[Dict], anchors: List[Dict]) -> int:
    """Matches TowerFloorConfig.AttunementReferencePower (live vs fixed squad_power mode)."""
    if cfg.attunement_mode == "live_mob_sum":
        counts = I.ENCOUNTER_COUNTS_BY_INDEX[(floor_id - 1) % 5]
        total = 0.0
        for role, cnt in counts.items():
            if cnt > 0:
                m_hp, m_atk = get_floor_stats(floor_id, role, cfg, legacy, anchors)
                total += (m_hp + 10.0 * m_atk) * cnt
        return round_power(total * 0.28)
    # Proposed fix: reference the on-curve per-hero power (SquadPower / Size) at that floor. Past Floor 50 the
    # F45->F50 anchor growth is extrapolated, so the last floors keep the same headroom instead of collapsing.
    if floor_id > I.FLOOR_COUNT:
        last, prev = anchors[-1], anchors[-2]
        per_floor = ((last["SquadPower"] / last["Size"]) / (prev["SquadPower"] / prev["Size"])) ** (1.0 / (last["Floor"] - prev["Floor"]))
        return round_power(last["SquadPower"] / last["Size"] * per_floor ** (floor_id - I.FLOOR_COUNT))
    interp = _interp_anchor(floor_id, cfg, legacy, anchors)
    return round_power(interp["SquadPower"] / interp["Size"])


def build_attunement_caps(cfg: I.ModelConfig, legacy: List[Dict], anchors: List[Dict]) -> Dict[int, float]:
    """Matches StatFormulas.GetAttunementCap running-maximum table."""
    caps: Dict[int, float] = {}
    best = 0.0
    for f in range(1, I.FLOOR_COUNT + 1):
        if cfg.attunement_mode == "live_mob_sum":
            # Live: StatFormulas.GetAttunementCap clamps to Floor 50 and divides a whole-floor mob sum by squad size
            ahead = min(I.FLOOR_COUNT, f + I.ATTUNEMENT_FLOORS_AHEAD)
            ref = attunement_reference_power(ahead, cfg, legacy, anchors)
            per_hero = ref / _interp_anchor(f, cfg, legacy, anchors)["Size"]
        else:
            per_hero = attunement_reference_power(f + I.ATTUNEMENT_FLOORS_AHEAD, cfg, legacy, anchors)
        best = max(best, cfg.attunement_headroom * per_hero)
        caps[f] = best
    return caps


def compute_permanent_banner_squad_power(floor_id: int, cfg: I.ModelConfig) -> int | None:
    """Actual SquadPower at anchor floors when fielding Call of the Rift's real hero seeds."""
    row = next((r for r in cfg.expected_squads if r[0] == floor_id), None)
    if not row:
        return None
    _, heroes, (wr, ws) = row
    power = I.RARITY_POWER[wr] * I.WEAPON_STAR_MULTIPLIERS[ws]
    speed = I.RARITY_SPEED[wr]
    total = 0
    for r, s, l in heroes:
        seed_pool = cfg.banner_seeds["CALL_OF_THE_RIFT"].get(r, [(40, 300, 0.85, 14.0)])
        # Average across heroes sharing that tier on Call of the Rift
        tier_powers = []
        eff_lvl = (s - 1) * 10 + l
        g = hero_rarity_combat(r) * (I.HERO_PROMOTION_MULT ** (s - 1)) * (I.LEVEL_MULT ** (eff_lvl - 1))
        for atk1, hp1, base_iv, _ in seed_pool:
            dmg = luau_round(atk1 * g * (1.0 + power / I.WEAPON_POWER_DIVISOR))
            hp = luau_round(hp1 * g * (1.0 + power / I.WEAPON_HP_DIVISOR))
            iv = scheduled_interval(max(0.20, base_iv / (1.0 + speed)))
            tier_powers.append(luau_round(10.0 * (dmg / iv) + hp))
        total += luau_round(sum(tier_powers) / len(tier_powers))
    return total


def analyze_difficulty(cfg: I.ModelConfig) -> Dict:
    legacy, anchors = build_anchors(cfg)
    caps = build_attunement_caps(cfg, legacy, anchors)
    rows = []
    prev_reg_hp = None
    max_intra_step = 0.0
    max_cliff_floor = (1, 1.0)
    min_boss_hits = float("inf")
    min_boss_hits_floor = 1

    for f in range(1, I.FLOOR_COUNT + 1):
        interp = _interp_anchor(f, cfg, legacy, anchors)
        reg_hp, reg_atk = get_tower_floor_stats(f, "REGULAR", cfg, legacy, anchors)
        elite_hp, elite_atk = get_tower_floor_stats(f, "ELITE", cfg, legacy, anchors)
        is_boss = (f % 5 == 0)
        apex_role = "BOSS" if is_boss else "ALPHA"
        apex_hp, apex_atk = get_tower_floor_stats(f, apex_role, cfg, legacy, anchors)

        hp_step = (reg_hp / prev_reg_hp) if prev_reg_hp else 1.0
        if f > 1 and hp_step > max_cliff_floor[1]:
            max_cliff_floor = (f, hp_step)
        if (f - 1) % 5 != 0 and hp_step > max_intra_step:
            max_intra_step = hp_step
        prev_reg_hp = reg_hp

        # TTK at 75% uptime against on-curve DPS
        ApexTTK_75 = apex_hp / (interp["DPS"] * 0.75)
        weak_hits = interp["MinHP"] / apex_atk
        if is_boss and weak_hits < min_boss_hits:
            min_boss_hits = weak_hits
            min_boss_hits_floor = f

        rec_pow = recommended_power(f, cfg, legacy, anchors)
        perm_sq_pow = compute_permanent_banner_squad_power(f, cfg)
        avg_hero_pow = (perm_sq_pow or interp["SquadPower"]) / interp["Size"]
        att_ratio = caps[f] / avg_hero_pow
        att_vs_curve = caps[f] / (interp["SquadPower"] / interp["Size"])

        rows.append({
            "Floor": f,
            "IndexInBiome": (f - 1) % 5 + 1,
            "IsBoss": is_boss,
            "RegHP": reg_hp,
            "RegATK": reg_atk,
            "HPStep": hp_step,
            "EliteHP": elite_hp,
            "ApexRole": apex_role,
            "ApexHP": apex_hp,
            "ApexATK": apex_atk,
            "AnchorDPS": interp["DPS"],
            "ApexTTK75": ApexTTK_75,
            "WeakestHeroHP": interp["MinHP"],
            "WeakestSurvivalHits": weak_hits,
            "RecommendedPower": rec_pow,
            "HanSquadPower": interp["SquadPower"],
            "PermBannerSquadPower": perm_sq_pow,
            "RecVsPermRatio": (rec_pow / perm_sq_pow) if perm_sq_pow else None,
            "AttunementCap": caps[f],
            "AttCapVsAvgHero": att_ratio,
            "AttCapVsCurveHero": att_vs_curve,
        })

    # Biome-to-biome anchor DPS jumps
    biome_jumps = []
    for i in range(1, len(anchors)):
        a0, a1 = anchors[i - 1], anchors[i]
        if a1["Floor"] - a0["Floor"] == 5:
            biome_jumps.append((a0["Floor"], a1["Floor"], a1["DPS"] / a0["DPS"]))

    return {
        "Floors": rows,
        "MaxFloorStep": max_cliff_floor,
        "MaxIntraBiomeStep": max_intra_step,
        "MinBossWeakestHits": (min_boss_hits_floor, min_boss_hits),
        "BiomeDpsJumps": biome_jumps,
    }
