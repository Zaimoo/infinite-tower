"""Module 5: Priority #2 Retention-Aligned Monetization, Value Anchor & DevEx LTV Model."""
from __future__ import annotations

from typing import Dict, List, Tuple

from . import inputs as I
from .economy import frontier_per_minute, weapon_copies_and_cost_to_star


def cohort_30d_usd_per_10k(buy_rate: float, arppu: float, retention: Tuple[float, float, float]) -> float:
    """30-day net USD per 10,000 installs (70% creator share, blended standard / U.S. 18+ DevEx)."""
    d1, d7, d30 = retention
    blended = (1.0 - I.US18_ROBUX_SHARE) * I.DEVEX_STANDARD_USD + I.US18_ROBUX_SHARE * I.DEVEX_US18_USD
    player_days = 1.0 + 5.0 * ((d1 + d7) / 2.0) + 23.0 * ((d7 + d30) / 2.0)
    return 10.0 * player_days * 1000.0 * buy_rate * arppu * I.CREATOR_SHARE * blended


# Hours a permanent GamePass or Robux banner saves per 28-day season / per pull. These are ASSUMPTIONS (no tower
# resource maps onto them), so offers that use them are marked "assumed" in the report.
ASSUMED_PASS_HOURS = {"pass_forge_autoroll": 6.0, "pass_outskirts_vip": 8.0, "pass_fast_reveal": 4.0}
ASSUMED_HOURS_PER_MIRROR_PULL = 0.85
ASSUMED_HOURS_PER_ANVIL_PULL = 0.75
ASSUMED_SERVER_BOOST_HOURS = 1.0


def _offer_hours(o: Dict, fp: Dict[str, float], cfg: I.ModelConfig, eta: float) -> Tuple[float, bool]:
    """Active hours (at Core efficiency) an offer saves at one frontier floor, and whether the figure is assumed."""
    gpm = fp["GoldPerMin"] * eta
    gem_pm = fp["GemsPerMin"] * eta
    stone_pm = max(0.05, fp["StonesPerMin"] * eta)
    lim_pull = cfg.limited_banner["Cost10X"] / 10.0
    kind = o["Kind"]
    gold_min = o.get("IncomeMinutes", 0) * fp["GoldPerMin"]
    xp_hours = o.get("XpPotionMinutes", 0) / 60.0  # +100% combat XP for N min saves N min of the binding XP gate
    if kind == "Gems":
        # Gem packs with IncomeMinutes grant that many minutes of patrol Gems when it beats Amount (ShopConfig.GrantAmount).
        return max(o["Amount"], o.get("IncomeMinutes", 0) * fp["GemsPerMin"]) / gem_pm / 60.0, False
    if kind == "Gold":
        return max(o["Amount"], gold_min) / gpm / 60.0, False
    if kind == "LimitedPulls":
        return o["Amount"] * lim_pull / gem_pm / 60.0, False
    if kind == "LimitedBundle":
        return (o["Amount"] * lim_pull + o.get("BonusGems", 0)) / gem_pm / 60.0, False
    if kind == "StarterBundle":
        return (o.get("LimitedPulls", 0) * lim_pull / gem_pm + gold_min / gpm) / 60.0 + xp_hours, False
    if kind == "PotionBundle":
        return gold_min / gpm / 60.0 + xp_hours, False
    if kind == "BattlePass":
        prem = cfg.battle_pass["PremiumTotals"]
        gold = prem.get("Gold", 0) + prem.get("IncomeMinutes", 0) * fp["IncomeGoldPerMin"]
        return (prem["Gems"] / gem_pm + gold / gpm + prem["Stones"] / stone_pm) / 60.0 + prem.get("XpPotionMinutes", 0) / 60.0, False
    if kind == "MirrorPulls":
        return o["Amount"] * ASSUMED_HOURS_PER_MIRROR_PULL, True
    if kind == "AnvilPulls":
        return o["Amount"] * ASSUMED_HOURS_PER_ANVIL_PULL, True
    if kind == "ServerBoost":
        return ASSUMED_SERVER_BOOST_HOURS, True
    return ASSUMED_PASS_HOURS.get(o["Id"], 4.0), True


def evaluate_shop_offers(cfg: I.ModelConfig) -> Dict:
    """Prices every offer on ONE anchor: Robux per active frontier hour saved, relative to the Vault of Gems.

    `ValueVsVault` > 1 means the offer buys more hours per Robux than the Vault. Offers below 0.5x are traps;
    offers above 4x undercut the Vault so hard that they cannibalise it (except one-time starters and the Pass).
    """
    vault = next(o for o in cfg.shop_offers if o["Id"] == "gems_15700")
    gem_anchor = vault["Amount"] / vault["Robux"]
    eta = 0.65
    fps = {f: frontier_per_minute(f, cfg, include_alpha_stones=True) for f in (10, 25, 40)}
    vault_rph = {f: vault["Robux"] / _offer_hours(vault, fp, cfg, eta)[0] for f, fp in fps.items()}

    offer_rows = []
    flagged_offers = []
    for o in cfg.shop_offers:
        hours = {}
        assumed = False
        for f, fp in fps.items():
            h, assumed = _offer_hours(o, fp, cfg, eta)
            hours[f] = h
        value = vault_rph[25] / (o["Robux"] / max(1e-6, hours[25]))
        gems_per_r = (o["Amount"] / o["Robux"]) if o["Kind"] == "Gems" else None
        # SocialWhale offers are gifts to the server: low personal value is by design, not a trap.
        if o["Category"] != "SocialWhale" and (value < 0.50 or (value > 4.0 and o["Category"] not in ("Starter", "BattlePass"))):
            flagged_offers.append((o["Id"], round(value, 2)))
        offer_rows.append({
            "Id": o["Id"],
            "Label": o["Label"],
            "Category": o["Category"],
            "Robux": o["Robux"],
            "GemsPerRobux": round(gems_per_r, 1) if gems_per_r else None,
            "VsVaultAnchor": round(value, 2),
            "Assumed": assumed,
            "HoursF10": round(hours[10], 2),
            "HoursF25": round(hours[25], 2),
            "HoursF40": round(hours[40], 2),
            "RobuxPerHourF25": round(o["Robux"] / max(0.05, hours[25]), 1),
        })

    # Gilded Anvil 7★ whale check (live S! = 5,040 copies vs Option A = 22 copies)
    anvil_7 = weapon_copies_and_cost_to_star(8, 7, cfg)
    copies_needed = anvil_7["Copies1Star"]
    # Each 60-pull cycle gives: 60 * 0.40 (Focus) + ~3.6 (10-pull guarantee lift) + 1 Spark = ~28.6 Focus copies
    focus_copies_per_pull = 28.6 / 60.0
    expected_anvil_pulls = copies_needed / focus_copies_per_pull
    anvil_robux = round((expected_anvil_pulls / 10.0) * I.ANVIL_BANNER["Robux10X"])

    # Whale depth of the Gem gacha, in Robux at the Vault rate
    spark = cfg.permanent_banner.get("WishlistSpark")
    spark_robux = round(spark * cfg.permanent_banner["Cost10X"] / 10.0 / gem_anchor) if spark else None

    funnel_table = []
    blended_rate = (1.0 - I.US18_ROBUX_SHARE) * I.DEVEX_STANDARD_USD + I.US18_ROBUX_SHARE * I.DEVEX_US18_USD
    for s_name, (lb, la, pb, pa) in I.FUNNEL_STORE_ASSUMPTIONS.items():
        buy_rate, arppu = (pb, pa) if cfg.name == "proposed" else (lb, la)
        d1, d7, d30 = I.RETENTION_ASSUMPTIONS[s_name][cfg.name]
        gross_robux_1k_dau = 1000.0 * buy_rate * arppu
        earned_robux_1k_dau = gross_robux_1k_dau * I.CREATOR_SHARE
        usd_std = earned_robux_1k_dau * I.DEVEX_STANDARD_USD
        usd_blended_us18 = earned_robux_1k_dau * blended_rate
        avg_days_retained_30d = 1.0 + 5.0 * ((d1 + d7) / 2.0) + 23.0 * ((d7 + d30) / 2.0)
        cohort_10k_installs_usd = cohort_30d_usd_per_10k(buy_rate, arppu, (d1, d7, d30))
        funnel_table.append({
            "Scenario": s_name,
            "DailyBuyRatePct": round(buy_rate * 100.0, 2),
            "ARPPU_Robux": arppu,
            "Retention": (d1, d7, d30),
            "GrossRobuxPer1kDAU": round(gross_robux_1k_dau),
            "EarnedRobuxPer1kDAU": round(earned_robux_1k_dau),
            "DailyUSD_StdDevEx": round(usd_std, 2),
            "DailyUSD_BlendedUS18": round(usd_blended_us18, 2),
            "Avg30dPlayerDays": round(avg_days_retained_30d, 2),
            "Cohort30dUSD_Per10kInstalls": round(cohort_10k_installs_usd),
        })

    return {
        "VaultAnchorGemsPerRobux": round(gem_anchor, 2),
        "VaultRobuxPerHourF25": round(vault_rph[25], 1),
        "RestrictedGemsPerRobux": round(cfg.restricted_gems_per_robux, 2),
        "Offers": offer_rows,
        "FlaggedOffers": flagged_offers,
        "Anvil7StarWhaleCheck": {
            "CopiesNeeded": copies_needed,
            "ExpectedPulls": round(expected_anvil_pulls, 1),
            "ExpectedRobux": anvil_robux,
            "ApproxBuyerUSD": round(anvil_robux * 0.0125),
        },
        "MythicalSparkRobux": spark_robux,
        "FunnelScenarios": funnel_table,
    }
