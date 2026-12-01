"""Module 6: Boss fight model (ECONOMY_ESTIMATES_PLAN.md §4.9).

`difficulty.py` compares HP and ATK. This module plays the fight: the boss follows the live priority and cooldown rules
(TowerEncounterRuntime.luau:1169-1182), telegraphs lock where they start and resolve against where heroes stand at
impact (AttackTimeline.luau:44-81), and the squad answers with what it really has:

- auto-evade (HeroCombatMovement planEvade geometry, per-archetype cooldowns, Specials and Signatures only);
- Recall (instant, no range check, 2 s pacify);
- the player moving the Master, so the squad walks (20 studs/s) or sprints (about 50 studs/s) out of a shape;
- Vanguard taunt and barrier, Healer heals, Overdrive.

It is event-driven: boss actions are exact, hero damage and skill gauge advance in chunks of at most 0.5 s. Every
fight is seeded, so the report is deterministic. Not calibrated yet: Plan §4.10 (Studio boss bench) is the reference.
"""
from __future__ import annotations

import math
import random
import zlib
from dataclasses import dataclass, replace
from typing import Dict, List, Optional, Tuple

from . import difficulty as D
from . import inputs as I

UPTIME = 0.75                # share of time a hero is attacking (difficulty.py's TTK75 assumption)
T_MAX = 240.0                # a fight still running after 4 minutes counts as a failed attempt
CHUNK = 0.5                  # hero output step, seconds
FIGHTS_PER_CELL = 100
BOSS_FLOORS = [5, 10, 15, 20, 25, 30, 35, 40, 45, 50]
ALPHA_FLOORS = [12]
R_GRID = [0.8, 1.0, 1.3, 1.6, 2.0, 2.5]
BAND_POLICIES = ["No input", "Average", "Skilled"]
DIAG_POLICIES = ["Recall reflex", "Kite only"]

# How the player plays. Reaction times include ~0.1 s of ping. A "move" is the Master pulling the squad out of a
# telegraph: walking keeps heroes on their targets, so live this needs Shift-sprint, which disengages heroes once the
# Master is 14 studs away and has them follow at ~50 studs/s (CombatSimulation.server.luau:2744-2780). `move` is the
# chance of moving instead of doing nothing; Average Recalls half its telegraphs first.
POLICIES = {
    "No input": {"recall": None, "move": 0.0, "react": (0.0, 0.0), "lock_react": 0.0, "basics": False, "overdrive": False, "master": (20.0, 30.0)},
    "Average": {"recall": "sometimes", "move": 0.5, "react": (0.5, 0.9), "lock_react": 0.35, "basics": False, "overdrive": True, "master": (12.0, 30.0)},
    "Skilled": {"recall": "fallback", "move": 1.0, "react": (0.25, 0.45), "lock_react": 0.1, "basics": False, "overdrive": True, "master": (26.0, 30.0)},
    "Recall reflex": {"recall": "reflex", "move": 0.0, "react": (0.5, 0.9), "lock_react": 0.0, "basics": False, "overdrive": True, "master": (12.0, 30.0)},
    "Kite only": {"recall": None, "move": 1.0, "react": (0.3, 0.5), "lock_react": 0.15, "basics": True, "overdrive": True, "master": (12.0, 30.0), "hold": True},
}
SPRINT_FOLLOW_SPEED = I.MASTER_WALK_SPEED * I.MASTER_SPRINT_MULT * 1.05   # SPRINT_FOLLOW_BUFFER
SPRINT_DISENGAGE = 14.0 / (I.MASTER_WALK_SPEED * I.MASTER_SPRINT_MULT)     # FOLLOW_CATCHUP_RADIUS at sprint speed
C13_DISENGAGE = 6.0 / I.MASTER_WALK_SPEED                                  # C13: 6-stud pull radius at walk speed
# Kite only holds the squad just outside Signature 1 (22) and the basic (14), where Marksmen and Scholars still shoot,
# and moves again whenever the boss walks into reach or telegraphs at them.
KITE_HOLD_DISTANCE = 24.0
# C14 gap-closer: a leap onto the target, used once no hero has been in basic reach for `Idle` seconds.
GAP_CLOSER = {"Slot": "Leap", "Shape": "TARGET_DISC", "Windup": 1.0, "Recovery": 0.8, "Range": 45.0, "Radius": 8.0,
              "Mult": 2.0, "Cooldown": 8.0, "Idle": 1.0}

# Challenge band (Plan §1.3) for boss floors: (min clear, max clear) per R and skill level.
BAND_TARGETS = {
    0.8: {"No input": (0.0, 0.10), "Average": (0.0, 0.40), "Skilled": (0.60, 1.0)},
    1.0: {"No input": (0.0, 0.40), "Average": (0.75, 1.0), "Skilled": (0.95, 1.0)},
    1.3: {"No input": (0.70, 1.0), "Average": (0.95, 1.0), "Skilled": (0.98, 1.0)},
    1.6: {"No input": (0.95, 1.0), "Average": (0.95, 1.0), "Skilled": (0.98, 1.0)},
    2.0: {"No input": (0.95, 1.0), "Average": (0.95, 1.0), "Skilled": (0.98, 1.0)},
    2.5: {"No input": (0.95, 1.0), "Average": (0.95, 1.0), "Skilled": (0.98, 1.0)},
}
# Damage budget (Plan §4.6), as shares of the typical on-curve hero's max HP (geometric mean of the squad), and seconds
# to down that hero if nothing is dodged. Guard: an undodged Signature never downs the weakest hero from full HP.
BUDGET_TARGETS = {"Basic": (0.12, 0.16), "Sig1": (0.40, 0.55), "Sig2": (0.45, 0.65), "TTD": (8.0, 14.0)}
BUDGET_WEAKEST_SIG_MAX = 1.0


@dataclass(frozen=True)
class CombatSettings:
    name: str
    recall_cooldown: float = I.RECALL_COOLDOWN_LIVE          # C1
    recall_pacify: float = I.RECALL_PACIFY                    # C1b
    recall_offset: float = 0.0                                # C1c: Recall lands the squad this far behind the Master, away from the boss
    perfect_recall_gauge: float = 0.0                         # C2
    signature_mults: Optional[Tuple[float, float]] = None     # C3 (Sig1, Sig2); None keeps the live kit
    alpha_special_mults: Optional[Tuple[float, float]] = None # C3 (TARGET_DISC, SELF_DISC)
    boss_basic_hits: Optional[float] = None                   # C3: boss ATK = weakest on-curve HP / this
    boss_atk_ref: str = "weakest"                             # C3c: "geomean" keys boss ATK off the squad's geometric-mean HP
    boss_ttk_seconds: Optional[float] = None                  # C3b: boss HP = on-curve Balanced squad DPS x this (no dodging)
    windup_ladder: bool = False                               # C4
    phase2: bool = False                                      # C5: 55% HP, Signature cooldowns -25%, combo from Biome 3
    aim_lock_lead: float = 0.0                                # C12: TARGET_DISC / ARC track the target until this long before impact
    no_boss_sig_evade_from_biome: Optional[int] = None        # C7b
    no_sprint_vs_apex: bool = False                           # C13: no sprint while a boss/Alpha is engaged; squad follows at 20
    gap_closer: bool = False                                  # C14: bosses leap onto a squad that stays out of reach
    enrage_seconds: Optional[float] = None                    # C15: after this long, an unavoidable pulse hits every hero
    enrage_pulse_atk: float = 1.0                             # C15: boss ATK dealt to every hero per second once enraged
                                                              # (~12.5% of an on-curve hero's HP; a 2x squad takes half that)
    mercy: bool = False                                       # C10: +5% per attempt after the 3rd, up to +15%
    no_healer_rally: float = 0.0                              # Step 11: no Healer fielded -> every Skill heals the squad this share


LIVE_RULES = CombatSettings("Live rules")
V4_RULES = CombatSettings(
    "v4 candidates",
    recall_cooldown=15.0,          # C1
    recall_pacify=1.0,             # C1b
    recall_offset=8.0,             # C1c
    perfect_recall_gauge=20.0,     # C2
    signature_mults=(3.25, 3.9),   # C3
    alpha_special_mults=(2.25, 2.0),
    boss_basic_hits=8.0,           # C3c: a boss basic is 1/8 of the squad's geometric-mean HP
    boss_atk_ref="geomean",
    boss_ttk_seconds=50.0,         # C3b
    windup_ladder=True,            # C4
    phase2=True,                   # C5
    aim_lock_lead=0.8,             # C12
    gap_closer=True,               # C14: sprint stays allowed (C13 is the fallback); the leap punishes holding out
    enrage_seconds=120.0,          # C15: ends the endless kite; on-curve fights take 40-70 s
    mercy=True,                    # C10
    no_healer_rally=0.10,          # Step 11: a Signature answer for squads with no Healer (Rally)
)
V4_CANDIDATES = "C1 + C1b + C1c + C2 + C3 + C3b + C3c + C4 + C5 + C10 + C12 + C14 + C15"
SCENARIOS = [("Live", "live", LIVE_RULES), ("v3", "proposed", LIVE_RULES), ("v4", "proposed", V4_RULES)]
# Anti-kite options compared on top of the rest of the v4 set (report §2.3).
ANTI_KITE_OPTIONS = [
    ("No anti-kite rule", replace(V4_RULES, gap_closer=False, enrage_seconds=None)),
    ("C13 no sprint vs bosses", replace(V4_RULES, gap_closer=False, enrage_seconds=None, no_sprint_vs_apex=True)),
    ("C14 gap-closer", replace(V4_RULES, enrage_seconds=None)),
    ("C14 gap-closer + C15 enrage at 120 s (chosen)", V4_RULES),
    ("C13 + C14 + C15", replace(V4_RULES, no_sprint_vs_apex=True)),
]
# Live and v3 already clear everything at R = 1.0, so only v4 runs the upper half of the grid.
SCENARIO_R = {"Live": [0.8, 1.0], "v3": [0.8, 1.0], "v4": R_GRID}


# ------------------------------------------------------------------------------------------------------------------
# Squad, boss and kit
# ------------------------------------------------------------------------------------------------------------------

def _arch_weights() -> Tuple[Dict[str, float], Dict[str, float]]:
    """Per-archetype DPS and HP weights, normalised so the six archetypes average 1.0 (the curve's neutral hero)."""
    dps, hp = {}, {}
    for name, a in I.ARCHETYPES.items():
        kit = (2.0 + a["Special"]) / 3.0 + a["Skill"] / 15.0
        dps[name] = a["ATK"] * (0.85 / a["Interval"]) * kit
        hp[name] = a["HP"]
    md, mh = sum(dps.values()) / len(dps), sum(hp.values()) / len(hp)
    return {k: v / md for k, v in dps.items()}, {k: v / mh for k, v in hp.items()}


ARCH_DPS, ARCH_HP = _arch_weights()


def _mix_for_size(mix: List[str], n: int) -> List[str]:
    if n >= 5:
        return mix[:5]
    if n == 4:
        return [mix[0]] + mix[2:5]
    if n == 3:
        return [mix[0], mix[2], mix[4]]
    return [mix[0], mix[2]][:n]


def _neutral_heroes(cfg: I.ModelConfig, floor: int, legacy, anchors) -> Tuple[List[Tuple[float, float]], float]:
    """(HP, DPS) per hero, strongest first, plus the weapon speed bonus, for the on-curve squad at `floor`."""
    row = next((r for r in cfg.expected_squads if r[0] == floor), None)
    if row and (cfg.unified_curve or floor >= 10):
        _, heroes, (wr, ws) = row
        power = I.RARITY_POWER[wr] * I.WEAPON_STAR_MULTIPLIERS[ws]
        iv = D.scheduled_interval(0.85 / (1.0 + I.RARITY_SPEED[wr]))
        out = []
        for r, s, l in heroes:
            g = D.hero_rarity_combat(r) * (I.HERO_PROMOTION_MULT ** (s - 1)) * (I.LEVEL_MULT ** ((s - 1) * 10 + l - 1))
            out.append((300.0 * g, D.luau_round(40.0 * g * (1.0 + power / I.WEAPON_POWER_DIVISOR)) / iv))
        return sorted(out, key=lambda h: -h[0]), I.RARITY_SPEED[wr]
    interp = D._interp_anchor(floor, cfg, legacy, anchors)
    n = interp["Size"]
    out = [(interp["HP"], interp["DPS"] / n) for _ in range(n)]
    out[-1] = (interp["MinHP"], interp["DPS"] / n)
    return out, 0.0


def build_squad(cfg: I.ModelConfig, floor: int, mix: List[str], legacy, anchors) -> List[Dict]:
    heroes, speed = _neutral_heroes(cfg, floor, legacy, anchors)
    archs = _mix_for_size(mix, len(heroes))
    squad = []
    for (hp, dps), arch in zip(heroes, archs):
        a = I.ARCHETYPES[arch]
        squad.append({
            "Arch": arch,
            "HP": hp * ARCH_HP[arch],
            "DPS": dps * ARCH_DPS[arch] * UPTIME,
            "APS": UPTIME * (1.0 + speed) / a["Interval"],
        })
    return squad


def build_kit(role: str, biome: int, settings: CombatSettings) -> List[Dict]:
    kit = [dict(m) for m in I.ENEMY_KITS_LIVE[role]]
    t = max(0.0, min(1.0, (biome - 2) / 8.0)) if settings.windup_ladder else 0.0
    for m in kit:
        if role == "BOSS":
            if m["Slot"] == "Sig1":
                if settings.signature_mults:
                    m["Mult"] = settings.signature_mults[0]
                m["Windup"] = max(1.0, m["Windup"] - t * (m["Windup"] - 1.2))
            elif m["Slot"] == "Sig2":
                if settings.signature_mults:
                    m["Mult"] = settings.signature_mults[1]
                m["Windup"] = max(1.0, m["Windup"] - t * (m["Windup"] - 1.4))
        elif m["Slot"] == "Special":
            if settings.alpha_special_mults:
                m["Mult"] = settings.alpha_special_mults[0 if m["Shape"] == "TARGET_DISC" else 1]
            m["Windup"] = max(1.0, m["Windup"] * (1.0 - t * 0.4 / 1.4))
    return kit


def floor_setup(cfg: I.ModelConfig, settings: CombatSettings, floor: int) -> Dict:
    legacy, anchors = D.build_anchors(cfg)
    role = "BOSS" if floor % 5 == 0 else "ALPHA"
    hp, atk = D.get_tower_floor_stats(floor, role, cfg, legacy, anchors)
    weakest = D._interp_anchor(floor, cfg, legacy, anchors)["MinHP"]
    if role == "BOSS" and settings.boss_basic_hits:
        ref = D._interp_anchor(floor, cfg, legacy, anchors)["HP"] if settings.boss_atk_ref == "geomean" else weakest
        atk = ref / settings.boss_basic_hits
    if role == "BOSS" and settings.boss_ttk_seconds:
        hp = sum(h["DPS"] for h in build_squad(cfg, floor, I.SQUAD_MIXES["Balanced"], legacy, anchors)) * settings.boss_ttk_seconds
    biome = (floor - 1) // 5 + 1
    return {"Floor": floor, "Role": role, "Biome": biome, "BossHP": float(hp), "BossATK": float(atk),
            "WeakestHP": weakest, "TypicalHP": D._interp_anchor(floor, cfg, legacy, anchors)["HP"], "Kit": build_kit(role, biome, settings), "Legacy": legacy, "Anchors": anchors}


# ------------------------------------------------------------------------------------------------------------------
# Static damage budget (Plan §4.6)
# ------------------------------------------------------------------------------------------------------------------

def boss_cast_schedule(kit: List[Dict], seconds: float = 70.0) -> Dict[str, int]:
    """Casts per move when a target is always in range and nothing is dodged (phase 1)."""
    t, ready, counts = 0.0, [0.0] * len(kit), {m["Slot"]: 0 for m in kit}
    while t < seconds:
        pick = next((i for i in range(len(kit) - 1, -1, -1) if ready[i] <= t + 1e-9), None)
        if pick is None:
            t = min(ready)
            continue
        m = kit[pick]
        ready[pick] = t + m["Cooldown"]
        if t + m["Windup"] <= seconds:
            counts[m["Slot"]] += 1
        t += m["Windup"] + m["Recovery"]
    return counts


def damage_budget(setup: Dict) -> Dict[str, float]:
    kit, atk, weak, typ = setup["Kit"], setup["BossATK"], setup["WeakestHP"], setup["TypicalHP"]
    by = {m["Slot"]: m for m in kit}
    counts = boss_cast_schedule(kit)
    per_sec = atk * sum(by[s]["Mult"] * c for s, c in counts.items()) / 70.0
    return {
        "Basic": atk * by["Basic"]["Mult"] / typ,
        "Sig1": atk * by["Sig1"]["Mult"] / typ,
        "Sig2": atk * by["Sig2"]["Mult"] / typ,
        "TTD": typ / per_sec,
        "WeakestBasicHits": weak / (atk * by["Basic"]["Mult"]),
        "WeakestSig": atk * max(by["Sig1"]["Mult"], by["Sig2"]["Mult"]) / weak,
        "WeakestTTD": weak / per_sec,
        "Casts": counts,
        "SigShare": sum(by[s]["Mult"] * c for s, c in counts.items() if s != "Basic") / sum(by[s]["Mult"] * c for s, c in counts.items()),
    }


# ------------------------------------------------------------------------------------------------------------------
# One fight
# ------------------------------------------------------------------------------------------------------------------

def _dist(p, q=(0.0, 0.0)) -> float:
    return math.hypot(p[0] - q[0], p[1] - q[1])


def _contains(m: Dict, aim, face: float, p) -> bool:
    if m["Shape"] == "ARC":
        d = _dist(p)
        if d > m["Range"]:
            return False
        return d < 0.01 or math.cos(math.atan2(p[1], p[0]) - face) >= I.ARC_HALF_COS
    if m["Shape"] == "SELF_DISC":
        return _dist(p) <= m["Radius"]
    return _dist(p, aim) <= m["Radius"]


def _escape(m: Dict, aim, p, tracked: bool) -> float:
    """Studs to walk out of the shape (0 when outside it)."""
    if m["Shape"] == "ARC":
        return max(0.0, m["Range"] - _dist(p))
    if m["Shape"] == "SELF_DISC":
        return max(0.0, m["Radius"] - _dist(p))
    return m["Radius"] if tracked else max(0.0, m["Radius"] - _dist(p, aim))


def _overdrive(a: float, b: float) -> float:
    """Seconds of [a, b] inside Overdrive windows (used on cooldown from t = 3 s)."""
    total, k = 0.0, max(0, int((a - 3.0 - I.OVERDRIVE_DURATION) // I.OVERDRIVE_COOLDOWN))
    while True:
        s = 3.0 + k * I.OVERDRIVE_COOLDOWN
        if s >= b:
            return total
        total += max(0.0, min(b, s + I.OVERDRIVE_DURATION) - max(a, s))
        k += 1


def simulate_fight(rng: random.Random, setup: Dict, squad: List[Dict], settings: CombatSettings, policy: str, r_scale: float) -> Dict:
    pol = POLICIES[policy]
    kit, biome = setup["Kit"], setup["Biome"]
    boss_max = setup["BossHP"]
    boss_hp = boss_max
    atk = setup["BossATK"]
    dm = rng.uniform(*pol["master"])
    master = (dm + settings.recall_offset, 0.0)

    H = []
    for tpl in squad:
        a = I.ARCHETYPES[tpl["Arch"]]
        ranged = a["Range"] >= I.RANGED_MIN_RANGE
        r = rng.uniform(0.6, 0.9) * a["Range"] if ranged else max(3.0, I.RING_BAND * a["Range"] + rng.uniform(-1.0, 1.0))
        ang = math.radians(a["Ring"] + rng.uniform(-20.0, 20.0))
        H.append({
            "Arch": tpl["Arch"], "x": r * math.cos(ang), "y": r * math.sin(ang),
            "max": tpl["HP"] * r_scale, "hp": tpl["HP"] * r_scale, "dps": tpl["DPS"] * r_scale, "aps": tpl["APS"],
            "g": rng.uniform(0.0, 60.0), "alive": True, "busy": 0.0, "away": -1.0, "back": 0.0, "ax": 0.0, "ay": 0.0,
            "hold": False, "ranged": ranged, "range": a["Range"],
            "evade_at": 0.0, "evcd": a["EvadeCooldown"], "bar": 0.0, "bar_until": -1.0,
        })
    van = next((h for h in H if h["Arch"] == "Vanguard"), None)
    rally = settings.no_healer_rally if not any(h["Arch"] == "Healer" for h in H) else 0.0

    st = {"recall_ready": 0.0, "last_recall": -99.0, "taunt_until": -1.0, "act": None}
    move_speed = I.HERO_BASE_SPEED if settings.no_sprint_vs_apex else SPRINT_FOLLOW_SPEED
    move_delay = C13_DISENGAGE if settings.no_sprint_vs_apex else SPRINT_DISENGAGE
    out = {"Clear": False, "Time": T_MAX, "Downs": 0, "Recalls": 0, "DmgBasic": 0.0, "DmgSig": 0.0, "SigCasts": 0,
           "SigHits": 0, "DodgeRecall": 0, "DodgeEvade": 0, "DodgeMove": 0, "TauntCancels": 0, "Perfect": 0}

    def away(h, t):
        return h["away"] <= t < h["back"]

    def pos(h, t):
        return (h["ax"], h["ay"]) if away(h, t) else (h["x"], h["y"])

    def come_back(t, skip=()):
        """The boss reached a held or recalled squad: everyone is back on its ring around the boss."""
        for h in H:
            if h["alive"] and away(h, t) and id(h) not in skip:
                h["back"], h["hold"] = t, False

    def recall(p):
        if p < st["recall_ready"]:
            return False
        st["recall_ready"] = p + settings.recall_cooldown
        st["last_recall"] = p
        out["Recalls"] += 1
        for h in H:
            if h["alive"]:
                h["away"], h["hold"] = p, False
                h["ax"], h["ay"] = master
                h["back"] = p + settings.recall_pacify + abs(dm - _dist((h["x"], h["y"]))) / I.HERO_BASE_SPEED
                h["busy"] = max(h["busy"], p + settings.recall_pacify)
        return True

    def advance(t0: float, t1: float):
        nonlocal boss_hp
        t = t0
        while t < t1 - 1e-9:
            b = min(t1, t + CHUNK)
            dmg, heals = 0.0, 0.0
            for h in H:
                if not h["alive"]:
                    continue
                s = max(t, h["busy"])
                if not (h["hold"] and h["ranged"] and _dist((h["ax"], h["ay"])) <= h["range"]):
                    s = max(s, h["back"])
                if s >= b:
                    continue
                dur = b - s
                eff = dur + (I.OVERDRIVE_ATK_SPEED - 1.0) * _overdrive(s, b) if pol["overdrive"] else dur
                dmg += h["dps"] * eff
                attacks = h["aps"] * eff
                h["g"] += attacks * I.SKILL_GAUGE_PER_ATTACK
                if h["Arch"] == "Healer":
                    heals += attacks / I.SPECIAL_CADENCE * I.HEALER_SPECIAL_HEAL
            if heals > 0.0:
                low = min((h for h in H if h["alive"]), key=lambda h: h["hp"] / h["max"])
                low["hp"] = min(low["max"], low["hp"] + heals * low["max"])
            if settings.enrage_seconds is not None and b > settings.enrage_seconds:
                pulse = settings.enrage_pulse_atk * atk * (b - max(t, settings.enrage_seconds))
                for h in H:
                    if h["alive"]:
                        h["hp"] -= pulse
                        if h["hp"] <= 0.0:
                            h["hp"], h["alive"] = 0.0, False
                            out["Downs"] += 1
                if not any(h["alive"] for h in H):
                    return b, "wipe"
            if dmg > 0.0 and boss_hp - dmg <= 0.0:
                out["Time"] = t + (b - t) * boss_hp / dmg
                boss_hp = 0.0
                return out["Time"], "dead"
            boss_hp -= dmg
            canceled = False
            for h in H:
                while h["alive"] and h["g"] >= 100.0:
                    h["g"] -= 100.0
                    if rally > 0.0:  # Step 11 Rally (HeroSkillEffects.Rally): the squad has no Healer
                        for o in H:
                            if o["alive"]:
                                o["hp"] = min(o["max"], o["hp"] + rally * o["max"])
                    if h["Arch"] == "Healer":
                        for o in H:
                            if o["alive"]:
                                o["hp"] = min(o["max"], o["hp"] + I.HEALER_SKILL_HEAL * o["max"])
                    elif h is van:
                        h["bar"], h["bar_until"] = I.VANGUARD_BARRIER * h["max"], b + I.VANGUARD_BARRIER_SECONDS
                        if not away(h, b) and _dist(pos(h, b)) <= I.VANGUARD_TAUNT_RADIUS:
                            st["taunt_until"] = b + I.VANGUARD_TAUNT_SECONDS
                            act = st["act"]
                            if act and b < act["impact"] and act["target"] is not van:
                                canceled = True
                                out["TauntCancels"] += 1 if act["threat"] else 0
            t = b
            if canceled:
                return t, "cancel"
        return t, None

    def finish(clear: bool, t: float):
        out["Clear"], out["Time"] = clear, t
        return out

    t, ev = advance(0.0, I.BOSS_IDLE_AT_SPAWN)
    if ev == "dead":
        return finish(True, t)
    ready = [0.0] * len(kit)
    gc_ready = 0.0
    unreach_since: Optional[float] = None
    phase2 = False
    chased: set = set()
    while True:
        if t >= T_MAX:
            return finish(False, T_MAX)
        alive = [h for h in H if h["alive"]]
        if not alive:
            return finish(False, t)
        phase2 = phase2 or (settings.phase2 and boss_hp <= 0.55 * boss_max)
        if van is not None and van["alive"] and st["taunt_until"] > t and not away(van, t):
            tgt = van
        else:
            tgt = min(alive, key=lambda h: _dist(pos(h, t)))
        d = _dist(pos(tgt, t))
        pick = next((i for i in range(len(kit) - 1, -1, -1) if ready[i] <= t + 1e-9 and d <= kit[i]["Range"]), None)
        m: Optional[Dict] = None
        if pick is None:
            if unreach_since is None:
                unreach_since = t
            leap_ok = settings.gap_closer and kit[0]["Range"] < d <= GAP_CLOSER["Range"]
            if leap_ok and gc_ready <= t + 1e-9 and t - unreach_since >= GAP_CLOSER["Idle"] - 1e-9:
                m = GAP_CLOSER
            else:
                nxt = [ready[i] for i in range(len(kit)) if kit[i]["Range"] >= d and ready[i] > t]
                nxt += [h["back"] for h in alive if t < h["back"] < math.inf]
                if leap_ok:
                    nxt.append(max(gc_ready, unreach_since + GAP_CLOSER["Idle"]))
                held = [h for h in alive if h["hold"] and away(h, t)]
                ev = None
                if held and len(held) == len(alive):
                    # Nothing to cast at a squad holding out of reach: the boss walks at it (7 studs/s).
                    reach = t + max(0.3, (d - kit[0]["Range"] * 0.85) / I.BOSS_MOVE_SPEED)
                    if not nxt or reach <= min(nxt):
                        t, ev = advance(t, reach)
                        if ev == "dead":
                            return finish(True, t)
                        come_back(t)
                        continue
                if nxt:
                    t, ev = advance(t, min(nxt))
                else:  # every hero is out of reach: the boss walks to the nearest one at 7 studs/s
                    walk = max(0.5, (d - kit[0]["Range"] * 0.8) / I.BOSS_MOVE_SPEED)
                    t, ev = advance(t, t + walk)
                    k = kit[0]["Range"] * 0.8 / max(_dist((tgt["x"], tgt["y"])), 0.01)
                    tgt["x"], tgt["y"] = tgt["x"] * k, tgt["y"] * k
                    chased.add(id(tgt))
                if ev == "dead":
                    return finish(True, t)
                continue
        else:
            unreach_since = None
            m = kit[pick]

        s = t
        imp, end = s + m["Windup"] + 0.0, s + m["Windup"] + m["Recovery"]
        is_sig = m["Slot"] in ("Sig1", "Sig2")
        if pick is not None:
            ready[pick] = s + m["Cooldown"] * (0.75 if phase2 and is_sig else 1.0)
        else:
            gc_ready = s + m["Cooldown"]
        threat = m["Slot"] != "Basic"
        out["SigCasts"] += 1 if threat else 0
        tracked = settings.aim_lock_lead > 0.0 and m["Shape"] in ("TARGET_DISC", "ARC")
        lock_t = imp - settings.aim_lock_lead if tracked else s
        tp = pos(tgt, s)
        aim, face = (tp if m["Shape"] == "TARGET_DISC" else (0.0, 0.0)), math.atan2(tp[1], tp[0])
        act = {"target": tgt, "impact": imp, "threat": threat}
        st["act"] = act
        evaded, moved = set(), set()

        def shape_now(when):
            if tracked:
                lp = pos(tgt, min(when, lock_t))
                return (lp if m["Shape"] == "TARGET_DISC" else (0.0, 0.0)), math.atan2(lp[1], lp[0])
            return aim, face

        events = []
        if threat:
            events.append((s + I.EVADE_REACTION, "evade"))
        dodge_this = threat or pol["basics"]
        if (dodge_this and pol["move"] > 0.0) or (threat and pol["recall"] in ("sometimes", "reflex")):
            roll = rng.random()
            press = s + rng.uniform(*pol["react"])
            if pol["recall"] == "sometimes" and threat and roll < 0.5:
                events.append((press, "recall"))
            elif pol["recall"] == "reflex" and threat:
                events.append((press, "recall"))
            elif dodge_this and rng.random() < pol["move"]:
                events.append((press, "move"))
        if pol["recall"] == "fallback" and threat:
            events.append((imp - 0.3, "fallback"))
        events.sort()

        canceled = False
        for when, kind in events:
            if when >= imp:
                continue
            t, ev = advance(t, when)
            if ev == "dead":
                return finish(True, t)
            if ev == "cancel":
                canceled = True
                break
            a2, f2 = shape_now(when)
            if kind == "evade":
                if settings.no_boss_sig_evade_from_biome and setup["Role"] == "BOSS" and biome >= settings.no_boss_sig_evade_from_biome:
                    continue
                for h in alive:
                    if not h["alive"] or h["evcd"] <= 0.0 or h["evade_at"] > when or away(h, when):
                        continue
                    p = pos(h, when)
                    is_t = tracked and h is tgt
                    if not (is_t or _contains(m, a2, f2, p)):
                        continue
                    avail = (settings.aim_lock_lead - 0.2) if is_t else (imp - when)
                    need = _escape(m, a2, p, is_t) + I.EVADE_MARGIN
                    if need <= I.HERO_BASE_SPEED * I.EVADE_SPEED * max(0.0, avail) * I.EVADE_TIME_BUDGET:
                        evaded.add(id(h))
                        h["evade_at"] = when + h["evcd"]
            elif kind == "recall":
                recall(when)
            elif kind == "move":
                # The whole squad follows the Master out. Stutter-steppers walk straight back after the impact, so
                # everyone stops attacking meanwhile; Kite only holds out of reach, where ranged heroes keep shooting.
                walk = 0.0
                movers = []
                for h in alive:
                    if not h["alive"] or id(h) in evaded or (away(h, when) and not h["hold"]):
                        continue
                    p = pos(h, when)
                    is_t = tracked and h is tgt
                    if not (is_t or _contains(m, a2, f2, p)):
                        movers.append((h, p, 0.0))
                        continue
                    start = max(when + move_delay, lock_t + pol["lock_react"]) if is_t else when + move_delay
                    need = _escape(m, a2, p, is_t)
                    walk = max(walk, need)
                    if need <= move_speed * max(0.0, imp - start):
                        moved.add(id(h))
                        movers.append((h, p, need))
                if pol.get("hold"):
                    for k, (h, p, need) in enumerate(movers):
                        r0 = _dist(p)
                        dx, dy = (p[0] / r0, p[1] / r0) if r0 > 0.01 else (1.0, 0.0)
                        out_to = min(60.0, max(KITE_HOLD_DISTANCE + rng.uniform(0.0, 4.0), r0 + need + 1.0))
                        h["away"], h["back"], h["hold"] = when, math.inf, True
                        h["ax"], h["ay"] = dx * out_to - dy * (k - 2) * 2.5, dy * out_to + dx * (k - 2) * 2.5
                        h["busy"] = max(h["busy"], when + move_delay + (walk + 3.0) / move_speed)
                else:
                    for h in alive:
                        if h["alive"] and not away(h, when):
                            h["busy"] = max(h["busy"], imp + walk / I.HERO_BASE_SPEED)
            elif kind == "fallback":
                a3, f3 = shape_now(imp)
                if any(h["alive"] and not away(h, when) and id(h) not in evaded and id(h) not in moved
                       and _contains(m, a3, f3, pos(h, imp if not (tracked and h is tgt) else lock_t)) for h in alive):
                    recall(when)
        if not canceled:
            t, ev = advance(t, imp)
            if ev == "dead":
                return finish(True, t)
            canceled = ev == "cancel"
        st["act"] = None
        if canceled:
            continue

        # Impact (AttackTimeline.Step): the action is dropped if its target went down during the wind-up.
        if tgt["alive"]:
            a2, f2 = shape_now(imp)
            for h in alive:
                if not h["alive"]:
                    continue
                home = (h["x"], h["y"])
                if id(h) in evaded or id(h) in moved:
                    out["DodgeEvade" if id(h) in evaded else "DodgeMove"] += 1 if threat else 0
                    continue
                p = pos(h, imp)
                if not _contains(m, a2, f2, p):
                    if away(h, imp) and not h["hold"] and threat and _contains(m, a2, f2, home):
                        out["DodgeRecall"] += 1
                        if imp - st["last_recall"] <= 0.5 and settings.perfect_recall_gauge > 0.0:
                            out["Perfect"] += 1
                            h["g"] += settings.perfect_recall_gauge
                    continue
                amount = atk * m["Mult"]
                if h["bar_until"] > imp and h["bar"] > 0.0:
                    absorbed = min(h["bar"], amount)
                    h["bar"] -= absorbed
                    amount -= absorbed
                h["hp"] -= amount
                if threat:
                    out["DmgSig"] += amount
                    out["SigHits"] += 1
                else:
                    out["DmgBasic"] += amount
                if h["hp"] <= 0.0:
                    h["hp"], h["alive"] = 0.0, False
                    out["Downs"] += 1
            if phase2 and biome >= 3 and m["Slot"] == "Sig1":
                ready[len(kit) - 1] = imp  # C5 combo: Signature 2 follows Signature 1
        if m is GAP_CLOSER:
            come_back(imp, moved)  # the boss lands on the squad; only those who dodged the leap are still out
        t, ev = advance(imp, end)
        if ev == "dead":
            return finish(True, t)


# ------------------------------------------------------------------------------------------------------------------
# Cells, band, attempts
# ------------------------------------------------------------------------------------------------------------------

def run_cell(setup: Dict, squad: List[Dict], settings: CombatSettings, policy: str, r_scale: float, key: str, n: int = FIGHTS_PER_CELL) -> Dict:
    rng = random.Random(zlib.crc32(key.encode()))
    fights = [simulate_fight(rng, setup, squad, settings, policy, r_scale) for _ in range(n)]
    clears = [f for f in fights if f["Clear"]]
    tot = lambda k: sum(f[k] for f in fights)
    dmg = tot("DmgBasic") + tot("DmgSig")
    return {
        "Clear": len(clears) / n,
        "Time": (sum(f["Time"] for f in clears) / len(clears)) if clears else None,
        "Downs": tot("Downs") / n,
        "Recalls": tot("Recalls") / n,
        "SigShare": (tot("DmgSig") / dmg) if dmg else 0.0,
        "SigCasts": tot("SigCasts") / n,
        "SigHits": tot("SigHits") / n,
        "DodgeRecall": tot("DodgeRecall") / n,
        "DodgeEvade": tot("DodgeEvade") / n,
        "DodgeMove": tot("DodgeMove") / n,
        "TauntCancels": tot("TauntCancels") / n,
        "Perfect": tot("Perfect") / n,
    }


def _interp(xs: List[float], ys: List[float], x: float) -> float:
    if x <= xs[0]:
        return ys[0]
    for (x0, y0), (x1, y1) in zip(zip(xs, ys), zip(xs[1:], ys[1:])):
        if x <= x1:
            return y0 + (y1 - y0) * (x - x0) / (x1 - x0)
    return ys[-1]


def expected_attempts(clear_at, r: float, mercy: bool, cap: int = 30) -> float:
    """Expected attempts to a first clear. `clear_at(R)` gives the clear rate; mercy adds +5% per attempt after the 3rd."""
    total, miss = 0.0, 1.0
    for k in range(1, cap + 1):
        boost = 1.0 + 0.05 * min(3, max(0, k - 3)) if mercy else 1.0
        p = max(0.0, min(1.0, clear_at(r * boost)))
        total += k * miss * p
        miss *= 1.0 - p
        if miss < 1e-6:
            break
    return total + (cap + 1) * miss


def analyze_combat(cfgs: Dict[str, I.ModelConfig]) -> Dict:
    """Runs every scenario. `cfgs` maps preset names ('live', 'proposed') to configs."""
    result = {"Scenarios": {}}
    mixes = I.SQUAD_MIXES
    for label, preset, settings in SCENARIOS:
        cfg = cfgs[preset]
        grid = SCENARIO_R[label]
        sc = {"Settings": settings, "Grid": grid, "Budget": {}, "Band": {}, "Diag": {}, "Mix": {}, "Alpha": {}}
        for fl in BOSS_FLOORS + ALPHA_FLOORS:
            setup = floor_setup(cfg, settings, fl)
            squad = build_squad(cfg, fl, mixes["Balanced"], setup["Legacy"], setup["Anchors"])
            if setup["Role"] == "BOSS":
                sc["Budget"][fl] = damage_budget(setup)
                for r in grid:
                    for pol in BAND_POLICIES:
                        sc["Band"][(fl, r, pol)] = run_cell(setup, squad, settings, pol, r, f"{label}|{fl}|{r}|{pol}|Balanced")
                for pol in DIAG_POLICIES:
                    sc["Diag"][(fl, pol)] = run_cell(setup, squad, settings, pol, 1.0, f"{label}|{fl}|1.0|{pol}|Balanced")
                if label == "v4":
                    for mix_name, mix in mixes.items():
                        if mix_name == "Balanced":
                            continue
                        msq = build_squad(cfg, fl, mix, setup["Legacy"], setup["Anchors"])
                        for pol in BAND_POLICIES:
                            sc["Mix"][(fl, mix_name, pol)] = run_cell(setup, msq, settings, pol, 1.0, f"{label}|{fl}|1.0|{pol}|{mix_name}")
            else:
                for pol in BAND_POLICIES + DIAG_POLICIES:
                    sc["Alpha"][(fl, pol)] = run_cell(setup, squad, settings, pol, 1.0, f"{label}|{fl}|1.0|{pol}|Balanced")

        # Band averages over boss floors, band misses per floor, what skill is worth, and persona attempts.
        avg = {(r, pol): sum(sc["Band"][(fl, r, pol)]["Clear"] for fl in BOSS_FLOORS) / len(BOSS_FLOORS) for r in grid for pol in BAND_POLICIES}
        sc["BandAvg"] = avg
        sc["DiagAvg"] = {pol: sum(sc["Diag"][(fl, pol)]["Clear"] for fl in BOSS_FLOORS) / len(BOSS_FLOORS) for pol in DIAG_POLICIES}
        sc["BandFails"] = [(fl, r, pol, sc["Band"][(fl, r, pol)]["Clear"]) for fl in BOSS_FLOORS for r in grid for pol in BAND_POLICIES
                           if not (BAND_TARGETS[r][pol][0] <= sc["Band"][(fl, r, pol)]["Clear"] <= BAND_TARGETS[r][pol][1])]
        goal = min(avg[(1.0, "Skilled")], 0.95)
        ys = [avg[(r, "Average")] for r in grid]
        i1 = grid.index(1.0)
        if ys[i1] >= goal:
            sc["SkillWorth"] = 0.0
        elif ys[-1] < goal:
            sc["SkillWorth"] = None
        else:
            hi = next(i for i in range(i1 + 1, len(grid)) if ys[i] >= goal)
            x0, x1, y0, y1 = grid[hi - 1], grid[hi], ys[hi - 1], ys[hi]
            sc["SkillWorth"] = x0 + (goal - y0) * (x1 - x0) / max(y1 - y0, 1e-9) - 1.0

        attempts = {}
        for persona, prof in I.COMBAT_PERSONAS.items():
            per_floor = []
            for fl in BOSS_FLOORS:
                curve = {pol: [sc["Band"][(fl, r, pol)]["Clear"] for r in grid] for pol in BAND_POLICIES}
                clear_at = lambda x, curve=curve: sum(w * _interp(grid, curve[pol], x) for pol, w in prof["Skill"].items())
                per_floor.append(expected_attempts(clear_at, prof["R"], settings.mercy))
            attempts[persona] = {"Mean": sum(per_floor) / len(per_floor), "Worst": max(per_floor),
                                 "WorstFloor": BOSS_FLOORS[per_floor.index(max(per_floor))]}
        sc["Attempts"] = attempts
        result["Scenarios"][label] = sc

    cfg = cfgs["proposed"]
    result["AntiKite"] = []
    for name, settings in ANTI_KITE_OPTIONS:
        row = {"Name": name}
        for pol in BAND_POLICIES + DIAG_POLICIES:
            cells = []
            for fl in BOSS_FLOORS:
                setup = floor_setup(cfg, settings, fl)
                squad = build_squad(cfg, fl, mixes["Balanced"], setup["Legacy"], setup["Anchors"])
                cells.append(run_cell(setup, squad, settings, pol, 1.0, f"antikite|{name}|{fl}|{pol}"))
            row[pol] = sum(c["Clear"] for c in cells) / len(cells)
            if pol == "Kite only":
                row["KiteDowns"] = sum(c["Downs"] for c in cells) / len(cells)
                done = [c["Time"] for c in cells if c["Time"] is not None]
                row["KiteSeconds"] = sum(done) / len(done) if done else None
        result["AntiKite"].append(row)
    return result
