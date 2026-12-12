--!strict
-- ReplicatedStorage/Shared/Config/ArchetypeCombatSkills.luau
-- Authoritative configuration for the 3-Tier Combat Attack & Skill System across all 6 Class Archetypes.
-- Implements GDD Section 4.4:
--   1. Basic Attack: Standard interval attack, generates +5 Stamina.
--   2. Special Attack: Procs every 3rd attack (Cadence: Basic -> Basic -> Special), generates +10 Stamina with amplified damage and secondary mechanics.
--   3. Skill Attack (Ultimate): Procs when Stamina reaches 100, consumes 100 Stamina (resets to 0) to execute archetype signature ability.

export type SecondaryEffectType =
	| "CONE_STAGGER"
	| "MULTI_CRIT"
	| "PIERCING_LINE"
	| "SEISMIC_STAGGER"
	| "ALLY_MINI_HEAL"
	| "CHAIN_LIGHTNING"
	| "BEAM_LINE" -- every mob on a line through the target (SecondaryParam = length; Vane)
	| "WHIRLWIND" -- every mob around the attacker (SecondaryParam = radius; Rhyman)
	| "RICOCHET" -- the hit carries on to the nearest other mobs (SecondaryParam = how many; Isabelle, Seraphine)
	| "LAST_STAND" -- the hit grows as the attacker's HP falls, plus the Berserker stagger (Rook)
	| "TWIN_MEND" -- heals the MendTargets most wounded allies for SecondaryParam of their Max HP each (Liora)

export type Delivery = "MELEE" | "PROJECTILE" | "AREA"

-- Delivery timing, shared by every tier (docs/projectile-skill-vfx-plan.md). HeroActionTiming
-- turns these into release and impact times; CombatSimulation lands the hit at impact.
--   Delivery: how the blow reaches the target. MELEE (default) lands at the clip's Release marker.
--   ProjectileSpeed: studs/s from release to the target (PROJECTILE).
--   TravelSeconds: fixed release-to-impact delay (AREA: a flare arrow, a falling meteor).
--   Ticks / TickSeconds: the impact repeats Ticks times, its damage split evenly between them.

export type BasicAttackDef = {
	Name: string,
	DamageMultiplier: number,
	StaminaGain: number,
	VFXKey: string,
	Delivery: Delivery?,
	ProjectileSpeed: number?,
	TravelSeconds: number?,
	Ticks: number?,
	TickSeconds: number?,
}

export type SpecialAttackDef = {
	Name: string,
	Cadence: number, -- Procs every Nth attack (default: 3)
	DamageMultiplier: number,
	StaminaGain: number,
	SecondaryEffect: SecondaryEffectType,
	SecondaryParam: number, -- e.g. heal percentage, cone radius, chain count
	BeamWidth: number?, -- BEAM_LINE: hit width in studs, bodies included
	BeamDamage: number?, -- BEAM_LINE: ATK multiplier for every other mob on the line
	SpinDamage: number?, -- WHIRLWIND: ATK multiplier for every other mob in the radius, split across the ticks
	MendTargets: number?, -- TWIN_MEND: how many allies it heals
	VFXKey: string,
	Delivery: Delivery?,
	ProjectileSpeed: number?,
	TravelSeconds: number?,
	Ticks: number?,
	TickSeconds: number?,
}

export type SkillAttackDef = {
	Name: string,
	StaminaCost: number, -- 100
	DamageMultiplier: number,
	HealPercent: number?, -- Fractional MaxHP (e.g. 0.35 for 35%)
	TargetLowestAlly: boolean?, -- True for single-target lowest-HP ally heals
	MaxHpBuffPercent: number?, -- Fractional MaxHP buff applied to the healed target (e.g. 0.25 for +25% Max HP)
	BarrierPercent: number?, -- Fractional MaxHP (e.g. 0.40 for 40%)
	Radius: number?, -- Radius in studs for AoE / Taunt
	Duration: number?, -- Duration in seconds for buffs / ground effects
	TauntDuration: number?, -- Duration in seconds for taunt
	Description: string,
	VFXKey: string,
	CastSeconds: number?, -- minimum animation lock; the hero's next attack waits for it
	-- A hero's own skill effect instead of its archetype's (HeroSkillEffects). EXECUTE: one blow
	-- on the target alone that kills any mob outright; raid bosses and Biome Bosses take the
	-- multiplier's damage instead (HeroSkillEffects.Executes).
	-- Gilded Mirror kits (docs/gilded-mirror-plan.md §5): TWIN_SHOT also hits the highest-HP other mob (or the
	-- target again) for the same damage; MIRROR_WALL adds ranged reflection to the Vanguard taunt and barrier;
	-- FRENZY adds an attack-speed buff to the Berserker slam.
	-- LIGHTHOUSE (Halcyon) is the Vanguard taunt and barrier; when the barrier ends, what is left of it heals the
	-- squad within HealRadius, split evenly (HeroSkillEffects.ReleaseHarbor).
	-- WAYSTONES (Liora): the Healer squad heal, then Waystones lanterns around the squad that heal
	-- allies within Radius of one for WaystoneHealPercent of Max HP each second for Duration.
	Effect: ("SINGULARITY" | "EXECUTE" | "TWIN_SHOT" | "MIRROR_WALL" | "FRENZY" | "LIGHTHOUSE" | "WAYSTONES")?,
	HealRadius: number?, -- LIGHTHOUSE: squad heroes within this many studs share the barrier left over
	Waystones: number?, -- WAYSTONES: how many lanterns
	WaystoneSpread: number?, -- WAYSTONES: studs from the squad's centre to each lantern
	WaystoneHealPercent: number?, -- WAYSTONES: fraction of Max HP each pulse heals
	ReflectPercent: number?, -- MIRROR_WALL: share of ranged damage taken sent back to the attacker
	AttackSpeedBonus: number?, -- FRENZY: +attack speed while the buff lasts (from the last tick)
	BuffSeconds: number?, -- FRENZY: how long the buff lasts
	SlamShare: number?, -- FRENZY: share of the total on the first tick (the slam); the rest is split over the later ticks
	SpinRadius: number?, -- FRENZY: splash radius of the later ticks (the whirlwind); the first uses Radius
	PullStudsPerTick: number?, -- SINGULARITY: studs each tick drags mobs towards the centre
	CoreRadius: number?, -- SINGULARITY: pulls stop this far from the centre
	Delivery: Delivery?,
	ProjectileSpeed: number?,
	TravelSeconds: number?,
	Ticks: number?,
	TickSeconds: number?,
}

export type ArchetypeSkillProfile = {
	Archetype: "Vanguard" | "Striker" | "Marksman" | "Berserker" | "Healer" | "Scholar",
	HeroId: string?, -- Set on per-hero kits; nil on archetype base profiles
	DisplayName: string,
	Role: string,
	Basic: BasicAttackDef,
	Special: SpecialAttackDef,
	Skill: SkillAttackDef,
	-- GILDED_EDGE (Nyx): Basic attacks charge GaugeBonus more skill gauge while another mirror hero of the
	-- same Master is within Radius studs. KEEPERS_WATCH (Halcyon): the same, while a Healer of his squad is.
	-- PILGRIM_LANTERN (Liora): every PulseSeconds, heals the most wounded ally within Radius studs for
	-- HealPercent of their Max HP.
	Passive: {
		Name: string,
		Effect: "GILDED_EDGE" | "KEEPERS_WATCH" | "PILGRIM_LANTERN",
		GaugeBonus: number?,
		Radius: number?,
		HealPercent: number?,
		PulseSeconds: number?,
		Description: string,
	}?,
}

local ArchetypeCombatSkills = {}

ArchetypeCombatSkills.Constants = {
	BASIC_STAMINA_GAIN = 5,
	SPECIAL_STAMINA_GAIN = 10,
	SPECIAL_CADENCE = 3,
	MAX_STAMINA = 100,
	SKILL_STAMINA_COST = 100,
}

ArchetypeCombatSkills.Profiles = {
	-- ------------------------------------------------------------------------
	-- 1. VANGUARD (Tank | Melee 6 studs | Interval ~1.20s | Sword & Shield)
	-- ------------------------------------------------------------------------
	Vanguard = {
		Archetype = "Vanguard",
		DisplayName = "Vanguard",
		Role = "Frontline Tank & Damage Absorber",
		Basic = {
			Name = "Shield Strike",
			DamageMultiplier = 1.00,
			StaminaGain = 5,
			VFXKey = "VANGUARD_BASIC",
		},
		Special = {
			Name = "Shield Bash",
			Cadence = 3,
			DamageMultiplier = 1.40,
			StaminaGain = 10,
			SecondaryEffect = "CONE_STAGGER",
			SecondaryParam = 10.0, -- 10-stud front cone
			VFXKey = "VANGUARD_SPECIAL",
		},
		Skill = {
			Name = "Fortress Aegis",
			StaminaCost = 100,
			DamageMultiplier = 0.00,
			BarrierPercent = 0.40, -- 40% Max HP personal damage barrier
			Radius = 25.0, -- Taunt radius
			Duration = 6.0, -- 6s barrier duration, 4s taunt
			TauntDuration = 4.0,
			Description = "Unleashes a resounding battle roar, taunting enemies within 25 studs for 4s, and gains a personal damage barrier equal to 40% Max HP for 6s.",
			VFXKey = "VANGUARD_SKILL",
			CastSeconds = 1.1,
		},
	} :: ArchetypeSkillProfile,

	-- ------------------------------------------------------------------------
	-- 2. STRIKER (Melee DPS | Melee 6 studs | Interval ~0.85s | Daggers)
	-- ------------------------------------------------------------------------
	Striker = {
		Archetype = "Striker",
		DisplayName = "Striker",
		Role = "Agile Melee Critical DPS",
		Basic = {
			Name = "Twin Slash",
			DamageMultiplier = 1.00,
			StaminaGain = 5,
			VFXKey = "STRIKER_BASIC",
		},
		Special = {
			Name = "Flurry Cross",
			Cadence = 3,
			DamageMultiplier = 1.60,
			StaminaGain = 10,
			SecondaryEffect = "MULTI_CRIT",
			SecondaryParam = 0.25, -- +25% bonus critical chance
			VFXKey = "STRIKER_SPECIAL",
		},
		Skill = {
			Name = "Blade Tempest",
			StaminaCost = 100,
			DamageMultiplier = 3.20,
			Radius = 12.0, -- 12-stud cyclone radius
			Duration = 0.6,
			Description = "Dashes through the primary target in an omni-directional blade flurry, dealing 3.20x ATK burst damage in a 12-stud radius.",
			VFXKey = "STRIKER_SKILL",
			CastSeconds = 1.0,
		},
	} :: ArchetypeSkillProfile,

	-- ------------------------------------------------------------------------
	-- 3. MARKSMAN (Ranged DPS | Range 28 studs | Interval ~0.80s | Bows)
	-- ------------------------------------------------------------------------
	Marksman = {
		Archetype = "Marksman",
		DisplayName = "Marksman",
		Role = "Long-Range Physical DPS & Armor Shredder",
		Basic = {
			Name = "Precision Shot",
			DamageMultiplier = 1.00,
			StaminaGain = 5,
			VFXKey = "MARKSMAN_BASIC",
			Delivery = "PROJECTILE",
			ProjectileSpeed = 95,
		},
		Special = {
			Name = "Piercing Volley",
			Cadence = 3,
			DamageMultiplier = 1.50,
			StaminaGain = 10,
			SecondaryEffect = "PIERCING_LINE",
			SecondaryParam = 32.0, -- Pierces in line up to 32 studs
			VFXKey = "MARKSMAN_SPECIAL",
			Delivery = "PROJECTILE",
			ProjectileSpeed = 120,
		},
		Skill = {
			Name = "Rain of Arrows",
			StaminaCost = 100,
			DamageMultiplier = 2.80,
			Radius = 16.0, -- 16-stud target area barrage
			Duration = 5.0, -- 5s 20% defense shred
			Description = "Calls down a concentrated arrow storm on the target area (16-stud radius) dealing 2.80x ATK over 4 rapid ticks and shredding enemy defense by 20% for 5s.",
			VFXKey = "MARKSMAN_SKILL",
			CastSeconds = 1.1,
			Delivery = "AREA",
			TravelSeconds = 0.35, -- flare arrow climbs, then the rain falls
			Ticks = 4,
			TickSeconds = 0.15,
		},
	} :: ArchetypeSkillProfile,

	-- ------------------------------------------------------------------------
	-- 4. BERSERKER (Two-handed bruiser | Melee 6 studs | Interval ~1.05s | Greataxes)
	-- ------------------------------------------------------------------------
	Berserker = {
		Archetype = "Berserker",
		DisplayName = "Berserker",
		Role = "Two-Handed Greataxe Bruiser & Ground Disruptor",
		Basic = {
			Name = "Greataxe Cleave",
			DamageMultiplier = 1.00,
			StaminaGain = 5,
			VFXKey = "BERSERKER_BASIC",
		},
		Special = {
			Name = "Seismic Slam",
			Cadence = 3,
			DamageMultiplier = 1.50,
			StaminaGain = 10,
			SecondaryEffect = "SEISMIC_STAGGER",
			SecondaryParam = 8.0, -- 8-stud ground shatter
			VFXKey = "BERSERKER_SPECIAL",
		},
		Skill = {
			Name = "Crystalline Cataclysm",
			StaminaCost = 100,
			DamageMultiplier = 2.60,
			Radius = 18.0, -- 18-stud crystalline shockwave
			Duration = 1.0,
			Description = "Slams the ground to summon sharp crystalline spikes under all nearby enemies within 18 studs, dealing 2.60x ATK blunt AoE damage and yielding bonus temporary Mana/Shard drops.",
			VFXKey = "BERSERKER_SKILL",
			CastSeconds = 1.15,
		},
	} :: ArchetypeSkillProfile,

	-- ------------------------------------------------------------------------
	-- 5. HEALER (Recovery Specialist | Range 24 studs | Interval ~1.25s | Tomes)
	-- ------------------------------------------------------------------------
	Healer = {
		Archetype = "Healer",
		DisplayName = "Healer",
		Role = "Squad Sustain & Restorative Sanctuary",
		Basic = {
			Name = "Holy Bolt",
			DamageMultiplier = 1.00,
			StaminaGain = 5,
			VFXKey = "HEALER_BASIC",
			Delivery = "PROJECTILE",
			ProjectileSpeed = 70,
		},
		Special = {
			Name = "Radiant Pulse",
			Cadence = 3,
			DamageMultiplier = 1.20,
			StaminaGain = 10,
			SecondaryEffect = "ALLY_MINI_HEAL",
			SecondaryParam = 0.08, -- Restores 8% Max HP to lowest-HP ally within 30 studs
			VFXKey = "HEALER_SPECIAL",
			Delivery = "PROJECTILE",
			ProjectileSpeed = 70,
		},
		Skill = {
			Name = "Sanctuary Miracle",
			StaminaCost = 100,
			DamageMultiplier = 0.00,
			HealPercent = 0.35, -- Immediately restores 35% Max HP to all active squad heroes
			Radius = 25.0, -- Squad aura radius
			Duration = 4.0, -- 4s duration (+3% HP/s regen)
			Description = "Chants a divine sanctuary circle around the squad, immediately restoring 35% Max HP to ALL active deployed heroes, clearing debuffs, and granting +3% HP/s regen for 4s.",
			VFXKey = "HEALER_SKILL",
			CastSeconds = 1.2,
			Delivery = "AREA",
		},
	} :: ArchetypeSkillProfile,

	-- ------------------------------------------------------------------------
	-- 6. SCHOLAR (Mage / Spell Specialist | Range 26 studs | Interval ~1.00s | Staves)
	-- ------------------------------------------------------------------------
	Scholar = {
		Archetype = "Scholar",
		DisplayName = "Scholar",
		Role = "Elemental Catalyst & Burst Magic Specialist",
		Basic = {
			Name = "Arcane Spark",
			DamageMultiplier = 1.00,
			StaminaGain = 5,
			VFXKey = "SCHOLAR_BASIC",
			Delivery = "PROJECTILE",
			ProjectileSpeed = 70,
		},
		Special = {
			Name = "Chain Lightning",
			Cadence = 3,
			DamageMultiplier = 1.40,
			StaminaGain = 10,
			SecondaryEffect = "CHAIN_LIGHTNING",
			SecondaryParam = 2.0, -- Chains to up to 2 adjacent mobs within 14 studs
			VFXKey = "SCHOLAR_SPECIAL",
			Delivery = "PROJECTILE",
			ProjectileSpeed = 80,
		},
		Skill = {
			Name = "Supernova Cataclysm",
			StaminaCost = 100,
			DamageMultiplier = 3.50,
			Radius = 20.0, -- 20-stud meteor blast radius
			Duration = 3.0, -- 3s lingering ground flames
			Description = "Chants a dimensional portal above the battlefield, dropping a massive burning meteor on the target area (20-stud radius) that deals 3.50x ATK fire damage with burning ground flames for 3s.",
			VFXKey = "SCHOLAR_SKILL",
			CastSeconds = 1.2,
			Delivery = "AREA",
			TravelSeconds = 0.3, -- the meteor falls
		},
	} :: ArchetypeSkillProfile,
}

-- Fallback profile if an unknown or custom archetype is provided
ArchetypeCombatSkills.DefaultProfile = ArchetypeCombatSkills.Profiles.Striker

-- ----------------------------------------------------------------------------
-- PER-HERO SKILL KITS (GDD Section 4.4 Hero Combat Skill Ledger)
-- Each hero inherits its archetype's numbers and secondary mechanics, then
-- overrides names, descriptions, and (optionally) multipliers with a bespoke kit.
-- ----------------------------------------------------------------------------
type HeroKitOverride = {
	Archetype: string,
	Basic: { [string]: any },
	Special: { [string]: any },
	Skill: { [string]: any },
	Passive: { [string]: any }?,
}

local function buildHeroProfile(heroId: string, kit: HeroKitOverride): ArchetypeSkillProfile
	local base = ArchetypeCombatSkills.Profiles[kit.Archetype] or ArchetypeCombatSkills.DefaultProfile
	local function merge(baseDef: { [string]: any }, override: { [string]: any }): any
		local def = table.clone(baseDef)
		for key, value in override do
			def[key] = value
		end
		return table.freeze(def)
	end
	local profile = table.clone(base) :: any
	profile.HeroId = heroId
	profile.Basic = merge(base.Basic :: any, kit.Basic)
	profile.Special = merge(base.Special :: any, kit.Special)
	profile.Skill = merge(base.Skill :: any, kit.Skill)
	profile.Passive = if kit.Passive then table.freeze(table.clone(kit.Passive)) else nil
	return table.freeze(profile) :: ArchetypeSkillProfile
end

local HERO_KITS: { [string]: HeroKitOverride } = {
	hero_han = {
		Archetype = "Striker",
		Basic = { Name = "Gloam Cut" },
		-- A leaping double stab with both daggers reversed: the 1.60x hit lands as two blows.
		Special = { Name = "Nightfall Fangs", Ticks = 2, TickSeconds = 0.1 },
		-- He flashes from point to point round the circle, on the ground and in the air, cutting
		-- through it each time: the 3.20x burst is split over eight waves, one per flash. The
		-- longer cast (1.3s) gives the flashes room.
		Skill = {
			Name = "Abyssal Wake",
			Description = "Han flashes from point to point around the target, on the ground and in the air, cutting through the circle with every flash: 3.20x ATK over 8 flashes to every enemy within 12 studs.",
			Ticks = 8,
			TickSeconds = 0.09,
			CastSeconds = 1.3,
		},
	},
	hero_aaron = {
		Archetype = "Vanguard",
		Basic = { Name = "Bastion Strike" },
		Special = { Name = "Aegis Shield Bash" },
		Skill = {
			Name = "Fortress Bulwark",
			Description = "Aaron plants his phalanx shield, taunting enemies within 25 studs for 4s and raising a barrier equal to 40% Max HP for 6s.",
		},
	},
	hero_catio = {
		Archetype = "Berserker",
		Basic = { Name = "Riftsteel Cleave" },
		Special = { Name = "Resonance Tremor" },
		Skill = {
			Name = "Crystalline Excavation",
			Description = "Catio strikes a resonant fault line, erupting crystal spikes under all enemies within 18 studs for 2.60x ATK blunt damage and bonus gem shards.",
		},
	},
	hero_gide = {
		Archetype = "Berserker",
		Basic = { Name = "Ironvein Chop" },
		Special = { Name = "Bedrock Sundering" },
		Skill = {
			Name = "Tunnelbreaker Fault",
			Description = "Gide drives his heavy axe into the floor, splitting a fault line that erupts jagged stone and crystal spikes under all enemies within 18 studs for 2.60x ATK blunt damage and bonus shard drops.",
		},
	},
	hero_rhyman = {
		Archetype = "Berserker",
		Basic = { Name = "Warbrand Cleave" },
		-- A full turn with the greataxe at arm's length. The 1.50x hit on the target lands as
		-- three cuts, and every other mob within 9 studs of him takes 0.90x ATK over the same three.
		Special = { Name = "Reaver's Whirl", SecondaryEffect = "WHIRLWIND", SecondaryParam = 9.0, SpinDamage = 0.90, Ticks = 3, TickSeconds = 0.12 },
		Skill = {
			Name = "Headsman's Verdict",
			Description = "Rhyman leaps and brings his greataxe straight down through one enemy, slaying any mob outright. Raid bosses and Biome Bosses survive it and take 6.00x ATK instead.",
			Effect = "EXECUTE",
			DamageMultiplier = 6.00,
			Radius = 4.0, -- the crater the blow leaves (visual; the execute hits its target alone)
			CastSeconds = 1.3, -- the crouch, the leap and the fall
		},
	},
	hero_valeria = {
		Archetype = "Healer",
		Basic = { Name = "Emerald Bolt" },
		Special = { Name = "Verdant Mend" },
		Skill = {
			Name = "Sanctuary Miracle",
			Description = "Valeria blooms an emerald sanctuary, restoring 35% Max HP to ALL deployed heroes, cleansing debuffs, and granting +3% HP/s regen for 4s.",
		},
	},
	hero_diran = {
		Archetype = "Healer",
		Basic = { Name = "Runeward Bolt" },
		Special = { Name = "Compass Mend" },
		Skill = {
			Name = "Vitality Covenant",
			HealPercent = 0.55,
			TargetLowestAlly = true,
			MaxHpBuffPercent = 0.25,
			Duration = 8.0,
			Description = "Diran invokes a sacred covenant from his grimoire, prioritizing the deployed ally with the lowest HP to restore 55% Max HP and buff their Max HP by 25% for 8s.",
		},
	},
	hero_ignis = {
		Archetype = "Vanguard",
		Basic = { Name = "Molten Cleave" },
		Special = { Name = "Magma Breaker" },
		Skill = {
			Name = "Infernal Juggernaut",
			Description = "Ignis ignites into a molten juggernaut, taunting enemies within 25 studs for 4s and encasing himself in a magma barrier equal to 40% Max HP for 6s.",
		},
	},
	hero_edis = {
		Archetype = "Striker",
		Basic = { Name = "Ravenclaw Cut" },
		Special = { Name = "Umbral Crosscut" },
		Skill = {
			Name = "Midnight Requiem",
			Description = "Edis vanishes into a whirl of black leather and steel, cutting through everything around the target for 3.20x ATK burst damage in a 12-stud radius.",
		},
	},
	hero_jenna = {
		Archetype = "Marksman",
		Basic = { Name = "Wind-Step Shot" },
		Special = { Name = "Piercing Gale Volley" },
		Skill = {
			Name = "Sylphid Arrow Storm",
			Description = "Jenna looses a sky-flare arrow that opens a wind sigil, raining gale arrows over a 16-stud radius for 2.80x ATK and shredding enemy defense by 20% for 5s.",
		},
	},
	hero_aeli = {
		Archetype = "Marksman",
		Basic = { Name = "Leafwind Arrow" },
		Special = { Name = "Thornbriar Volley" },
		Skill = {
			Name = "Canopy's Wrath",
			Description = "Aeli looses a seed-arrow into the sky that bursts into a canopy of leaf-bladed arrows over a 16-stud radius, dealing 2.80x ATK and shredding enemy defense by 20% for 5s.",
		},
	},
	hero_velkist = {
		Archetype = "Striker",
		Basic = { Name = "Twin Fang Cut" },
		Special = { Name = "Shadow Rend" },
		Skill = {
			Name = "Phantom Lotus Execution",
			Description = "Velkist blinks through the target in a blooming phantom lotus of blades, dealing 3.20x ATK burst damage in a 12-stud radius.",
		},
	},
	hero_eolka = {
		Archetype = "Scholar",
		Basic = { Name = "Ruby Firebolt" },
		Special = { Name = "Wildfire Chain" },
		Skill = {
			Name = "Crimson Hellfire Pillar",
			Description = "Eolka calls a crimson hellfire pillar onto the target area (20-stud radius), dealing 3.50x ATK fire damage and leaving burning ground for 3s.",
		},
	},
	hero_shurn = {
		Archetype = "Scholar",
		Basic = { Name = "Cinder Spark" },
		Special = { Name = "Arcing Hearthbolt" },
		Skill = {
			Name = "Dawnstone Convergence",
			Description = "Shurn raises his crystal-bound branch staff and calls down a radiant pillar of golden-amber light onto the target area (20-stud radius), dealing 3.50x ATK magic damage and scorching the ground for 3s.",
		},
	},
	-- Void archmage (docs/vane-hero-plan.md §3, vane-spell-animations-plan.md). Singularity Lance
	-- is an instant 36-stud beam through the target that hits every mob on the line. Event
	-- Horizon is a black hole for 4s: the 3.50x is split over 8 ticks 0.5s apart, and each tick
	-- drags mobs 1.5 studs inward (bosses and Alphas hold their ground).
	hero_vane = {
		Archetype = "Scholar",
		Basic = { Name = "Null Bolt" },
		Special = {
			Name = "Singularity Lance",
			SecondaryEffect = "BEAM_LINE",
			SecondaryParam = 36, -- beam length, studs
			BeamWidth = 4,
			BeamDamage = 0.8,
			Delivery = "AREA",
			TravelSeconds = 0, -- the beam is instant: it hits on the release frame
		},
		Skill = {
			Name = "Event Horizon",
			Description = "Vane collapses the space around the target into a miniature black hole for 4s (16-stud radius), dragging enemies inward and dealing 3.50x ATK void damage over 8 pulses.",
			Effect = "SINGULARITY",
			Radius = 16.0,
			Ticks = 8,
			TickSeconds = 0.5,
			PullStudsPerTick = 1.5,
			CoreRadius = 3,
			CastSeconds = 1.4,
			TravelSeconds = 0, -- the hole opens on the clench
		},
	},
	hero_morrigan = {
		Archetype = "Vanguard",
		Basic = { Name = "Abyssal Reap" },
		Special = { Name = "Dread Shockwave" },
		Skill = {
			Name = "Obsidian Bastion",
			Description = "Morrigan raises an obsidian bastion, taunting enemies within 25 studs for 4s and gaining an abyssal barrier equal to 40% Max HP for 6s.",
		},
	},
	hero_archon = {
		Archetype = "Striker",
		Basic = { Name = "Void Lance Strike" },
		Special = { Name = "Rift Sever" },
		Skill = {
			Name = "Dimensional Cataclysm",
			Description = "The Sovereign Archon tears open a dimensional rift around the target, dealing 3.20x ATK burst damage in a 12-stud radius.",
		},
	},
	hero_solaris = {
		Archetype = "Scholar",
		Basic = { Name = "Solar Ray" },
		Special = { Name = "Corona Arc" },
		Skill = {
			Name = "Supernova Starfall",
			Description = "Solaris collapses a miniature star onto the battlefield (20-stud radius), dealing 3.50x ATK fire damage with lingering solar flames for 3s.",
		},
	},
	hero_astrea = {
		Archetype = "Marksman",
		Basic = { Name = "Astral Arrow" },
		Special = { Name = "Nebula Piercer" },
		Skill = {
			Name = "Constellation Judgment",
			Description = "Astrea draws a constellation across the sky and fires its stars down over a 16-stud radius, dealing 2.80x ATK and shredding enemy defense by 20% for 5s.",
			CastSeconds = 1.4, -- the pirouette, the sky shot and the hand that calls the stars down
			TravelSeconds = 0.9, -- the arrow climbs and the constellation draws itself before the first stars fall
		},
	},

	-- THE GILDED MIRROR (docs/gilded-mirror-plan.md §5). Numbers match the archetype defaults: a mirror
	-- hero's strength comes from its mirror share, not a stronger kit (Rook's buff is the featured extra).
	hero_isabelle = {
		Archetype = "Marksman",
		Basic = { Name = "Glint Shot" },
		Special = {
			Name = "Ricochet",
			Description = "A 1.50x ATK arrow that bounces once to the nearest other enemy within 14 studs for 0.75x ATK.",
			SecondaryEffect = "RICOCHET",
			SecondaryParam = 1,
			RicochetDamage = 0.75,
			RicochetRadius = 14,
		},
		Skill = {
			Name = "Twin Reflection",
			Description = "Isabelle holds a glowing draw, then the arrow splits: 2.50x ATK to the target and 2.50x ATK to the toughest other enemy within 30 studs (both halves hit a lone target).",
			Effect = "TWIN_SHOT",
			DamageMultiplier = 2.50,
			TwinRange = 30.0, -- how far the second half looks for the toughest other enemy
			CastSeconds = 1.5, -- a long, glowing held draw
		},
	},
	hero_nyx = {
		Archetype = "Striker",
		Basic = { Name = "Gilt Cut", Ticks = 2, TickSeconds = 0.12 },
		Special = { Name = "Mirror Step", Description = "Nyx blinks behind the target for a 1.60x ATK stab with +25% critical chance." },
		Skill = {
			Name = "Shatterdance",
			Description = "Five mirror clones slash inward in turn: 3.25x ATK to the target over five cuts, and half of that to every enemy within 12 studs.",
			DamageMultiplier = 3.25,
			Radius = 12.0,
			Ticks = 5,
			TickSeconds = 0.18, -- spread out so each clone's cut reads
			CastSeconds = 1.4,
		},
		Passive = {
			Name = "Gilded Edge",
			Effect = "GILDED_EDGE",
			GaugeBonus = 0.15,
			Radius = 8,
			Description = "Basic attacks charge 15% more skill gauge while another mirror hero stands within 8 studs.",
		},
	},
	hero_caspian = {
		Archetype = "Vanguard",
		Basic = { Name = "Gilt Edge" },
		Special = { Name = "Polished Bash" },
		Skill = {
			Name = "Looking-Glass Bulwark",
			Description = "Caspian plants his shield and a glass wall rises: enemies within 25 studs are taunted for 4s, he gains a barrier of 40% Max HP for 6s, and for those 6s 20% of the ranged damage he takes is reflected at the shooter.",
			Effect = "MIRROR_WALL",
			ReflectPercent = 0.20,
			CastSeconds = 1.2,
		},
	},
	hero_seraphine = {
		Archetype = "Scholar",
		Basic = { Name = "Shard Bolt" },
		Special = {
			Name = "Refraction",
			Description = "A 1.50x ATK glass prism that splits on impact into three shards, each hitting another enemy within 14 studs for 0.60x ATK.",
			DamageMultiplier = 1.50,
			SecondaryEffect = "RICOCHET",
			SecondaryParam = 3,
			RicochetDamage = 0.60,
			RicochetRadius = 14,
		},
		Skill = {
			Name = "Hall of Mirrors",
			Description = "Four mirror crystals rise around the target and fire for 4s: 3.50x ATK over 8 pulses to the target, and 60% of that to every enemy within 16 studs.",
			Radius = 16.0,
			Ticks = 8,
			TickSeconds = 0.5,
			CastSeconds = 1.4,
		},
	},
	-- Halcyon, the Lighthouse Warden (the Premium Battle Pass's Lv.50 hero): the Vanguard numbers, drawn as a
	-- lighthouse. The beam is the taunt; the barrier left when it ends heals the squad.
	hero_halcyon = {
		Archetype = "Vanguard",
		Basic = { Name = "Harbor Cut" },
		Special = {
			Name = "Beacon Bash",
			Description = "Halcyon drives his shield in and it flares like a lighthouse lens: 1.40x ATK to the target, and the flash hits up to 2 more enemies within 10 studs for 0.50x ATK.",
		},
		Skill = {
			Name = "The Last Lighthouse",
			Description = "The beacon on Halcyon's back blazes and its beam sweeps a full circle: enemies within 25 studs are taunted for 4s and he gains a barrier of 40% Max HP for 6s. When the barrier ends, whatever is left of it heals his squad within 25 studs, shared evenly.",
			Effect = "LIGHTHOUSE",
			HealRadius = 25.0,
			CastSeconds = 1.4, -- the beam's full sweep
		},
		Passive = {
			Name = "Keeper's Watch",
			Effect = "KEEPERS_WATCH",
			GaugeBonus = 0.15,
			Radius = 12,
			Description = "Basic attacks charge 15% more skill gauge while a Healer of his squad stands within 12 studs.",
		},
	},
	hero_rook = {
		Archetype = "Berserker",
		Basic = { Name = "Gilt Cleave" },
		Special = {
			Name = "Last Stand",
			Description = "An overhead chop for 1.50x ATK, rising to 2.50x ATK as Rook's HP falls to 10%, that also staggers enemies within 8 studs.",
			SecondaryEffect = "LAST_STAND",
			SecondaryParam = 8.0,
			MaxMultiplier = 2.50,
		},
		Skill = {
			Name = "Gilded Frenzy",
			Description = "Rook leaps and slams the ground for 1.20x ATK within 18 studs, tears into a whirlwind of 4 spins for 0.35x ATK each within 12 studs (2.60x in total), then gains +25% attack speed for 4s.",
			Effect = "FRENZY",
			Radius = 18.0,
			SpinRadius = 12.0,
			Ticks = 5, -- the slam, then one tick per spin
			TickSeconds = 0.3,
			SlamShare = 1.2 / 2.6,
			AttackSpeedBonus = 0.25,
			BuffSeconds = 4,
			CastSeconds = 2.4,
		},
	},

	-- BATTLE PASS (free row, Lv.50). Liora, the Lantern Pilgrim: a road healer who spreads her
	-- healing (two allies, three lanterns, a steady passive) instead of one big burst.
	hero_liora = {
		Archetype = "Healer",
		Basic = { Name = "Wayfarer's Spark" },
		Special = {
			Name = "Twin Wicks",
			Description = "Two lantern flames strike the target for 1.20x ATK, and two motes mend the two most wounded allies for 5% Max HP each.",
			SecondaryEffect = "TWIN_MEND",
			SecondaryParam = 0.05,
			MendTargets = 2,
		},
		Skill = {
			Name = "The Road Home",
			Description = "Liora raises her lantern: every deployed hero recovers 30% Max HP, and three Waystone lanterns light up around the squad for 6s, healing allies within 10 studs of one for 2% Max HP each second.",
			Effect = "WAYSTONES",
			HealPercent = 0.30,
			Radius = 10.0,
			Duration = 6.0,
			Waystones = 3,
			WaystoneSpread = 7.0,
			WaystoneHealPercent = 0.02,
			CastSeconds = 1.3, -- the gather, the lantern raised high and the release (her Skill clip)
		},
		Passive = {
			Name = "Pilgrim's Lantern",
			Effect = "PILGRIM_LANTERN",
			HealPercent = 0.01,
			PulseSeconds = 1,
			Radius = 40,
			Description = "Every second, her lantern mends the most wounded ally within 40 studs for 1% Max HP.",
		},
	},
	-- Roster expansion (docs/hero-roster-expansion-concept.md): the archetype budgets, re-shaped only where
	-- noted. Commons, Uncommons and Rares are pure archetype kits with their own names and promises.
	hero_bram = {
		Archetype = "Vanguard",
		Basic = { Name = "Watchman's Cut" },
		Special = { Name = "Gatebreaker Shove" },
		Skill = {
			Name = "Palisade Stand",
			Description = "Bram hammers his sword on his shield: an amber-iron ring taunts enemies within 25 studs for 4s, and a warded bastion shell gives him a barrier equal to 40% Max HP for 6s.",
		},
	},
	hero_kestrel = {
		Archetype = "Marksman",
		Basic = { Name = "Featherline Shot" },
		Special = { Name = "Split-Shaft Volley" },
		Skill = {
			Name = "Watchfire Rain",
			Description = "Kestrel blows her lookout whistle and looses a red watchfire flare overhead; four waves of arrows rain on the painted sigil (16-stud radius) for 2.80x ATK and shred enemy defense by 20% for 5s.",
		},
	},
	-- The Special's 1.60x lands as two quick cuts (a feint, then the real one).
	hero_corvin = {
		Archetype = "Striker",
		Basic = { Name = "Gutter Flick" },
		Special = { Name = "Cross-Street Feint", Ticks = 2, TickSeconds = 0.08 },
		Skill = {
			Name = "Cobblestone Flurry",
			Description = "Corvin drops low and spins a flurry of cold steel crescents round the target, dealing 3.20x ATK burst damage to every enemy within 12 studs.",
		},
	},
	hero_tamsin = {
		Archetype = "Healer",
		Basic = { Name = "Lampfire Bolt" },
		Special = { Name = "Oil-Wick Balm" },
		Skill = {
			Name = "Lampkeeper's Vigil",
			Description = "Tamsin unfurls a Velmari gill-wheel round the squad: every deployed hero recovers 35% Max HP under a seafoam column of lamplight, is cleansed of debuffs, and regenerates 3% HP/s for 4s.",
		},
	},
	-- Budget-neutral twist: the Scholar's 3.50x (and its 0.60x splash) falls as three thunderbolts
	-- 0.2s apart instead of one meteor. Same total damage; the cast holds him 0.05s longer.
	hero_orin = {
		Archetype = "Scholar",
		Basic = { Name = "Copper-Arc Spark" },
		Special = { Name = "Forked Cairn-Bolt" },
		Skill = {
			Name = "Highland Tempest",
			Description = "Orin raises a hammered-copper storm ring over the target area and calls down three rolling thunderbolts, dealing 3.50x ATK over 3 strikes to every enemy within 20 studs.",
			Ticks = 3,
			TickSeconds = 0.2,
			CastSeconds = 1.25,
		},
	},
	hero_pell = {
		Archetype = "Vanguard",
		Basic = { Name = "Starplate Slash" },
		Special = { Name = "Astrolabe Bash" },
		Skill = {
			Name = "Halcyr Ward",
			Description = "Pell plants his feet and pulses an indigo-and-brass warding ring that taunts enemies within 25 studs for 4s, wrapping himself in a star-glass barrier equal to 40% Max HP for 6s.",
		},
	},
	hero_mira = {
		Archetype = "Striker",
		Basic = { Name = "Comet Nick" },
		Special = { Name = "Shooting-Star Cross" },
		Skill = {
			Name = "Meteor Dash",
			Description = "Mira cuts a comet-tail ring of cyan and rose slashes round the target, dealing 3.20x ATK burst damage to every enemy within 12 studs.",
		},
	},
	hero_wren = {
		Archetype = "Scholar",
		Basic = { Name = "Star-Ink Dart" },
		Special = { Name = "Constellation Snap" },
		Skill = {
			Name = "Fallen Almanac",
			Description = "Wren opens a spinning brass star-chart over the target area and drops a blazing star-shard on it, dealing 3.50x ATK to every enemy within 20 studs and leaving starfire on the ground for 3s.",
		},
	},
	hero_draxen = {
		Archetype = "Berserker",
		Basic = { Name = "Sky-Iron Hew" },
		Special = { Name = "Crater Drop" },
		Skill = {
			Name = "Starfall Rupture",
			Description = "Draxen drives his greataxe into the floor and star-obsidian spikes erupt under every enemy within 18 studs, dealing 2.60x ATK blunt damage and yielding bonus shard drops.",
		},
	},
	hero_lyra = {
		Archetype = "Marksman",
		Basic = { Name = "Dusk-Feather Arrow" },
		Special = { Name = "Moon-Pierce Volley" },
		Skill = {
			Name = "Lunar Hail",
			Description = "Lyra looses a silver moon-flare that opens a crescent sigil overhead; four waves of starlight arrows fall over a 16-stud radius for 2.80x ATK and shred enemy defense by 20% for 5s.",
		},
	},
	-- Budget-neutral twist: the Healer Special's 8% heal is split 4% + 4% over the two most wounded allies
	-- (Liora's TWIN_MEND at a lower share: she heals 5% + 5%).
	hero_celeste = {
		Archetype = "Healer",
		Basic = { Name = "Vesper Chime" },
		Special = {
			Name = "Twin Star-Hymn",
			Description = "A golden chime strikes the target for 1.20x ATK, and two starlight motes mend the two most wounded allies for 4% Max HP each.",
			SecondaryEffect = "TWIN_MEND",
			SecondaryParam = 0.04,
			MendTargets = 2,
		},
		Skill = {
			Name = "Starlight Sanctuary",
			Description = "Celeste sings a silver-and-gold choir ring underfoot: every deployed hero recovers 35% Max HP under a column of starlight, is cleansed of debuffs, and regenerates 3% HP/s for 4s.",
		},
	},
}

local heroProfiles: { [string]: ArchetypeSkillProfile } = {}
for heroId, kit in HERO_KITS do
	heroProfiles[heroId] = buildHeroProfile(heroId, kit)
end
ArchetypeCombatSkills.HeroProfiles = table.freeze(heroProfiles)

-- Resolves a hero-specific kit first (by HeroId / TemplateId), then falls back to an
-- archetype profile. Accepts either a HeroId or an Archetype as the first argument
-- for backward compatibility with archetype-only callers.
function ArchetypeCombatSkills.GetSkillProfile(heroIdOrArchetype: string?, fallbackArchetype: string?): ArchetypeSkillProfile
	if heroIdOrArchetype then
		local heroProfile = ArchetypeCombatSkills.HeroProfiles[heroIdOrArchetype]
		if heroProfile then
			return heroProfile
		end
		local archetypeProfile = ArchetypeCombatSkills.Profiles[heroIdOrArchetype]
		if archetypeProfile then
			return archetypeProfile
		end
	end
	if fallbackArchetype then
		return ArchetypeCombatSkills.Profiles[fallbackArchetype] or ArchetypeCombatSkills.DefaultProfile
	end
	return ArchetypeCombatSkills.DefaultProfile
end

return table.freeze(ArchetypeCombatSkills)
