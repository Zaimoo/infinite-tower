"""Infinite Tower economy model inputs.

Every live constant carries a comment citing its exact `file:line` in `src/`.
Supports two presets side by side:
  - `live`: exact current runtime behavior verified against Git & Studio MCP.
  - `proposed`: retention-first (Priority #1) + aligned monetization (Priority #2)
    configuration using Option A weapon promotion (1..6 of 1-star same-rarity donors = 22 copies to 7-star).
"""
from __future__ import annotations

import copy
from dataclasses import dataclass, field
from typing import Dict, List, Tuple

# ==============================================================================
# 1. TOWER FLOORS, RELICS & FRONTIER INCOME
# ==============================================================================

# src/ReplicatedStorage/Shared/Config/TowerFloorConfig.luau:32-47
FLOOR_COUNT = 50
FLOORS_PER_BIOME = 5
REWARD_GOLD_PER_FLOOR = 1.055  # TowerFloorConfig.luau:41
BASE_ROLE_REWARDS = {
    # role: (base_gold, unused_xp_reward)  -- TowerFloorConfig.luau:43-46
    "REGULAR": (80, 20),
    "ELITE": (210, 55),
    "ALPHA": (450, 110),
    "BOSS": (800, 200),
}

# src/ReplicatedStorage/Shared/Config/TowerFloorConfig.luau:251-252
KILL_GEMS_BY_ROLE_LIVE = {"REGULAR": 1.0, "ELITE": 5.0, "ALPHA": 10.0, "BOSS": 50.0}
KILL_GEM_FLOOR_SCALING_LIVE = 0.02
# TowerFloorConfig.KillGoldMultiplier / KillGemMultiplier: every kill pays 3x its table Gold and Gems. Prices set in
# minutes of income (Fortress Tree, Guard Post, calendar and Battle Pass Gold) read the base table (IncomeGoldPerMin).
KILL_GOLD_MULTIPLIER = 3.0
KILL_GEM_MULTIPLIER = 3.0
# FrontierIncome.DenseFloorFrom / DenseRegularScale: from Floor 21 Regular kills and their relics come 20% faster.
DENSE_FLOOR_FROM = 21
DENSE_REGULAR_SCALE = 1.2

# src/ReplicatedStorage/Shared/Config/TowerFloorConfig.luau RelicFloorMultipliers
RELIC_GOLD_FLOOR_SCALING = 0.05  # per floor inside the biome: x1.00 .. x1.20, restarting at each biome
RELIC_GEM_FLOOR_SCALING = 0.01   # per floor above Floor 1


# src/ReplicatedStorage/Shared/Config/RelicConfig.luau ReanchorGemScaleByBiome (GemReanchor on; live multiplier 1)
REANCHOR_GEM_SCALE_BY_BIOME = [3.50, 3.28, 3.06, 2.83, 2.61, 2.39, 2.17, 1.94, 1.72, 1.51]


def relic_gold_floor_mult(floor_id: int) -> float:
    """Matches TowerFloorConfig.RelicFloorMultipliers (Gold): scaling restarts at each biome's first floor."""
    return 1.0 + RELIC_GOLD_FLOOR_SCALING * ((floor_id - 1) % FLOORS_PER_BIOME)

# src/ReplicatedStorage/Shared/Config/TowerFloorConfig.luau:194-200
RELIC_DROP_STEP = 11
RELIC_DROPS = {
    "REGULAR": {"Drop": (0.04, 0.065, 0.055), "Heart": (0.0, 0.0), "Core": (0.0, 0.0), "Urn": (0.12, 0.25)},
    "ELITE": {"Drop": (0.16, 0.24, 0.22), "Heart": (0.0, 0.0), "Core": (0.06, 0.15), "Urn": (0.30, 0.40)},
    "ALPHA": {"Drop": (0.32, 0.40, 0.45), "Heart": (0.02, 0.05), "Core": (0.0, 0.0), "Urn": (0.45, 0.55)},
    "BOSS": {"Drop": (0.38, 0.44, 0.49), "Heart": (0.04, 0.10), "Core": (0.0, 0.0), "Urn": (0.45, 0.55)},
}

# src/ReplicatedStorage/Shared/Config/TowerFloorConfig.luau:203-208
PROMOTION_STONE_DROPS = {
    "REGULAR": {"Chance": (0.0, 0.0), "Min": 0, "Max": 0},
    "ELITE": {"Chance": (0.04, 0.08), "Min": 1, "Max": 1},
    "ALPHA": {"Chance": (0.30, 0.70), "Min": 1, "Max": 2},
    "BOSS": {"Chance": (0.60, 1.00), "Min": 1, "Max": 3},
}

# src/ReplicatedStorage/Shared/Config/RelicConfig.luau:171 (extracted 1:1 via Studio MCP)
# Per biome 1..10: [Geode, Urn, Core, Heart] -> (gold, gems, stones)
BIOME_RELIC_PAYOUTS_LIVE: List[List[Tuple[int, int, int]]] = [
    [(325, 94, 0), (625, 139, 0), (950, 344, 0), (1300, 650, 0)],
    [(1450, 102, 0), (1950, 152, 1), (2500, 367, 1), (3100, 750, 1)],
    [(3400, 110, 0), (4500, 165, 1), (5800, 390, 1), (7500, 850, 2)],
    [(9000, 125, 1), (11500, 190, 2), (15000, 435, 2), (19500, 1150, 3)],
    [(22000, 140, 1), (27500, 215, 2), (34000, 480, 3), (42000, 1550, 3)],
    [(32500, 155, 2), (39000, 240, 3), (46800, 525, 3), (57200, 2100, 4)],
    [(65000, 170, 2), (78000, 265, 4), (94250, 570, 4), (113750, 2850, 4)],
    [(130000, 185, 3), (152750, 290, 4), (178750, 615, 4), (208000, 3850, 5)],
    [(240500, 200, 3), (279500, 315, 4), (325000, 660, 5), (377000, 5200, 5)],
    [(435500, 215, 4), (507000, 340, 5), (585000, 705, 5), (715000, 7000, 6)],
]

# src/ReplicatedStorage/Shared/Util/FrontierIncome.luau:13-14 + plan spec (0.25 Alpha/min)
FRONTIER_KILLS_PER_MIN = {"REGULAR": 30.0, "ELITE": 3.0, "ALPHA": 0.25}
FRONTIER_RELICS_PER_MIN = 1.0

# src/ServerScriptService/Core/TowerLayout.luau:5483 (exact Studio MCP counts by IndexInBiome 1..5)
ENCOUNTER_COUNTS_BY_INDEX = [
    {"REGULAR": 18, "ELITE": 1, "ALPHA": 1, "BOSS": 0},
    {"REGULAR": 23, "ELITE": 2, "ALPHA": 1, "BOSS": 0},
    {"REGULAR": 25, "ELITE": 3, "ALPHA": 1, "BOSS": 0},
    {"REGULAR": 34, "ELITE": 4, "ALPHA": 1, "BOSS": 0},
    {"REGULAR": 33, "ELITE": 6, "ALPHA": 0, "BOSS": 1},
]

# src/ReplicatedStorage/Shared/Config/TowerHardcoreConfig.luau:12-17
WIPE_LOSS_FRACTION = 0.25
STREAK_BONUS_PER_FLOOR = 0.05
STREAK_BONUS_CAP = 1.00
STARTER_GEMS = 900
STARTER_GOLD = 500  # src/ServerScriptService/Core/DataManager.server.luau:521

# src/ServerScriptService/Combat/CombatSimulation.server.luau:3431-3441
FIRST_CLEAR_BOSS_GOLD_MULT = 3
FIRST_CLEAR_FLOOR_GEMS_BASE = 10
FIRST_CLEAR_FLOOR_GEMS_PER_FLOOR = 2
FIRST_CLEAR_BIOME_BOSS_GEMS_PER_TIER = 300

# ==============================================================================
# 2. STAT BALANCE, HEROES, PIT & RIFT ATTUNEMENT
# ==============================================================================

# src/ReplicatedStorage/Shared/Config/StatBalance.luau:5-56
TICK_SECONDS = 0.10
HERO_PROMOTION_MULT = 1.5
LEVEL_MULT = 1.08
HERO_RARITY_COMBAT_MULT = 1.35
HERO_RARITY_LABOR_MULT = 1.12
LEGACY_SUMMON_COMBAT_MULT = 3.0
LEGACY_SUMMON_LABOR_MULT = 1.35
RARITY_COMP_FULL_TIER = 3
RARITY_COMP_ABOVE = 0.5
MIRROR_BASE = {7: 1.10, 8: 1.20, 9: 1.30, 10: 1.40, 11: 1.50}
MIRROR_PER_STAR = 0.02
MAX_HERO_INVENTORY = 50
MAX_ARTIFACT_INVENTORY = 50
WEAPON_POWER_DIVISOR = 40.0
WEAPON_HP_DIVISOR = 40.0
WEAPON_STAR_MULTIPLIERS = [0.0, 1.0, 1.6, 2.5, 4.0, 6.5, 10.0, 16.0]
RARITY_POWER = [
    0, 20, 60, 180, 540, 1400, 3500, 7000,
    10000, 14000, 20000, 28000, 40000, 56000, 80000, 112000, 160000,
]
RARITY_SPEED = [
    0.0, 0.05, 0.075, 0.10, 0.13, 0.165, 0.20, 0.30,
    0.35, 0.40, 0.45, 0.50, 0.55, 0.60, 0.65, 0.70, 0.75,
]
RARITY_GOLD_MULTIPLIER = [0, 1, 1, 1.5, 3, 8, 25, 60]

# src/ReplicatedStorage/Shared/Config/StatBalance.luau:84, 100-110, 126-168
LEGACY_BUILDS = [
    (1, 2, 2, 5, 2, 1, 1),
    (5, 3, 2, 10, 2, 2, 1),
    (10, 4, 3, 10, 3, 3, 1),
]
TOWER_COMBAT_SCALE_LIVE = [
    (1, 0.225, 0.12),
    (2, 0.24, 0.18),
    (3, 0.27, 0.28),
    (4, 0.30, 0.36),
    (5, 0.32, 0.45),
    (10, 0.13, 0.32),
]
EXPECTED_SQUADS_LIVE = [
    (10, [(3, 2, 5), (3, 2, 1), (3, 1, 10), (2, 1, 10)], (3, 1)),
    (15, [(4, 2, 5), (3, 2, 10), (3, 2, 5), (3, 2, 5), (3, 1, 10)], (4, 1)),
    (20, [(4, 3, 1), (4, 2, 10), (3, 3, 1), (3, 2, 10), (3, 2, 10)], (4, 2)),
    (25, [(5, 2, 5), (4, 3, 5), (4, 3, 1), (4, 2, 10), (3, 3, 5)], (5, 1)),
    (30, [(5, 3, 10), (5, 3, 5), (5, 3, 5), (4, 3, 10), (4, 4, 1)], (5, 2)),
    (35, [(6, 3, 10), (5, 4, 5), (5, 4, 5), (5, 4, 1), (5, 3, 10)], (5, 3)),
    (40, [(6, 4, 10), (6, 4, 5), (5, 5, 5), (5, 5, 1), (5, 4, 10)], (6, 2)),
    (45, [(7, 6, 1), (6, 6, 1), (6, 5, 10), (6, 5, 10), (6, 5, 10)], (6, 4)),
    (50, [(7, 7, 10), (7, 7, 10), (6, 7, 10), (6, 7, 10), (6, 7, 10)], (6, 5)),
]
BIOME_STEP = [0.85, 0.95, 1.05, 1.15, 1.30]
# StatBalance.UnifiedBossStep: with the unified curve every floor follows the anchor curve (no sawtooth); only the Biome Boss
# keeps the boss floor's x1.30, so the boss fight is as tough as before against its floor.
UNIFIED_BOSS_STEP = 1.30
ROLE_MULTIPLIERS_LIVE = {
    "REGULAR": (2.0, 0.085),
    "ELITE": (8.0, 0.135),
    "ALPHA": (15.0, 0.155),
    "BOSS": (25.0, 0.165),
}
TOWER_DIFFICULTY_LIVE = {"HP": 1.35, "ATK": 1.20, "AtkTaperFrom": 40}

# src/ReplicatedStorage/Shared/Util/StatFormulas.luau:194-195
ATTUNEMENT_HEADROOM = 1.25
# Combat Step 12 / economy Step 5 (EconomyTuning AttunementHeadroom): with the unified curve and the per-hero reference
# on, 1.13 keeps the cap <= 2.5x an on-curve hero on every floor (peak 2.48x on F1; 1.25 peaks at 2.74x).
PROPOSED_ATTUNEMENT_HEADROOM = 1.13
ATTUNEMENT_FLOORS_AHEAD = 2

# src/ReplicatedStorage/Shared/Config/PitBalanceConfig.luau:13-39
PIT_SYNTHESIS = {
    "BaseXP": 100,
    "StarMultiplier": 3,
    "LevelXP": 25,
    "EfficiencyGrace": 5,
    "EfficiencyLossPerLevel": 0.025,
    "MinimumEfficiency": 0.55,
    "GoldPerXP": 1.0,
    "MinimumGold": 50,
}
HERO_PROMOTION_COSTS = {
    # current_star -> (base_gold, promotion_stones)  -- PitBalanceConfig.luau:31-36
    1: (1500, 1),
    2: (7500, 3),
    3: (35000, 8),
    4: (150000, 18),
    5: (450000, 40),
    6: (1250000, 85),
}
COMBAT_XP_LIVE = {
    # PitBalanceConfig.CombatXP via CombatXpRules.Amount. The v2 audit's ALPHA bug (Alphas fell into Ring1 = 25) was
    # fixed in economy Step 7: Alphas grant the Elite amount.
    "REGULAR": 25.0,
    "ELITE": 65.0,
    "ALPHA": 65.0,
    "BOSS": 150.0,
    "Cooldown": 8.0,
}

# src/ReplicatedStorage/Shared/Config/HeroCatalog.luau:40-145 & Seeds (extracted via Studio MCP)
PERMANENT_BANNER_LIVE = {
    "Id": "CALL_OF_THE_RIFT",
    "Cost1X": 100,
    "Cost10X": 900,
    "MaxPity": 120,
    "PityMinTier": 5,
    "TenPullMinTier": 3,
    "FirstTenPullMinTier": 4,
    "Limited5050": False,
    "SoftPityStart": None,
    "WishlistSpark": None,
    "Rates": [0.7514, 0.1800, 0.0470, 0.0165, 0.0033, 0.0015, 0.0003],
}
LIMITED_BANNER_LIVE = {
    "Id": "A_STARS_ARRIVAL",
    "Cost1X": 200,
    "Cost10X": 1800,
    "MaxPity": 100,
    "PityMinTier": 5,
    "TenPullMinTier": 3,
    "FirstTenPullMinTier": 3,
    "Limited5050": True,
    "SoftPityStart": None,
    "WishlistSpark": None,
    "Rates": [0.6114, 0.2400, 0.0950, 0.0380, 0.0120, 0.0030, 0.0006],
}
MIRROR_BANNER = {
    "Id": "GILDED_MIRROR",
    "Robux1X": 49,
    "Robux10X": 499,
    "TenPullMinTier": 9,
    "SparkPulls": 80,
    "RestrictedGemsPerPull_Live": 150,
    "RatesByTier": {7: 0.50, 8: 0.28, 9: 0.14, 10: 0.06, 11: 0.02},
}

# Canonical hero seeds per banner & tier from Studio MCP inspection (ATK_1Star, HP_1Star, Interval, Labor_1Star)
BANNER_HERO_SEEDS_LIVE = {
    "CALL_OF_THE_RIFT": {
        1: [(36, 340, 1.05, 15.0), (46, 220, 1.00, 18.0)],  # Gide, Shurn
        2: [(36, 450, 1.00, 16.0)],                          # Aaron (economy Step 4 parity; was 28/450/1.10, 0.57x Han DPS)
        3: [(38, 300, 0.95, 20.0)],                          # Catio (economy Step 4 parity; was 24/280/1.05, 0.49x)
        4: [(42, 220, 0.80, 16.0)],                          # Aeli (1.18x Han DPS)
        5: [(40, 450, 1.00, 18.0), (44, 300, 0.90, 22.0)],   # Ignis, Diran (economy Step 4 parity; were 0.49x / 0.41x)
        6: [(62, 320, 0.75, 20.0), (60, 220, 1.00, 22.0)],   # Edis, Vane
        7: [(40, 300, 0.85, 14.0)],                          # Han (1.00x calibration seed)
    },
    "A_STARS_ARRIVAL": {
        1: [(34, 210, 0.80, 13.0)],                          # Jenna
        2: [(44, 300, 0.75, 14.0)],                          # Velkist
        3: [(52, 230, 1.00, 22.0)],                          # Eolka
        4: [(24, 450, 1.15, 18.0)],                          # Morrigan
        5: [(65, 350, 0.80, 25.0), (18, 260, 1.25, 24.0)],   # Archon (1.83x), Valeria (0.31x)
        6: [(55, 240, 0.95, 22.0), (58, 360, 1.00, 20.0)],   # Solaris, Rhyman
        7: [(48, 230, 0.70, 18.0)],                          # Astrea (1.54x Han DPS)
    },
}

# ==============================================================================
# 3. OPEN FORGE PEDESTALS, WEAPON PROMOTION & REFORGE
# ==============================================================================

# src/ReplicatedStorage/Shared/Config/ArtifactCatalog.luau:62, 74-98, 212-220
FORGE_ROLL_RATES = [0.5927, 0.260, 0.100, 0.035, 0.010, 0.002, 0.0003]
FORGE_RARITY_TARGET_FLOOR = [1, 8, 15, 20, 28, 40, 50]
FORGE_ENHANCED_SHARE = 0.40       # ForgeRollRules.luau:101
FORGE_ENHANCED_COST_MULT = 1.30   # ArtifactCatalog.EnhancedCostMultiplier
FORGE_PEDESTAL_PRICE_MULT = 3     # ArtifactCatalog.PedestalPriceMultiplier
FORGE_SELL_BASE = [0, 100, 250, 600, 1500, 5000, 12000, 40000]

# src/ServerScriptService/Core/ForgeRollService.luau:30-33
FORGE_MANUAL_SLOT_SEC = 0.42
FORGE_MANUAL_SETTLE_SEC = 0.30
FORGE_AUTO_SLOT_SEC = 0.14
FORGE_AUTO_SETTLE_SEC = 0.28

# src/ReplicatedStorage/Shared/Config/StatBalance.luau:41-48
WEAPON_PROMOTION_COSTS = {
    # current_star -> (donors, base_gold, gems)
    1: (1, 500, 0),
    2: (2, 2000, 0),
    3: (3, 8000, 0),
    4: (4, 25000, 50),
    5: (5, 75000, 150),
    6: (6, 250000, 500),
}

ANVIL_BANNER = {
    # ArtifactCatalog.AnvilBanner (verified in Studio MCP)
    "Robux1X": 49,
    "Robux10X": 449,
    "RarityTier": 8,
    "FocusChance": 0.40,
    "GuaranteeOnTenPull": True,
    "SparkPulls": 60,
    "RestrictedGemsPerPull_Live": 135,
}

# src/ReplicatedStorage/Shared/Config/ReforgeConfig.luau:37-43
REFORGE_BASE_GOLD = 5000
REFORGE_STAR_STEP = 0.5
REFORGE_EPIC_PITY = 50

# ==============================================================================
# 4. FORTRESS TREE, FACILITIES, RAIDS, EVENTS, REWARDS, PASS & SHOP
# ==============================================================================

# src/ReplicatedStorage/Shared/Config/FortressTreeConfig.luau: every bought node as (id, fixed Gold, FloorGate, IncomeMinutes).
# Income-priced nodes cost max(Gold, round3(minutes x frontier Gold/min at the gate)) (FortressTree.BaseCost).
FORTRESS_TREE_NODES = [
    ("sq_1", 500, 0, None), ("sq_2", 2000, 0, None), ("sq_3", 6000, 5, None), ("sq_4", 15000, 10, None),
    ("st_1", 1500, 0, None), ("st_2", 4000, 0, None), ("st_3", 12000, 5, None), ("st_4", 30000, 15, 20),
    ("st_5", 75000, 25, 40), ("st_6", 100000, 25, 45),
    ("rs_1", 2000, 0, None), ("rs_2", 8000, 5, None), ("rs_3", 30000, 10, 15), ("rs_4", 100000, 20, 30),
    ("rs_5", 300000, 30, 60),
    ("gp_2", 1500, 0, None), ("gp_3", 6000, 5, None), ("gp_night_watch", 8000, 5, None), ("gp_4", 20000, 15, 20),
    ("gp_5", 60000, 25, 45), ("gp_long_patrols", 75000, 25, 60),
    ("mk_1", 1000, 0, None), ("mk_2", 3500, 0, None), ("mk_3", 12000, 5, None), ("mk_extra_stall", 15000, 5, None),
    ("mk_4", 35000, 15, 20), ("mk_5", 90000, 25, 45), ("mk_appraiser", 110000, 25, 60),
    ("tg_1", 1200, 0, None), ("tg_2", 4000, 0, None), ("tg_3", 14000, 5, None), ("tg_drill_sergeant", 18000, 5, None),
    ("tg_4", 40000, 15, 20), ("tg_5", 100000, 25, 45), ("tg_veteran_drills", 125000, 25, 60),
    ("gb_1", 2500, 5, None), ("gb_2", 8000, 5, None), ("gb_3", 25000, 5, None), ("gb_votive_candles", 30000, 5, None),
    ("gb_4", 70000, 15, 25), ("gb_5", 180000, 25, 50), ("gb_saints_favor", 200000, 25, 60),
    ("fp_1", 1500, 0, None), ("fp_2", 6000, 5, None), ("fp_3", 25000, 15, 20), ("fp_4", 90000, 25, 45),
    ("fp_5", 350000, 35, 75),
    ("rl_1", 2000, 0, None), ("rl_2", 7500, 5, None), ("rl_3", 25000, 10, 15), ("rl_4", 65000, 20, 30),
]
FORTRESS_TREE_FIXED_FLOOR_GOLD = sum(n[1] for n in FORTRESS_TREE_NODES)  # 2,512,700: the old fixed prices
ENDLESS_ROLL_LUCK_BASE_GOLD = 50000     # rl_endless fixed floor; rank-0 price is 20 income minutes at Floor 20
ENDLESS_ROLL_LUCK_INCOME_MINUTES = 20
ENDLESS_ROLL_LUCK_GATE = 20
ENDLESS_ROLL_LUCK_GROWTH = 1.22
ENDLESS_ROLL_LUCK_STEP = 0.05
FIXED_ROLL_LUCK_TOTAL = 0.50            # rl_1..rl_4 = +50%

# src/ReplicatedStorage/Shared/Config/FacilityConfig.luau:37-105
GUARD_POST_LEVELS = {
    # level -> (upgrade_gold, max_workers, base_gold_per_min, max_offline_min, offline_eff)
    1: (0, 1, 30, 240, 0.75),
    2: (1500, 2, 75, 360, 0.80),
    3: (6000, 3, 160, 480, 0.85),
    4: (20000, 4, 300, 600, 0.90),
    5: (60000, 5, 550, 720, 1.00),
}
GUARD_POST_LABOR_MULT = 0.85
GUARD_POST_BOSS_TIER_MULT = 0.15

# src/ReplicatedStorage/Shared/Config/RaidConfig.luau:41-66
RAID_INTERVAL_MIN = 30
RAID_MAX_GEMS = 2000
RAID_GOLD_PER_GEM = 25
RAID_AVG_SHARE_GEMS = 320  # typical qualifier share (16% of 2,000 pool)

# src/ReplicatedStorage/Shared/Config/RewardsConfig.luau:17-54 & RewardCodes.luau:14-17
DAILY_CALENDAR_LIVE = [
    {"Gold": 2000, "Gems": 0, "Stones": 0},
    {"Gold": 0, "Gems": 50, "Stones": 0},
    {"Gold": 5000, "Gems": 0, "Stones": 0},
    {"Gold": 0, "Gems": 0, "Stones": 2},
    {"Gold": 0, "Gems": 100, "Stones": 0},
    {"Gold": 10000, "Gems": 0, "Stones": 0},
    {"Gold": 0, "Gems": 300, "Stones": 3},
]
WEEKLY_CHEST_LIVE = {"Gold": 30000, "Gems": 500, "Stones": 5}
PLAYTIME_TIERS_LIVE = [
    (5, {"Gold": 1000, "Gems": 0, "Stones": 0}),
    (10, {"Gold": 0, "Gems": 25, "Stones": 0}),
    (15, {"Gold": 2500, "Gems": 0, "Stones": 0}),
    (20, {"Gold": 0, "Gems": 40, "Stones": 0}),
    (30, {"Gold": 0, "Gems": 0, "Stones": 2}),
    (45, {"Gold": 5000, "Gems": 0, "Stones": 0}),
    (60, {"Gold": 0, "Gems": 100, "Stones": 0}),
]
GROUP_CHEST = {"Gold": 50000, "Gems": 2000, "Stones": 0}
PROMO_CODES = {"Gold": 20000, "Gems": 450, "Stones": 3}  # WELCOME + TOWER + MASTER
ONBOARDING_GUIDE_REWARDS = {"Gold": 6750, "Gems": 1050, "Stones": 0}  # GuideConfig.luau:33-63

# src/ReplicatedStorage/Shared/Config/BattlePassConfig.luau:21-145
BATTLE_PASS_LIVE = {
    "SeasonDays": 28,
    "MaxLevel": 50,
    "XpPerLevel": 1500,  # 75,000 XP for Lv.50 -> Core finishes ~Day 25, Grinder ~Day 16, Casual ~Lv.32
    "KillRegular": 1,
    "KillElite": 4,
    "KillAlpha": 15,
    "FloorBoss": 60,
    "BiomeBoss": 150,
    "FirstClear": 100,
    "RelicBanked": 8,
    "Raid": 200,
    "DailyClaim": 150,
    "WeeklyClaim": 500,
    "PlaytimeClaim": 30,
    "DailyQuestsTotalXp": 600,
    "WeeklyQuestsTotalXp": 3600,
    "DailyCombatXpSoftCap": 750,
    "PostCapRate": 0.20,
    # BattlePassConfig.Free / Premium (Free has 4 Hero XP Potions, Premium 6; PotionConfig.XpPotion = +100% for 30 min)
    "FreeTotals": {"Gold": 303000, "Gems": 1700, "Stones": 31, "IncomeMinutes": 0, "XpPotionMinutes": 120},
    "PremiumTotals": {"Gold": 513000, "Gems": 7220, "Stones": 85, "IncomeMinutes": 0, "XpPotionMinutes": 180},
}

# src/ReplicatedStorage/Shared/Config/ShopConfig.luau:50-124
SHOP_OFFERS_LIVE = [
    {"Id": "gems_1000", "Label": "Pouch of Gems", "Robux": 19, "Kind": "Gems", "Amount": 1000, "IncomeMinutes": 7, "Category": "Gems"},
    {"Id": "gems_2840", "Label": "Sack of Gems", "Robux": 49, "Kind": "Gems", "Amount": 2840, "IncomeMinutes": 20, "Category": "Gems"},
    {"Id": "gems_6250", "Label": "Chest of Gems", "Robux": 99, "Kind": "Gems", "Amount": 6250, "IncomeMinutes": 43, "Category": "Gems"},
    {"Id": "gems_15700", "Label": "Vault of Gems", "Robux": 199, "Kind": "Gems", "Amount": 15700, "IncomeMinutes": 109, "Category": "Gems"},
    {"Id": "gold_100k", "Label": "Coin Purse", "Robux": 19, "Kind": "Gold", "Amount": 100000, "IncomeMinutes": 10, "Category": "Gold"},
    {"Id": "gold_520k", "Label": "Gold Strongbox", "Robux": 79, "Kind": "Gold", "Amount": 520000, "IncomeMinutes": 52, "Category": "Gold"},
    {"Id": "gold_1680k", "Label": "Dragon's Hoard", "Robux": 199, "Kind": "Gold", "Amount": 1680000, "IncomeMinutes": 168, "Category": "Gold"},
    {"Id": "pack_summon_1", "Label": "Star's Arrival 1x", "Robux": 39, "Kind": "LimitedPulls", "Amount": 1, "Category": "Featured"},
    {"Id": "pack_summon_5", "Label": "Star's Arrival 5x", "Robux": 149, "Kind": "LimitedPulls", "Amount": 5, "Category": "Featured"},
    {"Id": "pack_summon_10", "Label": "Star's Arrival 10x", "Robux": 239, "Kind": "LimitedPulls", "Amount": 10, "Category": "Featured"},
    {"Id": "pack_mirror_1", "Label": "Gilded Mirror 1x", "Robux": 49, "Kind": "MirrorPulls", "Amount": 1, "Category": "Whale"},
    {"Id": "pack_mirror_10", "Label": "Gilded Mirror 10x", "Robux": 499, "Kind": "MirrorPulls", "Amount": 10, "Category": "Whale"},
    {"Id": "pack_anvil_1", "Label": "Gilded Anvil 1x", "Robux": 49, "Kind": "AnvilPulls", "Amount": 1, "Category": "Whale"},
    {"Id": "pack_anvil_10", "Label": "Gilded Anvil 10x", "Robux": 449, "Kind": "AnvilPulls", "Amount": 10, "Category": "Whale"},
    {"Id": "pass_forge_autoroll", "Label": "Forge Auto-Roll Pass", "Robux": 199, "Kind": "GamePass", "Amount": 1, "Category": "GamePass"},
    {"Id": "pass_premium", "Label": "Premium Battle Pass", "Robux": 399, "Kind": "BattlePass", "Amount": 1, "Category": "BattlePass"},
]

# Roblox Creator Docs (verified via Studio MCP http_get, effective June 8, 2026)
CREATOR_SHARE = 0.70            # 70% creator share on in-experience Developer Products & GamePasses
DEVEX_STANDARD_USD = 0.0038     # Standard DevEx rate ($0.0038 / Earned Robux)
DEVEX_US18_USD = 0.0054         # U.S. 18+ verified DevEx rate ($0.0054 / Earned Robux, R15 Only required)

# Funnel & retention ASSUMPTIONS (not measured; replace with Creator Hub analytics after soft launch).
# Store assumptions are per scenario; retention curves are per preset because the model's findings (Floor 10 wall,
# return-hook weight, Casual calendar resets) are what is expected to move them.
FUNNEL_STORE_ASSUMPTIONS = {
    # scenario: (daily buy rate live, ARPPU live R$, daily buy rate proposed, ARPPU proposed R$)
    "Low": (0.004, 150, 0.006, 160),
    "Base": (0.008, 250, 0.012, 280),
    "High": (0.015, 400, 0.022, 450),
}
RETENTION_ASSUMPTIONS = {
    # scenario: {preset: (D1, D7, D30)}
    "Low": {"live": (0.31, 0.09, 0.025), "proposed": (0.40, 0.15, 0.06)},
    "Base": {"live": (0.35, 0.11, 0.035), "proposed": (0.46, 0.19, 0.085)},
    "High": {"live": (0.40, 0.14, 0.05), "proposed": (0.52, 0.24, 0.11)},
}
US18_ROBUX_SHARE = 0.35  # share of Robux volume from verified U.S. 18+ accounts (assumption)

# ==============================================================================
# 5. PLAYER PERSONAS (Plan §7.1)
# ==============================================================================

PERSONAS = {
    "Casual": {
        "minutes_per_session": 30.0,
        "days_per_week": 5.0,
        "efficiency": 0.55,
        "raids_per_active_day": 0.4,
        "events_per_active_day": 1.0,
        "friend_gold_mult": 1.00,
        "offline_hours_per_claim": 10.0,
        "robux_per_season": 0,
    },
    "Core": {
        "minutes_per_session": 85.0,
        "days_per_week": 7.0,
        "efficiency": 0.65,
        "raids_per_active_day": 1.0,
        "events_per_active_day": 2.0,
        "friend_gold_mult": 1.10,
        "offline_hours_per_claim": 10.0,
        "robux_per_season": 0,
    },
    "Grinder": {
        "minutes_per_session": 240.0,
        "days_per_week": 7.0,
        "efficiency": 0.75,
        "raids_per_active_day": 3.0,
        "events_per_active_day": 5.0,
        "friend_gold_mult": 1.20,
        "offline_hours_per_claim": 8.0,
        "robux_per_season": 0,
    },
    "LightPayer": {
        "minutes_per_session": 85.0,
        "days_per_week": 7.0,
        "efficiency": 0.65,
        "raids_per_active_day": 1.0,
        "events_per_active_day": 2.0,
        "friend_gold_mult": 1.10,
        "offline_hours_per_claim": 10.0,
        "robux_per_season": 498,  # 99 R$ Starter Pack + 399 R$ Premium Pass
        "owns_starter_pack": True,
        "owns_premium_pass": True,
    },
}

# ==============================================================================
# 6. COMBAT: BOSS KITS, SQUAD TOOLS & ARCHETYPES (Plan §4, fight model combat.py)
# ==============================================================================

# src/ReplicatedStorage/Shared/Config/FirstBiomeCombat.luau:37-57, 113-131
# move(id, slot, shape, windup, recovery, range, radius, damage, cooldown); HalfArcCos = 0.05 for every ARC.
# Kits are listed in TowerEncounterRuntime priority order: the last entry is tried first (:1169-1182).
ENEMY_KITS_LIVE = {
    "BOSS": [
        {"Slot": "Basic", "Shape": "ARC", "Windup": 1.1, "Recovery": 1.0, "Range": 14.0, "Radius": 0.0, "Mult": 1.0, "Cooldown": 3.0},
        {"Slot": "Sig1", "Shape": "SELF_DISC", "Windup": 1.8, "Recovery": 1.2, "Range": 22.0, "Radius": 22.0, "Mult": 1.2, "Cooldown": 10.0},
        {"Slot": "Sig2", "Shape": "TARGET_DISC", "Windup": 2.2, "Recovery": 1.5, "Range": 55.0, "Radius": 13.0, "Mult": 1.4, "Cooldown": 14.0},
    ],
    "ALPHA": [
        {"Slot": "Basic", "Shape": "ARC", "Windup": 0.9, "Recovery": 0.8, "Range": 10.5, "Radius": 0.0, "Mult": 1.0, "Cooldown": 2.2},
        {"Slot": "Special", "Shape": "TARGET_DISC", "Windup": 1.4, "Recovery": 1.0, "Range": 34.0, "Radius": 10.0, "Mult": 1.3, "Cooldown": 7.0},
        {"Slot": "Special", "Shape": "SELF_DISC", "Windup": 1.6, "Recovery": 1.1, "Range": 16.0, "Radius": 16.0, "Mult": 1.2, "Cooldown": 11.0},
    ],
}
ARC_HALF_COS = 0.05
BOSS_IDLE_AT_SPAWN = 2.2           # TowerEncounterRuntime.luau:1052-1056
BOSS_PHASE2_HP_LIVE = 0.50         # TowerEncounterRuntime.luau:1050 (cosmetic: nothing else changes)

# src/ServerScriptService/Combat/CombatSimulation.server.luau:130-136, 2024-2066
RECALL_COOLDOWN_LIVE = 6.0
RECALL_PACIFY = 2.0
OVERDRIVE_COOLDOWN = 20.0
OVERDRIVE_DURATION = 5.0
OVERDRIVE_ATK_SPEED = 1.40
HERO_BASE_SPEED = 20.0             # CombatSimulation.server.luau:2756 (seed MovementSpeed or 20)
MASTER_WALK_SPEED = 16.0           # MasterController.client.luau:26-27 (Shift sprints at 3x = 48)
MASTER_SPRINT_MULT = 3.0
# src/ReplicatedStorage/Shared/Config/FirstBiomeCombat.luau:30, 164-165: bosses walk 7 studs/s (Elites 9, Regulars 12),
# aggro at 75 and give up past a 105-stud leash from home, walking back without healing (TowerEncounterRuntime.luau:1156).
BOSS_MOVE_SPEED = 7.0
BOSS_AGGRO_RANGE = 75.0
MOB_LEASH_RANGE = 105.0
# HeroCombatMovement.luau:89-99: ranged heroes back off 5 studs at half speed when a mob is within 6-9 studs, every 4 s.
KITE_SPEED = 0.5
KITE_STEP = 5.0
KITE_COOLDOWN = 4.0

# src/ServerScriptService/Combat/HeroCombatMovement.luau:73-131
EVADE_REACTION = 0.4
EVADE_MARGIN = 1.6
EVADE_TIME_BUDGET = 0.7
EVADE_SPEED = 0.85
RING_BAND = 0.8
RANGED_MIN_RANGE = 14.0

# src/ReplicatedStorage/Shared/Config/ArchetypeCombatSkills.luau:105-111 (gauge) and the archetype base kits
SKILL_GAUGE_PER_ATTACK = (5 + 5 + 10) / 3.0   # Basic, Basic, Special (cadence 3) -> 100 every 15 attacks
SPECIAL_CADENCE = 3
HEALER_SKILL_HEAL = 0.35 + 0.03 * 4.0         # 35% now + 3%/s for 4 s (:295-297)
HEALER_SPECIAL_HEAL = 0.08                    # lowest-HP ally, every 3rd attack (:286)
VANGUARD_BARRIER = 0.40                       # 40% max HP for 6 s (:145-148)
VANGUARD_BARRIER_SECONDS = 6.0
VANGUARD_TAUNT_SECONDS = 4.0                  # radius 25; cancels a wind-up aimed at anyone else (TowerEncounterRuntime.luau:71-83)
VANGUARD_TAUNT_RADIUS = 25.0

# Archetype averages over every HeroCatalog seed (src/ReplicatedStorage/Shared/Config/HeroCatalog.luau), relative to the
# 300 HP / 40 ATK / 0.85 s seed the ExpectedSquads curve is built on. Kit = (2 Basics + 1 Special) / 3 + Skill / 15.
# EvadeCooldown from HeroCombatMovement.luau:120-127 (0 = never evades).
ARCHETYPES = {
    "Vanguard": {"HP": 451 / 300, "ATK": 26.0 / 40, "Interval": 1.14, "Range": 7.5, "Special": 1.40, "Skill": 0.0, "EvadeCooldown": 0.0, "Ring": 0.0},
    "Striker": {"HP": 316 / 300, "ATK": 54.6 / 40, "Interval": 0.77, "Range": 6.0, "Special": 1.60, "Skill": 3.2, "EvadeCooldown": 14.0, "Ring": 180.0},
    "Marksman": {"HP": 220 / 300, "ATK": 42.0 / 40, "Interval": 0.76, "Range": 30.0, "Special": 1.50, "Skill": 2.8, "EvadeCooldown": 18.0, "Ring": 35.0},
    "Berserker": {"HP": 338 / 300, "ATK": 44.0 / 40, "Interval": 1.03, "Range": 6.0, "Special": 1.50, "Skill": 2.6, "EvadeCooldown": 0.0, "Ring": 40.0},
    "Scholar": {"HP": 226 / 300, "ATK": 54.6 / 40, "Interval": 0.99, "Range": 30.0, "Special": 1.40, "Skill": 3.5, "EvadeCooldown": 20.0, "Ring": -35.0},
    "Healer": {"HP": 280 / 300, "ATK": 20.0 / 40, "Interval": 1.23, "Range": 24.0, "Special": 1.20, "Skill": 0.0, "EvadeCooldown": 22.0, "Ring": -70.0},
}

# Squad mixes the fight model checks. Heroes are assigned strongest-first, so the last slot holds the weakest hero.
SQUAD_MIXES = {
    "Balanced": ["Striker", "Scholar", "Vanguard", "Marksman", "Healer"],
    "No Vanguard": ["Striker", "Scholar", "Berserker", "Marksman", "Healer"],
    "No Healer": ["Striker", "Scholar", "Vanguard", "Marksman", "Berserker"],
}

# Persona combat profile (Plan §5.3, §7.1): Power Ratio R at a boss attempt, and the share of attempts at each skill level.
# Assumptions until telemetry (tower_boss_fight) replaces them.
COMBAT_PERSONAS = {
    "Casual": {"R": 1.0, "Skill": {"Average": 1.0}},
    "Core": {"R": 1.0, "Skill": {"Average": 0.5, "Skilled": 0.5}},
    "Grinder": {"R": 1.3, "Skill": {"Skilled": 1.0}},
    "LightPayer": {"R": 1.15, "Skill": {"Average": 0.5, "Skilled": 0.5}},
}


@dataclass
class ModelConfig:
    name: str
    # Difficulty & Attunement
    unified_curve: bool
    expected_squads: List[Tuple[int, List[Tuple[int, int, int]], Tuple[int, int]]]
    role_multipliers: Dict[str, Tuple[float, float]]
    tower_difficulty: Dict[str, float]
    attunement_mode: str  # "live_mob_sum" vs "squad_power"
    attunement_headroom: float
    banner_seeds: Dict[str, Dict[int, List[Tuple[int, int, float, float]]]]
    # Economy & Gems
    biome_relic_payouts: List[List[Tuple[int, int, int]]]
    kill_gems_by_role: Dict[str, float]
    kill_gem_floor_scaling: float
    first_clear_floor_gems_base: int
    first_clear_floor_gems_per_floor: int
    first_clear_biome_gems_per_tier: int
    daily_quest_completion_gems: int
    calendar_resets_on_miss: bool
    daily_calendar: List[Dict[str, int]]
    weekly_chest: Dict[str, int]
    starter_7day_track_gems: int
    # XP & Guard Post
    combat_xp: Dict[str, float]
    combat_xp_floor_growth: float
    boss_first_clear_xp_mult: float
    rested_xp_minutes_per_day: float
    guard_post_frontier_share_by_level: Dict[int, float]
    auto_synth_fodder: bool
    # Weapon Promotion & Forge
    weapon_donor_mode: str  # "live_factorial" vs "option_a_1star"
    forge_batch10_income_minutes: float  # 0 = unavailable (manual 1x rerolls only)
    # Banners & Battle Pass & Shop
    permanent_banner: Dict
    limited_banner: Dict
    battle_pass: Dict
    shop_offers: List[Dict]
    restricted_gems_per_robux: float
    # Rested XP bank cap in minutes of +100% combat XP (0 = one day's accrual, no banking)
    rested_xp_pool_cap_minutes: float = 0.0
    # Multiplier on repeat (non-first-clear) Promotion Stone drops from relics, Elites and Alphas
    repeat_stone_scale: float = 1.0
    # Rested XP bonus while the pool lasts (1.0 = +100%, i.e. double combat XP)
    rested_xp_bonus: float = 1.0


def get_preset(name: str) -> ModelConfig:
    if name == "live":
        return ModelConfig(
            name="live",
            unified_curve=False,
            expected_squads=copy.deepcopy(EXPECTED_SQUADS_LIVE),
            role_multipliers=copy.deepcopy(ROLE_MULTIPLIERS_LIVE),
            tower_difficulty=copy.deepcopy(TOWER_DIFFICULTY_LIVE),
            attunement_mode="live_mob_sum",
            attunement_headroom=ATTUNEMENT_HEADROOM,
            banner_seeds=copy.deepcopy(BANNER_HERO_SEEDS_LIVE),
            biome_relic_payouts=copy.deepcopy(BIOME_RELIC_PAYOUTS_LIVE),
            kill_gems_by_role=copy.deepcopy(KILL_GEMS_BY_ROLE_LIVE),
            kill_gem_floor_scaling=KILL_GEM_FLOOR_SCALING_LIVE,
            first_clear_floor_gems_base=FIRST_CLEAR_FLOOR_GEMS_BASE,
            first_clear_floor_gems_per_floor=FIRST_CLEAR_FLOOR_GEMS_PER_FLOOR,
            first_clear_biome_gems_per_tier=FIRST_CLEAR_BIOME_BOSS_GEMS_PER_TIER,
            daily_quest_completion_gems=0,
            calendar_resets_on_miss=True,
            daily_calendar=copy.deepcopy(DAILY_CALENDAR_LIVE),
            weekly_chest=copy.deepcopy(WEEKLY_CHEST_LIVE),
            starter_7day_track_gems=0,
            combat_xp=copy.deepcopy(COMBAT_XP_LIVE),
            combat_xp_floor_growth=1.0,
            boss_first_clear_xp_mult=1.0,
            rested_xp_minutes_per_day=0.0,
            guard_post_frontier_share_by_level={},
            auto_synth_fodder=False,
            weapon_donor_mode="option_a_1star",  # economy Step 6 shipped Option A (was "live_factorial")
            forge_batch10_income_minutes=0.0,
            permanent_banner=copy.deepcopy(PERMANENT_BANNER_LIVE),
            limited_banner=copy.deepcopy(LIMITED_BANNER_LIVE),
            battle_pass=copy.deepcopy(BATTLE_PASS_LIVE),
            shop_offers=copy.deepcopy(SHOP_OFFERS_LIVE),
            restricted_gems_per_robux=150.0 / 49.0,
        )

    if name == "proposed":
        # 1. Unified 50-floor expected squads (v3 refit, accelerating top): Floors 5-35 grow on-curve squad DPS by
        #    ~5.8x-6.3x a biome (about x1.43 a floor); from Floor 35 the climb accelerates, x10.2 / x15.2 / x21.5 a
        #    biome (x1.59 / x1.72 / x1.85 a floor), so Floor 50 asks for ~24T squad power: two 7* Mythicals and three
        #    7* Legendaries with 7* Mythical weapons. With no sawtooth (UNIFIED_BOSS_STEP), every floor is harder
        #    than the one below. Weapon rarity never steps backwards between anchors.
        proposed_squads = [
            (1, [(3, 1, 5), (2, 1, 6)], (1, 1)),
            (5, [(4, 1, 4), (3, 1, 6), (3, 1, 2)], (2, 1)),
            (10, [(4, 1, 9), (3, 2, 1), (3, 1, 9), (3, 1, 8)], (2, 4)),
            (15, [(4, 2, 7), (4, 2, 4), (3, 2, 9), (3, 2, 8), (3, 2, 7)], (3, 3)),
            (20, [(4, 3, 3), (4, 2, 10), (4, 2, 9), (3, 3, 3), (3, 3, 3)], (4, 3)),
            (25, [(5, 2, 9), (4, 3, 9), (4, 3, 7), (4, 3, 6), (4, 3, 6)], (4, 5)),
            (30, [(5, 3, 10), (5, 3, 9), (5, 3, 7), (4, 4, 7), (4, 4, 7)], (5, 4)),
            (35, [(6, 3, 4), (5, 4, 3), (5, 4, 2), (5, 4, 1), (5, 4, 1)], (5, 6)),
            (40, [(6, 4, 5), (6, 4, 4), (6, 4, 4), (5, 5, 4), (5, 5, 4)], (6, 6)),
            (45, [(7, 6, 4), (6, 6, 3), (6, 6, 2), (6, 6, 1), (6, 6, 1)], (7, 4)),
            (50, [(7, 7, 5), (7, 7, 5), (6, 7, 10), (6, 7, 4), (6, 7, 4)], (7, 7)),
        ]
        # 2. Balanced Call of the Rift seeds so permanent-banner heroes aren't <0.5x DPS starved
        proposed_seeds = copy.deepcopy(BANNER_HERO_SEEDS_LIVE)
        proposed_seeds["CALL_OF_THE_RIFT"][2] = [(36, 450, 1.00, 16.0)]  # Aaron: 0.81x Han DPS + Vanguard tank
        proposed_seeds["CALL_OF_THE_RIFT"][3] = [(38, 300, 0.95, 20.0)]  # Catio: 0.85x Han DPS
        proposed_seeds["CALL_OF_THE_RIFT"][5] = [
            (40, 450, 1.00, 18.0),  # Ignis: 0.90x Han DPS
            (44, 300, 0.90, 22.0),  # Diran: 1.10x combat/support parity
        ]

        # 3. Compressed Relic Gold curve (~149x total Gold inflation vs 474x) + re-anchored Gem & Stone pacing
        #    (12-25 pulls/hr active play vs 96-305 pulls/hr spam, paired with Soft Pity, 50/50 on all Legendary+, & 300-pull Spark).
        proposed_relics: List[List[Tuple[int, int, int]]] = [
            [(325, 10, 0), (625, 18, 0), (950, 60, 0), (1300, 180, 0)],
            [(850, 12, 0), (1350, 22, 0), (1900, 75, 1), (2600, 220, 1)],
            [(1800, 14, 0), (2700, 26, 1), (3800, 90, 1), (5200, 260, 1)],
            [(3800, 16, 0), (5400, 30, 1), (7600, 110, 1), (10500, 310, 2)],
            [(7500, 18, 0), (10500, 35, 1), (14500, 130, 2), (20000, 370, 2)],
            [(14000, 20, 1), (19000, 40, 1), (26000, 155, 2), (36000, 440, 3)],
            [(25000, 23, 1), (34000, 46, 2), (46000, 185, 2), (64000, 520, 3)],
            [(44000, 26, 1), (58000, 52, 2), (78000, 220, 3), (108000, 620, 3)],
            [(75000, 30, 1), (98000, 60, 2), (132000, 260, 3), (182000, 740, 4)],
            [(125000, 34, 2), (162000, 68, 3), (218000, 310, 4), (300000, 880, 4)],
        ]
        # RelicConfig.ReanchorGemScaleByBiome: relic Gems x the biome's scale (the frontier Master's own biome, so the
        # banker cap in RelicConfig.GemScale never bites here).
        proposed_relics = [
            [(gold, gems * REANCHOR_GEM_SCALE_BY_BIOME[b], stones) for gold, gems, stones in biome]
            for b, biome in enumerate(proposed_relics)
        ]

        perm_banner = copy.deepcopy(PERMANENT_BANNER_LIVE)
        perm_banner["SoftPityStart"] = 90
        perm_banner["WishlistSpark"] = 300  # Guaranteed chosen Exalted/Mythical every 300 pulls!
        perm_banner["Rates"] = [0.7420, 0.1840, 0.0500, 0.0180, 0.0040, 0.0015, 0.0005]

        lim_banner = copy.deepcopy(LIMITED_BANNER_LIVE)
        lim_banner["SoftPityStart"] = 75
        lim_banner["Featured5050OnAnyLegendary"] = True  # Standard 50/50 on EVERY Legendary+ hit (not only hard pity 100!)
        lim_banner["Rates"] = [0.6000, 0.2450, 0.0980, 0.0400, 0.0130, 0.0032, 0.0008]

        bp = copy.deepcopy(BATTLE_PASS_LIVE)
        bp.update({
            "XpPerLevel": 1500,  # 75,000 XP for Lv.50 -> Core finishes Day 19-21
            "KillRegular": 1,
            "KillElite": 4,
            "KillAlpha": 15,
            "RelicBanked": 8,
            "FirstClear": 150,
            "DailyQuestsTotalXp": 1200,
            "WeeklyQuestsTotalXp": 6000,
            "DailyCombatXpSoftCap": 750,
            "PostCapRate": 0.20,
            "FreeTotals": {"Gold": 0, "Gems": 3910, "Stones": 45, "IncomeMinutes": 310, "XpPotionMinutes": 120},
            "PremiumTotals": {"Gold": 0, "Gems": 9000, "Stones": 65, "IncomeMinutes": 420, "XpPotionMinutes": 240},
        })

        # Priority #2: Coherent Vault-anchored (25.13 Gems/R$ = ~2.5h active Gems) 4-tier Monetization Ladder
        proposed_offers = [
            # Tier 1: Minnow / First-Purchase Conversion
            {"Id": "starter_rift_pack", "Label": "Rift Starter Pack (1x)", "Robux": 99, "Kind": "StarterBundle", "Amount": 1, "LimitedPulls": 10, "IncomeMinutes": 120, "XpPotionMinutes": 60, "Category": "Starter"},
            {"Id": "gems_400", "Label": "Pouch of Gems (+2x 1st Buy)", "Robux": 19, "Kind": "Gems", "Amount": 400, "FirstBuyMult": 2.0, "Category": "Gems"},
            {"Id": "gems_1100", "Label": "Sack of Gems (+2x 1st Buy)", "Robux": 49, "Kind": "Gems", "Amount": 1100, "FirstBuyMult": 2.0, "Category": "Gems"},
            {"Id": "gems_2350", "Label": "Chest of Gems (+2x 1st Buy)", "Robux": 99, "Kind": "Gems", "Amount": 2350, "FirstBuyMult": 2.0, "Category": "Gems"},
            {"Id": "gems_15700", "Label": "Vault of Gems (5,000 Anchor)", "Robux": 199, "Kind": "Gems", "Amount": 5000, "FirstBuyMult": 2.0, "Category": "Gems"},
            # v3: the live ladder tops out at 199 R$; two deeper tiers with a small volume bonus give repeat payers a home.
            {"Id": "gems_13000", "Label": "Hoard of Gems", "Robux": 499, "Kind": "Gems", "Amount": 13000, "Category": "Gems"},
            {"Id": "gems_27500", "Label": "Treasury of Gems", "Robux": 999, "Kind": "Gems", "Amount": 27500, "Category": "Gems"},
            # Gold (IncomeMinutes-scaled). v3 keeps live's 10/52/168 minutes: v2's 35/155/420 priced Gold at ~2.7x the
            # Vault anchor per hour saved even though Gold never gates progression.
            {"Id": "gold_100k", "Label": "Coin Purse", "Robux": 19, "Kind": "Gold", "Amount": 0, "IncomeMinutes": 10, "Category": "Gold"},
            {"Id": "gold_520k", "Label": "Gold Strongbox", "Robux": 79, "Kind": "Gold", "Amount": 0, "IncomeMinutes": 52, "Category": "Gold"},
            {"Id": "gold_1680k", "Label": "Dragon's Hoard", "Robux": 199, "Kind": "Gold", "Amount": 0, "IncomeMinutes": 168, "Category": "Gold"},
            # Tier 2: Repriced Limited Event Bundles (+32% better than Vault Gems, limit 2/rotation) & Potions
            {"Id": "pack_summon_10", "Label": "Star's Arrival 10x + 3.1k Gems (2/rot)", "Robux": 149, "Kind": "LimitedBundle", "Amount": 10, "BonusGems": 3150, "Category": "Featured"},
            {"Id": "pack_raid_potions", "Label": "Boss & Raid Prep Potion Kit", "Robux": 79, "Kind": "PotionBundle", "Amount": 6, "IncomeMinutes": 45, "XpPotionMinutes": 60, "Category": "Dolphin"},
            {"Id": "pass_premium", "Label": "Premium Battle Pass (1.6x Gems + Loot)", "Robux": 399, "Kind": "BattlePass", "Amount": 1, "Category": "BattlePass"},
            {"Id": "pass_forge_autoroll", "Label": "Forge Auto-Roll Pass", "Robux": 199, "Kind": "GamePass", "Amount": 1, "Category": "GamePass"},
            {"Id": "pass_outskirts_vip", "Label": "Outskirts VIP & Rested Pass", "Robux": 299, "Kind": "GamePass", "Amount": 1, "Category": "GamePass"},
            {"Id": "pass_fast_reveal", "Label": "2x Summon & Merge Speed Pass", "Robux": 149, "Kind": "GamePass", "Amount": 1, "Category": "GamePass"},
            # Tier 3: Whale Horizontal / Prestige & Social Server Boost
            {"Id": "boost_server_blessing", "Label": "Server Rift Blessing (15m +50% Gold)", "Robux": 149, "Kind": "ServerBoost", "Amount": 1, "Category": "SocialWhale"},
            {"Id": "pack_mirror_10", "Label": "Gilded Mirror 10x", "Robux": 499, "Kind": "MirrorPulls", "Amount": 10, "Category": "Whale"},
            {"Id": "pack_anvil_10", "Label": "Gilded Anvil 10x (Option A: 22 to 7★)", "Robux": 449, "Kind": "AnvilPulls", "Amount": 10, "Category": "Whale"},
        ]

        return ModelConfig(
            name="proposed",
            unified_curve=True,
            expected_squads=proposed_squads,
            role_multipliers={
                "REGULAR": (2.0, 0.075),
                "ELITE": (7.5, 0.12),
                "ALPHA": (14.0, 0.14),
                "BOSS": (22.0, 0.155),
            },
            tower_difficulty={"HP": 1.15, "ATK": 1.10, "AtkTaperFrom": 35},
            attunement_mode="squad_power",
            attunement_headroom=PROPOSED_ATTUNEMENT_HEADROOM,  # cap <= 2.5x an on-curve hero (economy Step 5)
            banner_seeds=proposed_seeds,
            biome_relic_payouts=proposed_relics,
            kill_gems_by_role=copy.deepcopy(KILL_GEMS_BY_ROLE_LIVE),  # GemReanchor leaves kill Gems alone (sent squads)
            kill_gem_floor_scaling=KILL_GEM_FLOOR_SCALING_LIVE,
            first_clear_floor_gems_base=25,
            first_clear_floor_gems_per_floor=5,
            first_clear_biome_gems_per_tier=500,
            daily_quest_completion_gems=120,
            calendar_resets_on_miss=False,
            daily_calendar=[
                {"Gold": 0, "IncomeMinutes": 15, "Gems": 60, "Stones": 0},
                {"Gold": 0, "IncomeMinutes": 0, "Gems": 90, "Stones": 2},
                {"Gold": 0, "IncomeMinutes": 25, "Gems": 90, "Stones": 0},
                {"Gold": 0, "IncomeMinutes": 0, "Gems": 120, "Stones": 3},
                {"Gold": 0, "IncomeMinutes": 35, "Gems": 120, "Stones": 0},
                {"Gold": 0, "IncomeMinutes": 0, "Gems": 180, "Stones": 4},
                {"Gold": 0, "IncomeMinutes": 60, "Gems": 360, "Stones": 6},
            ],
            weekly_chest={"Gold": 0, "IncomeMinutes": 90, "Gems": 750, "Stones": 10},
            starter_7day_track_gems=1800,
            # v3: XP is the one binding gate (Gold/Gems/Stones run in surplus), so its floor growth sets content
            # runway. 7/20/35/65 x 1.033^(f-1) = 7 -> 35 Regular XP from F1 to F50 (live: flat 25).
            combat_xp={"REGULAR": 7.0, "ELITE": 20.0, "ALPHA": 35.0, "BOSS": 65.0, "Cooldown": 8.0},
            combat_xp_floor_growth=1.033,
            boss_first_clear_xp_mult=5.0,
            # Rested XP: +200% combat XP (triple) for 30 min per day away, banked up to 90 min. A 30-min Casual
            # session is fully rested, an 85-min Core session about a third: the main Casual catch-up lever.
            rested_xp_minutes_per_day=30.0,
            rested_xp_pool_cap_minutes=90.0,
            rested_xp_bonus=2.0,
            # v3: 10%-18% (was 10%-26%) keeps an 8h return at ~90-150 active minutes instead of 240.
            guard_post_frontier_share_by_level={1: 0.10, 2: 0.12, 3: 0.14, 4: 0.16, 5: 0.18},
            auto_synth_fodder=True,
            weapon_donor_mode="option_a_1star",
            forge_batch10_income_minutes=2.0,
            permanent_banner=perm_banner,
            limited_banner=lim_banner,
            battle_pass=bp,
            shop_offers=proposed_offers,
            restricted_gems_per_robux=5000.0 / 199.0,  # 25.13 Gems/R$ (exact proposed Vault anchor)
        )

    raise ValueError(f"Unknown preset: {name}")
